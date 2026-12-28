import Foundation

/// Uma simulação de forças no jeito do d3-force: repulsão por Barnes-Hut, molas nas ligações, colisão e um ponto de
/// atração por nó. Serve ao grafo do Brain, com milhares de notas; quem roda passo a passo é a tela, fora da fila
/// principal.
public struct SimulacaoDeForcas: Sendable {
    public struct Ligacao: Sendable, Equatable {
        public var a: Int, b: Int, distancia: Double, forca: Double
        public init(_ a: Int, _ b: Int, distancia: Double, forca: Double) { (self.a, self.b, self.distancia, self.forca) = (a, b, distancia, forca) }
    }

    public private(set) var x: [Double]
    public private(set) var y: [Double]
    private var vx: [Double], vy: [Double]
    private let raio: [Double]
    public var alvos: [(x: Double, y: Double)]
    public var ligacoes: [Ligacao] { didSet { contar() } }
    private var graus: [Int] = []
    /// Quanto cada nó empurra os outros (negativo) e quanto o alvo dele puxa.
    public var repulsao: Double
    public var centro: Double
    /// O calor: começa em 1 e esfria; abaixo de `parada` nada mais anda.
    public private(set) var calor = 1.0
    public var calorAlvo = 0.0
    /// O nó que o mouse segura.
    public private(set) var preso: (no: Int, x: Double, y: Double)?

    static let parada = 0.001, esfria = 1 - pow(0.001, 1.0 / 300), atrito = 0.6, longe2 = 260.0 * 260, teta2 = 0.81

    public init(posicoes: [(x: Double, y: Double)], raios: [Double], alvos: [(x: Double, y: Double)], ligacoes: [Ligacao], repulsao: Double, centro: Double) {
        x = posicoes.map(\.x)
        y = posicoes.map(\.y)
        vx = [Double](repeating: 0, count: posicoes.count)
        vy = vx
        raio = raios
        self.alvos = alvos
        self.ligacoes = ligacoes
        self.repulsao = repulsao
        self.centro = centro
        contar()
    }

    public var parou: Bool { calor < Self.parada && calorAlvo < Self.parada && preso == nil }
    public mutating func aquecer(_ a: Double = 1) { calor = max(calor, a) }
    public mutating func esfriar() { calor = 0 }
    public mutating func segurar(_ no: Int, _ x: Double, _ y: Double) { (preso, calorAlvo) = ((no, x, y), 0.25); aquecer(0.25) }
    public mutating func largar() { (preso, calorAlvo) = (nil, 0) }

    private mutating func contar() {
        graus = [Int](repeating: 0, count: x.count)
        for l in ligacoes { graus[l.a] += 1; graus[l.b] += 1 }
    }

    public mutating func passo() {
        guard !x.isEmpty else { return }
        calor += (calorAlvo - calor) * Self.esfria
        molas()
        empurrar()
        for i in x.indices {
            vx[i] += (alvos[i].x - x[i]) * centro * calor
            vy[i] += (alvos[i].y - y[i]) * centro * calor
        }
        separar()
        for i in x.indices {
            vx[i] *= Self.atrito
            vy[i] *= Self.atrito
            x[i] += vx[i]
            y[i] += vy[i]
        }
        if let p = preso, x.indices.contains(p.no) { (x[p.no], y[p.no], vx[p.no], vy[p.no]) = (p.x, p.y, 0, 0) }
    }

    private mutating func molas() {
        for l in ligacoes {
            var dx = x[l.b] + vx[l.b] - x[l.a] - vx[l.a], dy = y[l.b] + vy[l.b] - y[l.a] - vy[l.a]
            if dx == 0 { dx = 1e-6 }
            if dy == 0 { dy = -1e-6 }
            let d = (dx * dx + dy * dy).squareRoot(), k = (d - l.distancia) / d * calor * l.forca
            dx *= k
            dy *= k
            // Quem tem mais ligações anda menos.
            let peso = Double(graus[l.a]) / Double(max(1, graus[l.a] + graus[l.b]))
            vx[l.b] -= dx * peso
            vy[l.b] -= dy * peso
            vx[l.a] += dx * (1 - peso)
            vy[l.a] += dy * (1 - peso)
        }
    }

    // MARK: Repulsão (Barnes-Hut)

    /// A árvore em vetores: quatro filhos por célula, `-1` vazio, `≥ 0` célula e `≤ -2` um nó (`-i - 2`).
    private struct Arvore {
        var filhos: [Int32] = [], massa: [Double] = [], cx: [Double] = [], cy: [Double] = []
        var proximo: [Int32]
        let x0: Double, y0: Double, lado: Double

        init(_ x: [Double], _ y: [Double]) {
            var (a, b, c, d) = (Double.infinity, -Double.infinity, Double.infinity, -Double.infinity)
            for i in x.indices { a = min(a, x[i]); b = max(b, x[i]); c = min(c, y[i]); d = max(d, y[i]) }
            (x0, y0, lado) = (a, c, max(b - a, d - c, 1) * 1.0001)
            proximo = [Int32](repeating: -1, count: x.count)
            filhos.reserveCapacity(x.count * 8)
            _ = celula()
            for i in x.indices { por(i, x, y) }
            for m in [massa.count] { cx = [Double](repeating: 0, count: m); cy = cx }
            somar(0, x, y)
        }

        private mutating func celula() -> Int { filhos.append(contentsOf: [-1, -1, -1, -1]); massa.append(0); return massa.count - 1 }

        private mutating func por(_ i: Int, _ x: [Double], _ y: [Double]) {
            var c = 0, (cx0, cy0, l) = (x0, y0, lado)
            while true {
                l /= 2
                let q = (x[i] >= cx0 + l ? 1 : 0) + (y[i] >= cy0 + l ? 2 : 0), aqui = c * 4 + q, f = filhos[aqui]
                if q & 1 == 1 { cx0 += l }
                if q & 2 == 2 { cy0 += l }
                if f == -1 { filhos[aqui] = Int32(-i - 2); return }
                if f >= 0 { c = Int(f); continue }
                let outro = Int(-f) - 2
                // Um em cima do outro (ou célula mínima): a mesma folha guarda os dois.
                if x[outro] == x[i] && y[outro] == y[i] || l < 1e-6 { proximo[i] = proximo[outro]; proximo[outro] = Int32(i); return }
                let nova = celula()
                filhos[aqui] = Int32(nova)
                let ql = l / 2, qo = (x[outro] >= cx0 + ql ? 1 : 0) + (y[outro] >= cy0 + ql ? 2 : 0)
                filhos[nova * 4 + qo] = f
                c = nova
            }
        }

        private mutating func somar(_ c: Int, _ x: [Double], _ y: [Double]) {
            var (m, sx, sy) = (0.0, 0.0, 0.0)
            for q in 0..<4 {
                let f = filhos[c * 4 + q]
                if f >= 0 {
                    somar(Int(f), x, y)
                    let k = massa[Int(f)]
                    m += k; sx += cx[Int(f)] * k; sy += cy[Int(f)] * k
                } else if f <= -2 {
                    var i = Int(-f) - 2
                    while i >= 0 { m += 1; sx += x[i]; sy += y[i]; i = Int(proximo[i]) }
                }
            }
            massa[c] = m
            cx[c] = m > 0 ? sx / m : 0
            cy[c] = m > 0 ? sy / m : 0
        }
    }

    private mutating func empurrar() {
        guard repulsao != 0, x.count > 1 else { return }
        let arvore = Arvore(x, y), k = repulsao * calor
        var pilha: [(Int, Double)] = []
        for i in x.indices {
            var (fx, fy) = (0.0, 0.0)
            let (px, py) = (x[i], y[i])
            let sofrer = { (qx: Double, qy: Double, m: Double, igual: Bool) in
                var dx = qx - px, dy = qy - py
                if dx == 0 { dx = igual ? 1e-3 * Double(i % 7 + 1) : 1e-3 }
                if dy == 0 { dy = igual ? -1e-3 * Double(i % 5 + 1) : 1e-3 }
                var d2 = dx * dx + dy * dy
                guard d2 < Self.longe2 else { return }
                // Some aos poucos até o limite: um corte seco deixa as nuvens vizinhas com um lado reto.
                let forca = k * m * (1 - d2 / Self.longe2)
                if d2 < 1 { d2 = d2.squareRoot() }
                fx += dx * forca / d2
                fy += dy * forca / d2
            }
            pilha.append((0, arvore.lado))
            while let (c, lado) = pilha.popLast() {
                let dx = arvore.cx[c] - px, dy = arvore.cy[c] - py, d2 = dx * dx + dy * dy
                if lado * lado / Self.teta2 < d2 { sofrer(arvore.cx[c], arvore.cy[c], arvore.massa[c], false); continue }
                for q in 0..<4 {
                    let f = arvore.filhos[c * 4 + q]
                    if f >= 0 { pilha.append((Int(f), lado / 2)) } else if f <= -2 {
                        var j = Int(-f) - 2
                        while j >= 0 { if j != i { sofrer(x[j], y[j], 1, true) }; j = Int(arvore.proximo[j]) }
                    }
                }
            }
            vx[i] += fx
            vy[i] += fy
        }
    }

    /// Ninguém por cima de ninguém: uma grade do tamanho do maior nó.
    private mutating func separar() {
        guard let maior = raio.max(), maior > 0 else { return }
        let lado = maior * 2
        var grade: [Int64: [Int]] = [:]
        let casa = { (gx: Int, gy: Int) in Int64(gx) << 32 | Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: gy))) }
        var onde = [(Int, Int)](repeating: (0, 0), count: x.count)
        for i in x.indices {
            onde[i] = (Int(((x[i] + vx[i]) / lado).rounded(.down)), Int(((y[i] + vy[i]) / lado).rounded(.down)))
            grade[casa(onde[i].0, onde[i].1), default: []].append(i)
        }
        for i in x.indices {
            for gx in onde[i].0 - 1...onde[i].0 + 1 {
                for gy in onde[i].1 - 1...onde[i].1 + 1 {
                    for j in grade[casa(gx, gy)] ?? [] where j > i {
                        var dx = x[i] + vx[i] - x[j] - vx[j], dy = y[i] + vy[i] - y[j] - vy[j]
                        let r = raio[i] + raio[j]
                        var d2 = dx * dx + dy * dy
                        guard d2 < r * r else { continue }
                        if dx == 0 { dx = 1e-3; d2 += 1e-6 }
                        if dy == 0 { dy = -1e-3; d2 += 1e-6 }
                        let d = d2.squareRoot(), k = (r - d) / d, peso = raio[j] * raio[j] / (raio[i] * raio[i] + raio[j] * raio[j])
                        vx[i] += dx * k * peso
                        vy[i] += dy * k * peso
                        vx[j] -= dx * k * (1 - peso)
                        vy[j] -= dy * k * (1 - peso)
                    }
                }
            }
        }
    }
}

/// O grafo inteiro do Brain pronto para a simulação: as nuvens das áreas, os projetos em volta delas e as notas.
public struct GrafoInteiro: Sendable, Equatable {
    /// As categorias da legenda, com a cor do tema de cada uma.
    public static let categorias: [(id: String, rotulo: String, tipos: [String], cor: String)] = [
        ("projeto", "Projetos", ["projeto"], "tx"), ("decisao", "Decisões", ["decisao"], "acc"), ("aprendizado", "Aprendizados", ["aprendizado"], "wait"), ("entrega", "Entregas", ["entrega"], "run"),
        ("incidente", "Incidentes", ["incidente"], "warn"), ("conhecimento", "Conhecimento", ["permanente", "literatura", "moc"], "ok"), ("diario", "Diário", ["daily"], "fnt"), ("outras", "Outras", [], "mut"),
    ]
    public static func categoria(_ tipo: String) -> String { categorias.first { $0.tipos.contains(tipo) }?.id ?? "outras" }
    public static let areas: [(id: String, rotulo: String)] = [("carreira", "Carreira"), ("trabalho", "Trabalho"), ("clientes", "Clientes"), ("pessoal", "Pessoal"), ("brain", "Brain"), ("semarea", "Sem área")]

    /// Os quatro controles, de 0 a 100, como no Obsidian.
    public struct Forcas: Codable, Sendable, Equatable {
        public var centro = 35.0, repulsao = 15.0, ligacao = 45.0, distancia = 18.0
        public init() {}
    }

    public let dados: GrafoDoBrain
    public let vizinhos: [[Int]]
    public let raios: [Double]

    public init(_ d: GrafoDoBrain) {
        var limpo = d
        limpo.edges = d.edges.filter { $0.count == 2 && $0[0] != $0[1] && d.nodes.indices.contains($0[0]) && d.nodes.indices.contains($0[1]) }
        dados = limpo
        var v = [[Int]](repeating: [], count: limpo.nodes.count)
        for e in limpo.edges { v[e[0]].append(e[1]); v[e[1]].append(e[0]) }
        vizinhos = v
        raios = limpo.nodes.map { $0.tipo == "projeto" ? 7 : 2.6 + min(5, Double($0.degree).squareRoot() * 0.75) }
    }

    public func entreProjetos(_ e: [Int]) -> Bool { let (a, b) = (dados.nodes[e[0]].projeto, dados.nodes[e[1]].projeto); return !a.isEmpty && !b.isEmpty && a != b }

    /// O centro de cada nota: a nuvem da área e, dentro dela, o ponto do projeto.
    public var alvos: [(x: Double, y: Double)] {
        var areas: [String] = [], projetos: [String: [String]] = [:]
        for n in dados.nodes {
            if !areas.contains(n.group) { areas.append(n.group) }
            if !n.projeto.isEmpty, projetos[n.group]?.contains(n.projeto) != true { projetos[n.group, default: []].append(n.projeto) }
        }
        var centro: [String: (x: Double, y: Double)] = [:]
        for (i, area) in areas.enumerated() {
            let a = Double(i) / Double(areas.count) * 2 * .pi - .pi / 2, base = (x: cos(a) * 620, y: sin(a) * 460), lista = projetos[area] ?? []
            centro[area] = base
            for (j, p) in lista.enumerated() {
                let b = Double(j) / Double(lista.count) * 2 * .pi, r = lista.count > 1 ? 110 + Double(lista.count) * 14 : 0
                centro["\(area):\(p)"] = (base.x + cos(b) * r, base.y + sin(b) * r)
            }
        }
        return dados.nodes.map { centro["\($0.group):\($0.projeto)"] ?? centro[$0.group]! }
    }

    public func ligacoes(_ f: Forcas) -> [SimulacaoDeForcas.Ligacao] {
        let distancia = 8 + f.distancia / 100 * 90, forca = f.ligacao / 100 * 0.5
        // As ligações entre projetos são bem mais frouxas: as nuvens não podem desabar umas nas outras.
        return dados.edges.map { e in let mesmo = dados.nodes[e[0]].projeto == dados.nodes[e[1]].projeto; return .init(e[0], e[1], distancia: mesmo ? distancia : distancia * 3, forca: mesmo ? forca : forca * 0.07) }
    }

    public func simulacao(_ f: Forcas, de guardadas: [(x: Double, y: Double)]? = nil) -> SimulacaoDeForcas {
        let alvos = self.alvos
        var semente = 7.0
        let sorteio = { () -> Double in semente = (semente * 16807).truncatingRemainder(dividingBy: 2_147_483_647); return (semente / 2_147_483_647 - 0.5) * 80 }
        let comeco = guardadas ?? alvos.map { ($0.x + sorteio(), $0.y + sorteio()) }
        return SimulacaoDeForcas(posicoes: comeco, raios: raios.map { $0 + 1.5 }, alvos: alvos, ligacoes: ligacoes(f), repulsao: -(4 + f.repulsao / 100 * 120), centro: f.centro / 100 * 0.2)
    }

    /// A vizinhança de uma nota: os mais ligados primeiro.
    public func emVolta(_ caminho: String, ate limite: Int = 12) -> (total: Int, notas: [GrafoDoBrain.Nota]) {
        guard let i = dados.nodes.firstIndex(where: { $0.path == caminho }) else { return (0, []) }
        let perto = Set(vizinhos[i])
        return (perto.count, perto.sorted { dados.nodes[$0].degree != dados.nodes[$1].degree ? dados.nodes[$0].degree > dados.nodes[$1].degree : $0 < $1 }.prefix(limite).map { dados.nodes[$0] })
    }
}

// MARK: - A tela do Brain

public struct SituacaoDoBrain: Codable, Sendable, Equatable {
    public var vault: String
    public var total: Int
    public var available: Bool
    public var types: [String: Int]?
}

/// O modelo de significado, os vetores e o juiz das sugestões.
public struct SemanticaDoBrain: Codable, Sendable, Equatable {
    public struct Modelo: Codable, Sendable, Equatable { public var state: String; public var error: String? }
    public struct Indice: Codable, Sendable, Equatable { public var notes: Int; public var vectors: Int }
    public struct Sugestoes: Codable, Sendable, Equatable { public var counts: [String: Int]; public var judged_today: Int; public var daily_max: Int }
    public var model: Modelo
    public var index: Indice
    public var suggestions: Sugestoes

    public var rotulo: String {
        ["pronto": "Busca por significado ligada", "parado": "Busca por significado pronta", "carregando": "Carregando o modelo de significado…", "baixando": "Baixando o modelo de significado…",
         "ausente": "Sem busca por significado", "erro": "O modelo de significado falhou"][model.state] ?? model.state
    }
}

public struct VarreduraDoBrain: Codable, Sendable, Equatable {
    public var skipped: Bool?
    public var baseline: Int?
    public var new: Int?
    public var judged: Int?
    public var created: [Int]?

    public var recado: String {
        if skipped == true { return "Já tem uma varredura em andamento." }
        if let baseline { return "Começou a acompanhar o Brain: \(Texto.plural(baseline, "registro existente fica", "registros existentes ficam")) como vistos." }
        return "\(Texto.plural(new ?? 0, "registro novo", "registros novos")), \(Texto.plural(created?.count ?? 0, "sugestão nova", "sugestões novas"))."
    }
}

/// As notas do Brain que uma sessão viu.
public struct TrilhaDaSessao: Codable, Sendable, Equatable {
    public struct No: Codable, Sendable, Equatable { public var path: String; public var title: String; public var via: [String] }
    public var nodes: [No]
    public static let vias = ["início": "leu ao começar", "precedente": "como precedente", "leitura": "leu", "busca": "achou na busca", "conflito": "conferiu conflito", "sugestão": "como sugestão", "registro": "escreveu"]
}

extension Nucleo {
    public func situacaoDoBrain() async throws -> SituacaoDoBrain { try await get("/brain/status") }
    public func buscarNoBrain(_ q: String, tipos: [String] = [], projeto: String = "", limite: Int = 60) async throws -> [AchadoDoBrain] {
        try await get("/brain/search?q=\(Nucleo.codificar(q))&tipo=\(Nucleo.codificar(tipos.joined(separator: ",")))&projeto=\(Nucleo.codificar(projeto))&limit=\(limite)")
    }
    public func semanticaDoBrain() async throws -> SemanticaDoBrain { try await get("/brain/semantica") }
    public func baixarSemantica() async throws { try await enviar("POST", "/brain/semantica/baixar") }
    public func procurarPrecedentes() async throws -> VarreduraDoBrain {
        var p = pedido("POST", "/brain/sugestoes/varrer", corpo: Data("{}".utf8))
        p.timeoutInterval = 300 // cada registro novo passa pelo juiz
        return try JSONDecoder().decode(VarreduraDoBrain.self, from: try await enviar(p))
    }
    /// As sugestões que saem desta nota, também as já decididas.
    public func precedentes(daNota caminho: String) async throws -> [Precedente] { try await get("/brain/sugestoes?project=&status=&nota=\(Nucleo.codificar(caminho))") }
    public func trilha(_ sessao: String) async throws -> TrilhaDaSessao { try await get("/brain/sessao/\(Nucleo.codificar(sessao))") }
}
