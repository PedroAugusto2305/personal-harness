import AppKit
import MetisNucleo
import SwiftUI

/// O campo da barra: um `NSTextView` que cresce com o texto (até umas 8 linhas), com as teclas da
/// barra, o print colado virando anexo e o desfazer do Mac.
struct CampoDaBarra: NSViewRepresentable {
    let barra: BarraDoAgente
    let dica: String
    let ligado: Bool
    @Binding var altura: CGFloat
    let aoFocar: () -> Void
    @Environment(\.tema) private var tema

    func makeCoordinator() -> Coordenador { Coordenador(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let rolagem = NSScrollView()
        rolagem.drawsBackground = false
        rolagem.hasVerticalScroller = true
        rolagem.autohidesScrollers = true
        rolagem.scrollerStyle = .overlay
        let campo = CampoDeTexto(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        campo.isRichText = false
        campo.allowsUndo = true
        campo.drawsBackground = false
        campo.isVerticallyResizable = true
        campo.autoresizingMask = .width
        campo.textContainerInset = NSSize(width: 0, height: 3)
        campo.textContainer?.lineFragmentPadding = 0
        campo.textContainer?.widthTracksTextView = true
        campo.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        campo.isAutomaticQuoteSubstitutionEnabled = false
        campo.isAutomaticDashSubstitutionEnabled = false
        campo.isAutomaticTextReplacementEnabled = false
        campo.isAutomaticSpellingCorrectionEnabled = false
        campo.isContinuousSpellCheckingEnabled = false
        campo.delegate = context.coordinator
        campo.string = barra.texto
        rolagem.documentView = campo
        context.coordinator.campo = campo
        return rolagem
    }

    func updateNSView(_ rolagem: NSScrollView, context: Context) {
        context.coordinator.pai = self
        guard let campo = rolagem.documentView as? CampoDeTexto else { return }
        campo.barra = barra
        campo.aoFocar = aoFocar
        barra.campo = campo
        campo.isEditable = ligado
        campo.font = Letras.fonte(14)
        campo.textColor = tema.nsCor("tx")
        campo.insertionPointColor = tema.nsCor("acc")
        campo.selectedTextAttributes = [.backgroundColor: tema.nsCor("acc").withAlphaComponent(0.32)]
        campo.corDaDica = tema.nsCor("fnt")
        campo.dica = dica
        // Só o que mudou por fora (ditado, enviar, outra sessão) entra aqui; digitando, o campo é a fonte.
        if campo.string != barra.texto, !campo.hasMarkedText() {
            campo.string = barra.texto
            campo.setSelectedRange(NSRange(location: (barra.texto as NSString).length, length: 0))
            campo.undoManager?.removeAllActions(withTarget: campo)
        }
        context.coordinator.medir()
    }

    @MainActor
    final class Coordenador: NSObject, NSTextViewDelegate {
        var pai: CampoDaBarra
        weak var campo: CampoDeTexto?

        init(_ pai: CampoDaBarra) { self.pai = pai }

        func textDidChange(_ notification: Notification) {
            guard let campo else { return }
            pai.barra.texto = campo.string
            campo.needsDisplay = true
            medir()
            guard !campo.hasMarkedText() else { return }
            pai.barra.procurarSugestao((campo.string as NSString).substring(to: campo.selectedRange().location))
        }

        func textDidEndEditing(_ notification: Notification) {
            // Um instante de folga: o clique numa sugestão tira o foco antes de chegar nela.
            let barra = pai.barra
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { MainActor.assumeIsolated { barra.sugestao = nil } }
        }

        func medir() {
            guard let campo, let caixa = campo.textContainer, let desenhista = campo.layoutManager else { return }
            desenhista.ensureLayout(for: caixa)
            let nova = min(178, max(25, ceil(desenhista.usedRect(for: caixa).height) + 7))
            if abs(nova - pai.altura) > 0.5 {
                let destino = pai.$altura
                DispatchQueue.main.async { destino.wrappedValue = nova }
            }
        }
    }
}

final class CampoDeTexto: NSTextView {
    weak var barra: BarraDoAgente?
    var aoFocar: () -> Void = {}
    var dica = "" { didSet { if dica != oldValue { needsDisplay = true } } }
    var corDaDica: NSColor = .gray

    override func keyDown(with evento: NSEvent) {
        // Compondo um acento (´ + a), a tecla é do teclado, não da barra.
        if !hasMarkedText(), barra?.tecla(evento) == true { return }
        super.keyDown(with: evento)
    }

    override func becomeFirstResponder() -> Bool {
        let virou = super.becomeFirstResponder()
        if virou { aoFocar() }
        return virou
    }

    /// Arquivo copiado no Finder vira anexo pelo caminho; print vira anexo que sobe; o resto é texto puro.
    override func paste(_ sender: Any?) {
        let area = NSPasteboard.general
        if let urls = area.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            barra?.anexar(urls.map(\.path))
            return
        }
        if area.string(forType: .string) == nil, let png = Self.png(area) {
            barra?.anexarImagem(png)
            return
        }
        pasteAsPlainText(sender)
    }

    static func png(_ area: NSPasteboard) -> Data? {
        if let png = area.data(forType: .png) { return png }
        guard let tiff = area.data(forType: .tiff) else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        // Com só uma imagem na área de transferência, o ⌘V do sistema viria apagado.
        if item.action == #selector(paste(_:)) { return isEditable }
        return super.validateUserInterfaceItem(item)
    }

    /// Quem recebe arquivo arrastado é a barra inteira, não o campo (que colaria o caminho).
    override func updateDragTypeRegistration() { unregisterDraggedTypes() }

    override func draw(_ area: NSRect) {
        super.draw(area)
        guard string.isEmpty, !hasMarkedText() else { return }
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        (dica as NSString).draw(in: bounds.insetBy(dx: textContainerInset.width, dy: textContainerInset.height),
                                withAttributes: [.font: font ?? .systemFont(ofSize: 14), .foregroundColor: corDaDica, .paragraphStyle: p])
    }
}
