import Foundation

// A divisão da tela em árvore (F2), porta do `app/src/lib/layout.ts` da MÊTIS em Tauri: cada worktree
// guarda a sua. A folha mostra uma aba (ou fica vazia) e o nó de divisão parte o espaço em dois,
// lado a lado (`row`) ou um em cima do outro (`col`), na proporção `razao`. Tudo puro, para testar.
// O JSON é o mesmo da tela React (`{t, id, tab}` e `{t, id, dir, ratio, a, b}`), então uma divisão
// guardada por um app serve para o outro.

public enum Sentido: String, Codable, Sendable { case row, col }

public enum Lado: String, Sendable, CaseIterable { case esquerda, direita, cima, baixo }

public indirect enum NoDePainel: Equatable, Sendable {
    case folha(id: String, aba: String?)
    case divisao(id: String, sentido: Sentido, razao: Double, a: NoDePainel, b: NoDePainel)

    public var id: String {
        switch self {
        case .folha(let id, _), .divisao(let id, _, _, _, _): id
        }
    }
}

extension NoDePainel: Codable {
    private enum Chave: String, CodingKey { case t, id, tab, dir, ratio, a, b }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        let id = try c.decode(String.self, forKey: .id)
        switch try c.decode(String.self, forKey: .t) {
        case "leaf":
            self = .folha(id: id, aba: try c.decodeIfPresent(String.self, forKey: .tab))
        case "split":
            let razao = try c.decode(Double.self, forKey: .ratio)
            self = .divisao(id: id, sentido: try c.decode(Sentido.self, forKey: .dir),
                            razao: min(Divisao.razaoMaxima, max(Divisao.razaoMinima, razao)),
                            a: try c.decode(NoDePainel.self, forKey: .a), b: try c.decode(NoDePainel.self, forKey: .b))
        default:
            throw DecodingError.dataCorruptedError(forKey: .t, in: c, debugDescription: "nó desconhecido")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Chave.self)
        switch self {
        case .folha(let id, let aba):
            try c.encode("leaf", forKey: .t)
            try c.encode(id, forKey: .id)
            try c.encode(aba, forKey: .tab)
        case .divisao(let id, let sentido, let razao, let a, let b):
            try c.encode("split", forKey: .t)
            try c.encode(id, forKey: .id)
            try c.encode(sentido, forKey: .dir)
            try c.encode(razao, forKey: .ratio)
            try c.encode(a, forKey: .a)
            try c.encode(b, forKey: .b)
        }
    }
}

/// Posição em frações do espaço dos painéis (0 a 1).
public struct CaixaDoPainel: Equatable, Sendable {
    public var x: Double, y: Double, w: Double, h: Double
    public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
}

public struct Divisoria: Equatable, Sendable {
    public var id: String
    public var sentido: Sentido
    public var caixa: CaixaDoPainel
    public var razao: Double
}

/// A divisão de uma worktree: a árvore e a folha em foco.
public struct Divisao: Equatable, Sendable, Codable {
    public var raiz: NoDePainel
    public var foco: String

    private enum Chave: String, CodingKey { case root, focus }

    public init(raiz: NoDePainel, foco: String) {
        self.raiz = raiz
        self.foco = foco
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        let raiz = try c.decode(NoDePainel.self, forKey: .root)
        let foco = try c.decodeIfPresent(String.self, forKey: .focus)
        self.raiz = raiz
        self.foco = foco.flatMap { Divisao.temFolha(raiz, $0) ? $0 : nil } ?? Divisao.folhas(raiz)[0].id
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Chave.self)
        try c.encode(raiz, forKey: .root)
        try c.encode(foco, forKey: .focus)
    }

    public static let razaoMinima = 0.12
    public static let razaoMaxima = 0.88

    nonisolated(unsafe) private static var contador = 0
    private static let trava = NSLock()

    public static func novoId() -> String {
        trava.lock()
        defer { trava.unlock() }
        contador += 1
        return "p" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(contador, radix: 36)
    }

    public static func folha(_ aba: String?) -> NoDePainel { .folha(id: novoId(), aba: aba) }

    public static func uma(_ aba: String?, id: String? = nil) -> Divisao {
        let no = NoDePainel.folha(id: id ?? novoId(), aba: aba)
        return Divisao(raiz: no, foco: no.id)
    }

    // MARK: - Leitura

    public static func folhas(_ no: NoDePainel) -> [(id: String, aba: String?)] {
        switch no {
        case .folha(let id, let aba): [(id, aba)]
        case .divisao(_, _, _, let a, let b): folhas(a) + folhas(b)
        }
    }

    public static func temFolha(_ no: NoDePainel, _ id: String) -> Bool { folhas(no).contains { $0.id == id } }

    public static func aba(_ no: NoDePainel, folha id: String) -> String? { folhas(no).first { $0.id == id }?.aba ?? nil }

    public static func folhaComAba(_ no: NoDePainel, _ aba: String) -> String? { folhas(no).first { $0.aba == aba }?.id }

    /// Abas que aparecem na árvore.
    public static func abasVisiveis(_ no: NoDePainel) -> [String] { folhas(no).compactMap(\.aba) }

    /// Onde um documento novo entra: no painel em foco, se ele está vazio ou já mostra um; senão, no primeiro que
    /// mostra um documento, para o agente em foco não sair da tela; senão, no painel em foco mesmo.
    public static func folhaParaDocumento(_ d: Divisao) -> String {
        let todas = folhas(d.raiz)
        let eDocumento = { (aba: String?) in aba?.hasPrefix(Documento.prefixo) == true }
        if let foco = todas.first(where: { $0.id == d.foco }), foco.aba == nil || eDocumento(foco.aba) { return d.foco }
        return todas.first { eDocumento($0.aba) }?.id ?? d.foco
    }

    // MARK: - Mudanças

    private static func mapearFolhas(_ no: NoDePainel, _ f: (String, String?) -> NoDePainel) -> NoDePainel {
        switch no {
        case .folha(let id, let aba): f(id, aba)
        case .divisao(let id, let s, let r, let a, let b): .divisao(id: id, sentido: s, razao: r, a: mapearFolhas(a, f), b: mapearFolhas(b, f))
        }
    }

    /// Põe a aba na folha; se ela já aparece em outra folha, as duas trocam (a aba nunca aparece duas vezes).
    public static func porAba(_ no: NoDePainel, folha alvo: String, _ aba: String?) -> NoDePainel {
        guard temFolha(no, alvo) else { return no }
        let antes = self.aba(no, folha: alvo)
        if antes == aba { return no }
        let outra = aba.flatMap { folhaComAba(no, $0) }
        return mapearFolhas(no) { id, atual in
            if id == alvo { return .folha(id: id, aba: aba) }
            if id == outra { return .folha(id: id, aba: antes) }
            return .folha(id: id, aba: atual)
        }
    }

    /// Troca a aba `de` por `para` onde ela estiver (agente reiniciado nasce no mesmo lugar).
    public static func trocarAba(_ no: NoDePainel, de: String, para: String) -> NoDePainel {
        mapearFolhas(no) { id, aba in .folha(id: id, aba: aba == de ? para : aba) }
    }

    /// Parte a folha em duas: a nova vai para o lado pedido, com a aba dada.
    public static func dividir(_ no: NoDePainel, folha alvo: String, lado: Lado, aba: String?) -> (raiz: NoDePainel, criada: String) {
        let nova = folha(aba)
        // Uma aba aparece num lugar só: se ela já está em outra folha, aquela fica vazia.
        let base = aba.map { a in mapearFolhas(no) { id, atual in .folha(id: id, aba: atual == a ? nil : atual) } } ?? no
        guard temFolha(base, alvo) else { return (no, nova.id) }
        let raiz = mapearFolhas(base) { id, atual in
            guard id == alvo else { return .folha(id: id, aba: atual) }
            let velha = NoDePainel.folha(id: id, aba: atual)
            let sentido: Sentido = lado == .esquerda || lado == .direita ? .row : .col
            let primeiro = lado == .esquerda || lado == .cima
            return .divisao(id: novoId(), sentido: sentido, razao: 0.5, a: primeiro ? nova : velha, b: primeiro ? velha : nova)
        }
        return (raiz, nova.id)
    }

    /// Tira a folha; a irmã ocupa o lugar do pai. Com uma folha só, devolve nil.
    public static func tirar(_ no: NoDePainel, folha alvo: String) -> NoDePainel? {
        switch no {
        case .folha(let id, _): return id == alvo ? nil : no
        case .divisao(let id, let s, let r, let a, let b):
            let na = tirar(a, folha: alvo), nb = tirar(b, folha: alvo)
            guard let na else { return nb }
            guard let nb else { return na }
            return .divisao(id: id, sentido: s, razao: r, a: na, b: nb)
        }
    }

    public static func mudarRazao(_ no: NoDePainel, divisao alvo: String, para razao: Double) -> NoDePainel {
        switch no {
        case .folha: return no
        case .divisao(let id, let s, let r, let a, let b):
            if id == alvo { return .divisao(id: id, sentido: s, razao: min(razaoMaxima, max(razaoMinima, razao)), a: a, b: b) }
            return .divisao(id: id, sentido: s, razao: r, a: mudarRazao(a, divisao: alvo, para: razao), b: mudarRazao(b, divisao: alvo, para: razao))
        }
    }

    /// Tira da árvore as abas que não existem mais. Com mais de uma folha, a folha da aba fechada sai
    /// (a irmã cresce); a última folha fica, com a aba de reserva ou vazia.
    public static func podar(_ divisao: Divisao, existe: (String) -> Bool, reserva: (Set<String>) -> String?) -> Divisao {
        var raiz: NoDePainel? = divisao.raiz
        for folha in folhas(divisao.raiz) {
            guard let aba = folha.aba, !existe(aba) else { continue }
            let sem = raiz.flatMap { tirar($0, folha: folha.id) }
            raiz = sem ?? .folha(id: folha.id, aba: nil)
        }
        guard var nova = raiz else { return uma(reserva([])) }
        let todas = folhas(nova)
        if todas.count == 1, todas[0].aba == nil, let aba = reserva(Set(abasVisiveis(nova))) {
            nova = .folha(id: todas[0].id, aba: aba)
        }
        if nova == divisao.raiz { return divisao }
        let foco = temFolha(nova, divisao.foco) ? divisao.foco : folhas(nova)[0].id
        return Divisao(raiz: nova, foco: foco)
    }

    // MARK: - Geometria

    /// Onde cada folha fica, e onde ficam as divisórias (para arrastar).
    public static func medir(_ no: NoDePainel, caixa: CaixaDoPainel = CaixaDoPainel(x: 0, y: 0, w: 1, h: 1)) -> (caixas: [String: CaixaDoPainel], divisorias: [Divisoria]) {
        var caixas: [String: CaixaDoPainel] = [:]
        var divisorias: [Divisoria] = []
        func andar(_ n: NoDePainel, _ r: CaixaDoPainel) {
            switch n {
            case .folha(let id, _): caixas[id] = r
            case .divisao(let id, let s, let razao, let a, let b):
                divisorias.append(Divisoria(id: id, sentido: s, caixa: r, razao: razao))
                if s == .row {
                    let wa = r.w * razao
                    andar(a, CaixaDoPainel(x: r.x, y: r.y, w: wa, h: r.h))
                    andar(b, CaixaDoPainel(x: r.x + wa, y: r.y, w: r.w - wa, h: r.h))
                } else {
                    let ha = r.h * razao
                    andar(a, CaixaDoPainel(x: r.x, y: r.y, w: r.w, h: ha))
                    andar(b, CaixaDoPainel(x: r.x, y: r.y + ha, w: r.w, h: r.h - ha))
                }
            }
        }
        andar(no, caixa)
        return (caixas, divisorias)
    }

    /// O menor painel que ainda dá para ler e escrever, em pontos.
    public static let minimo = (largura: 230.0, altura: 200.0)

    /// Dá para dividir esta folha? As duas metades têm de ficar no mínimo; área desconhecida (zero) deixa passar.
    public static func cabe(_ no: NoDePainel, folha: String, lado: Lado, largura: Double, altura: Double) -> Bool {
        guard largura > 0, altura > 0, let c = medir(no).caixas[folha] else { return true }
        return lado == .esquerda || lado == .direita ? c.w * largura / 2 >= minimo.largura : c.h * altura / 2 >= minimo.altura
    }

    /// O painel vizinho na direção pedida (o que mais encosta no atual), para ⌘⌥ e as setas.
    public static func vizinho(_ no: NoDePainel, de folha: String, lado: Lado) -> String? {
        let caixas = medir(no).caixas
        guard let atual = caixas[folha] else { return nil }
        let eps = 1e-6
        var melhor: (id: String, distancia: Double, encosta: Double)?
        for (id, r) in caixas.sorted(by: { $0.key < $1.key }) where id != folha {
            let distancia: Double, encosta: Double
            switch lado {
            case .esquerda, .direita:
                distancia = lado == .direita ? r.x - (atual.x + atual.w) : atual.x - (r.x + r.w)
                encosta = min(atual.y + atual.h, r.y + r.h) - max(atual.y, r.y)
            case .cima, .baixo:
                distancia = lado == .baixo ? r.y - (atual.y + atual.h) : atual.y - (r.y + r.h)
                encosta = min(atual.x + atual.w, r.x + r.w) - max(atual.x, r.x)
            }
            if distancia < -eps || encosta <= eps { continue }
            if let m = melhor, !(distancia < m.distancia - eps || (abs(distancia - m.distancia) <= eps && encosta > m.encosta)) { continue }
            melhor = (id, distancia, encosta)
        }
        return melhor?.id
    }

    /// Parte de um painel sob o ponteiro ao arrastar uma aba: uma borda (dividir) ou o meio (trocar; nil).
    public static func zonaDeSoltar(largura: Double, altura: Double, x: Double, y: Double) -> Lado? {
        let fx = x / max(largura, 1), fy = y / max(altura, 1)
        let perto = [(Lado.esquerda, fx), (.direita, 1 - fx), (.cima, fy), (.baixo, 1 - fy)].min { $0.1 < $1.1 }!
        return perto.1 < 0.25 ? perto.0 : nil
    }
}
