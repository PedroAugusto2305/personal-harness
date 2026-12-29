import AppKit
import MetisNucleo
import QuartzCore
import SwiftUI

/// Como os agentes aparecem neste Mac: dots (o padrão) ou a arte pintada. A escolha fica em Ajustes → Aparência.
@MainActor @Observable
final class VisualDosAgentes {
    static let casa = VisualDosAgentes()
    var dots: Bool { didSet { Preferencias.casa.set(dots ? "dots" : "arte", forKey: "agentes.visual") } }

    private init() {
        // `METIS_DOTS=0|1` vale só para esta abertura (a bancada fotografa os dois sem gravar a escolha).
        switch ProcessInfo.processInfo.environment["METIS_DOTS"] {
        case "0": dots = false
        case "1": dots = true
        default: dots = Preferencias.casa.string(forKey: "agentes.visual") != "arte"
        }
    }
}

@MainActor
enum Dots {
    static var ligados: Bool { VisualDosAgentes.casa.dots }

    /// Descansando, a cor se afasta em direção ao fundo.
    static func cores(_ dot: Dot, _ tema: Tema, apagado: Bool) -> (corpo: NSColor, olho: NSColor) {
        let tinta = tema.claro ? "#0B0B0E" : "#F4F5FA"
        let cheia = Tema.ns(dot.cor ?? tinta)
        let olho = dot.cor == nil && !tema.claro ? NSColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 1) : .white
        return apagado ? (cheia.blended(withFraction: 0.5, of: tema.nsCor("bg")) ?? cheia, olho.blended(withFraction: 0.25, of: tema.nsCor("bg")) ?? olho) : (cheia, olho)
    }
}

// MARK: - A pelúcia do GPT

/// Onde está o dot de pelúcia: a imagem do estado e a parada, que dá o tamanho dele em todos os estados.
struct EnderecoDaPelucia: Equatable {
    let pose: URL
    let parada: URL
    /// Dormindo sem pose própria: a imagem parada, escurecida.
    var apagada = false

    init(pose: URL, parada: URL) { (self.pose, self.parada) = (pose, parada) }

    /// Nil: o agente ainda não tem pelúcia e aparece desenhado.
    init?(_ agente: Agente, _ estado: String, _ nucleo: Nucleo?) {
        guard let parada = nucleo?.sprite(agente: agente, visual: .dots), let pose = nucleo?.sprite(agente: agente, estado: estado, visual: .dots) else { return nil }
        self.init(pose: pose, parada: parada)
        apagada = estado == "sleeping" && pose == parada
    }
}

/// A imagem pronta para a tela, com as medidas do corpo.
struct Pelucia {
    let imagem: CGImage
    let molde: MoldeDaPelucia
}

/// A pelúcia em ícone de lista: só o corpo, sem a folga da imagem.
struct IconeDaPelucia: View {
    private let endereco: EnderecoDaPelucia
    private let tamanho: CGFloat
    @Environment(\.displayScale) private var escala
    @State private var baixada: Pelucia?

    /// O recorte segue a própria pose: a que estica para o alto não perde a ponta.
    init(imagem: URL, tamanho: CGFloat) { (endereco, self.tamanho) = (EnderecoDaPelucia(pose: imagem, parada: imagem), tamanho) }

    var body: some View {
        // O corpo ocupa parte do quadrado da imagem: pede um degrau a mais para o ícone sair nítido.
        let px = tamanho * escala * 1.5, p = EstanteDeSprites.casa.peluciaPronta(endereco, lado: px) ?? baixada
        Group {
            if let p, let corpo = p.imagem.cropping(to: p.recorte) { Image(decorative: corpo, scale: 1).resizable().interpolation(.high).scaledToFit().padding(tamanho * 0.03) } else { Color.clear }
        }
        .frame(width: tamanho, height: tamanho)
        .task(id: endereco.pose) { if let nova = await EstanteDeSprites.casa.pelucia(endereco, lado: px) { baixada = nova } }
        .accessibilityHidden(true)
    }
}

extension Pelucia {
    /// O corpo, em pontos da imagem.
    fileprivate var recorte: CGRect {
        let q = molde.quadro, c = molde.caixa, k = CGFloat(imagem.width) / q.width
        return CGRect(x: (c.minX - q.minX) * k, y: (q.maxY - c.maxY) * k, width: c.width * k, height: c.height * k).insetBy(dx: -2, dy: -2).integral
            .intersection(CGRect(x: 0, y: 0, width: imagem.width, height: imagem.height))
    }
}

// MARK: - Parado

/// O dot sem movimento, para ícone de lista (20 a 44 pontos): os olhos engrossam para continuar legíveis.
struct DotParado: View {
    @Environment(\.tema) private var tema
    let dot: Dot
    var estado = "idle"
    var semente = ""
    let tamanho: CGFloat

    var body: some View {
        let cores = Dots.cores(dot, tema, apagado: estado == "sleeping")
        Canvas { ctx, area in
            let c = dot.forma.contorno, olhar = Dot.olhar(estado, semente: Dot.semente(semente)), d = dot.desvio(olhar)
            let r = min(area.width, area.height) * 0.94 / max(c.caixa.width, c.caixa.height)
            ctx.translateBy(x: area.width / 2, y: area.height / 2)
            ctx.scaleBy(x: r, y: -r)
            ctx.fill(Path(c.caminho), with: .color(Color(nsColor: cores.corpo)))
            ctx.translateBy(x: c.rosto.x + d.x, y: c.rosto.y + d.y)
            for o in Dot.olhos(estado, olhar: olhar, reforco: 1 + max(0, min(0.4, (44 - tamanho) / 60))) {
                ctx.fill(Path(o.caminho).offsetBy(dx: o.centro.x, dy: o.centro.y), with: .color(Color(nsColor: cores.olho)))
            }
        }
        .frame(width: tamanho, height: tamanho)
        .accessibilityHidden(true)
    }
}

// MARK: - Vivo

/// O desenho em camadas: quem anima é o servidor de janelas, como nas sprites. Serve à vista e ao monte.
@MainActor
final class DesenhoDoDot {
    let raiz = CALayer()
    private let pulo = CALayer(), massa = CALayer(), corpo = CAShapeLayer(), rosto = CALayer(), olhos = [CAShapeLayer(), CAShapeLayer()], pele = CALayer()
    private var agora: (dot: Dot, estado: String, r: CGFloat, corpo: CGColor, olho: CGColor, vivo: Bool, imagem: CGImage?)?
    private var seguindo: CGPoint?
    var semente: UInt64 = 0

    init() {
        raiz.addSublayer(pulo); pulo.addSublayer(massa); massa.addSublayer(corpo); massa.addSublayer(rosto); massa.addSublayer(pele)
        pele.minificationFilter = .trilinear; pele.contentsGravity = .resizeAspect
        for o in olhos { rosto.addSublayer(o) }
        for camada in [corpo] + olhos { camada.contentsScale = 2; camada.actions = ["path": NSNull(), "fillColor": NSNull()] }
    }

    /// `r`: pontos por unidade. A origem da `raiz` é o centro do corpo. Com `pelucia`, a imagem do GPT toma o
    /// lugar do corpo e dos olhos; o movimento é o mesmo, menos piscar e olhar em volta.
    func mostrar(_ dot: Dot, estado: String, r: CGFloat, cores: (corpo: NSColor, olho: NSColor), vivo: Bool, pula: Bool = true, pelucia: Pelucia? = nil) {
        if let a = agora, a.dot == dot, a.estado == estado, a.r == r, a.corpo == cores.corpo.cgColor, a.olho == cores.olho.cgColor, a.vivo == vivo, a.imagem === pelucia?.imagem { return }
        let mudou = agora.map { $0.estado != estado } ?? false, trocou = agora?.imagem != nil && agora?.imagem !== pelucia?.imagem
        agora = (dot, estado, r, cores.corpo.cgColor, cores.olho.cgColor, vivo, pelucia?.imagem)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        var escala = CGAffineTransform(scaleX: r, y: r)
        let c = dot.forma.contorno, pe = (pelucia?.molde.caixa ?? c.caixa).minY * r
        corpo.isHidden = pelucia != nil; rosto.isHidden = pelucia != nil; pele.isHidden = pelucia == nil
        if trocou, vivo { let passa = CATransition(); passa.type = .fade; passa.duration = 0.25; pele.add(passa, forKey: "pose") }
        pele.contents = pelucia?.imagem
        if let q = pelucia?.molde.quadro { pele.frame = CGRect(x: q.minX * r, y: q.minY * r - pe, width: q.width * r, height: q.height * r) }
        corpo.path = c.caminho.copy(using: &escala)
        // Amassa e estica a partir do chão, não do meio.
        pulo.position = CGPoint(x: 0, y: pe)
        corpo.position = CGPoint(x: 0, y: -pe)
        let olhar = Dot.olhar(estado, semente: semente)
        for (camada, o) in zip(olhos, Dot.olhos(estado, olhar: olhar)) {
            camada.path = o.caminho.copy(using: &escala)
            camada.position = CGPoint(x: o.centro.x * r, y: o.centro.y * r)
            camada.fillColor = cores.olho.cgColor
        }
        rosto.position = lugarDoRosto(olhar)
        CATransaction.commit()
        let cor = CABasicAnimation(keyPath: "fillColor"); cor.fromValue = corpo.presentation()?.fillColor ?? corpo.fillColor; cor.duration = 0.3
        corpo.fillColor = cores.corpo.cgColor
        if mudou, vivo { corpo.add(cor, forKey: "cor") }
        animar(dot, estado, r, vivo: vivo, pula: pula, mudou: mudou)
    }

    /// O rosto fica de pé mesmo com o corpo tombado no monte.
    func girarRosto(_ angulo: CGFloat) { rosto.setAffineTransform(CGAffineTransform(rotationAngle: angulo)) }

    private func lugarDoRosto(_ olhar: CGPoint) -> CGPoint {
        guard let a = agora else { return .zero }
        let c = a.dot.forma.contorno, d = a.dot.desvio(olhar)
        return CGPoint(x: (c.rosto.x + d.x) * a.r, y: (c.rosto.y + d.y - c.caixa.minY) * a.r)
    }

    /// Acompanha o mouse (nil: volta a olhar em volta sozinho). Trabalhando ou dormindo, ele não liga para você.
    func seguir(_ alvo: CGPoint?) {
        guard let a = agora, a.vivo, a.imagem == nil, a.estado != "sleeping", a.estado != "working" else { return }
        if alvo == nil, seguindo == nil { return }
        seguindo = alvo
        if let atual = rosto.presentation()?.position, rosto.animation(forKey: "olha") != nil { rosto.removeAnimation(forKey: "olha"); semAcao { rosto.position = atual } }
        CATransaction.begin(); CATransaction.setAnimationDuration(alvo == nil ? 0.5 : 0.14); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        rosto.position = lugarDoRosto(alvo ?? Dot.olhar(a.estado, semente: semente))
        CATransaction.commit()
        if alvo == nil { olharEmVolta(a.estado) }
    }

    private func semAcao(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }

    // MARK: O movimento

    private func animar(_ dot: Dot, _ estado: String, _ r: CGFloat, vivo: Bool, pula: Bool, mudou: Bool) {
        for camada in [pulo, massa, rosto] + olhos { camada.removeAllAnimations() }
        guard vivo else { return }
        seguindo = nil
        let atraso = Double(semente % 1000) / 1000
        func quadros(_ camada: CALayer, _ chave: String, _ valores: [Double], _ tempos: [Double], _ dura: Double, repete: Float = .infinity, nome: String? = nil, soma: Bool = false) {
            let a = CAKeyframeAnimation(keyPath: chave)
            a.values = valores; a.keyTimes = tempos.map { NSNumber(value: $0) }; a.duration = dura; a.repeatCount = repete; a.isAdditive = soma
            a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: valores.count - 1)
            if repete == .infinity { a.timeOffset = atraso * dura }
            camada.add(a, forKey: nome ?? chave)
        }
        // Respirar: devagar e fundo dormindo.
        let dorme = estado == "sleeping", fundo = dorme ? 0.055 : 0.02
        if estado != "waiting" || !pula {
            quadros(massa, "transform.scale.y", [1, 1 - fundo, 1], [0, 0.5, 1], dorme ? 4.4 : 3)
            quadros(massa, "transform.scale.x", [1, 1 + fundo * 0.7, 1], [0, 0.5, 1], dorme ? 4.4 : 3)
        }
        switch estado {
        case "waiting" where pula:
            // Agacha, pula, cai e amassa; depois espera olhando para você.
            let t = [0, 0.05, 0.12, 0.2, 0.28, 0.33, 0.4, 1]
            quadros(massa, "transform.scale.y", [1, 0.84, 1.1, 1.02, 1.08, 0.86, 1, 1], t, 2.6)
            quadros(massa, "transform.scale.x", [1, 1.12, 0.93, 0.99, 0.94, 1.1, 1, 1], t, 2.6)
            quadros(pulo, "transform.translation.y", [0, 0, 0.24, 0.34, 0.18, 0, 0, 0].map { $0 * r }, t, 2.6)
        case "working":
            quadros(pulo, "transform.rotation.z", [-0.035, 0.035, -0.035], [0, 0.5, 1], 1.5)
        case "done" where mudou:
            quadros(pulo, "transform.translation.y", [0, 0.6 * r, 0, 0.18 * r, 0], [0, 0.35, 0.65, 0.82, 1], 0.8, repete: 1)
        case "error":
            if mudou { quadros(pulo, "transform.translation.x", [0, -0.12, 0.12, -0.08, 0.08, 0].map { $0 * r }, [0, 0.2, 0.4, 0.6, 0.8, 1], 0.45, repete: 1) }
        default: break
        }
        guard agora?.imagem == nil else { return }
        olharEmVolta(estado)
        guard !dorme, estado != "done" else { return }
        // Piscar: num ciclo longo, em horas que dependem de quem é. Sem acordar o app.
        let ciclo = 11 + atraso * 6
        var valores = [mudou ? 0.1 : 1.0], tempos = [0.0], t = 1.4 + atraso * 2
        while t < ciclo - 0.6 {
            for (v, dt) in [(1.0, 0.0), (0.08, 0.07), (1.0, 0.16)] { valores.append(v); tempos.append((t + dt) / ciclo) }
            t += 2.6 + Double((semente >> 3) % 5) * 0.45
        }
        valores.append(1); tempos.append(1)
        for o in olhos { quadros(o, "transform.scale.y", valores, tempos, ciclo, nome: "pisca") }
    }

    private func olharEmVolta(_ estado: String) {
        guard let a = agora else { return }
        let base = Dot.olhar(estado, semente: semente)
        let alvos: [CGPoint], dura: Double
        switch estado {
        case "working":  // lê linha por linha
            alvos = [CGPoint(x: -0.45, y: -0.4), CGPoint(x: 0.5, y: -0.4), CGPoint(x: -0.45, y: -0.65), CGPoint(x: 0.5, y: -0.65)]; dura = 3.6
        case "idle":
            alvos = [base, base, CGPoint(x: -base.x, y: 0.1), CGPoint(x: -base.x, y: 0.1), CGPoint(x: 0, y: 0.35), base]; dura = 13 + Double(semente % 7)
        default: return
        }
        let anda = CAKeyframeAnimation(keyPath: "position"), n = Double(alvos.count)
        // Olha, para, olha: o olho salta de um ponto ao outro e fica.
        let para = estado == "working" ? 0.12 : 0.9
        var lugares: [NSValue] = [], tempos: [NSNumber] = []
        for (i, p) in alvos.enumerated() {
            let onde = NSValue(point: lugarDoRosto(p)), comeca = Double(i) / n
            lugares += [onde, onde]
            tempos += [NSNumber(value: comeca), NSNumber(value: comeca + para / n)]
        }
        anda.values = lugares + [lugares[0]]
        anda.keyTimes = tempos + [1]
        anda.duration = dura; anda.repeatCount = .infinity
        anda.timeOffset = Double(semente % 1000) / 1000 * dura
        if a.vivo { rosto.add(anda, forKey: "olha") }
    }
}

/// O dot de corpo inteiro, com os pés no chão do quadro (como a sprite).
struct DotVivo: NSViewRepresentable {
    @Environment(\.tema) private var tema
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    let dot: Dot
    var estado = "idle"
    var semente = ""
    /// Quanto do quadro o corpo ocupa; o resto é o espaço do pulo.
    var corpo: CGFloat = 0.78
    /// Nil: ele ainda não tem o de pelúcia e aparece desenhado.
    var pelucia: EnderecoDaPelucia?

    func makeNSView(context: Context) -> VistaDoDot { VistaDoDot() }
    func updateNSView(_ v: VistaDoDot, context: Context) {
        v.pedido = (dot, estado, Dot.semente(semente), corpo, Dots.cores(dot, tema, apagado: estado == "sleeping"), !semMovimento)
        v.vestir(pelucia)
        v.needsLayout = true
    }
    static func dismantleNSView(_ v: VistaDoDot, coordinator: ()) { v.vestir(nil) }
}

@MainActor
final class VistaDoDot: NSView {
    let desenho = DesenhoDoDot()
    var pedido: (dot: Dot, estado: String, semente: UInt64, corpo: CGFloat, cores: (corpo: NSColor, olho: NSColor), vivo: Bool)?

    private var endereco: EnderecoDaPelucia?, pelucia: Pelucia?, baixando: Task<Void, Never>?

    /// Troca a imagem. A de antes fica até a nova chegar; sem imagem nenhuma, o dot desenhado.
    func vestir(_ novo: EnderecoDaPelucia?) {
        guard novo != endereco else { return }
        endereco = novo
        baixando?.cancel()
        guard let novo else { pelucia = nil; return }
        if let ja = EstanteDeSprites.casa.peluciaPronta(novo, lado: 640) { pelucia = ja; return }
        desenho.raiz.isHidden = pelucia == nil
        baixando = Task { [weak self] in
            let nova = await EstanteDeSprites.casa.pelucia(novo, lado: 640)
            guard let self, !Task.isCancelled else { return }
            self.pelucia = nova
            self.desenho.raiz.isHidden = false
            self.needsLayout = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(desenho.raiz)
    }
    required init?(coder: NSCoder) { nil }
    override var isOpaque: Bool { false }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard let p = pedido, bounds.width > 1 else { return }
        let c = pelucia?.molde.caixa ?? p.dot.forma.contorno.caixa, r = min(bounds.width, bounds.height) * p.corpo / 2
        CATransaction.begin(); CATransaction.setDisableActions(true)
        desenho.raiz.position = CGPoint(x: bounds.midX, y: -c.minY * r + bounds.height * 0.02)
        CATransaction.commit()
        desenho.semente = p.semente
        desenho.mostrar(p.dot, estado: p.estado, r: r, cores: p.cores, vivo: p.vivo, pelucia: pelucia)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { OlhosNoMouse.casa.entrar(self) }
    }

    func olharPara(_ mouse: NSPoint?) {
        guard let mouse else { return desenho.seguir(nil) }
        let meio = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil), dx = mouse.x - meio.x, dy = mouse.y - meio.y
        let longe = max(hypot(dx, dy), 150)
        desenho.seguir(CGPoint(x: dx / longe, y: dy / longe))
    }
}

/// Os olhos acompanham o mouse enquanto ele anda na janela; parado por 2,5 s, cada um volta a olhar em volta.
@MainActor
final class OlhosNoMouse {
    static let casa = OlhosNoMouse()
    private let vistas = NSHashTable<VistaDoDot>.weakObjects()
    private var escuta: Any?, descanso: Timer?

    func entrar(_ v: VistaDoDot) {
        vistas.add(v)
        v.window?.acceptsMouseMovedEvents = true
        guard escuta == nil else { return }
        escuta = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in
            MainActor.assumeIsolated { self?.andou(e) }
            return e
        }
    }

    private func andou(_ e: NSEvent) {
        for v in vistas.allObjects where v.window != nil && v.window === e.window { v.olharPara(e.locationInWindow) }
        descanso?.invalidate()
        descanso = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { for v in self?.vistas.allObjects ?? [] { v.olharPara(nil) } }
        }
    }
}
