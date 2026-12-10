// Abre uma página num WKWebView, numa janela só dela, para medir a tela React no mesmo motor
// da MÊTIS atual (o Tauri usa o WKWebView do sistema). F0, critérios 2 e 6.
//
//   metis-medida-web URL [--js 'código'] [--js-depois 3] [--foto saida.png] [--segundos 40]
//                        [--tamanho 1280x820] [--resultado 'expressão JS']
//
// --js roda depois de carregar (ex.: clicar até Ajustes → Recursos); --resultado é avaliada
// no fim e impressa (ex.: um número que a página mediu). O PID do processo do WebKit desta
// janela sai na saída, para o `ps` medir memória e CPU só dele.
import AppKit
import WebKit

enum Config {
    static let args = Array(CommandLine.arguments.dropFirst())
    static func valor(_ nome: String) -> String? {
        guard let i = args.firstIndex(of: nome), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static let endereco = args.first.flatMap(URL.init(string:))
    static let segundos = Double(valor("--segundos") ?? "") ?? 40
    static let tamanho = (valor("--tamanho") ?? "1280x820").split(separator: "x").compactMap { Double($0) }
}
func valor(_ nome: String) -> String? { Config.valor(nome) }
guard Config.endereco != nil else {
    print("uso: metis-medida-web URL …")
    exit(2)
}

final class Delegado: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    var janela: NSWindow!
    var web: WKWebView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let quadro = NSRect(x: 80, y: 80, width: Config.tamanho.first ?? 1280, height: Config.tamanho.last ?? 820)
        janela = NSWindow(contentRect: quadro, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        janela.title = "medida web"
        let ajustes = WKWebViewConfiguration()
        ajustes.websiteDataStore = .nonPersistent()
        // Guarda os erros da página em window.__erros (para o --resultado ler).
        let coletor = """
        window.__erros = [];
        window.addEventListener('error', e => window.__erros.push(String(e.message) + ' @' + e.filename + ':' + e.lineno));
        window.addEventListener('unhandledrejection', e => window.__erros.push('promessa: ' + String(e.reason && (e.reason.stack || e.reason))));
        const erroOriginal = console.error;
        console.error = (...a) => { window.__erros.push('console: ' + a.map(String).join(' ').slice(0, 400)); erroOriginal(...a); };
        """
        ajustes.userContentController.addUserScript(WKUserScript(source: coletor, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: quadro, configuration: ajustes)
        web.navigationDelegate = self
        janela.contentView = web
        janela.makeKeyAndOrderFront(nil)
        NSApp.activate()
        web.load(URLRequest(url: Config.endereco!))
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.segundos) { self.terminar() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // O PID do processo de conteúdo (API privada estável desde o macOS 10.x; só para medir).
        if let pid = webView.value(forKey: "_webProcessIdentifier") as? Int {
            print("webcontent_pid: \(pid)")
            fflush(stdout)
        }
        if let js = valor("--js") {
            let espera = Double(valor("--js-depois") ?? "") ?? 3
            DispatchQueue.main.asyncAfter(deadline: .now() + espera) {
                webView.evaluateJavaScript(js) { resultado, erro in
                    print("js: \(String(describing: resultado ?? erro))")
                    fflush(stdout)
                }
            }
        }
    }

    func terminar() {
        let fim = {
            if let foto = valor("--foto") {
                self.web.takeSnapshot(with: nil) { imagem, _ in
                    if let imagem, let tiff = imagem.tiffRepresentation, let mapa = NSBitmapImageRep(data: tiff),
                       let png = mapa.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: foto))
                        print("foto: \(foto)")
                    }
                    exit(0)
                }
            } else {
                exit(0)
            }
        }
        if let expressao = valor("--resultado") {
            web.evaluateJavaScript(expressao) { resultado, erro in
                print("resultado: \(String(describing: resultado ?? erro))")
                fflush(stdout)
                fim()
            }
        } else {
            fim()
        }
    }
}

let app = NSApplication.shared
let delegado = Delegado()
app.delegate = delegado
app.run()
