import AppKit
import MetisNucleo
import QuartzCore
import SwiftUI

/// A sprite que respira, reage ao estado e tem os efeitos vivos em volta (raios, aura, faíscas, brilho).
/// Tudo é Core Animation: quem anima é o servidor de janelas, e o app só acorda duas vezes por segundo
/// para sortear os próximos raios e faíscas das sprites à vista.
struct SpriteViva: NSViewRepresentable {
    let url: URL?
    var estado = "idle"
    var efeitos = EfeitosVivos()
    /// A cor do agente: a dos efeitos quando não há cor escolhida nem magia pintada.
    var cor: String?
    /// Cada um respira no seu tempo, para a sala não respirar em coro.
    var semente = ""

    func makeNSView(context: Context) -> CamadaDaSprite { CamadaDaSprite() }
    func updateNSView(_ v: CamadaDaSprite, context: Context) { v.mostrar(self) }
    static func dismantleNSView(_ v: CamadaDaSprite, coordinator: ()) { v.sair() }
}

@MainActor
final class CamadaDaSprite: NSView {
    /// O desenho é feito num quadro de lado fixo, com os pés no chão; a janela só muda a escala.
    private static let R: CGFloat = 400
    /// Abaixo disto a sprite é ícone de lista: sem efeitos.
    static let menorComEfeito: CGFloat = 64

    private let palco = CALayer(), corpo = CALayer(), pele = CALayer()
    private let aura = CALayer(), brilho = CALayer(), nevoas = CALayer(), faiscas = CALayer(), raios = CALayer()
    private var pedido: SpriteViva?
    private var efeito: EfeitoPronto?
    private var carregar: Task<Void, Never>?
    private var preparar: Task<Void, Never>?
    private var faltaRaio = Double.random(in: 0.2...1), faltaFaisca = 0.0, faltaNevoa = 0.0
    private var parada: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(palco)
        palco.anchorPoint = CGPoint(x: 0.5, y: 0)
        palco.bounds = CGRect(x: 0, y: 0, width: Self.R, height: Self.R)
        corpo.anchorPoint = CGPoint(x: 0.5, y: 0)
        corpo.bounds = palco.bounds
        corpo.position = CGPoint(x: Self.R / 2, y: 0)
        palco.addSublayer(corpo)
        pele.frame = palco.bounds
        pele.contentsGravity = .resizeAspect
        let m = Self.R * EfeitoPronto.margem
        for c in [aura, brilho] { c.frame = palco.bounds.insetBy(dx: -m, dy: -m); c.opacity = 0 }
        for c in [nevoas, faiscas, raios] { c.frame = palco.bounds }
        for c in [aura, nevoas, pele, brilho, raios, faiscas] { corpo.addSublayer(c) }
        // O que é luz soma com o que está atrás em vez de cobrir.
        for c in [nevoas, brilho, raios, faiscas] { c.compositingFilter = "plusL" }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let lado = min(bounds.width, bounds.height)
        palco.position = CGPoint(x: bounds.midX, y: bounds.minY)
        palco.transform = CATransform3DMakeScale(lado / Self.R, lado / Self.R, 1)
        CATransaction.commit()
    }

    func sair() {
        carregar?.cancel()
        preparar?.cancel()
        RelogioDosEfeitos.casa.tirar(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Fora da janela o Core Animation descarta as animações que não acabam: recomeçam ao voltar.
        if window == nil { RelogioDosEfeitos.casa.tirar(self) } else if let p = pedido { viver(p); acender(p) }
    }

    func mostrar(_ novo: SpriteViva) {
        let antes = pedido
        pedido = novo
        if antes?.url != novo.url { trocar(novo) }
        if antes?.estado != novo.estado || antes?.semente != novo.semente { viver(novo) }
        if antes?.url != novo.url || antes?.efeitos != novo.efeitos || antes?.cor != novo.cor {
            preparar?.cancel()
            guard let url = novo.url, !novo.efeitos.quais.isEmpty else { efeito = nil; return acender(novo) }
            preparar = Task { [weak self] in
                let pronto = await EstanteDeSprites.casa.efeito(url, novo.efeitos, corDoAgente: novo.cor)
                guard let self, !Task.isCancelled else { return }
                self.efeito = pronto
                if let p = self.pedido { self.acender(p) }
            }
        } else if antes?.estado != novo.estado {
            acender(novo)
        }
    }

    private func trocar(_ p: SpriteViva) {
        carregar?.cancel()
        guard let url = p.url else { pele.contents = nil; return }
        carregar = Task { [weak self] in
            let imagem = await EstanteDeSprites.casa.imagem(url, lado: 640)
            guard let self, !Task.isCancelled, let imagem else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // A troca de pose é uma passagem curta, sem piscar em branco.
            if self.pele.contents != nil, !self.parada {
                let passar = CATransition()
                passar.type = .fade
                passar.duration = 0.25
                self.pele.add(passar, forKey: "pose")
            }
            self.pele.contents = imagem
            self.pele.magnificationFilter = imagem.pixelArt ? .nearest : .linear
            self.pele.minificationFilter = .trilinear
            CATransaction.commit()
        }
    }

    // MARK: - O corpo

    private func quadros(_ caminho: String, _ valores: [Any], _ tempos: [NSNumber], _ duracao: Double) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: caminho)
        a.values = valores
        a.keyTimes = tempos
        a.duration = duracao
        a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: max(0, valores.count - 1))
        return a
    }

    private func forma(_ sx: CGFloat, _ sy: CGFloat, graus: CGFloat = 0, dx: CGFloat = 0, dy: CGFloat = 0) -> NSValue {
        var t = CATransform3DMakeTranslation(dx * Self.R, dy * Self.R, 0)
        t = CATransform3DRotate(t, -graus * .pi / 180, 0, 0, 1)
        return NSValue(caTransform3D: CATransform3DScale(t, sx, sy, 1))
    }

    /// O movimento do estado, sempre a partir dos pés: respira parado, balança trabalhando, pula ao
    /// concluir, treme no erro. Depois do pulo e do tremor, volta a respirar.
    private func viver(_ p: SpriteViva) {
        corpo.removeAllAnimations()
        guard !parada, window != nil else { return }
        let respira = quadros("transform", [forma(1, 1), forma(1.006, 1.016), forma(1, 1)], [0, 0.5, 1], p.estado == "sleeping" ? 5.2 : 3.6)
        respira.repeatCount = .infinity
        respira.timeOffset = Double(p.semente.unicodeScalars.reduce(UInt32(0)) { $0 &* 31 &+ $1.value } % 36) / 10
        var reacao: CAKeyframeAnimation?
        switch p.estado {
        case "working":
            let trabalha = quadros("transform", [forma(1, 1), forma(1.004, 0.992, graus: -1.4), forma(1, 1.008, graus: 1), forma(1, 1)], [0, 0.3, 0.7, 1], 1.6)
            trabalha.repeatCount = .infinity
            corpo.add(trabalha, forKey: "vida")
            return
        case "done":
            reacao = quadros("transform", [forma(1, 1), forma(1.03, 0.95), forma(0.98, 1.03, dy: 0.07), forma(1.02, 0.97), forma(1, 1)], [0, 0.15, 0.45, 0.75, 1], 0.9)
            reacao?.repeatCount = 2
        case "error":
            reacao = quadros("transform", [forma(1, 1), forma(1, 1, graus: -0.8, dx: -0.016), forma(1, 1, graus: 0.8, dx: 0.016), forma(1, 1)], [0, 0.25, 0.75, 1], 0.6)
            reacao?.repeatCount = 3
        default: break
        }
        if let reacao {
            corpo.add(reacao, forKey: "reacao")
            respira.beginTime = corpo.convertTime(CACurrentMediaTime(), from: nil) + reacao.duration * Double(reacao.repeatCount)
        }
        corpo.add(respira, forKey: "vida")
    }

    // MARK: - Os efeitos

    /// Liga (ou apaga) a aura e o brilho e entra no relógio dos raios e das faíscas.
    private func acender(_ p: SpriteViva) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for c in [aura, brilho] { c.removeAllAnimations(); c.opacity = 0 }
        RelogioDosEfeitos.casa.tirar(self)
        guard let e = efeito, window != nil else { return }
        let peso = p.efeitos.forca.peso, humor = EfeitosVivos.humor(p.estado)
        if let imagem = e.aura {
            aura.contents = imagem
            let meio = 0.62 * peso * humor.aura
            aura.opacity = Float(min(1, meio))
            if !parada {
                pulsar(aura, "opacity", [meio - 0.28 * peso * humor.aura, min(1, meio + 0.28 * peso * humor.aura)], 1.43)
                pulsar(aura, "transform.scale", [0.985, 1.03], 2.2)
            }
        }
        if let imagem = e.brilho {
            brilho.contents = imagem
            if p.efeitos.quais.contains(.brilho) {
                let forca = { (x: Double) in min(0.9, max(0, x) * peso * humor.brilho) * e.folga }
                brilho.opacity = Float(forca(0.36))
                if !parada {
                    // Pisca como chama: sobe e desce no compasso, com um tropeço em cada volta.
                    let valores = (0...12).map { i in forca(0.36 + 0.26 * sin(Double(i) * .pi / 3) + (i % 12 == 0 ? 0 : Double.random(in: -0.12...0.12))) }
                    let pisca = quadros("opacity", valores, (0...12).map { NSNumber(value: Double($0) / 12) }, 4.1)
                    pisca.repeatCount = .infinity
                    brilho.add(pisca, forKey: "pisca")
                }
            }
        }
        if !parada, !p.efeitos.quais.isDisjoint(with: [.raios, .faiscas, .aura]) { RelogioDosEfeitos.casa.por(self) }
    }

    private func pulsar(_ c: CALayer, _ caminho: String, _ de: [Double], _ meiaVolta: Double) {
        let a = CABasicAnimation(keyPath: caminho)
        (a.fromValue, a.toValue) = (max(0, de[0]), de[1])
        a.duration = meiaVolta
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        c.add(a, forKey: caminho)
    }

    /// Na foto da bancada a janela costuma estar atrás das outras: vale como à vista.
    private static let naFoto = CommandLine.arguments.contains("--foto")
    var aVista: Bool { (Self.naFoto || window?.occlusionState.contains(.visible) == true) && !isHiddenOrHasHiddenAncestor && bounds.width >= Self.menorComEfeito }

    private func lugar(_ p: PontoDaCena) -> CGPoint { CGPoint(x: p.x * Self.R, y: (1 - p.y) * Self.R) }

    /// Sorteia o que estala e sobe no próximo pedaço de tempo.
    func soprar(_ dt: Double) {
        guard let p = pedido, let e = efeito else { return }
        let peso = p.efeitos.forca.peso, humor = EfeitosVivos.humor(p.estado)
        var g = SystemRandomNumberGenerator()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if p.efeitos.quais.contains(.raios), humor.raios > 0 {
            faltaRaio -= dt * 2.6 * peso * humor.raios
            while faltaRaio <= 0 {
                for _ in 0..<(Double.random(in: 0..<1) < 0.18 ? 2 : 1) { estalar(e, daqui: Double.random(in: 0..<dt), &g) }
                faltaRaio += Double.random(in: 0.35...1.25)
            }
        }
        if p.efeitos.quais.contains(.faiscas) {
            faltaFaisca -= dt * 11 * peso * humor.faiscas
            while faltaFaisca <= 0 { subir(e, nevoa: false, forca: 0.95, daqui: Double.random(in: 0..<dt), &g); faltaFaisca += 1 }
        }
        if p.efeitos.quais.contains(.aura) {
            faltaNevoa -= dt * 5 * peso * humor.aura
            while faltaNevoa <= 0 { subir(e, nevoa: true, forca: min(1, 0.22 * peso * humor.aura), daqui: Double.random(in: 0..<dt), &g); faltaNevoa += 1 }
        }
    }

    private func passar(_ c: CALayer, em pai: CALayer, _ animacoes: [CAAnimation], vida: Double, daqui: Double) {
        pai.addSublayer(c)
        let grupo = CAAnimationGroup()
        grupo.animations = animacoes
        grupo.duration = vida
        grupo.beginTime = c.convertTime(CACurrentMediaTime(), from: nil) + daqui
        c.add(grupo, forKey: "vida")
        // Fora da animação a camada é transparente; sai logo depois.
        DispatchQueue.main.asyncAfter(deadline: .now() + daqui + vida + 0.1) { [weak c] in MainActor.assumeIsolated { c?.removeFromSuperlayer() } }
    }

    private func estalar(_ e: EfeitoPronto, daqui: Double, _ g: inout SystemRandomNumberGenerator) {
        let (pontas, doAceso) = Raio.pontas(e.leitura, acesos: e.acesos, &g)
        let vida = Double.random(in: 0.14...0.34), formas = max(2, Int(vida / 0.055))
        // O raio muda de forma enquanto vive: as mesmas pontas, outro zigue-zague.
        let caminhos = (0..<formas).map { _ -> CGPath in
            let c = CGMutablePath()
            for traco in Raio.tracos(pontas, &g) { c.addLines(between: traco.map(lugar)) }
            return c
        }
        let grossura = Self.R * 0.014 * Double.random(in: 0.8...1.3)
        for (largura, cor, forca, halo) in [(grossura * 1.3, e.cor.cg(0.55), 0.9, true), (grossura * 0.6, e.cor.clareada(0.8).cg(), 1.0, false)] {
            let c = CAShapeLayer()
            c.frame = raios.bounds
            c.path = caminhos[0]
            c.fillColor = nil
            c.strokeColor = cor
            c.lineWidth = largura
            c.lineCap = .round
            c.lineJoin = .round
            c.opacity = 0
            if halo {
                c.shadowColor = e.cor.cg()
                c.shadowOffset = .zero
                c.shadowRadius = grossura * 1.6
                c.shadowOpacity = 1
            }
            let muda = CAKeyframeAnimation(keyPath: "path")
            muda.values = caminhos
            muda.calculationMode = .discrete
            let apaga = CAKeyframeAnimation(keyPath: "opacity")
            apaga.values = [forca, forca * 0.7, forca * 0.85, 0]
            apaga.keyTimes = [0, 0.4, 0.55, 1]
            passar(c, em: raios, [muda, apaga], vida: vida, daqui: daqui)
        }
        if doAceso, let imagem = e.brilho {
            // O que está aceso na pintura acompanha o estalo.
            let c = CALayer()
            c.frame = brilho.frame
            c.contents = imagem
            c.opacity = 0
            let clarao = CAKeyframeAnimation(keyPath: "opacity")
            clarao.values = [0.6 * e.folga, 0]
            passar(c, em: raios, [clarao], vida: 0.18, daqui: daqui)
        }
    }

    private func subir(_ e: EfeitoPronto, nevoa: Bool, forca: Double, daqui: Double, _ g: inout SystemRandomNumberGenerator) {
        let doAceso = !nevoa && e.acesos.count >= 20 && Double.random(in: 0..<1) < 0.75
        guard let de = (doAceso ? e.acesos : e.leitura.contorno).randomElement(using: &g) else { return }
        let lado = Self.R * (nevoa ? Double.random(in: 0.1...0.2) : Double.random(in: 0.05...0.11))
        let vida = nevoa ? Double.random(in: 1.3...2.4) : Double.random(in: 0.6...1.6)
        let sobe = (nevoa ? Double.random(in: 0.05...0.11) : Double.random(in: 0.12...0.32)) * vida * Self.R
        let anda = (de.x - e.leitura.centro.x > 0 ? 0.04 : -0.04) * vida * Self.R, balanco = Double.random(in: -0.03...0.03) * Self.R
        let c = CALayer(), p = lugar(de)
        c.bounds = CGRect(x: 0, y: 0, width: lado, height: lado)
        c.position = p
        c.contents = e.faisca
        c.opacity = 0
        let caminho = CGMutablePath()
        caminho.move(to: p)
        caminho.addCurve(to: CGPoint(x: p.x + anda + balanco, y: p.y + sobe), control1: CGPoint(x: p.x - balanco, y: p.y + sobe * 0.35), control2: CGPoint(x: p.x + anda + balanco * 2, y: p.y + sobe * 0.7))
        let andar = CAKeyframeAnimation(keyPath: "position")
        andar.path = caminho
        let acende = CAKeyframeAnimation(keyPath: "opacity")
        acende.values = nevoa ? [0, forca, forca * 0.5, 0] : [0, forca, forca * 0.45, forca * 0.8, forca * 0.25, 0]
        acende.keyTimes = nevoa ? [0, 0.15, 0.6, 1] : [0, 0.12, 0.35, 0.55, 0.75, 1]
        let cresce = CABasicAnimation(keyPath: "transform.scale")
        (cresce.fromValue, cresce.toValue) = (nevoa ? 1 : 1.1, nevoa ? 1.8 : 0.5)
        passar(c, em: nevoa ? nevoas : faiscas, [andar, acende, cresce], vida: vida, daqui: daqui)
    }
}

/// Um relógio só para todas as sprites com raio, faísca ou aura; para quando nenhuma está à vista.
@MainActor
final class RelogioDosEfeitos {
    static let casa = RelogioDosEfeitos()
    private static let passo = 0.5
    private var vivas: [ObjectIdentifier: () -> CamadaDaSprite?] = [:]
    private var relogio: Timer?

    func por(_ c: CamadaDaSprite) {
        vivas[ObjectIdentifier(c)] = { [weak c] in c }
        guard relogio == nil else { return }
        let t = Timer(timeInterval: Self.passo, repeats: true) { _ in MainActor.assumeIsolated { RelogioDosEfeitos.casa.bater() } }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        relogio = t
    }

    func tirar(_ c: CamadaDaSprite) { vivas[ObjectIdentifier(c)] = nil }

    private func bater() {
        vivas = vivas.filter { $0.value() != nil }
        if vivas.isEmpty { relogio?.invalidate(); relogio = nil; return }
        for v in vivas.values { if let c = v(), c.aVista { c.soprar(Self.passo) } }
    }
}

/// Um clarão que treme (a chama) ou cintila (a água) por cima do desenho parado.
struct LuzViva: NSViewRepresentable {
    let agua: Bool
    let atraso: Double

    func makeNSView(context: Context) -> Clarao { Clarao(agua: agua, atraso: atraso) }
    func updateNSView(_ v: Clarao, context: Context) {}

    final class Clarao: NSView {
        private let luz = CAGradientLayer()
        private let agua: Bool, atraso: Double

        init(agua: Bool, atraso: Double) {
            self.agua = agua
            self.atraso = atraso
            super.init(frame: .zero)
            wantsLayer = true
            let cor = agua ? CorRGB(0.6, 0.86, 1) : CorRGB(1, 0.72, 0.35)
            luz.type = .radial
            luz.colors = [cor.cg(agua ? 0.4 : 0.6), cor.cg(agua ? 0.12 : 0.2), cor.cg(0)]
            luz.locations = [0, 0.45, 1]
            (luz.startPoint, luz.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
            luz.compositingFilter = "plusL"
            layer?.addSublayer(luz)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            luz.frame = bounds
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            luz.removeAllAnimations()
            guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = agua ? [0.45, 0.9, 0.55, 1, 0.45] : [0.75, 1, 0.65, 0.95, 0.7, 1, 0.75]
            a.duration = agua ? 4.5 : 1.7
            a.timeOffset = atraso
            a.repeatCount = .infinity
            luz.add(a, forKey: "treme")
        }
    }
}
