import Foundation

/// `GET /brain/graph`: as notas, as ligações (pares de índices) e as áreas.
public struct GrafoDoBrain: Codable, Sendable, Equatable {
    public struct Nota: Codable, Sendable, Equatable {
        public var path: String
        public var title: String
        public var tipo: String
        public var projeto: String
        /// `carreira`, `trabalho`, `clientes`, `pessoal`, `brain` ou `semarea`.
        public var group: String
        public var degree: Int

        public init(path: String, title: String, tipo: String, projeto: String, group: String = "semarea", degree: Int = 1) {
            self.path = path
            self.title = title
            self.tipo = tipo
            self.projeto = projeto
            self.group = group
            self.degree = degree
        }
    }
    public var nodes: [Nota]
    public var edges: [[Int]]

    public init(nodes: [Nota], edges: [[Int]]) {
        self.nodes = nodes
        self.edges = edges
    }
}

/// O mapa dos projetos (o `ProjectGraph.tsx`): cada projeto é um nó com nome, com as notas mais ligadas em
/// volta, e as ligações entre projetos em destaque. As posições saem de uma simulação de forças igual à do
/// d3-force (repulsão, molas, colisão e centro), assentada de uma vez e encaixada no quadro pedido.
public struct GrafoDeProjetos: Sendable, Equatable {
    public struct No: Sendable, Equatable, Identifiable {
        public var id: String
        public var nome: String
        public var projeto: String
        public var grupo: String
        public var ehProjeto: Bool
        public var raio: Double
        public var caminho: String
        public var x = 0.0
        public var y = 0.0
    }
    public struct Laco: Sendable, Equatable {
        public var a: Int
        public var b: Int
        /// Entre projetos diferentes, com quantas ligações de notas.
        public var entre: Bool
        public var peso: Int
    }
    public var nos: [No] = []
    public var lacos: [Laco] = []

    public static func montar(_ dados: GrafoDoBrain, satelites: Int = 3, cruzadas: Int = 14, largura: Double, altura: Double, passos: Int = 300) -> GrafoDeProjetos {
        var g = GrafoDeProjetos()
        var ordem: [String] = []
        var porProjeto: [String: [GrafoDoBrain.Nota]] = [:]
        for n in dados.nodes where !n.projeto.isEmpty {
            if porProjeto[n.projeto] == nil { ordem.append(n.projeto) }
            porProjeto[n.projeto, default: []].append(n)
        }
        var centro: [String: Int] = [:]
        for projeto in ordem {
            let notas = porProjeto[projeto]!
            let dona = notas.first { $0.tipo == "projeto" } ?? notas[0]
            let i = g.nos.count
            centro[projeto] = i
            g.nos.append(No(id: "p:\(projeto)", nome: projeto, projeto: projeto, grupo: dona.group, ehProjeto: true, raio: 5 + min(4, Double(notas.count).squareRoot() * 0.6), caminho: dona.path))
            for n in notas.filter({ $0 != dona }).enumerated().sorted(by: { $0.element.degree != $1.element.degree ? $0.element.degree > $1.element.degree : $0.offset < $1.offset }).prefix(satelites).map(\.element) {
                g.lacos.append(Laco(a: i, b: g.nos.count, entre: false, peso: 1))
                g.nos.append(No(id: n.path, nome: n.title, projeto: projeto, grupo: n.group, ehProjeto: false, raio: 2.2 + min(2.2, Double(n.degree).squareRoot() * 0.4), caminho: n.path))
            }
        }
        var pares: [[Int]: Int] = [:]
        for e in dados.edges where e.count == 2 && dados.nodes.indices.contains(e[0]) && dados.nodes.indices.contains(e[1]) {
            guard let a = centro[dados.nodes[e[0]].projeto], let b = centro[dados.nodes[e[1]].projeto], a != b else { continue }
            pares[[min(a, b), max(a, b)], default: 0] += 1
        }
        for (par, peso) in pares.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key.lexicographicallyPrecedes($1.key) }).prefix(cruzadas) {
            g.lacos.append(Laco(a: par[0], b: par[1], entre: true, peso: peso))
        }
        g.assentar(passos)
        g.encaixar(largura, altura)
        return g
    }

    private mutating func assentar(_ passos: Int) {
        let n = nos.count
        guard n > 0 else { return }
        // O começo do d3: espiral de girassol.
        var x = (0..<n).map { 10 * (0.5 + Double($0)).squareRoot() * cos(Double($0) * .pi * (3 - 5.0.squareRoot())) }
        var y = (0..<n).map { 10 * (0.5 + Double($0)).squareRoot() * sin(Double($0) * .pi * (3 - 5.0.squareRoot())) }
        var vx = [Double](repeating: 0, count: n), vy = vx
        let carga = nos.map { $0.ehProjeto ? -340.0 : -26.0 }
        let corpo = nos.map { $0.raio + ($0.ehProjeto ? 28 : 3) }
        var grau = [Double](repeating: 0, count: n)
        for l in lacos { grau[l.a] += 1; grau[l.b] += 1 }
        var alfa = 1.0
        let queda = 1 - pow(0.001, 1 / 300.0)
        for _ in 0..<passos {
            alfa -= alfa * queda
            for i in 0..<n {
                for j in 0..<n where j != i {
                    let dx = x[j] - x[i], dy = y[j] - y[i]
                    var l = dx * dx + dy * dy
                    if l == 0 { continue }
                    if l < 1 { l = l.squareRoot() }
                    let f = carga[j] * alfa / l
                    vx[i] += dx * f
                    vy[i] += dy * f
                }
            }
            for l in lacos {
                var dx = x[l.b] + vx[l.b] - x[l.a] - vx[l.a], dy = y[l.b] + vy[l.b] - y[l.a] - vy[l.a]
                let d = max((dx * dx + dy * dy).squareRoot(), 1e-6)
                let f = (d - (l.entre ? 150 : 24)) / d * alfa * (l.entre ? 0.04 : 0.9)
                dx *= f
                dy *= f
                let vies = grau[l.a] / (grau[l.a] + grau[l.b])
                vx[l.b] -= dx * vies
                vy[l.b] -= dy * vies
                vx[l.a] += dx * (1 - vies)
                vy[l.a] += dy * (1 - vies)
            }
            for i in 0..<n {
                for j in (i + 1)..<max(n, i + 1) {
                    let dx = x[i] + vx[i] - x[j] - vx[j], dy = y[i] + vy[i] - y[j] - vy[j]
                    let r = corpo[i] + corpo[j], d2 = dx * dx + dy * dy
                    guard d2 < r * r, d2 > 0 else { continue }
                    let d = d2.squareRoot(), f = (r - d) / d
                    let parte = corpo[j] * corpo[j] / (corpo[i] * corpo[i] + corpo[j] * corpo[j])
                    vx[i] += dx * f * parte
                    vy[i] += dy * f * parte
                    vx[j] -= dx * f * (1 - parte)
                    vy[j] -= dy * f * (1 - parte)
                }
            }
            for i in 0..<n {
                vx[i] = (vx[i] - x[i] * 0.05 * alfa) * 0.6
                vy[i] = (vy[i] - y[i] * 0.07 * alfa) * 0.6
                x[i] += vx[i]
                y[i] += vy[i]
            }
        }
        for i in 0..<n { nos[i].x = x[i]; nos[i].y = y[i] }
    }

    /// Encaixa no quadro, com margem para os nomes, sem distorcer.
    private mutating func encaixar(_ largura: Double, _ altura: Double) {
        guard let minX = nos.map(\.x).min(), let maxX = nos.map(\.x).max(), let minY = nos.map(\.y).min(), let maxY = nos.map(\.y).max() else { return }
        let vaoX = max(1, maxX - minX), vaoY = max(1, maxY - minY)
        let escala = max(0.05, min((largura - 92) / vaoX, (altura - 54) / vaoY))
        let dx = (largura - vaoX * escala) / 2, dy = (altura - 10 - vaoY * escala) / 2
        for i in nos.indices {
            nos[i].x = dx + (nos[i].x - minX) * escala
            nos[i].y = dy + (nos[i].y - minY) * escala
        }
    }
}
