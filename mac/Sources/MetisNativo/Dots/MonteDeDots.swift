import AppKit
import MetisNucleo
import SpriteKit
import SwiftUI

/// A Casa como um monte: os dots caem e se empilham de verdade, e quem precisa de você fica em cima. Dá para
/// pegar um e largar em outro lugar. O SpriteKit só faz a conta da física; quem desenha é o mesmo `DesenhoDoDot`.
/// O de pelúcia cai com a casca tirada da imagem e se endireita sozinho, porque o rosto dele não gira à parte.
struct MonteDeDots: NSViewRepresentable {
    @Environment(\.tema) private var tema
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    let nucleo: Nucleo?
    let mesas: [MesaDoAgente]
    let escolhido: String?
    let escolher: (String?) -> Void
    let abrir: (MesaDoAgente) -> Void

    func makeNSView(context: Context) -> VistaDoMonte { VistaDoMonte() }
    func updateNSView(_ v: VistaDoMonte, context: Context) {
        v.escolher = escolher; v.abrir = abrir
        v.nucleo = nucleo
        v.mostrar(mesas, escolhido: escolhido, tema: tema, vivo: !semMovimento)
    }
}

@MainActor
final class VistaDoMonte: NSView, @preconcurrency SKSceneDelegate {
    @MainActor private final class Peca {
        let no = SKNode(), desenho = DesenhoDoDot(), nome = EtiquetaDoDot()
        var mesa: MesaDoAgente
        var endereco: EnderecoDaPelucia?, pelucia: Pelucia?
        init(_ m: MesaDoAgente) { mesa = m }
    }

    var nucleo: Nucleo?
    var escolher: (String?) -> Void = { _ in }, abrir: (MesaDoAgente) -> Void = { _ in }
    private let motor = SKView(), cena = SKScene(size: CGSize(width: 10, height: 10)), palco = NSView(), chao = CALayer()
    private var pecas: [Peca] = [], tema = Tema.dracula, vivo = true, escolhido: String?, montado = CGSize.zero
    private var r: CGFloat = 60, pega: (peca: Peca, desvio: CGPoint, inicio: CGPoint, alvo: CGPoint)?, sobre: Peca?
    private var quieto = 0, chamada: Timer?
    private static let altura: CGFloat = 46  // a faixa do chão

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        motor.allowsTransparency = true
        cena.backgroundColor = .clear; cena.delegate = self; cena.scaleMode = .resizeFill
        palco.wantsLayer = true
        addSubview(motor); addSubview(palco)
        palco.layer?.addSublayer(chao)
        motor.presentScene(cena)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func mostrar(_ mesas: [MesaDoAgente], escolhido: String?, tema: Tema, vivo: Bool) {
        self.tema = tema; self.vivo = vivo; self.escolhido = escolhido
        if Set(mesas.map(\.id)) != Set(pecas.map(\.mesa.id)) {
            for p in pecas { p.no.removeFromParent(); p.desenho.raiz.removeFromSuperlayer(); p.nome.raiz.removeFromSuperlayer() }
            pecas = mesas.map { Peca($0) }
            for p in pecas { palco.layer?.addSublayer(p.desenho.raiz) }
            for p in pecas { palco.layer?.addSublayer(p.nome.raiz) }
            montado = .zero
        } else {
            for m in mesas { if let p = pecas.first(where: { $0.mesa.id == m.id }) {
                let pediu = p.mesa.estado != "waiting" && m.estado == "waiting"
                p.mesa = m
                if pediu { empurrar(p) }
            } }
        }
        for p in pecas { vestir(p) }
        needsLayout = true
        pintar()
    }

    /// Busca a imagem do estado; quando ela dá a primeira forma ao corpo, a física passa a usar a casca dela.
    private func vestir(_ p: Peca) {
        let novo = EnderecoDaPelucia(p.mesa.agente, p.mesa.estado, nucleo)
        guard novo != p.endereco else { return }
        p.endereco = novo
        let trocar = { [weak self, weak p] (nova: Pelucia?) in
            guard let self, let p, p.endereco == novo else { return }
            let molde = p.pelucia?.molde
            p.pelucia = nova
            p.desenho.raiz.isHidden = false
            if molde != nova?.molde, p.no.physicsBody != nil { self.encorpar(p); self.acordar() }
        }
        guard let novo else { return trocar(nil) }
        if let ja = EstanteDeSprites.casa.peluciaPronta(novo, lado: 640) { return trocar(ja) }
        p.desenho.raiz.isHidden = p.pelucia == nil
        Task { [weak self] in
            let nova = await EstanteDeSprites.casa.pelucia(novo, lado: 640)
            trocar(nova)
            self?.pintar()
        }
    }

    override func layout() {
        super.layout()
        motor.frame = bounds; palco.frame = bounds
        guard bounds.width > 100, bounds.height > 100, !pecas.isEmpty, montado != bounds.size else { return }
        montado = bounds.size
        cena.size = bounds.size
        montar()
        pintar()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        chamada?.invalidate(); chamada = nil
        guard window != nil else { return motor.isPaused = true }
        acordar()
        // Quem espera você dá um pulinho de tempos em tempos.
        chamada = Timer.scheduledTimer(withTimeInterval: 3.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.vivo else { return }; for p in self.pecas where p.mesa.estado == "waiting" { self.empurrar(p) } }
        }
    }

    // MARK: Montar

    /// As fileiras de baixo para cima: 4, 3, 2, 1. Embaixo quem descansa; em cima quem espera você.
    private func montar() {
        var base = 1
        while base * (base + 1) / 2 < pecas.count { base += 1 }
        r = min((bounds.height - Self.altura) / (CGFloat(base) * 1.6 + 1.2), bounds.width / (CGFloat(base) * 2.1 + 1.2), 120)
        cena.removeAllChildren()
        cena.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let piso = SKNode()
        piso.physicsBody = SKPhysicsBody(edgeLoopFrom: CGRect(x: 0, y: Self.altura, width: bounds.width, height: bounds.height * 4))
        piso.physicsBody?.friction = 0.95
        cena.addChild(piso)
        // Dois batentes baixos seguram a fileira de baixo; quem você pega e larga passa por eles.
        for lado in [-1.0, 1.0] {
            let b = SKNode(), x = bounds.midX + lado * (CGFloat(base) * r * 0.98 + r * 0.1)
            b.physicsBody = SKPhysicsBody(edgeFrom: CGPoint(x: x, y: Self.altura), to: CGPoint(x: x + lado * r * 0.25, y: Self.altura + r * 1.5))
            b.physicsBody?.categoryBitMask = 2
            cena.addChild(b)
        }
        let ordem = ["sleeping": 0, "idle": 1, "done": 2, "working": 3, "error": 4, "waiting": 5]
        let fila = pecas.sorted { (ordem[$0.mesa.estado] ?? 1, $0.mesa.id) < (ordem[$1.mesa.estado] ?? 1, $1.mesa.id) }
        var i = 0
        for fileira in 0..<base {
            for coluna in 0..<(base - fileira) where i < fila.count {
                let p = fila[i], s = Dot.semente(p.mesa.id), n = CGFloat(base - fileira)
                i += 1
                encorpar(p)
                p.no.position = CGPoint(x: bounds.midX + (CGFloat(coluna) - (n - 1) / 2) * r * 2.02, y: Self.altura + r * (1.05 + CGFloat(fileira) * 1.95) + (vivo ? CGFloat(fileira) * r * 0.7 + r * 0.4 : 0))
                p.no.zRotation = (CGFloat(s % 100) / 100 - 0.5) * 0.7
                cena.addChild(p.no)
            }
        }
        acordar()
    }

    private func encorpar(_ p: Peca) {
        let corpo = SKPhysicsBody(polygonFrom: poligono(p.pelucia?.molde.casca ?? Dot.de(p.mesa.agente).forma.contorno.casca))
        corpo.friction = 0.9; corpo.restitution = 0.12; corpo.linearDamping = 0.15; corpo.angularDamping = 1.4; corpo.mass = 1
        // 1: os dots; 2: os batentes; o resto é o piso.
        corpo.categoryBitMask = 1; corpo.collisionBitMask = .max
        p.no.physicsBody = corpo
    }

    private func poligono(_ casca: [CGPoint]) -> CGPath {
        let c = CGMutablePath()
        c.addLines(between: casca.map { CGPoint(x: $0.x * r * 1.012, y: $0.y * r * 1.012) })
        c.closeSubpath()
        return c
    }

    private func pintar() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        chao.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.altura)
        chao.backgroundColor = (tema.claro ? tema.nsCor("line") : tema.nsCor("elev")).withAlphaComponent(0.6).cgColor
        for p in pecas {
            let dot = Dot.de(p.mesa.agente)
            p.desenho.semente = Dot.semente(p.mesa.id)
            p.desenho.mostrar(dot, estado: p.mesa.estado, r: r, cores: Dots.cores(dot, tema, apagado: p.mesa.estado == "sleeping"), vivo: vivo, pula: false, pelucia: p.pelucia)
            let pede = p.mesa.estado == "waiting" || p.mesa.estado == "error"
            p.nome.mostrar(p.mesa.agente.name, cor: tema.nsCor(pede ? corDaPose(p.mesa.estado) : "bar"), letra: pede ? tema.nsCor("onacc") : tema.nsCor("tx"),
                           visivel: pede || p === sobre || p.mesa.id == escolhido || pega?.peca === p, escala: window?.backingScaleFactor ?? 2)
        }
        CATransaction.commit()
        lugares()
    }

    private func lugares() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for p in pecas {
            p.desenho.raiz.position = p.no.position
            p.desenho.raiz.setAffineTransform(CGAffineTransform(rotationAngle: p.no.zRotation))
            // O corpo tomba, o rosto quase não: dá para ler o estado de qualquer jeito que ele caia.
            let a = atan2(sin(p.no.zRotation), cos(p.no.zRotation))
            p.desenho.girarRosto(-a * 0.92)
            p.nome.raiz.position = CGPoint(x: p.no.position.x, y: min(p.no.position.y + r * 1.12, bounds.height - 14))
        }
        CATransaction.commit()
    }

    // MARK: A física

    private func acordar() { quieto = 0; motor.isPaused = false; cena.isPaused = false }

    private func empurrar(_ p: Peca) {
        guard vivo, pega == nil, p.no.physicsBody != nil else { return }
        acordar()
        p.no.physicsBody?.applyImpulse(CGVector(dx: 0, dy: 230 * (r / 60).squareRoot()))
    }

    func update(_ currentTime: TimeInterval, for scene: SKScene) {
        for p in pecas where p.pelucia != nil {
            let a = atan2(sin(p.no.zRotation), cos(p.no.zRotation))
            p.no.physicsBody?.applyTorque(-a * 0.7 * (r / 60) * (r / 60))
        }
        guard let g = pega, let corpo = g.peca.no.physicsBody else { return }
        // Puxado pelo mouse, e não colado nele: empurra os outros no caminho.
        corpo.velocity = CGVector(dx: (g.alvo.x - g.peca.no.position.x) * 14, dy: (g.alvo.y - g.peca.no.position.y) * 14)
        corpo.angularVelocity *= 0.9
    }

    func didSimulatePhysics(for scene: SKScene) {
        lugares()
        // Todo mundo parado há 1 s: a física dorme até alguém mexer.
        let anda = pega != nil || pecas.contains { p in p.no.physicsBody.map { hypot($0.velocity.dx, $0.velocity.dy) > 3 || abs($0.angularVelocity) > 0.05 } ?? false }
        quieto = anda ? 0 : quieto + 1
        if quieto > 60 { motor.isPaused = true }
    }

    // MARK: O mouse

    private func peca(em e: NSEvent) -> Peca? {
        let p = convert(e.locationInWindow, from: nil)
        return pecas.first { hypot($0.no.position.x - p.x, $0.no.position.y - p.y) < r * 0.98 }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with e: NSEvent) {
        let agora = peca(em: e)
        if agora !== sobre { sobre = agora; pintar(); (agora == nil ? NSCursor.arrow : .openHand).set() }
        let m = convert(e.locationInWindow, from: nil)
        for p in pecas {
            let dx = m.x - p.no.position.x, dy = m.y - p.no.position.y, longe = max(hypot(dx, dy), 150)
            p.desenho.seguir(CGPoint(x: dx / longe, y: dy / longe))
        }
    }

    override func mouseExited(with e: NSEvent) {
        sobre = nil; pintar()
        for p in pecas { p.desenho.seguir(nil) }
    }

    override func mouseDown(with e: NSEvent) {
        let onde = convert(e.locationInWindow, from: nil)
        guard let p = peca(em: e) else { return escolher(nil) }
        if e.clickCount == 2 { return abrir(p.mesa) }
        pega = (p, CGPoint(x: p.no.position.x - onde.x, y: p.no.position.y - onde.y), onde, p.no.position)
        p.no.physicsBody?.collisionBitMask = 1
        p.desenho.raiz.zPosition = 1
        NSCursor.closedHand.set()
        acordar()
    }

    override func mouseDragged(with e: NSEvent) {
        guard let g = pega else { return }
        let onde = convert(e.locationInWindow, from: nil)
        pega?.alvo = CGPoint(x: min(max(onde.x + g.desvio.x, r), bounds.width - r), y: min(max(onde.y + g.desvio.y, Self.altura + r), bounds.height - r))
    }

    override func mouseUp(with e: NSEvent) {
        guard let g = pega else { return }
        pega = nil
        g.peca.desenho.raiz.zPosition = 0
        NSCursor.openHand.set()
        let onde = convert(e.locationInWindow, from: nil)
        if hypot(onde.x - g.inicio.x, onde.y - g.inicio.y) < 4 { escolher(g.peca.mesa.id == escolhido ? nil : g.peca.mesa.id) }
        pintar()
    }
}

/// O nome em cima do dot, numa pílula.
@MainActor
final class EtiquetaDoDot {
    let raiz = CALayer()
    private let texto = CATextLayer()
    private var dito = ""

    init() {
        raiz.addSublayer(texto)
        raiz.zPosition = 2
        texto.font = Fontes.ns(11.5, .medium); texto.fontSize = 11.5; texto.alignmentMode = .center
    }

    func mostrar(_ nome: String, cor: NSColor, letra: NSColor, visivel: Bool, escala: CGFloat) {
        if dito != nome {
            dito = nome
            let w = (nome as NSString).size(withAttributes: [.font: Fontes.ns(11.5, .medium)]).width.rounded(.up)
            raiz.bounds = CGRect(x: 0, y: 0, width: w + 18, height: 21); raiz.cornerRadius = 10.5
            texto.frame = CGRect(x: 4, y: 2.5, width: w + 10, height: 15)
            texto.string = nome
        }
        texto.contentsScale = escala; texto.foregroundColor = letra.cgColor
        raiz.backgroundColor = cor.cgColor
        raiz.opacity = visivel ? 1 : 0
    }
}
