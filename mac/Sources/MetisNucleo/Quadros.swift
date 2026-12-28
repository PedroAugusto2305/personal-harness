import Foundation

// Etapa 9d: os quadros. Cada um é um `.canvas` do Obsidian (JSON Canvas 1.0) na pasta do projeto. O que a MÊTIS não
// conhece no arquivo fica guardado e volta igual ao salvar.

public struct Retangulo: Sendable, Equatable {
    public var x: Double, y: Double, largura: Double, altura: Double
    public init(x: Double, y: Double, largura: Double, altura: Double) { (self.x, self.y, self.largura, self.altura) = (x, y, largura, altura) }
    public var meio: PontoDaCena { PontoDaCena(x + largura / 2, y + altura / 2) }
    public func tem(_ p: PontoDaCena) -> Bool { p.x >= x && p.x <= x + largura && p.y >= y && p.y <= y + altura }
    public func contem(_ r: Retangulo) -> Bool { r.x >= x && r.y >= y && r.x + r.largura <= x + largura && r.y + r.altura <= y + altura }
    public func cruza(_ r: Retangulo, folga: Double = 0) -> Bool { x < r.x + r.largura + folga && x + largura + folga > r.x && y < r.y + r.altura + folga && y + altura + folga > r.y }

    public static func juntar(_ lista: [Retangulo]) -> Retangulo? {
        guard let x0 = lista.map(\.x).min(), let y0 = lista.map(\.y).min(), let x1 = lista.map({ $0.x + $0.largura }).max(), let y1 = lista.map({ $0.y + $0.altura }).max() else { return nil }
        return Retangulo(x: x0, y: y0, largura: x1 - x0, altura: y1 - y0)
    }
}

public enum LadoDoCartao: String, Sendable, CaseIterable { case top, right, bottom, left }

/// O que a MÊTIS guarda num cartão de texto (`%%metis {…}%%`, que o Obsidian esconde).
public enum MarcaDoCartao: Sendable, Equatable {
    case sessao(id: String, titulo: String, tipo: String, pasta: String, agente: String?)
    case tarefa(projeto: String, id: String)

    static let marca = "%%metis"

    /// O texto do cartão e a marca dele. Sem marca (ou com JSON torto), é uma nota solta e o texto fica como está.
    public static func ler(_ texto: String) -> (marca: MarcaDoCartao?, corpo: String) {
        guard let onde = texto.range(of: marca, options: .backwards) else { return (nil, texto) }
        let fim = texto[onde.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard fim.hasSuffix("%%"), let j = JSONValor.ler(String(fim.dropLast(2))) else { return (nil, texto) }
        let corpo = String(texto[..<onde.lowerBound]).replacing(/\s+$/, with: "")
        switch j["tipo"]?.texto {
        case "sessao":
            guard let id = j["sessao"]?.texto else { return (nil, texto) }
            return (.sessao(id: id, titulo: j["titulo"]?.texto ?? "Sessão", tipo: j["kind"]?.texto ?? "claude", pasta: j["cwd"]?.texto ?? "", agente: j["agente"]?.texto?.nadaSeVazio), corpo)
        case "tarefa":
            guard let id = j["id"]?.texto, let p = j["projeto"]?.texto else { return (nil, texto) }
            return (.tarefa(projeto: p, id: id), corpo)
        default: return (nil, texto)
        }
    }

    public func escrever(_ corpo: String) -> String {
        let campos: [String: JSONValor] = switch self {
        case .sessao(let id, let titulo, let tipo, let pasta, let agente):
            ["tipo": .texto("sessao"), "sessao": .texto(id), "titulo": .texto(titulo), "kind": .texto(tipo), "cwd": .texto(pasta)].merging(agente.map { ["agente": .texto($0)] } ?? [:]) { $1 }
        case .tarefa(let projeto, let id): ["tipo": .texto("tarefa"), "projeto": .texto(projeto), "id": .texto(id)]
        }
        let codigo = JSONEncoder()
        codigo.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = (try? codigo.encode(JSONValor.objeto(campos))).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return corpo.replacing(/\s+$/, with: "") + "\n\n\(Self.marca) \(json)%%"
    }
}

public struct CartaoDoQuadro: Codable, Sendable, Equatable, Identifiable {
    public enum Tipo: String, Sendable, CaseIterable {
        case sessao, nota, tarefa, link, solta, anexo, grupo
        public var rotulo: String { ["Conversas", "Notas do Brain", "Tarefas", "Links", "Notas suas", "Anexos", "Grupos"][Tipo.allCases.firstIndex(of: self)!] }
        public var simbolo: String { ["terminal", "brain", "checklist", "globe", "note.text", "paperclip", "square.dashed"][Tipo.allCases.firstIndex(of: self)!] }
        /// O tamanho de um cartão novo.
        public var tamanho: (largura: Double, altura: Double) {
            switch self {
            case .sessao: (420, 330)
            case .nota: (340, 200)
            case .tarefa: (300, 150)
            case .link: (360, 120)
            case .solta: (280, 150)
            case .anexo: (280, 110)
            case .grupo: (560, 380)
            }
        }
    }

    /// Tudo o que o arquivo tem deste nó.
    var campos: [String: JSONValor]

    public init(from decoder: Decoder) throws { campos = try [String: JSONValor](from: decoder) }
    public func encode(to encoder: Encoder) throws { try campos.encode(to: encoder) }

    public init(_ formato: String, em r: Retangulo, texto: String? = nil, arquivo: String? = nil, url: String? = nil, nome: String? = nil) {
        campos = ["id": .texto(Quadro.idNovo()), "type": .texto(formato), "x": .numero(r.x), "y": .numero(r.y), "width": .numero(r.largura), "height": .numero(r.altura)]
        if let texto { campos["text"] = .texto(texto) }
        if let arquivo { campos["file"] = .texto(arquivo) }
        if let url { campos["url"] = .texto(url) }
        if let nome { campos["label"] = .texto(nome) }
    }

    public var id: String { campos["id"]?.texto ?? "" }
    public var formato: String { campos["type"]?.texto ?? "text" }
    public var lugar: Retangulo {
        get { Retangulo(x: n("x"), y: n("y"), largura: max(20, n("width", 200)), altura: max(20, n("height", 100))) }
        set { for (k, v) in [("x", newValue.x), ("y", newValue.y), ("width", newValue.largura), ("height", newValue.altura)] { campos[k] = .numero(v.rounded()) } }
    }
    private func n(_ k: String, _ falta: Double = 0) -> Double { campos[k]?.numero ?? falta }
    /// `1` a `6` (as do Obsidian) ou `#rrggbb`.
    public var cor: String? { get { campos["color"]?.texto?.nadaSeVazio } set { campos["color"] = newValue.map(JSONValor.texto) } }
    public var texto: String { get { campos["text"]?.texto ?? "" } set { campos["text"] = .texto(newValue) } }
    public var nome: String { get { campos["label"]?.texto ?? "" } set { campos["label"] = .texto(newValue) } }
    public var arquivo: String { campos["file"]?.texto ?? "" }
    public var url: String { campos["url"]?.texto ?? "" }
    public var marca: MarcaDoCartao? { formato == "text" ? MarcaDoCartao.ler(texto).marca : nil }

    public var tipo: Tipo {
        switch formato {
        case "group": .grupo
        case "link": .link
        case "file": arquivo.lowercased().hasSuffix(".md") ? .nota : .anexo
        default: switch marca { case .sessao: .sessao; case .tarefa: .tarefa; case nil: .solta }
        }
    }

    public var sessao: (id: String, titulo: String, tipo: String, pasta: String, agente: String?)? { if case .sessao(let i, let t, let k, let p, let a) = marca { (i, t, k, p, a) } else { nil } }
    public var tarefa: (projeto: String, id: String)? { if case .tarefa(let p, let i) = marca { (p, i) } else { nil } }

    /// O nome do cartão numa lista.
    public var resumo: String {
        switch tipo {
        case .sessao: sessao?.titulo ?? "Conversa"
        case .nota, .anexo: Quadro.nomeDoArquivo(arquivo)
        case .tarefa: MarcaDoCartao.ler(texto).corpo.firstMatch(of: /- \[[ xX]\] (.+)/).map { Texto.corrido(String($0.1), 60) } ?? "Tarefa"
        case .link: EnderecoDoCartao(url).rotulo
        case .solta: texto.split(separator: "\n").first { !$0.allSatisfy(\.isWhitespace) }.map { Texto.corrido(String($0), 42) }?.nadaSeVazio ?? "Nota vazia"
        case .grupo: nome.nadaSeVazio ?? "Grupo"
        }
    }
}

public struct LigacaoDoQuadro: Codable, Sendable, Equatable, Identifiable {
    var campos: [String: JSONValor]
    public init(from decoder: Decoder) throws { campos = try [String: JSONValor](from: decoder) }
    public func encode(to encoder: Encoder) throws { try campos.encode(to: encoder) }

    public init(de: String, _ ladoDe: LadoDoCartao?, para: String, _ ladoPara: LadoDoCartao?, rotulo: String? = nil) {
        campos = ["id": .texto(Quadro.idNovo()), "fromNode": .texto(de), "toNode": .texto(para)]
        if let ladoDe { campos["fromSide"] = .texto(ladoDe.rawValue) }
        if let ladoPara { campos["toSide"] = .texto(ladoPara.rawValue) }
        self.rotulo = rotulo
    }

    public var id: String { campos["id"]?.texto ?? "" }
    public var de: String { campos["fromNode"]?.texto ?? "" }
    public var para: String { campos["toNode"]?.texto ?? "" }
    public var ladoDe: LadoDoCartao? { campos["fromSide"]?.texto.flatMap(LadoDoCartao.init(rawValue:)) }
    public var ladoPara: LadoDoCartao? { campos["toSide"]?.texto.flatMap(LadoDoCartao.init(rawValue:)) }
    public var rotulo: String? { get { campos["label"]?.texto?.nadaSeVazio } set { campos["label"] = newValue?.nadaSeVazio.map(JSONValor.texto) } }
    public var cor: String? { campos["color"]?.texto?.nadaSeVazio }
    /// O padrão do formato: seta só no fim.
    public var setaNoFim: Bool { campos["toEnd"]?.texto != "none" }
    public var setaNoComeco: Bool { campos["fromEnd"]?.texto == "arrow" }
}

/// O endereço de um cartão de link, em partes.
public struct EnderecoDoCartao: Sendable, Equatable {
    public var casa: String, caminho: String, local: Bool
    public init(_ url: String) {
        guard let u = URLComponents(string: url), let h = u.host else { (casa, caminho, local) = (url, "", false); return }
        casa = h + (u.port.map { ":\($0)" } ?? "")
        caminho = (u.path == "/" ? "" : u.path) + (u.query.map { "?\($0)" } ?? "") + (u.fragment.map { "#\($0)" } ?? "")
        local = h == "localhost" || h == "127.0.0.1"
    }
    public var rotulo: String { casa + caminho }
    /// Parece um endereço colado, e não uma frase?
    public static func parece(_ t: String) -> Bool { let s = t.trimmingCharacters(in: .whitespacesAndNewlines); return !s.contains(where: \.isWhitespace) && s.lowercased().wholeMatch(of: /(https?:\/\/.+|localhost(:\d+)?(\/.*)?|127\.0\.0\.1.*)/) != nil }
}

public struct Quadro: Codable, Sendable, Equatable {
    public var cartoes: [CartaoDoQuadro]
    public var ligacoes: [LigacaoDoQuadro]
    private var resto: [String: JSONValor]

    public init(cartoes: [CartaoDoQuadro] = [], ligacoes: [LigacaoDoQuadro] = []) { (self.cartoes, self.ligacoes, resto) = (cartoes, ligacoes, [:]) }

    private struct Chave: CodingKey { var stringValue: String; var intValue: Int? { nil }; init(stringValue: String) { self.stringValue = stringValue }; init?(intValue: Int) { nil } }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        cartoes = try c.decodeIfPresent([CartaoDoQuadro].self, forKey: Chave(stringValue: "nodes")) ?? []
        ligacoes = try c.decodeIfPresent([LigacaoDoQuadro].self, forKey: Chave(stringValue: "edges")) ?? []
        resto = [:]
        for k in c.allKeys where k.stringValue != "nodes" && k.stringValue != "edges" { resto[k.stringValue] = try c.decode(JSONValor.self, forKey: k) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Chave.self)
        try c.encode(cartoes, forKey: Chave(stringValue: "nodes"))
        try c.encode(ligacoes, forKey: Chave(stringValue: "edges"))
        for (k, v) in resto { try c.encode(v, forKey: Chave(stringValue: k)) }
    }

    /// 16 letras hexadecimais, como as que o Obsidian gera.
    public static func idNovo() -> String { (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }
    public static func nomeDoArquivo(_ caminho: String) -> String { let n = caminho.split(separator: "/").last.map(String.init) ?? caminho; return n.lowercased().hasSuffix(".md") ? String(n.dropLast(3)) : n }

    public func cartao(_ id: String) -> CartaoDoQuadro? { cartoes.first { $0.id == id } }

    // MARK: Mexer

    /// Um lugar livre perto do ponto: anda em anéis até não encostar em ninguém.
    public func lugarLivre(perto p: PontoDaCena, _ tamanho: (largura: Double, altura: Double), grupo: Bool = false) -> Retangulo {
        let outros = cartoes.filter { grupo || $0.tipo != .grupo }.map(\.lugar)
        var r = Retangulo(x: (p.x - tamanho.largura / 2).rounded(), y: (p.y - tamanho.altura / 2).rounded(), largura: tamanho.largura, altura: tamanho.altura)
        let livre = { (r: Retangulo) in !outros.contains { r.cruza($0, folga: 24) } }
        if livre(r) { return r }
        let (x0, y0) = (r.x, r.y)
        for anel in 1...60 {
            var pontos: [(Int, Int)] = []
            for i in -anel...anel { pontos += [(i, -anel), (i, anel)]; if abs(i) < anel { pontos += [(-anel, i), (anel, i)] } }
            for (a, b) in pontos.sorted(by: { hypot(Double($0.0), Double($0.1) * 1.4) < hypot(Double($1.0), Double($1.1) * 1.4) }) {
                (r.x, r.y) = (x0 + Double(a) * 40, y0 + Double(b) * 40)
                if livre(r) { return r }
            }
        }
        r.x = (outros.map { $0.x + $0.largura }.max() ?? 0) + 48
        r.y = y0
        return r
    }

    /// Grupo vai para o começo: no Obsidian a ordem é a de desenho, e a moldura fica atrás.
    public mutating func por(_ c: CartaoDoQuadro) { if c.tipo == .grupo { cartoes.insert(c, at: 0) } else { cartoes.append(c) } }

    public mutating func mudar(_ id: String, _ f: (inout CartaoDoQuadro) -> Void) { if let i = cartoes.firstIndex(where: { $0.id == id }) { f(&cartoes[i]) } }
    public mutating func mudar(ligacao id: String, _ f: (inout LigacaoDoQuadro) -> Void) { if let i = ligacoes.firstIndex(where: { $0.id == id }) { f(&ligacoes[i]) } }

    public mutating func tirar(_ id: String) {
        cartoes.removeAll { $0.id == id }
        ligacoes.removeAll { $0.id == id || $0.de == id || $0.para == id }
    }

    /// Quem anda junto com o cartão: num grupo, tudo o que está dentro dele.
    public func juntoCom(_ id: String) -> [String] {
        guard let c = cartao(id) else { return [] }
        return c.tipo == .grupo ? [id] + cartoes.filter { $0.id != id && c.lugar.contem($0.lugar) }.map(\.id) : [id]
    }

    /// Ligações entre nota do Brain e conversa de agente: a conversa recebeu a nota como contexto.
    public var contextos: Set<String> {
        let por = Dictionary(cartoes.map { ($0.id, $0) }) { a, _ in a }
        return Set(ligacoes.filter { l in
            guard let a = por[l.de], let b = por[l.para], a.tipo == .nota || b.tipo == .nota, let s = (a.tipo == .nota ? b : a).sessao else { return false }
            return s.tipo != "shell"
        }.map(\.id))
    }

    // MARK: Geometria

    public static func ancora(_ r: Retangulo, _ lado: LadoDoCartao) -> PontoDaCena {
        switch lado {
        case .top: PontoDaCena(r.x + r.largura / 2, r.y)
        case .bottom: PontoDaCena(r.x + r.largura / 2, r.y + r.altura)
        case .left: PontoDaCena(r.x, r.y + r.altura / 2)
        case .right: PontoDaCena(r.x + r.largura, r.y + r.altura / 2)
        }
    }

    /// Os lados que se olham, quando a ligação não diz quais.
    public static func ladosQueSeOlham(_ a: Retangulo, _ b: Retangulo) -> (LadoDoCartao, LadoDoCartao) {
        let dx = b.meio.x - a.meio.x, dy = b.meio.y - a.meio.y
        if abs(dx) / (a.largura + b.largura) >= abs(dy) / (a.altura + b.altura) { return dx >= 0 ? (.right, .left) : (.left, .right) }
        return dy >= 0 ? (.bottom, .top) : (.top, .bottom)
    }

    /// O lado do cartão mais perto do ponto em que a ligação foi solta.
    public static func ladoPerto(_ r: Retangulo, _ p: PontoDaCena) -> LadoDoCartao {
        let d: [(LadoDoCartao, Double)] = [(.top, abs(p.y - r.y)), (.bottom, abs(p.y - r.y - r.altura)), (.left, abs(p.x - r.x)), (.right, abs(p.x - r.x - r.largura))]
        return d.min { $0.1 < $1.1 }!.0
    }
}

/// A curva de uma ligação: sai e chega na perpendicular do lado.
public struct CurvaDaLigacao: Sendable, Equatable {
    public var a: PontoDaCena, c1: PontoDaCena, c2: PontoDaCena, b: PontoDaCena

    public init(_ a: PontoDaCena, _ la: LadoDoCartao, _ b: PontoDaCena, _ lb: LadoDoCartao?) {
        let k = max(36, min(180, hypot(b.x - a.x, b.y - a.y) * 0.4))
        let sair = { (p: PontoDaCena, l: LadoDoCartao) -> PontoDaCena in
            switch l { case .top: PontoDaCena(p.x, p.y - k); case .bottom: PontoDaCena(p.x, p.y + k); case .left: PontoDaCena(p.x - k, p.y); case .right: PontoDaCena(p.x + k, p.y) }
        }
        (self.a, self.b, c1, c2) = (a, b, sair(a, la), lb.map { sair(b, $0) } ?? b)
    }

    public init(_ l: LigacaoDoQuadro, _ de: Retangulo, _ para: Retangulo) {
        let (x, y) = Quadro.ladosQueSeOlham(de, para), la = l.ladoDe ?? x, lb = l.ladoPara ?? y
        self.init(Quadro.ancora(de, la), la, Quadro.ancora(para, lb), lb)
    }

    public func ponto(_ t: Double) -> PontoDaCena {
        let u = 1 - t, (p, q, r, s) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
        return PontoDaCena(p * a.x + q * c1.x + r * c2.x + s * b.x, p * a.y + q * c1.y + r * c2.y + s * b.y)
    }
    public var meio: PontoDaCena { ponto(0.5) }
    /// A menor distância de um ponto até a curva (para o clique).
    public func distancia(_ p: PontoDaCena) -> Double { (0...24).map { let q = ponto(Double($0) / 24); return hypot(q.x - p.x, q.y - p.y) }.min()! }
}

public struct ResumoDoQuadro: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var nome: String
    public var projeto: String?
    public var itens: Int
    /// Quando o arquivo mudou (segundos): o Obsidian também salva.
    public var alterado: Double
    public var id: String { path }
}

public struct QuadroAberto: Codable, Sendable, Equatable {
    public var path: String
    public var nome: String
    public var projeto: String?
    public var alterado: Double
    public var canvas: Quadro
    /// As notas dos cartões de arquivo (nil: a nota não existe mais).
    public var notas: [String: AchadoDoBrain?]
}

extension Nucleo {
    public func quadros() async throws -> [ResumoDoQuadro] { try await get("/quadros") }
    public func novoQuadro(_ projeto: String, _ nome: String) async throws -> ResumoDoQuadro { try await enviar("POST", "/quadros", json: ["projeto": projeto, "nome": nome]) }
    public func quadro(_ caminho: String) async throws -> QuadroAberto { try await get("/quadros/abrir?path=\(Nucleo.codificar(caminho))") }

    public struct QuadroSalvo: Decodable, Sendable { public var alterado: Double; public var notas: [String: AchadoDoBrain?] }
    /// `base`: o `alterado` que a tela conhece. Se o Obsidian salvou depois, o núcleo recusa (409).
    public func salvar(_ q: Quadro, em caminho: String, base: Double) async throws -> QuadroSalvo {
        struct Corpo: Encodable { var path: String; var canvas: Quadro; var base: Double }
        return try JSONDecoder().decode(QuadroSalvo.self, from: try await enviar(pedido("PUT", "/quadros/salvar", corpo: JSONEncoder().encode(Corpo(path: caminho, canvas: q, base: base)))))
    }
    /// A conversa recebe o pedido de ler a nota.
    public func ligarNota(_ nota: String, a sessao: String) async throws { try await enviar("POST", "/quadros/ligar", json: ["sessao": sessao, "nota": nota]) }
}
