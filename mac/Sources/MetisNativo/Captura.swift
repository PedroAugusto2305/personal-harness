import AppKit
import Carbon.HIToolbox
import MetisNucleo
import SwiftUI

/// A captura rápida (⌥Espaço): uma caixinha por cima de qualquer app que manda o texto ao núcleo
/// (`POST /captura`), que decide se é lembrete, tarefa, nota ou pedido ao Hermes. É o `CaptureApp.tsx`
/// num `NSPanel`. Atrás de um ajuste deste app: até a troca (F5) o ⌥Espaço é da MÊTIS atual, e o
/// atalho global só tem um dono (o segundo app que pede recebe erro).
@MainActor
final class Captura {
    static let compartilhada = Captura()

    private var atalho: EventHotKeyRef?
    private var tratador: EventHandlerRef?
    private var painel: NSPanel?
    private weak var estado: EstadoApp?
    /// Por que o atalho não ligou (outro app com ele), para Ajustes → Este app.
    private(set) var problema: String?

    func ligar(_ ligado: Bool, estado: EstadoApp) {
        self.estado = estado
        if ligado { registrar() } else { soltar() }
    }

    private func registrar() {
        guard atalho == nil else { return }
        var tipo = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        if tratador == nil {
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in Captura.compartilhada.alternar() }
                return noErr
            }, 1, &tipo, nil, &tratador)
        }
        let id = EventHotKeyID(signature: OSType(0x4D455449), id: 1)  // "METI"
        let codigo = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &atalho)
        problema = codigo == noErr ? nil : "o ⌥Espaço está com outro app (erro \(codigo)); a captura abre pelo menu Arquivo"
    }

    private func soltar() {
        if let atalho { UnregisterEventHotKey(atalho) }
        atalho = nil
        problema = nil
        painel?.orderOut(nil)
    }

    /// Abre a caixinha por cima de tudo (ou fecha, se já estiver na frente).
    func alternar() {
        if let painel, painel.isVisible, painel.isKeyWindow {
            painel.orderOut(nil)
            return
        }
        let painel = painel ?? criarPainel()
        self.painel = painel
        painel.contentView = NSHostingView(rootView: CaixaDeCaptura(estado: estado) { [weak painel] in painel?.orderOut(nil) })
        painel.center()
        NSApp.activate()
        painel.makeKeyAndOrderFront(nil)
    }

    private func criarPainel() -> NSPanel {
        let painel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 132),
                             styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        painel.titlebarAppearsTransparent = true
        painel.titleVisibility = .hidden
        painel.isFloatingPanel = true
        painel.level = .floating
        painel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        painel.hidesOnDeactivate = true
        painel.isMovableByWindowBackground = true
        painel.standardWindowButton(.closeButton)?.isHidden = true
        painel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        painel.standardWindowButton(.zoomButton)?.isHidden = true
        return painel
    }
}

struct CaixaDeCaptura: View {
    let estado: EstadoApp?
    let fechar: () -> Void
    @State private var texto = ""
    @State private var resultado: String?
    @State private var erro: String?
    @State private var mandando = false
    @FocusState private var foco: Bool

    var body: some View {
        let tema = estado?.tema ?? .dracula
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("MÊTIS").font(.metisTitulo(15, .bold)).foregroundStyle(tema.cor("acc"))
                TextField("Me lembra de… · tarefa… · anota… · ou peça ao Hermes", text: $texto)
                    .textFieldStyle(.plain).font(.metis(17)).foregroundStyle(tema.cor("tx"))
                    .focused($foco)
                    .onSubmit { Task { await mandar() } }
                    .onExitCommand(perform: fechar)
                    .disabled(mandando || estado?.nucleo == nil)
                if mandando { ProgressView().controlSize(.small) }
            }
            Group {
                if let erro {
                    Text(erro).foregroundStyle(tema.cor("err"))
                } else if let resultado {
                    Text(resultado).foregroundStyle(tema.cor("ok"))
                } else {
                    Text(estado?.nucleo == nil ? "Núcleo fora do ar" : "Enter manda · Esc fecha").foregroundStyle(tema.cor("fnt"))
                }
            }
            .font(.metis(12))
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(width: 640, alignment: .leading)
        .background(tema.cor("elev"))
        .onAppear { foco = true }
    }

    private func mandar() async {
        let valor = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !valor.isEmpty, let nucleo = estado?.nucleo else { return }
        mandando = true
        erro = nil
        do {
            resultado = try await nucleo.capturar(valor)
            texto = ""
            try? await Task.sleep(for: .seconds(1.8))
            fechar()
        } catch {
            self.erro = error.localizedDescription
        }
        mandando = false
    }
}
