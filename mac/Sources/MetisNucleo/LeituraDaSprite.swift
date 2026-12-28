import Foundation

// Etapa 9a: os efeitos vivos saem da própria pintura. Aqui a sprite é lida uma vez (contorno, centro,
// a cor da magia pintada e as partes acesas); quem anima é a tela, com o que sai daqui.

public struct CorRGB: Sendable, Equatable, Hashable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    /// `#rrggbb`, de 0 a 1.
    public init?(hex: String) {
        guard let rgb = Tema.rgb(hex) else { return nil }
        self.init(rgb.0, rgb.1, rgb.2)
    }

    /// Matiz (graus), saturação e brilho.
    public var hsv: (h: Double, s: Double, v: Double) { LeituraDaSprite.hsv(r, g, b) }

    public init(h: Double, s: Double, v: Double) {
        let f = { (n: Double) -> Double in
            let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
            return v - v * s * max(0, min(k, 4 - k, 1))
        }
        self.init(f(5), f(3), f(1))
    }

    public func clareada(_ k: Double) -> CorRGB { CorRGB(r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k) }
}

public struct LeituraDaSprite: Sendable {
    /// Lado da grade em que a sprite é lida.
    public static let lado = 256
    /// Os tons quentes de pele, ouro e bronze (graus de matiz), que não são magia.
    static let quentes = 14.0...62.0

    let pixels: [UInt8]
    /// Pontos do contorno (0 a 1).
    public let contorno: [PontoDaCena]
    public let centro: PontoDaCena
    /// A linha dos pés (0 a 1).
    public let pes: Double
    /// O matiz da magia pintada (acesa, saturada e fora dos tons quentes), ou nil.
    public let matiz: Double?

    static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, v: Double) {
        let maior = max(r, g, b), menor = min(r, g, b), d = maior - menor
        var h = 0.0
        if d > 0 {
            if maior == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) } else if maior == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        }
        return (h, maior > 0 ? d / maior : 0, maior)
    }

    /// `rgba`: a sprite reduzida para `lado` × `lado`, sem alfa pré-multiplicado. Nil quando quase não há figura.
    public init?(rgba: [UInt8]) {
        let n = Self.lado
        guard rgba.count == n * n * 4 else { return nil }
        var contorno: [PontoDaCena] = []
        var hist = [Double](repeating: 0, count: 36)
        var total = 0, sx = 0, sy = 0, fundo = 0
        rgba.withUnsafeBufferPointer { p in
            let dentro = { (i: Int) in p[i * 4 + 3] > 110 }
            for y in 0..<n {
                for x in 0..<n {
                    let i = y * n + x
                    guard dentro(i) else { continue }
                    total += 1
                    sx += x
                    sy += y
                    fundo = max(fundo, y)
                    if x == 0 || y == 0 || x == n - 1 || y == n - 1 || !dentro(i - 1) || !dentro(i + 1) || !dentro(i - n) || !dentro(i + n) {
                        contorno.append(PontoDaCena((Double(x) + 0.5) / Double(n), (Double(y) + 0.5) / Double(n)))
                    }
                    let (h, s, v) = Self.hsv(Double(p[i * 4]) / 255, Double(p[i * 4 + 1]) / 255, Double(p[i * 4 + 2]) / 255)
                    if v > 0.72, s > 0.35, !Self.quentes.contains(h) { hist[Int(h / 10) % 36] += s * s * pow(v, 8) }
                }
            }
        }
        guard total >= 60 else { return nil }
        let melhor = hist.indices.max { hist[$0] < hist[$1] }!
        let vizinhos = [(melhor + 35) % 36, melhor, (melhor + 1) % 36]
        if vizinhos.reduce(0, { $0 + hist[$1] }) > Double(total) * 0.004 {
            let (ax, ay) = vizinhos.reduce((0.0, 0.0)) { soma, k in
                let angulo = (Double(k) + 0.5) * 10 * .pi / 180
                return (soma.0 + cos(angulo) * hist[k], soma.1 + sin(angulo) * hist[k])
            }
            matiz = (atan2(ay, ax) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        } else {
            matiz = nil
        }
        pixels = rgba
        self.contorno = contorno
        centro = PontoDaCena(Double(sx) / Double(total) / Double(n), Double(sy) / Double(total) / Double(n))
        pes = Double(fundo + 1) / Double(n)
    }

    /// As partes acesas da pintura perto de uma cor (com o miolo branco quente que fica no meio delas).
    public struct Aceso: Sendable {
        /// RGBA (alfa: quão acesa), `lado` × `lado`; nil quando quase nada está aceso.
        public var pixels: [UInt8]?
        /// De onde saem faíscas e raios (0 a 1).
        public var pontos: [PontoDaCena]
        /// Quanto do brilho cabe: sprite com muito aceso pulsa menos, senão desbota inteira.
        public var folga: Double
    }

    public func aceso(matiz: Double?) -> Aceso {
        let n = Self.lado
        var peso = [Double](repeating: 0, count: n * n)
        var branco = [Bool](repeating: false, count: n * n)
        var figura = 0
        pixels.withUnsafeBufferPointer { p in
            for i in 0..<n * n {
                let alfa = Double(p[i * 4 + 3]) / 255
                guard alfa >= 0.45 else { continue }
                figura += 1
                let (h, s, v) = Self.hsv(Double(p[i * 4]) / 255, Double(p[i * 4 + 1]) / 255, Double(p[i * 4 + 2]) / 255)
                // O mais aceso, de qualquer cor (a ponta da arma, a coroa), e mais forte o que é da cor do efeito.
                var w = s > 0.2 && v > 0.84 ? min(1, (v - 0.84) / 0.14) * 0.8 : 0
                if let matiz, s > 0.28, v > 0.68 {
                    let dif = abs(h - matiz).truncatingRemainder(dividingBy: 360)
                    let d = dif > 180 ? 360 - dif : dif
                    if d < 32 { w = max(w, min(1, (v - 0.68) / 0.27) * (1 - d / 32).squareRoot()) }
                }
                branco[i] = v > 0.93 && s <= 0.2
                peso[i] = w * alfa
            }
            // O branco só conta encostado no aceso; senão é o branco da roupa.
            for y in 3..<n - 3 {
                for x in 3..<n - 3 where branco[y * n + x] {
                    let i = y * n + x
                    busca: for dy in -3...3 { for dx in -3...3 where peso[i + dy * n + dx] > 0.3 { peso[i] = 0.85 * Double(p[i * 4 + 3]) / 255; break busca } }
                }
            }
        }
        let acesos = peso.indices.filter { peso[$0] > 0.4 }
        let passo = max(1, acesos.count / 900)
        let pontos = stride(from: 0, to: acesos.count, by: passo).map { PontoDaCena((Double(acesos[$0] % n) + 0.5) / Double(n), (Double(acesos[$0] / n) + 0.5) / Double(n)) }
        var saida: [UInt8]?
        if acesos.count >= 12, Double(acesos.count) >= Double(figura) * 0.0015 {
            var px = pixels
            for i in 0..<n * n { px[i * 4 + 3] = UInt8((peso[i] * 255).rounded()) }
            saida = px
        }
        let parte = figura > 0 ? Double(acesos.count) / Double(figura) : 0
        return Aceso(pixels: saida, pontos: pontos, folga: parte > 0.06 ? (0.06 / parte).squareRoot() : 1)
    }

    /// A cor dos efeitos: a escolhida; senão a da magia pintada; senão a do agente, acesa.
    public func cor(escolhida: String, doAgente: String?) -> CorRGB {
        if let c = CorRGB(hex: escolhida) { return c }
        if let matiz { return CorRGB(h: matiz, s: 0.75, v: 1) }
        let (h, s, _) = (doAgente.flatMap(CorRGB.init(hex:)) ?? CorRGB(130 / 255, 160 / 255, 1)).hsv
        return s > 0.15 ? CorRGB(h: h, s: min(0.8, max(0.55, s)), v: 1) : CorRGB(220 / 255, 236 / 255, 1)
    }
}

/// Os raios em volta do corpo: por onde passam (0 a 1, no quadro da sprite).
public enum Raio {
    /// Uma linha quebrada entre dois pontos, cada vez mais fina.
    public static func zigueZague(_ a: PontoDaCena, _ b: PontoDaCena, aspereza: Double, passos: Int, _ g: inout some RandomNumberGenerator) -> [PontoDaCena] {
        var pontos = [a, b]
        var amplitude = aspereza * hypot(b.x - a.x, b.y - a.y)
        for _ in 0..<passos {
            var novos = [pontos[0]]
            for (p, q) in zip(pontos, pontos.dropFirst()) {
                let tamanho = max(hypot(q.x - p.x, q.y - p.y), 1e-6)
                let desvio = Double.random(in: -1...1, using: &g) * amplitude
                novos.append(PontoDaCena((p.x + q.x) / 2 - (q.y - p.y) / tamanho * desvio, (p.y + q.y) / 2 + (q.x - p.x) / tamanho * desvio))
                novos.append(q)
            }
            pontos = novos
            amplitude *= 0.55
        }
        return pontos
    }

    private static func doContorno(_ l: LeituraDaSprite, _ g: inout some RandomNumberGenerator) -> PontoDaCena {
        var p = l.centro
        for _ in 0..<8 {
            p = l.contorno.randomElement(using: &g) ?? l.centro
            if p.y <= l.pes - 0.04 { break }
        }
        return p
    }

    /// Começo, meio e fim: um arco que abraça o corpo ou um estalo para fora.
    public static func pontas(_ l: LeituraDaSprite, acesos: [PontoDaCena], _ g: inout some RandomNumberGenerator) -> (pontas: [PontoDaCena], doAceso: Bool) {
        let paraFora = { (p: PontoDaCena) -> PontoDaCena in
            let dx = p.x - l.centro.x, dy = (p.y - l.centro.y) * 0.8, t = max(hypot(dx, dy), 1e-6)
            return PontoDaCena(dx / t, dy / t)
        }
        let doAceso = acesos.count >= 10 && Double.random(in: 0..<1, using: &g) < 0.55
        let a = doAceso ? acesos.randomElement(using: &g)! : doContorno(l, &g)
        if Double.random(in: 0..<1, using: &g) < 0.65 {
            for _ in 0..<16 {
                let b = doContorno(l, &g), d = hypot(b.x - a.x, b.y - a.y)
                guard d >= 0.1, d <= 0.34 else { continue }
                let meio = PontoDaCena((a.x + b.x) / 2, (a.y + b.y) / 2), fora = paraFora(meio), arco = 0.04 + d * 0.35
                return ([a, PontoDaCena(meio.x + fora.x * arco, meio.y + fora.y * arco), b], doAceso)
            }
        }
        let fora = paraFora(a), giro = Double.random(in: -0.6...0.6, using: &g), t = Double.random(in: 0.08...0.21, using: &g)
        let dx = fora.x * cos(giro) - fora.y * sin(giro), dy = fora.x * sin(giro) + fora.y * cos(giro)
        return ([a, PontoDaCena(a.x + dx * t / 2, a.y + dy * t / 2), PontoDaCena(a.x + dx * t, a.y + dy * t)], doAceso)
    }

    /// O traço inteiro: o tronco e, às vezes, um galho.
    public static func tracos(_ pontas: [PontoDaCena], _ g: inout some RandomNumberGenerator) -> [[PontoDaCena]] {
        let tronco = zigueZague(pontas[0], pontas[1], aspereza: 0.32, passos: 4, &g) + zigueZague(pontas[1], pontas[2], aspereza: 0.32, passos: 4, &g).dropFirst()
        guard Bool.random(using: &g), tronco.count > 6 else { return [tronco] }
        let j = Int.random(in: 2..<tronco.count - 2, using: &g)
        let angulo = atan2(tronco[j + 1].y - tronco[j - 1].y, tronco[j + 1].x - tronco[j - 1].x) + (Bool.random(using: &g) ? 1 : -1) * Double.random(in: 0.5...1.1, using: &g)
        let t = hypot(pontas[2].x - pontas[0].x, pontas[2].y - pontas[0].y) * Double.random(in: 0.25...0.5, using: &g)
        return [tronco, zigueZague(tronco[j], PontoDaCena(tronco[j].x + cos(angulo) * t, tronco[j].y + sin(angulo) * t), aspereza: 0.35, passos: 3, &g)]
    }
}

/// A sprite de quem não tem sprite: um busto greco-romano de 16 × 16, tirado do nome e na cor do agente.
public enum BustoGrego {
    static let desenho = [
        "................", "................", "......oooo......", ".....ohhhho.....", "....ohhhhhho....", "....ohssssho....", "....oseSSeso....", "....osssssso....",
        "....ossmmsso....", ".....osssso.....", "......oSSo......", "..oowwwwwwwwoo..", ".owwwwwwwwwwwwo.", ".owwwWwwwwWwwwo.", "owwwwWwwwwWwwwwo", "owwwwWwwwwWwwwwo",
    ]

    private typealias Remendo = [(Int, Int, Character)]
    private static func faixa(_ linha: Int, _ de: Int, _ ate: Int, _ letra: Character) -> Remendo { (de...ate).map { (linha, $0, letra) } }

    private static let manto: Remendo = [(11, 4, "c"), (11, 5, "g"), (11, 6, "c")] + faixa(12, 2, 5, "c") + [
        (12, 6, "C"), (13, 1, "c"), (13, 2, "C"), (13, 5, "c"), (13, 6, "c"), (13, 7, "C"), (14, 1, "c"), (14, 2, "C"), (14, 7, "c"), (14, 8, "c"), (14, 9, "C"),
        (15, 1, "c"), (15, 2, "C"), (15, 9, "c"), (15, 10, "c"), (15, 11, "C"),
    ]

    private static let cabecas: [(nome: String, remendo: Remendo)] = [
        ("louros", [(2, 6, "G"), (2, 9, "G"), (3, 5, "g"), (3, 10, "g"), (4, 4, "g"), (4, 5, "G"), (4, 10, "G"), (4, 11, "g"), (5, 4, "g"), (5, 11, "g")]),
        ("elmo", faixa(0, 6, 9, "c") + [(1, 5, "c")] + faixa(1, 6, 9, "c") + [(1, 10, "C")] + faixa(2, 6, 9, "b") + faixa(3, 5, 10, "b") + [(3, 5, "B")] + faixa(4, 5, 10, "b")
            + [(4, 5, "B"), (5, 5, "b"), (5, 10, "b"), (5, 7, "B"), (5, 8, "B"), (6, 5, "b"), (6, 10, "b"), (6, 7, "B"), (6, 8, "B"), (7, 5, "b"), (7, 10, "b"), (8, 5, "B"), (8, 10, "B")]),
        ("diadema", faixa(4, 5, 10, "g") + [(4, 7, "c"), (4, 8, "c")]),
        ("veu", faixa(2, 6, 9, "c") + faixa(3, 5, 10, "c") + faixa(4, 5, 10, "c") + [
            (4, 5, "C"), (4, 10, "C"), (5, 5, "c"), (5, 10, "c"), (6, 4, "c"), (6, 11, "c"), (7, 4, "c"), (7, 11, "c"), (8, 4, "C"), (8, 11, "C"),
            (9, 4, "c"), (9, 11, "c"), (10, 4, "c"), (10, 5, "C"), (10, 10, "C"), (10, 11, "c"),
        ]),
        ("nada", []),
    ]

    private static let barbas: [String: Remendo] = {
        let curta: Remendo = [(8, 5, "h"), (8, 10, "h")] + faixa(9, 6, 9, "h")
        return ["nenhuma": [], "curta": curta, "longa": curta + faixa(10, 6, 9, "h") + faixa(11, 6, 9, "H") + [(12, 7, "H"), (12, 8, "H")]]
    }()

    static let peles = ["#f1c7a1", "#e2a979", "#c88956", "#8f5b3c"]
    static let cabelos = ["#2b1d14", "#5a3a22", "#a8743c", "#cfc9bf"]

    /// FNV-1a: o desenho não muda entre aberturas (nem entre a tela React e esta).
    static func semente(_ texto: String) -> UInt32 { texto.utf16.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 } }

    /// 16 linhas de 16 cores (nil: transparente).
    public static func celulas(semente nome: String, cor: String) -> [[CorRGB?]] {
        let bits = semente(nome)
        let cabeca = cabecas[Int(bits % 5)]
        let pele = CorRGB(hex: peles[Int((bits >> 3) % 4)])!, cabelo = CorRGB(hex: cabelos[Int((bits >> 6) % 4)])!
        let opcoes = cabeca.nome == "veu" ? ["nenhuma"] : cabeca.nome == "elmo" ? ["nenhuma", "curta"] : ["nenhuma", "curta", "longa"]
        let barba = barbas[opcoes[Int((bits >> 9) % UInt32(opcoes.count))]]!
        let dele = CorRGB(hex: cor) ?? CorRGB(130 / 255, 160 / 255, 1)
        let escuro = { (c: CorRGB, f: Double) in CorRGB(c.r * f, c.g * f, c.b * f) }
        let hex = { (h: String) in CorRGB(hex: h)! }
        let paleta: [Character: CorRGB] = [
            "o": hex("#1c1828"), "e": hex("#1c1828"), "s": pele, "S": escuro(pele, 0.86), "m": escuro(pele, 0.62), "h": cabelo, "H": escuro(cabelo, 0.8),
            "w": hex("#ece6d8"), "W": hex("#c9c0ad"), "c": dele, "C": escuro(dele, 0.68), "g": hex("#e2b44c"), "G": hex("#a87b2c"), "b": hex("#c58a42"), "B": hex("#8a5a28"),
        ]
        var grade = desenho.map(Array.init)
        for (l, c, letra) in manto + barba + cabeca.remendo { grade[l][c] = letra }
        return grade.map { $0.map { paleta[$0] } }
    }
}
