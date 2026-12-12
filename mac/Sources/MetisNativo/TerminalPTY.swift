import AppKit
import MetisNucleo
import SwiftTerm
import SwiftUI

/// O terminal de uma sessão no app nativo (F2), no lugar do xterm.js do `TerminalView.tsx`: um
/// SwiftTerm ligado ao WebSocket do PTY do núcleo, com a reposição do backlog, religando sozinho
/// quando a ligação cai (o núcleo reiniciando com os terminais vivos no guardião, A5) e seguindo a
/// regra de um app por sessão (o núcleo fecha o terminal daqui quando a MÊTIS atual o toma).
///
/// Um hóspede por sessão, guardado pela tela de Terminais enquanto a sessão está aberta aqui: trocar
/// de aba ou de worktree só tira a view da janela, como a tela React, que deixa todos montados.
@MainActor @Observable
final class HospedeDoTerminal: NSObject, TerminalViewDelegate {
    enum Situacao: Equatable {
        case ligando
        case ligado
        /// A sessão está aberta no outro app (`janela`: a MÊTIS atual).
        case noOutroApp(String)
        case encerrado(Int?)
        /// A ligação caiu e está tentando de novo.
        case religando
    }

    let sessaoId: String
    @ObservationIgnored let vista: TerminalDaMetis
    private(set) var situacao: Situacao = .ligando
    /// Quando o terminal apareceu pela última vez (para soltar os mais antigos, `TerminaisEstado`).
    @ObservationIgnored var ultimaVez = Date()

    @ObservationIgnored private var conexao: ConexaoPTY?
    @ObservationIgnored private let runtimeAtual: @MainActor () -> Runtime?
    @ObservationIgnored private var tentativas = 0
    @ObservationIgnored private var religar: DispatchWorkItem?
    @ObservationIgnored private var abriuUmaVez = false
    @ObservationIgnored private var desligado = false
    @ObservationIgnored private var tamanho: (cols: Int, rows: Int)?
    /// Bytes que chegaram antes de o terminal ter tamanho de verdade. O backlog chega logo que o
    /// WebSocket abre, muitas vezes antes de o SwiftUI pôr a view na janela; dado entregue nessa
    /// hora se perdia (o terminal abria vazio). Depois do primeiro tamanho, entra direto.
    @ObservationIgnored private var esperando: [UInt8] = []
    @ObservationIgnored private var teveTamanho = false
    /// Abrir link do terminal (⌘clique); o navegador embutido é outra tarefa, então vai para o Mac.
    @ObservationIgnored var aoAbrirLink: (URL) -> Void = { NSWorkspace.shared.open($0) }

    init(sessao: String, runtimeAtual: @escaping @MainActor () -> Runtime?, aparencia: AparenciaDoTerminal) {
        sessaoId = sessao
        self.runtimeAtual = runtimeAtual
        // 5.000 linhas de histórico, como o xterm.js da tela React (o padrão do SwiftTerm é 500, e a
        // busca e a rolagem não alcançam o que saiu dele).
        vista = TerminalDaMetis(frame: NSRect(x: 0, y: 0, width: 800, height: 500), options: TerminalOptions(scrollback: 5000))
        super.init()
        vista.terminalDelegate = self
        vista.optionAsMetaKey = true
        // O xterm.js da MÊTIS sublinha sempre o hiperlink OSC 8 (o link do artefato, o "Security guide"
        // do Claude); o padrão do SwiftTerm só sublinha com ⌘ e o mouse em cima.
        vista.linkHighlightMode = .always
        vista.registerForDraggedTypes([.fileURL])
        aplicar(aparencia)
        // Metal por padrão (F0: 8 MB em 0,14 s contra 1,08 s do xterm.js); METIS_METAL=0 desliga.
        if ProcessInfo.processInfo.environment["METIS_METAL"] != "0" { try? vista.setUseMetal(true) }
    }

    // MARK: - Ligação

    /// Liga ao PTY. `tomar`: o Pedro abriu a sessão aqui, então ela sai da MÊTIS atual.
    func ligar(tomar: Bool) {
        religar?.cancel()
        conexao?.fechar()
        conexao = nil
        desligado = false
        guard let runtime = runtimeAtual(), let endereco = runtime.enderecoPTY(sessao: sessaoId, cliente: "nativa", tomar: tomar) else {
            agendarReligar()
            return
        }
        if situacao != .ligado { situacao = abriuUmaVez ? .religando : .ligando }
        let conexao = ConexaoPTY(endereco: endereco)
        let depurar = ProcessInfo.processInfo.environment["METIS_DEPURAR"] == "1"
        // O hóspede é do MainActor: os avisos chegam na fila do WebSocket e passam para a principal.
        conexao.aoAbrir = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.abriu(conexao) } }
        }
        conexao.aoReceber = { [weak self] dados in
            let bytes = [UInt8](dados)
            if depurar { FileHandle.standardError.write(Data("pty \(conexao.hashValue): \(bytes.count) bytes\n".utf8)) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.entregar(bytes, de: conexao) } }
        }
        conexao.aoSair = { [weak self] codigo in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.conexao === conexao else { return }
                    self.situacao = .encerrado(codigo)
                    let texto = codigo.map { " · código \($0)" } ?? ""
                    self.vista.feed(text: "\r\n\u{1b}[2m[sessão encerrada\(texto)]\u{1b}[0m\r\n")
                }
            }
        }
        conexao.aoRecusar = { [weak self] dono in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.conexao === conexao else { return }
                    self.situacao = .noOutroApp(dono)
                }
            }
        }
        conexao.aoCair = { [weak self] codigo in
            if depurar { FileHandle.standardError.write(Data("pty caiu: \(codigo)\n".utf8)) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.conexao === conexao, !self.desligado else { return }
                    if case .noOutroApp = self.situacao { return }
                    if case .encerrado = self.situacao { return }
                    self.situacao = .religando
                    self.agendarReligar()
                }
            }
        }
        self.conexao = conexao
        conexao.abrir()
        if let tamanho { conexao.redimensionar(cols: tamanho.cols, rows: tamanho.rows) }
    }

    private func abriu(_ conexao: ConexaoPTY) {
        guard self.conexao === conexao else { return }
        // Religando (ou voltando da MÊTIS atual), o histórico vem inteiro de novo: a tela recomeça.
        if abriuUmaVez {
            vista.feed(text: "\u{1b}c")  // RIS: a tela e o histórico recomeçam
            esperando = []
        }
        abriuUmaVez = true
        tentativas = 0
        situacao = .ligado
        if let tamanho { conexao.redimensionar(cols: tamanho.cols, rows: tamanho.rows) }
    }

    /// Tenta de novo com espera crescente (até 5 s), como a tela React desde a v1.8.0.
    private func agendarReligar() {
        guard !desligado else { return }
        religar?.cancel()
        let espera = min(5.0, 0.25 * pow(2, Double(tentativas)))
        tentativas += 1
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.desligado else { return }
                self.ligar(tomar: false)
            }
        }
        religar = item
        DispatchQueue.main.asyncAfter(deadline: .now() + espera, execute: item)
    }

    /// Solta a sessão: a MÊTIS atual religa sozinha quando a folga do núcleo passar.
    func desligar() {
        desligado = true
        religar?.cancel()
        conexao?.fechar()
        conexao = nil
    }

    /// A MÊTIS atual largou a sessão (evento `session.dono`): religa sem tomar.
    func outroAppLargou() {
        if case .noOutroApp = situacao { ligar(tomar: false) }
    }

    // MARK: - Dados

    private func entregar(_ bytes: [UInt8], de conexao: ConexaoPTY) {
        guard self.conexao === conexao else { return }
        if !teveTamanho {
            esperando += bytes
            if esperando.count == bytes.count { tentarEntregar() }
            return
        }
        vista.feed(byteArray: bytes[...])
    }

    private func tentarEntregar() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.vista.window == nil || self.vista.bounds.width < 40 { return self.tentarEntregar() }
                self.teveTamanho = true
                let tudo = self.esperando
                self.esperando = []
                self.vista.feed(byteArray: tudo[...])
            }
        }
    }

    /// Cola como colagem de verdade (um caminho arrastado): quem entrega é o núcleo.
    func colar(_ texto: String) { conexao?.colar(texto) }

    // MARK: - Aparência e ações

    func aplicar(_ a: AparenciaDoTerminal) {
        let fonte = NSFont(name: a.fonte, size: a.tamanho) ?? NSFont(name: "SF Mono", size: a.tamanho)
            ?? NSFont.monospacedSystemFont(ofSize: a.tamanho, weight: .regular)
        if vista.font != fonte { vista.font = fonte }
        vista.nativeBackgroundColor = Tema.ns(a.fundo)
        vista.nativeForegroundColor = Tema.ns(a.texto)
        vista.caretColor = Tema.ns(a.cursor)
        vista.selectedTextBackgroundColor = Tema.ns(a.selecao)
        vista.installColors(a.ansi.map { hex in
            let (r, g, b) = Tema.rgb(hex) ?? (1, 0, 1)
            return SwiftTerm.Color(red: UInt16(r * 65535), green: UInt16(g * 65535), blue: UInt16(b * 65535))
        })
    }

    func focar() {
        vista.window?.makeFirstResponder(vista)
    }

    /// ⌘F: a barra de busca do próprio SwiftTerm (texto, maiúsculas, palavra inteira e regex).
    func buscar() {
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        vista.performTextFinderAction(item)
    }

    // MARK: - TerminalViewDelegate

    func send(source: TerminalView, data: ArraySlice<UInt8>) { conexao?.entrada(bytes: data) }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        tamanho = (newCols, newRows)
        conexao?.redimensionar(cols: newCols, rows: newRows)
    }

    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func bell(source: TerminalView) {}

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        // Como no xterm.js da MÊTIS: o link só abre com ⌘ (o SwiftTerm já exige o ⌘ no clique).
        if let url = URL(string: request.link), ["http", "https"].contains(url.scheme ?? "") { aoAbrirLink(url) }
    }

    func clipboardCopy(source: TerminalView, content: Data) {
        // OSC 52: o programa no terminal (tmux, nvim, um agente) copia para a área de transferência.
        if let texto = String(data: content, encoding: .utf8) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(texto, forType: .string)
        }
    }

    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

/// As cores e a letra do terminal: o tema do Ghostty guardado no núcleo (o mesmo da MÊTIS atual)
/// por cima das cores do tema da janela, e a Geist Mono da casa.
struct AparenciaDoTerminal: Equatable {
    var fundo: String
    var texto: String
    var cursor: String
    var selecao: String
    var ansi: [String]
    var fonte = "GeistMono-Regular"
    var tamanho: CGFloat = 13

    init(tema: Tema, terminal: TemaDoTerminal?, tamanho: CGFloat) {
        let c = terminal?.cores ?? [:]
        fundo = c["background"] ?? tema["term"]
        texto = c["foreground"] ?? tema["tx"]
        cursor = c["cursor"] ?? tema["acc"]
        selecao = c["selectionBackground"] ?? tema["sel"]
        ansi = terminal?.ansi(base: tema.ansi) ?? tema.ansi
        self.tamanho = tamanho
    }
}

/// O `TerminalView` do SwiftTerm com o que a MÊTIS precisa a mais: aceitar arquivo arrastado, que
/// vira o caminho colado (o `registerForDraggedTypes` é feito por quem cria).
final class TerminalDaMetis: TerminalView {
    var aoSoltarArquivos: ([String]) -> Void = { _ in }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        aoSoltarArquivos(urls.map(\.path))
        return true
    }
}

/// Caminho pronto para colar no terminal: aspas simples só quando precisa (`quotePath` da tela React).
enum Caminhos {
    static func citar(_ caminho: String) -> String {
        let livre = caminho.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "@%+=:,./~-_".unicodeScalars.contains($0) }
        return livre && !caminho.isEmpty ? caminho : "'" + caminho.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func citar(_ caminhos: [String]) -> String { caminhos.map { citar($0) }.joined(separator: " ") }
}

/// A view do terminal de um hóspede num painel. A view do SwiftTerm é do hóspede e muda de caixa
/// quando o painel muda (trocar de aba, dividir): o SwiftUI desfaz a caixa, o terminal continua.
struct TerminalPTY: NSViewRepresentable {
    let hospede: HospedeDoTerminal

    func makeNSView(context: Context) -> CaixaDoTerminal {
        let caixa = CaixaDoTerminal()
        caixa.acolher(hospede.vista)
        return caixa
    }

    func updateNSView(_ caixa: CaixaDoTerminal, context: Context) {
        caixa.acolher(hospede.vista)
    }

    static func dismantleNSView(_ caixa: CaixaDoTerminal, coordinator: ()) {
        caixa.soltar()
    }
}

final class CaixaDoTerminal: NSView {
    private weak var atual: NSView?

    func acolher(_ vista: NSView) {
        if vista.superview === self { return }
        vista.removeFromSuperview()
        vista.frame = bounds
        vista.autoresizingMask = [.width, .height]
        addSubview(vista)
        atual = vista
    }

    func soltar() {
        if let atual, atual.superview === self { atual.removeFromSuperview() }
    }
}
