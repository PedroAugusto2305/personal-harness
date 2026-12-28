import AppKit
import SwiftUI

/// O mouse e o trackpad de uma tela com zoom (o grafo, os quadros, as automações): dois dedos andam, a pinça (ou ⌘ e a
/// roda) aproxima no cursor, e o clique e o arrasto chegam com o ponto na view, de cima para baixo.
struct SensorDeTela: NSViewRepresentable {
    struct Gesto {
        enum Fase { case comecou, andou, acabou }
        var fase: Fase
        var ponto: CGPoint
        /// Do começo do gesto até aqui.
        var andado: CGSize
        var cliques: Int
        var teclas: NSEvent.ModifierFlags
        /// Passou dos 3 pontos: é arrasto, não clique.
        var arrastou: Bool
    }

    var passou: (CGPoint?) -> Void = { _ in }
    var gesto: (Gesto) -> Void
    var andar: (CGSize) -> Void
    var aproximar: (Double, CGPoint) -> Void
    var menu: ((CGPoint) -> NSMenu?)?
    var cursor: NSCursor = .arrow
    /// Onde o sensor deixa o clique passar para o que está embaixo (um cartão com campos, por exemplo).
    var ignora: (CGPoint) -> Bool = { _ in false }
    /// Com cartões por cima do sensor: a rolagem e a pinça valem também sobre eles, menos no que rola por dentro.
    var sobreCartoes = false

    func makeNSView(context: Context) -> Vista { Vista() }
    func updateNSView(_ v: Vista, context: Context) {
        if v.sensor?.cursor !== cursor { v.sensor = self; v.window?.invalidateCursorRects(for: v) } else { v.sensor = self }
    }

    final class Vista: NSView {
        var sensor: SensorDeTela?
        private var inicio: CGPoint?
        private var arrastou = false
        private var vigia: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let vigia { NSEvent.removeMonitor(vigia) }
            vigia = nil
            guard window != nil, sensor?.sobreCartoes == true else { return }
            vigia = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] e in
                let fica = MainActor.assumeIsolated { self?.tomar(e) ?? true }
                return fica ? e : nil
            }
        }

        /// Devolve verdadeiro quando o evento segue para quem está embaixo do cursor.
        private func tomar(_ e: NSEvent) -> Bool {
            guard let janela = window, e.window === janela, visibleRect.contains(ponto(e)), let raiz = janela.contentView, let alvo = raiz.hitTest(raiz.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow), alvo !== self else { return true }
            // Um painel solto por cima da tela (menu, folha) não é cartão.
            if e.type == .scrollWheel, !e.modifierFlags.contains(.command) {
                var v: NSView? = alvo
                while let atual = v {
                    if let r = atual as? NSScrollView, let d = r.documentView, d.frame.height > r.contentView.bounds.height + 1 {
                        let y = r.contentView.bounds.origin.y, fim = d.frame.height - r.contentView.bounds.height
                        if e.scrollingDeltaY > 0 ? y > 0.5 : y < fim - 0.5 { return true }
                    }
                    v = atual.superview
                }
            }
            if e.type == .magnify { magnify(with: e) } else { scrollWheel(with: e) }
            return false
        }

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let dono = superview, super.hitTest(point) != nil else { return nil }
            return sensor?.ignora(convert(point, from: dono)) == true ? nil : self
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }

        override func resetCursorRects() { if let c = sensor?.cursor, c !== NSCursor.arrow { addCursorRect(bounds, cursor: c) } }

        private func ponto(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
        override func mouseMoved(with e: NSEvent) { sensor?.passou(ponto(e)) }
        override func mouseExited(with e: NSEvent) { sensor?.passou(nil) }

        private func mandar(_ fase: Gesto.Fase, _ e: NSEvent) {
            let p = ponto(e), de = inicio ?? p, andado = CGSize(width: p.x - de.x, height: p.y - de.y)
            if abs(andado.width) + abs(andado.height) > 3 { arrastou = true }
            sensor?.gesto(Gesto(fase: fase, ponto: p, andado: andado, cliques: e.clickCount, teclas: e.modifierFlags, arrastou: arrastou))
        }

        override func mouseDown(with e: NSEvent) {
            window?.makeFirstResponder(self)
            (inicio, arrastou) = (ponto(e), false)
            mandar(.comecou, e)
        }
        override func mouseDragged(with e: NSEvent) { mandar(.andou, e) }
        override func mouseUp(with e: NSEvent) { mandar(.acabou, e); inicio = nil }

        override func scrollWheel(with e: NSEvent) {
            if e.modifierFlags.contains(.command) { sensor?.aproximar(exp(e.scrollingDeltaY * 0.01), ponto(e)); return }
            let passo: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
            sensor?.andar(CGSize(width: e.scrollingDeltaX * passo, height: e.scrollingDeltaY * passo))
        }
        override func magnify(with e: NSEvent) { sensor?.aproximar(1 + e.magnification, ponto(e)) }
        override func menu(for e: NSEvent) -> NSMenu? { sensor?.menu?(ponto(e)) }
    }
}

/// Onde a tela com zoom está olhando.
struct Camera: Equatable {
    var escala = 1.0
    var x = 0.0
    var y = 0.0

    func naTela(_ px: Double, _ py: Double) -> CGPoint { CGPoint(x: px * escala + x, y: py * escala + y) }
    func noMundo(_ p: CGPoint) -> (x: Double, y: Double) { ((p.x - x) / escala, (p.y - y) / escala) }

    mutating func aproximar(_ fator: Double, em p: CGPoint, limites: ClosedRange<Double>) {
        let nova = min(limites.upperBound, max(limites.lowerBound, escala * fator))
        x = p.x - (p.x - x) * (nova / escala)
        y = p.y - (p.y - y) * (nova / escala)
        escala = nova
    }

    mutating func andar(_ d: CGSize) { x += d.width; y += d.height }

    /// Encaixa um retângulo do mundo na tela, com folga.
    static func enquadrar(_ r: CGRect, em tela: CGSize, folga: Double = 40, ate maior: Double = 2.5) -> Camera {
        guard tela.width > 0, tela.height > 0 else { return Camera() }
        let k = max(0.02, min((tela.width - folga * 2) / max(1, r.width), (tela.height - folga * 2) / max(1, r.height), maior))
        return Camera(escala: k, x: tela.width / 2 - r.midX * k, y: tela.height / 2 - r.midY * k)
    }
}
