import CoreGraphics
import Foundation

/// O agente como dot: uma forma de cor chapada com dois olhos. A forma e a cor dizem
/// quem é; os olhos dizem como ele está. Aqui tudo é geometria: é o que aparece enquanto o agente não
/// tem o dot de pelúcia feito pelo GPT, e a forma e a cor vão no pedido dele.
public struct Dot: Sendable, Equatable {
    public var forma: Forma
    /// Vazia: a tinta do tema (preto no claro, quase branco no escuro).
    public var cor: String?
    /// Por que essa forma, numa frase curta.
    public var porque: String

    public enum Forma: String, CaseIterable, Sendable {
        case coroa, sol, bloco, cartao, gota, hexagono, moeda, escudo, nuvem, cone

        /// A forma do corpo, como vai no pedido ao GPT.
        public var pedido: String {
            switch self {
            case .coroa: "a soft crown: a wide round base and three puffy rounded points on top"
            case .sol: "a rising sun: a half dome, flat at the base, with short puffy rounded rays along the top edge"
            case .bloco: "a puffy cube with very rounded corners"
            case .cartao: "an upright rounded card, a little taller than wide, thick like a pillow"
            case .gota: "a water drop leaning to one side, its rounded tip pointing up and back"
            case .hexagono: "a puffy hexagon with very rounded corners"
            case .moeda: "a thick round coin seen from the front, like a round cushion with a soft rim"
            case .escudo: "a rounded shield: wide and flat at the top, narrowing to a soft tip at the bottom"
            case .nuvem: "a fluffy cloud made of four or five round lobes"
            case .cone: "a soft cone with a wide base and a rounded tip"
            }
        }
    }

    /// Os dez de hoje. Os quatro que tinham o mesmo azul (#82a0ff) ganharam cor própria.
    static let conhecidos: [String: Dot] = [
        "agamenon": Dot(forma: .coroa, cor: "#FF3B30", porque: "a coroa do rei de Micenas"),
        "aurora": Dot(forma: .sol, cor: "#AF52DE", porque: "o sol nascendo"),
        "dedalo": Dot(forma: .bloco, cor: "#2E5E8C", porque: "o bloco com que ele constrói"),
        "gerente-de-projetos": Dot(forma: .cartao, cor: "#00B8A0", porque: "um cartão do kanban"),
        "hermes": Dot(forma: .gota, cor: "#5AC8FA", porque: "uma gota correndo"),
        "imu": Dot(forma: .hexagono, cor: nil, porque: "o cofre, sempre na sombra"),
        "moneta": Dot(forma: .moeda, cor: "#C9A227", porque: "a moeda"),
        "paladino": Dot(forma: .escudo, cor: "#FF7A1A", porque: "o escudo"),
        "platao": Dot(forma: .nuvem, cor: "#FF3D9A", porque: "o mundo das ideias"),
        "ronda": Dot(forma: .cone, cor: "#007AFF", porque: "o cone de quem vigia"),
    ]
    static let sorteio = ["#FF3B30", "#AF52DE", "#00B8A0", "#5AC8FA", "#C9A227", "#FF7A1A", "#FF3D9A", "#007AFF", "#8E6BFF", "#A0693C"]

    /// O dot do agente: o dos conhecidos ou, para agente novo, um tirado do id (sempre o mesmo) com a cor dele.
    public static func de(id: String, cor: String?) -> Dot {
        if let d = conhecidos[id] { return d }
        let n = semente(id)
        let propria = cor.flatMap { Tema.rgb($0) != nil && $0.lowercased() != "#82a0ff" ? $0 : nil }
        return Dot(forma: Forma.allCases[Int(n % UInt64(Forma.allCases.count))], cor: propria ?? sorteio[Int(n / 16 % UInt64(sorteio.count))], porque: "tirada do nome")
    }
    public static func de(_ a: Agente) -> Dot { de(id: a.id, cor: a.color) }

    /// O mesmo texto dá sempre o mesmo número (o `hashValue` do Swift muda a cada abertura).
    public static func semente(_ texto: String) -> UInt64 { texto.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
}

// MARK: - A forma

/// O contorno em unidades do dot: centrado em (0, 0), y para cima, todas com a mesma área visual (um círculo de raio 0,88).
public struct Contorno: @unchecked Sendable {
    public let caminho: CGPath
    /// Onde fica o rosto, com o olhar para a frente.
    public let rosto: CGPoint
    public let caixa: CGRect
    /// Quanto o rosto pode andar para os lados sem os olhos encostarem na borda.
    public let folga: CGFloat
    /// O polígono convexo que a física usa (12 pontos no máximo, sentido anti-horário).
    public let casca: [CGPoint]
}

extension Dot.Forma {
    public var contorno: Contorno { Dot.Forma.prontos[self]! }
    private static let prontos = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.montar()) })

    private func montar() -> Contorno {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func bola(_ x: Double, _ y: Double, _ r: Double) -> CGPath { CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil) }
        func poligono(_ pontos: [CGPoint], _ raio: CGFloat) -> CGPath {
            let c = CGMutablePath(), n = pontos.count
            c.move(to: CGPoint(x: (pontos[n - 1].x + pontos[0].x) / 2, y: (pontos[n - 1].y + pontos[0].y) / 2))
            for i in 0..<n { c.addArc(tangent1End: pontos[i], tangent2End: pontos[(i + 1) % n], radius: raio) }
            c.closeSubpath()
            return c
        }
        switch self {
        case .moeda: return Self.normal(bola(0, 0, 1), rosto: p(0, 0.08))
        case .bloco:
            // Superelipse: o quadrado que a mão arredondou, e não um retângulo de cantos redondos.
            let c = CGMutablePath()
            for i in 0..<96 {
                let a = Double(i) / 96 * 2 * .pi, e = 2.0 / 4.2
                let q = p(pow(abs(cos(a)), e) * (cos(a) < 0 ? -1 : 1), pow(abs(sin(a)), e) * (sin(a) < 0 ? -1 : 1))
                if i == 0 { c.move(to: q) } else { c.addLine(to: q) }
            }
            c.closeSubpath()
            return Self.normal(c, rosto: p(0, 0.12))
        case .cartao: return Self.normal(CGPath(roundedRect: CGRect(x: -0.78, y: -1, width: 1.56, height: 2), cornerWidth: 0.44, cornerHeight: 0.44, transform: nil), rosto: p(0, 0.3))
        case .hexagono: return Self.normal(poligono((0..<6).map { p(cos(Double($0) * .pi / 3), sin(Double($0) * .pi / 3)) }, 0.34), rosto: p(0, 0.06))
        case .cone: return Self.normal(poligono([p(0, 1.32), p(-1.14, -0.8), p(1.14, -0.8)], 0.42), rosto: p(0, -0.16))
        case .gota:
            // A ponta fica para trás: ele está sempre indo.
            let c = CGMutablePath()
            c.move(to: p(-0.78, 1.0))
            c.addCurve(to: p(0.94, -0.04), control1: p(0.2, 0.98), control2: p(0.94, 0.7))
            c.addCurve(to: p(0, -0.96), control1: p(0.94, -0.56), control2: p(0.52, -0.96))
            c.addCurve(to: p(-1.0, 0.78), control1: p(-0.78, -0.96), control2: p(-0.98, -0.1))
            c.addCurve(to: p(-0.78, 1.0), control1: p(-1.0, 0.92), control2: p(-0.92, 1.0))
            c.closeSubpath()
            return Self.normal(c, rosto: p(0.06, 0.02))
        case .escudo:
            let c = CGMutablePath()
            c.move(to: p(0, 0.96))
            c.addCurve(to: p(-0.74, 0.86), control1: p(-0.2, 0.96), control2: p(-0.4, 0.86))
            c.addCurve(to: p(-0.94, 0.64), control1: p(-0.88, 0.86), control2: p(-0.94, 0.78))
            c.addCurve(to: p(-0.16, -0.98), control1: p(-0.98, -0.2), control2: p(-0.72, -0.68))
            c.addCurve(to: p(0.16, -0.98), control1: p(-0.05, -1.04), control2: p(0.05, -1.04))
            c.addCurve(to: p(0.94, 0.64), control1: p(0.72, -0.68), control2: p(0.98, -0.2))
            c.addCurve(to: p(0.74, 0.86), control1: p(0.94, 0.78), control2: p(0.88, 0.86))
            c.addCurve(to: p(0, 0.96), control1: p(0.4, 0.86), control2: p(0.2, 0.96))
            c.closeSubpath()
            return Self.normal(c, rosto: p(0, 0.22))
        case .nuvem:
            let bolas = [(-0.6, -0.3, 0.5), (0.02, -0.42, 0.52), (0.64, -0.26, 0.5), (-0.34, 0.3, 0.52), (0.36, 0.34, 0.5)]
            return Self.normal(bolas.reduce(bola(0, 0, 0.5)) { $0.union(bola($1.0, $1.1, $1.2)) }, rosto: p(0, -0.04))
        case .coroa:
            return Self.normal(poligono([p(-0.86, -0.82), p(0.86, -0.82), p(1.06, 0.92), p(0.5, 0.36), p(0, 1.08), p(-0.5, 0.36), p(-1.06, 0.92)], 0.17), rosto: p(0, -0.2))
        case .sol:
            let c = CGMutablePath()
            c.addArc(center: p(0, 0), radius: 1, startAngle: 0, endAngle: .pi, clockwise: false)
            c.addArc(tangent1End: p(-1.02, -0.5), tangent2End: p(0, -0.5), radius: 0.32)
            c.addArc(tangent1End: p(1.02, -0.5), tangent2End: p(1, 0), radius: 0.32)
            c.closeSubpath()
            return Self.normal(c, rosto: p(0, 0.16))
        }
    }

    private static func normal(_ bruto: CGPath, rosto: CGPoint) -> Contorno {
        let pontos = achatar(bruto), b = bruto.boundingBoxOfPath
        var area = 0.0
        for i in pontos.indices { let a = pontos[i], q = pontos[(i + 1) % pontos.count]; area += a.x * q.y - q.x * a.y }
        let e = min((Double.pi * 0.88 * 0.88 / abs(area / 2)).squareRoot(), 1.04 / max(b.width, b.height) * 2)
        var t = CGAffineTransform(scaleX: e, y: e).translatedBy(x: -b.midX, y: -b.midY)
        let pronto = bruto.copy(using: &t)!
        let meio = CGPoint(x: (rosto.x - b.midX) * e, y: (rosto.y - b.midY) * e)
        let folga = stride(from: 0.3, through: 0.06, by: -0.02).first { d in
            [-1.0, 1.0].allSatisfy { lado in [-0.2, 0.2].allSatisfy { pronto.contains(CGPoint(x: meio.x + lado * (d + 0.47), y: meio.y + $0)) } }
        } ?? 0.06
        return Contorno(caminho: pronto, rosto: meio, caixa: pronto.boundingBoxOfPath, folga: folga, casca: casca(achatar(pronto)))
    }

    private static func achatar(_ c: CGPath) -> [CGPoint] {
        var pontos: [CGPoint] = []
        c.flattened(threshold: 0.004).applyWithBlock { e in
            if e.pointee.type == .moveToPoint || e.pointee.type == .addLineToPoint { pontos.append(e.pointee.points[0]) }
        }
        return pontos
    }

    /// O ponto mais longe em cada uma de 12 direções: convexo e no sentido anti-horário por construção.
    static func casca(_ pontos: [CGPoint]) -> [CGPoint] {
        var saida: [CGPoint] = []
        for i in 0..<12 {
            let a = Double(i) / 12 * 2 * .pi + 0.02
            let longe = pontos.max { $0.x * cos(a) + $0.y * sin(a) < $1.x * cos(a) + $1.y * sin(a) }!
            if !saida.contains(where: { hypot($0.x - longe.x, $0.y - longe.y) < 0.05 }) { saida.append(longe) }
        }
        return saida
    }
}

// MARK: - A pelúcia

/// As medidas de um dot de pelúcia, tiradas do contorno da imagem dele: o corpo na mesma escala dos dots
/// desenhados (a mesma área visual), com o meio na origem, e a casca que a física usa.
public struct MoldeDaPelucia: Sendable, Equatable {
    /// O quadrado inteiro da imagem, em unidades do dot.
    public let quadro: CGRect
    /// Só o corpo.
    public let caixa: CGRect
    public let casca: [CGPoint]

    /// `alfa`: a opacidade de cada ponto da imagem quadrada, linha por linha, de cima para baixo.
    public init?(alfa: [UInt8], lado: Int) {
        guard lado > 0, alfa.count == lado * lado else { return nil }
        let cheios = alfa.indices.filter { alfa[$0] > 127 }.map { CGPoint(x: Double($0 % lado) + 0.5, y: Double(lado - $0 / lado) - 0.5) }
        guard cheios.count > 12, let x0 = cheios.map(\.x).min(), let x1 = cheios.map(\.x).max(), let y0 = cheios.map(\.y).min(), let y1 = cheios.map(\.y).max() else { return nil }
        let (w, h) = (x1 - x0 + 1, y1 - y0 + 1), meio = CGPoint(x: (x0 + x1) / 2, y: (y0 + y1) / 2)
        let e = min((Double.pi * 0.88 * 0.88 / Double(cheios.count)).squareRoot(), 1.04 / max(w, h) * 2)
        quadro = CGRect(x: -meio.x * e, y: -meio.y * e, width: Double(lado) * e, height: Double(lado) * e)
        caixa = CGRect(x: -w / 2 * e, y: -h / 2 * e, width: w * e, height: h * e)
        casca = Dot.Forma.casca(cheios.map { CGPoint(x: ($0.x - meio.x) * e, y: ($0.y - meio.y) * e) })
    }
}

// MARK: - Os olhos

/// Um olho em unidades do dot: o centro em relação ao rosto e o desenho em volta dele.
public struct OlhoDoDot: @unchecked Sendable {
    public let centro: CGPoint
    public let caminho: CGPath
}

extension Dot {
    /// Para onde ele olha em cada estado, de -1 a 1 (x para a direita, y para cima).
    public static func olhar(_ estado: String, semente: UInt64 = 0) -> CGPoint {
        switch estado {
        case "waiting": CGPoint(x: 0, y: 0.15)  // encara você
        case "working": CGPoint(x: 0.35, y: -0.55)  // olha o trabalho
        case "done": CGPoint(x: 0, y: 0.2)
        case "error": CGPoint(x: -0.15, y: -0.3)
        case "sleeping": CGPoint(x: 0, y: -0.35)
        default: CGPoint(x: semente % 2 == 0 ? 0.55 : -0.55, y: Double(semente / 2 % 3) * 0.2 - 0.05)
        }
    }

    /// O rosto anda com o olhar.
    public func desvio(_ olhar: CGPoint) -> CGPoint { CGPoint(x: olhar.x * forma.contorno.folga, y: olhar.y * 0.22) }

    /// Os dois olhos do estado. `reforco` engrossa o desenho em tamanho de ícone.
    public static func olhos(_ estado: String, olhar: CGPoint = .zero, reforco: CGFloat = 1) -> [OlhoDoDot] {
        let arcos = estado == "done" || estado == "sleeping"
        return [-1.0, 1.0].map { lado in
            // Virado, o olho de lá fica mais fino e os dois se aproximam.
            let fino = 1 - 0.32 * max(0, lado * olhar.x), dx = (arcos ? 0.31 : 0.27) * lado * (1 - 0.12 * abs(olhar.x)) * (1 + (reforco - 1) * 0.6)
            var caminho: CGPath
            func pilula(_ w: CGFloat, _ h: CGFloat, giro: CGFloat = 0) -> CGPath {
                let (w, h) = (w * fino * reforco, h * (1 + (reforco - 1) * 0.5))
                var t = CGAffineTransform(rotationAngle: giro)
                return CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: min(w, h) / 2, cornerHeight: min(w, h) / 2, transform: &t)
            }
            func arco(alto: Bool) -> CGPath {
                let c = CGMutablePath(), w = 0.15 * reforco, h = 0.17 * (alto ? 1.0 : -0.75)
                c.move(to: CGPoint(x: -w, y: -h / 2))
                c.addQuadCurve(to: CGPoint(x: w, y: -h / 2), control: CGPoint(x: 0, y: h * 1.5))
                return c.copy(strokingWithWidth: 0.135 * reforco, lineCap: .round, lineJoin: .round, miterLimit: 1)
            }
            switch estado {
            case "waiting": caminho = pilula(0.31, 0.6)
            case "working": caminho = pilula(0.24, 0.42)
            case "done": caminho = arco(alto: true)
            case "sleeping": caminho = arco(alto: false)
            case "error": caminho = pilula(0.21, 0.5, giro: lado * 0.5)
            default: caminho = pilula(0.24, 0.54)
            }
            return OlhoDoDot(centro: CGPoint(x: dx, y: 0), caminho: caminho)
        }
    }
}
