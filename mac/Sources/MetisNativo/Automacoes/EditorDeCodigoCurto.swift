import AppKit
import MetisNucleo
import SwiftUI

/// O código de um passo: o mesmo campo do editor de arquivos (recuo, Tab, desfazer), sem calha nem gravação própria.
struct EditorDeCodigoCurto: NSViewRepresentable {
    @Binding var texto: String
    let lingua: String
    var editavel = true
    @Environment(\.tema) private var tema

    func makeCoordinator() -> Coordenador { Coordenador() }

    func makeNSView(context: Context) -> NSScrollView {
        let rolagem = NSScrollView(), campo = CampoDeCodigo(quebrar: true)
        rolagem.documentView = campo
        rolagem.hasVerticalScroller = true
        rolagem.autohidesScrollers = true
        rolagem.wantsLayer = true
        rolagem.layer?.cornerRadius = 9
        rolagem.layer?.borderWidth = 1
        campo.layoutManager?.delegate = context.coordinator.cores
        campo.delegate = context.coordinator
        campo.setAccessibilityLabel("Código do passo")
        context.coordinator.campo = campo
        return rolagem
    }

    func updateNSView(_ rolagem: NSScrollView, context: Context) {
        let c = context.coordinator
        guard let campo = c.campo else { return }
        c.mudou = { texto = $0 }
        campo.isEditable = editavel
        let novas = c.tema != tema || c.lingua != lingua
        (c.tema, c.lingua) = (tema, lingua)
        if novas {
            campo.backgroundColor = tema.nsCor("bg")
            rolagem.backgroundColor = tema.nsCor("bg")
            rolagem.layer?.borderColor = tema.nsCor("line2").cgColor
            campo.textColor = tema.nsCor("tx")
            campo.insertionPointColor = tema.nsCor("acc")
            campo.selectedTextAttributes = [.backgroundColor: tema.nsCor("acc").withAlphaComponent(0.32)]
        }
        if campo.string != texto { campo.trocar(texto); c.colorir() } else if novas { c.colorir() }
    }

    @MainActor
    final class Coordenador: NSObject, NSTextViewDelegate {
        weak var campo: CampoDeCodigo?
        let cores = CoresDaTela()
        var tema: Tema?
        var lingua = ""
        var mudou: (String) -> Void = { _ in }

        func textDidChange(_ aviso: Notification) {
            guard let campo else { return }
            mudou(campo.string)
            colorir()
        }

        /// O código de um passo é curto: colore inteiro a cada mudança.
        func colorir() {
            guard let campo, let tema, let layout = campo.layoutManager else { return }
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: (campo.string as NSString).length))
            var i = 0
            for p in RealceDeCodigo.pedacos(campo.string, lingua: lingua) {
                let n = p.texto.utf16.count
                if p.tipo != .normal { layout.addTemporaryAttribute(.foregroundColor, value: CodigoPintado.cor(p.tipo, tema), forCharacterRange: NSRange(location: i, length: n)) }
                i += n
            }
        }
    }
}
