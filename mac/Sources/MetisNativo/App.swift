import AppKit
import MetisNucleo
import SwiftUI

/// O que a linha de comando pede (para o agente conferir a tela sem o Pedro):
/// `--tela sistema|terminal`, `--sessao <id>`, `--tema <id>`, `--tamanho 1280x820`,
/// `--foto <arquivo.png>` (tira a foto da própria janela depois de `--espera` segundos e sai),
/// `--mudar-tamanho 900x560` (muda o tamanho 3 s depois de abrir, como quem arrasta a borda).
struct Pedido {
    var tela = "sistema"
    var sessao: String?
    var tema: String?
    var foto: String?
    /// Arquivo gravado para passar pelo terminal com janela (medida do critério 2).
    var reproduzir: String?
    var espera: Double = 4
    var largura: CGFloat = 1280
    var altura: CGFloat = 820
    var mudarPara: CGSize?
    var buscar: String?

    static func daLinhaDeComando(_ argumentos: [String] = CommandLine.arguments) -> Pedido {
        var pedido = Pedido()
        var i = 1
        func proximo() -> String? { i += 1; return i < argumentos.count ? argumentos[i] : nil }
        while i < argumentos.count {
            switch argumentos[i] {
            case "--tela": pedido.tela = proximo() ?? pedido.tela
            case "--sessao": pedido.sessao = proximo()
            case "--tema": pedido.tema = proximo()
            case "--foto": pedido.foto = proximo()
            case "--reproduzir": pedido.reproduzir = proximo()
            case "--espera": pedido.espera = Double(proximo() ?? "") ?? pedido.espera
            case "--tamanho":
                let partes = (proximo() ?? "").split(separator: "x").compactMap { Double($0) }
                if partes.count == 2 { pedido.largura = partes[0]; pedido.altura = partes[1] }
            case "--buscar": pedido.buscar = proximo()
            case "--mudar-tamanho":
                let partes = (proximo() ?? "").split(separator: "x").compactMap { Double($0) }
                if partes.count == 2 { pedido.mudarPara = CGSize(width: partes[0], height: partes[1]) }
            default: break
            }
            i += 1
        }
        return pedido
    }
}

@main
struct MetisNativoApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    private let pedido = Pedido.daLinhaDeComando()

    var body: some Scene {
        WindowGroup("MÊTIS nativa") {
            Raiz(pedido: pedido)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: pedido.largura, height: pedido.altura)
    }
}

final class Delegado: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Rodando direto do `swift run` (fora do .app), o processo nasce sem Dock nem foco.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        let pedido = Pedido.daLinhaDeComando()
        if let novo = pedido.mudarPara {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                for janela in NSApp.windows where janela.isVisible {
                    janela.setContentSize(novo)
                }
            }
        }
        if let foto = pedido.foto {
            // O SwiftUI restaura a posição da última execução, que pode estar fora da tela
            // principal (outro monitor); a captura só pega o que aparece. Centraliza antes.
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, pedido.espera - 1)) {
                for janela in NSApp.windows where janela.isVisible {
                    if let tela = NSScreen.screens.first?.visibleFrame {  // a tela da barra de menus
                        janela.setFrameOrigin(NSPoint(x: tela.midX - janela.frame.width / 2, y: tela.midY - janela.frame.height / 2))
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + pedido.espera) {
                Foto.tirar(para: URL(fileURLWithPath: foto))
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Foto da própria janela, sem a permissão de Gravação de Tela que o `screencapture` exige:
/// um app pode capturar as próprias janelas pelo servidor de janelas. O `CGWindowListCreateImage`
/// saiu do SDK no macOS 15, mas continua no sistema; é chamado pelo nome. Se faltar, cai no
/// desenho das camadas da janela (que perde parte do SwiftUI).
enum Foto {
    private typealias CriarImagem = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    @MainActor
    static func tirar(para destino: URL) {
        // A maior janela visível: dicas e painéis do sistema também são janelas do app.
        let janelas = NSApp.windows.filter(\.isVisible).sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
        if ProcessInfo.processInfo.environment["METIS_DEPURAR"] == "1" {
            for j in NSApp.windows { print("janela: \(type(of: j)) \(j.frame) visível=\(j.isVisible)") }
        }
        guard let janela = janelas.first, let vista = janela.contentView else {
            FileHandle.standardError.write(Data("sem janela para fotografar\n".utf8))
            return
        }
        var imagem: CGImage?
        if let simbolo = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") {
            let criar = unsafeBitCast(simbolo, to: CriarImagem.self)
            // .null = só os limites da janela; 1 << 3 = optionIncludingWindow; 1 << 0 = boundsIgnoreFraming.
            imagem = criar(.null, 1 << 3, UInt32(janela.windowNumber), 1 << 0)?.takeRetainedValue()
        }
        if imagem == nil, let camada = vista.layer {
            let escala = janela.backingScaleFactor
            let largura = Int(vista.bounds.width * escala), altura = Int(vista.bounds.height * escala)
            if let contexto = CGContext(data: nil, width: largura, height: altura, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                contexto.scaleBy(x: escala, y: escala)
                camada.render(in: contexto)
                imagem = contexto.makeImage()
            }
        }
        guard let imagem else { return }
        let mapa = NSBitmapImageRep(cgImage: imagem)
        if let png = mapa.representation(using: .png, properties: [:]) {
            try? png.write(to: destino)
            print("foto: \(destino.path) (\(imagem.width)x\(imagem.height) px)")
        }
    }
}

/// A janela: barra lateral com os terminais do núcleo e os Ajustes; à direita, a tela escolhida.
struct Raiz: View {
    let pedido: Pedido
    @State private var nucleo: Nucleo?
    @State private var erro: String?
    @State private var sessoes: [Sessao] = []
    @State private var escolha: Escolha?
    @State private var tema: Tema = .dracula

    enum Escolha: Hashable {
        case sistema
        case terminal(String)
    }

    var body: some View {
        if let arquivo = pedido.reproduzir {
            ReproducaoView(arquivo: URL(fileURLWithPath: arquivo), tema: tema).padding(10).background(tema.cor("term"))
        } else {
            janela
        }
    }

    private var janela: some View {
        NavigationSplitView {
            barraLateral
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            detalhe
        }
        .environment(\.tema, tema)
        .preferredColorScheme(tema.claro ? .light : .dark)
        .task { await iniciar() }
    }

    private var barraLateral: some View {
        List(selection: $escolha) {
            Section("Terminais") {
                ForEach(sessoes) { sessao in
                    HStack(spacing: 8) {
                        IconeDoTipo(tipo: sessao.kind)
                        Text(sessao.title).lineLimit(1)
                        Spacer()
                        Circle().fill(tema.cor(EstadoSessao.token(sessao.status))).frame(width: 7, height: 7)
                    }
                    .tag(Escolha.terminal(sessao.id))
                }
            }
            Section("Ajustes") {
                Label("Recursos", systemImage: "cpu").tag(Escolha.sistema)
            }
        }
        .scrollContentBackground(.hidden)
        .background(tema.cor("bar"))
    }

    @ViewBuilder
    private var detalhe: some View {
        if let erro {
            CaixaDeErro(texto: erro).padding(30).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(tema.cor("side"))
        } else if let nucleo {
            switch escolha {
            case .terminal(let id):
                if let sessao = sessoes.first(where: { $0.id == id }) {
                    TerminalPTY(runtime: nucleo.runtime, sessao: sessao, tema: tema)
                        .id(sessao.id)
                        .padding(10)
                        .background(tema.cor("term"))
                } else {
                    Text("Sessão \(id) não está mais aberta.").foregroundStyle(tema.cor("mut"))
                }
            default:
                SistemaView(nucleo: nucleo) { id in escolha = .terminal(id) }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(tema.cor("side"))
        }
    }

    private func iniciar() async {
        tema = Tema.escolher(pedido.tema)
        do {
            let nucleo = try Nucleo.noAr()
            self.nucleo = nucleo
            sessoes = try await nucleo.sessoes()
            if pedido.tela == "terminal", let id = pedido.sessao ?? sessoes.first?.id {
                escolha = .terminal(id)
            } else {
                escolha = .sistema
            }
        } catch {
            erro = error.localizedDescription
        }
        // A lista de terminais acompanha o núcleo (a tela React usa o /events; aqui, a cada 5 s).
        while !Task.isCancelled, let nucleo {
            try? await Task.sleep(for: .seconds(5))
            if let novas = try? await nucleo.sessoes() { sessoes = novas }
        }
    }
}
