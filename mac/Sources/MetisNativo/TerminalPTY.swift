import AppKit
import MetisNucleo
import SwiftTerm
import SwiftUI

/// Um terminal SwiftTerm ligado ao WebSocket do PTY de uma sessão do núcleo, no lugar do
/// xterm.js do `TerminalView.tsx`. Só o terminal cru: a barra de entrada, o véu da caixa do
/// Claude e a detecção de menu ficam para a F2.
struct TerminalPTY: NSViewRepresentable {
    let runtime: Runtime
    let sessao: Sessao
    let tema: Tema
    var tamanhoDaLetra: CGFloat = 13

    func makeCoordinator() -> Coordenador { Coordenador() }

    func makeNSView(context: Context) -> TerminalView {
        // 5.000 linhas de histórico, como o xterm.js da tela React (o padrão do SwiftTerm é 500,
        // e a busca e a rolagem não alcançam o que saiu dele).
        let vista = TerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500), options: TerminalOptions(scrollback: 5000))
        vista.terminalDelegate = context.coordinator
        vista.optionAsMetaKey = true
        // O xterm.js da MÊTIS sublinha sempre o hiperlink OSC 8 (o link do artefato, o "Security
        // guide" do Claude); o padrão do SwiftTerm só sublinha com ⌘ e o mouse em cima.
        vista.linkHighlightMode = .always
        vista.font = NSFont(name: "SF Mono", size: tamanhoDaLetra)
            ?? NSFont.monospacedSystemFont(ofSize: tamanhoDaLetra, weight: .regular)
        aplicar(tema, em: vista)
        if ProcessInfo.processInfo.environment["METIS_METAL"] == "1" {
            try? vista.setUseMetal(true)
        }
        context.coordinator.ligar(vista: vista, runtime: runtime, sessao: sessao)
        return vista
    }

    func updateNSView(_ vista: TerminalView, context: Context) {
        if context.coordinator.sessaoId != sessao.id {
            context.coordinator.ligar(vista: vista, runtime: runtime, sessao: sessao)
        }
    }

    static func dismantleNSView(_ vista: TerminalView, coordinator: Coordenador) {
        coordinator.desligar()
    }

    private func aplicar(_ tema: Tema, em vista: TerminalView) {
        vista.nativeBackgroundColor = tema.nsCor("term")
        vista.nativeForegroundColor = tema.nsCor("tx")
        vista.caretColor = tema.nsCor("acc")
        vista.selectedTextBackgroundColor = tema.nsCor("sel")
        vista.installColors(tema.ansi.map { hex in
            let (r, g, b) = Tema.rgb(hex) ?? (1, 0, 1)
            return SwiftTerm.Color(red: UInt16(r * 65535), green: UInt16(g * 65535), blue: UInt16(b * 65535))
        })
    }

    @MainActor
    final class Coordenador: NSObject, TerminalViewDelegate {
        private(set) var sessaoId: String?
        private var conexao: ConexaoPTY?
        private weak var vista: TerminalView?
        /// O último tamanho que o SwiftTerm calculou (chega pelo `sizeChanged`).
        private var tamanho: (cols: Int, rows: Int)?

        func ligar(vista: TerminalView, runtime: Runtime, sessao: Sessao) {
            desligar()
            guard let endereco = runtime.enderecoPTY(sessao: sessao.id) else { return }
            self.vista = vista
            sessaoId = sessao.id
            let conexao = ConexaoPTY(endereco: endereco)
            // O coordenador é do MainActor (e por isso Sendable): os bytes chegam na fila do
            // WebSocket e vão para o SwiftTerm na thread principal.
            let depurar = ProcessInfo.processInfo.environment["METIS_DEPURAR"] == "1"
            conexao.aoReceber = { [weak self] dados in
                let bytes = [UInt8](dados)
                if depurar { FileHandle.standardError.write(Data("pty: \(bytes.count) bytes\n".utf8)) }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.entregar(bytes) } }
            }
            conexao.aoFechar = { [weak self] motivo in
                if depurar { FileHandle.standardError.write(Data("pty fechou: \(motivo)\n".utf8)) }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.vista?.feed(text: "\r\n\u{1b}[2m[MÊTIS nativa: \(motivo)]\u{1b}[0m\r\n") }
                }
            }
            self.conexao = conexao
            conexao.abrir()
            // Prova da busca (critério 1): `--buscar <termo>` procura o termo para trás a partir
            // do fim, 2 s antes da foto, e diz quantas ocorrências achou.
            if let termo = Pedido.daLinhaDeComando().buscar {
                let espera = max(1, Pedido.daLinhaDeComando().espera - 2)
                DispatchQueue.main.asyncAfter(deadline: .now() + espera) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let vista = self?.vista else { return }
                        let inicio = Date()
                        let resumo = vista.searchMatchSummary(termo)
                        let achou = vista.findPrevious(termo)
                        let ms = Int(Date().timeIntervalSince(inicio) * 1000)
                        print("busca: \"\(termo)\" achou=\(achou) ocorrencias=\(resumo.total) ms=\(ms)")
                    }
                }
            }
            if let tamanho { conexao.redimensionar(cols: tamanho.cols, rows: tamanho.rows) }
        }

        /// Bytes que chegaram antes de o terminal estar numa janela com tamanho. O backlog chega
        /// logo que o WebSocket abre, muitas vezes antes do SwiftUI pôr a view na janela; dado
        /// entregue nessa hora se perdia (o terminal abria vazio, só com o cursor).
        private var esperando: [UInt8] = []

        func entregar(_ bytes: [UInt8]) {
            guard let vista else { return }
            if vista.window == nil || vista.bounds.width < 40 || !esperando.isEmpty {
                esperando += bytes
                if esperando.count == bytes.count { tentarDeNovo() }
                return
            }
            vista.feed(byteArray: bytes[...])
        }

        private func tentarDeNovo() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let vista = self.vista else { return }
                    if vista.window == nil || vista.bounds.width < 40 { return self.tentarDeNovo() }
                    let tudo = self.esperando
                    self.esperando = []
                    vista.feed(byteArray: tudo[...])
                }
            }
        }

        func desligar() {
            esperando = []
            conexao?.fechar()
            conexao = nil
            sessaoId = nil
        }

        // MARK: TerminalViewDelegate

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
            // Como no xterm.js da MÊTIS: o link só abre com ⌘ (aqui, sempre no navegador do Mac).
            if let url = URL(string: request.link), ["http", "https"].contains(url.scheme ?? "") {
                NSWorkspace.shared.open(url)
            }
        }

        func clipboardCopy(source: TerminalView, content: Data) {
            if let texto = String(data: content, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(texto, forType: .string)
            }
        }

        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
