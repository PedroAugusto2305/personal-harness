import AppKit
import MetisNucleo
import SwiftUI
import WebKit

/// O que a linha de comando pede (para o agente conferir a tela sem o Pedro):
/// `--tela inicio|projetos|kanban|…|ajustes|terminal|projeto`,
/// (uma seção dos Ajustes abre pelo nome dela: `contas`, `aparencia`, `atalhos`…), `--sessao <id>`, `--projeto <id>`, `--tema <id>`, `--tamanho 1280x820`,
/// `--foto <arquivo.png>` (tira a foto da própria janela depois de `--espera` segundos e sai),
/// `--mudar-tamanho 900x560` (muda o tamanho 3 s depois de abrir, como quem arrasta a borda),
/// `--capa <arquivo.json>` (mostra a capa da atualização com esse estado, para conferir a tela),
/// `--sem-abertura` (não dispara o gatilho `abertura` da versão pronta; com `--foto`, também não),
/// `--acao reiniciar|perfil:<id>` (depois de ligar, reinicia o núcleo ou troca de perfil, sem confirmar),
/// `--vista conversa|terminal` (o que o painel do agente mostra), `--buscar <texto>` (abre a busca ⌘F com ele),
/// `--eventos <arquivo>` (eventos do núcleo em JSON, um por linha, só para a bancada), `--rolar fim` (a tela rolada até embaixo; com valor, porque uma opção solta faz o AppKit tomar a seguinte por documento), `--escrever <texto>` (escreve na barra sem enviar) e `--anexar <arquivo>` (pode repetir),
/// `--mandar <texto>` (escreve na barra e envia, como se você tivesse digitado; pode repetir, um a cada 2 s),
/// `--web <endereço>` (abre o painel do navegador com uma aba nesse endereço; `--design` liga o modo de design nela).
struct Pedido {
    var tela = "inicio"
    var projeto: String?
    /// Etapa 9a, com `--tela agentes`: o agente escolhido; `--modo lista|papel|sprite|novo` abre a lista ou o editor.
    var agente: String?
    var capa: String?
    var semAbertura = false
    var acao: String?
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
    /// Etapa 6, para a bancada (mac/scripts/isolado.sh).
    var mandar: [String] = []
    /// Escreve na barra sem enviar (as sugestões do `/` e do `@`) e põe arquivos como anexo.
    var escrever: String?
    var anexar: [String] = []
    /// Abre a tela rolada até o fim (a foto do que fica embaixo).
    var noFim = false
    /// Um evento do núcleo em JSON por linha, entregue depois de ligar (o que a bancada não consegue provocar).
    var eventos: String?
    var vista: VistaDoAgente?
    /// F2: abre o painel do navegador com uma aba nesse endereço (`--web <url>`).
    var web: String?
    /// Com `--web`, liga o modo de design na aba (`--design`).
    var design = false
    /// Etapa 7b, o Kanban: `--modo projetos|agentes`, `--cartao <trecho>` (abre a tarefa) e `--dialogo rodar|lote|escolher|nova`.
    var modo: String?
    var cartao: String?
    var dialogo: String?
    /// `--paleta tudo|pular`: abre o ⌘K ou o ⌘J, com o texto de `--buscar`.
    var paleta: String?
    /// Etapa 7c: `--painel mudancas|arquivos|portas|brain|contexto` e `--doc <tipo>:<caminho na worktree>[:<modo do diff>]`.
    var painel: String?
    var documento: String?
    /// Etapa 7d: `--linha <título>` acende a linha dos Ajustes, e `--fazer <id>` roda uma ação como se fosse a tecla dela (pode repetir).
    var linha: String?
    var fazer: [String] = []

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
            case "--mandar": if let texto = proximo() { pedido.mandar.append(texto) }
            case "--escrever": pedido.escrever = proximo()
            case "--anexar": if let caminho = proximo() { pedido.anexar.append(caminho) }
            case "--eventos": pedido.eventos = proximo()
            case "--rolar": pedido.noFim = proximo() == "fim"
            case "--vista": pedido.vista = proximo().flatMap(VistaDoAgente.init(rawValue:))
            case "--web": pedido.web = proximo()
            case "--design": pedido.design = true
            case "--modo": pedido.modo = proximo()
            case "--cartao": pedido.cartao = proximo()
            case "--dialogo": pedido.dialogo = proximo()
            case "--paleta": pedido.paleta = proximo()
            case "--painel": pedido.painel = proximo()
            case "--doc": pedido.documento = proximo()
            case "--linha": pedido.linha = proximo()
            case "--fazer": if let id = proximo() { pedido.fazer.append(id) }
            case "--projeto": pedido.projeto = proximo()
            case "--agente": pedido.agente = proximo()
            case "--capa": pedido.capa = proximo()
            case "--sem-abertura": pedido.semAbertura = true
            case "--acao": pedido.acao = proximo()
            case "--mudar-tamanho":
                let partes = (proximo() ?? "").split(separator: "x").compactMap { Double($0) }
                if partes.count == 2 { pedido.mudarPara = CGSize(width: partes[0], height: partes[1]) }
            default: break
            }
            i += 1
        }
        if pedido.foto != nil { pedido.semAbertura = true }
        return pedido
    }

    /// A tela pedida em `--tela` (nil: a de sempre, o Início).
    var telaInicial: Tela? {
        if tela.hasPrefix("ajustes:") { return .ajustes(SecaoAjustes(rawValue: String(tela.dropFirst(8))) ?? .contas) }
        switch tela {
        case "sistema": return .ajustes(.recursos)
        case "ajustes": return .ajustes(.contas)
        case "terminais": return .terminais
        case "terminal": return sessao.map { .terminal($0) }
        case "projeto": return projeto.map { .projeto($0) }
        case "projetos": return .projetos
        case "kanban": return .kanban
        case "quadros": return .quadros
        case "artefatos": return .artefatos
        case "brain": return .brain
        case "agentes": return .agentes
        case "estudo": return .estudo
        case "automacoes": return .automacoes
        case "conectores": return .conectores
        default: return SecaoAjustes(rawValue: tela).map { .ajustes($0) }
        }
    }
}

@main
struct MetisNativoApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    @State private var estado: EstadoApp

    init() {
        // `Metis --aviso '<json>'`: só o aviso, sem janela nem núcleo.
        let argumentos = CommandLine.arguments
        if let i = argumentos.firstIndex(of: "--aviso"), i + 1 < argumentos.count {
            exit(Avisos.ajudante(argumentos[i + 1]))
        }
        // Aberto pelo Finder ou pelo Dock, o app herda um PATH curto: o do shell de login entra antes
        // de subir qualquer núcleo (o `uv`, o `claude` e o `codex` moram nele).
        Ambiente.descartarSessao()
        Ambiente.adotarPathDoLogin()
        Fontes.registrar()
        let estado = EstadoApp(pedido: Pedido.daLinhaDeComando())
        _estado = State(initialValue: estado)
        Delegado.estado = estado
    }

    var body: some Scene {
        WindowGroup("MÊTIS", id: "principal") {
            Self.conteudo(estado)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: estado.pedido.largura, height: estado.pedido.altura)
        .commands { Menus(estado: estado) }
    }

    static func conteudo(_ estado: EstadoApp) -> some View {
        Group { if Dots.prova { ProvaDosDots(pedido: estado.pedido) } else { Raiz(estado: estado) } }.frame(minWidth: 900, minHeight: 560)
    }
}

final class Delegado: NSObject, NSApplicationDelegate {
    @MainActor static var estado: EstadoApp?
    @MainActor private static var daFoto: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) { Avisos.prepararCliques() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Rodando direto do `swift run` (fora do .app), o processo nasce sem Dock nem foco.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // Aqui, e não na janela: aberto em segundo plano, o app só ganha janela quando você vem a ele.
        if !Dots.prova { Self.estado?.iniciar() }
        let pedido = Pedido.daLinhaDeComando()
        if let novo = pedido.mudarPara {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                for janela in NSApp.windows where janela.isVisible {
                    janela.setContentSize(novo)
                }
            }
        }
        if let foto = pedido.foto {
            // Com outro app na frente o macOS não ativa este, e sem ativar o SwiftUI não cria a janela: a foto cria a dela, atrás.
            if let estado = Self.estado, !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
                let j = NSWindow(contentRect: NSRect(x: 0, y: 0, width: pedido.largura, height: pedido.altura), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
                j.titlebarAppearsTransparent = true; j.titleVisibility = .hidden; j.isReleasedWhenClosed = false
                j.contentView = NSHostingView(rootView: MetisNativoApp.conteudo(estado))
                j.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 1)
                j.orderBack(nil)
                Self.daFoto = j
            }
            // Atrás das outras janelas: o Stage Manager não encolhe a janela nesse nível e a foto não fica na
            // frente de quem está usando o Mac (a captura pega a janela mesmo coberta).
            DispatchQueue.main.async {
                for janela in NSApp.windows where janela.isVisible {
                    if pedido.mudarPara == nil { janela.setContentSize(NSSize(width: pedido.largura, height: pedido.altura)) }
                    janela.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 1)
                    janela.collectionBehavior.formUnion([.stationary, .ignoresCycle])
                }
            }
            // O SwiftUI restaura a posição da última execução, que pode estar fora da tela
            // principal (outro monitor); a captura só pega o que aparece. Centraliza antes.
            // Um balão aberto é janela filha e anda com a mãe: centralizado sozinho, sairia longe do botão dele.
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, pedido.espera - 1)) {
                for janela in NSApp.windows where janela.isVisible && janela.parent == nil {
                    if let tela = NSScreen.screens.first?.visibleFrame {  // a tela da barra de menus
                        janela.setFrameOrigin(NSPoint(x: tela.midX - janela.frame.width / 2, y: tela.midY - janela.frame.height / 2))
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.6, pedido.espera - 0.4)) { NotificationCenter.default.post(name: Foto.vaiTirar, object: nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + pedido.espera) {
                Task { @MainActor in
                    Foto.tirar(para: URL(fileURLWithPath: foto), paginas: await Foto.paginas())
                    // Com um diálogo aberto o AppKit recusa o encerramento: sai mesmo assim.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
                    NSApp.terminate(nil)
                }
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
    /// Pouco antes de fotografar: quem desenha por conta própria termina o que está pendente.
    static let vaiTirar = Notification.Name("metis.foto.vaiTirar")
    private typealias CriarImagem = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    /// O retrato de cada página à vista: com a janela coberta o WebKit para de pintar e a captura traz só o fundo.
    @MainActor
    static func paginas() async -> [(vista: WKWebView, imagem: CGImage)] {
        func dentro(_ v: NSView) -> [WKWebView] { v.isHidden ? [] : (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(dentro) }
        var prontas: [(vista: WKWebView, imagem: CGImage)] = []
        for web in NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(dentro) where web.bounds.width > 1 {
            if let foto = try? await web.takeSnapshot(configuration: nil), let imagem = foto.cgImage(forProposedRect: nil, context: nil, hints: nil) { prontas.append((web, imagem)) }
        }
        return prontas
    }

    @MainActor
    static func tirar(para destino: URL, paginas: [(vista: WKWebView, imagem: CGImage)] = []) {
        // A maior janela visível: dicas e painéis do sistema também são janelas do app.
        let janelas = NSApp.windows.filter(\.isVisible).sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
        if ProcessInfo.processInfo.environment["METIS_DEPURAR"] == "1" {
            for j in NSApp.windows { FileHandle.standardError.write(Data("janela: \(type(of: j)) \(j.frame) visível=\(j.isVisible) filha=\(j.parent != nil) tela=\(j.screen?.frame ?? .zero) app escondido=\(NSApp.isHidden)\n".utf8)) }
        }
        guard let janela = janelas.first, let vista = janela.contentView else {
            FileHandle.standardError.write(Data("sem janela para fotografar\n".utf8))
            return
        }
        var imagem: CGImage?
        if let simbolo = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") {
            let criar = unsafeBitCast(simbolo, to: CriarImagem.self)
            // .null = só os limites da janela; 1 << 3 = optionIncludingWindow; 1 << 0 = boundsIgnoreFraming.
            let fotografar = { (j: NSWindow) in criar(.null, 1 << 3, UInt32(j.windowNumber), 1 << 0)?.takeRetainedValue() }
            imagem = fotografar(janela)
            if let fundo = imagem, !paginas.isEmpty,
               let c = CGContext(data: nil, width: fundo.width, height: fundo.height, bitsPerComponent: 8, bytesPerRow: 0, space: fundo.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                let escala = CGFloat(fundo.width) / janela.frame.width
                c.draw(fundo, in: CGRect(x: 0, y: 0, width: fundo.width, height: fundo.height))
                for pagina in paginas where pagina.vista.window === janela {
                    let r = pagina.vista.convert(pagina.vista.bounds, to: nil)
                    c.draw(pagina.imagem, in: CGRect(x: r.minX * escala, y: r.minY * escala, width: r.width * escala, height: r.height * escala))
                }
                imagem = c.makeImage()
            }
            // O diálogo (sheet) e o balão (popover) são outras janelas: entram por cima, no lugar delas.
            let porCima = ([janela.attachedSheet].compactMap { $0 } + (janela.childWindows ?? [])).filter(\.isVisible)
            for folha in porCima {
                guard let fundo = imagem, let frente = fotografar(folha),
                      let c = CGContext(data: nil, width: fundo.width, height: fundo.height, bitsPerComponent: 8, bytesPerRow: 0, space: fundo.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                let escala = CGFloat(fundo.width) / janela.frame.width
                c.draw(fundo, in: CGRect(x: 0, y: 0, width: fundo.width, height: fundo.height))
                c.draw(frente, in: CGRect(x: (folha.frame.minX - janela.frame.minX) * escala, y: (folha.frame.minY - janela.frame.minY) * escala,
                                          width: folha.frame.width * escala, height: folha.frame.height * escala))
                imagem = c.makeImage()
            }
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

