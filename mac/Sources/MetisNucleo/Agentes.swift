import Foundation

// Etapa 9a: a Casa dos agentes. O rascunho do editor, os postos do Templo de Métis e a câmera, os
// efeitos vivos e os trabalhos do estúdio da sprite. A tela só desenha o que sai daqui.

/// O tipo do agente decide onde o terminal aberto pela Casa aparece (v1.5.0).
public enum TipoDeAgente: String, Sendable, CaseIterable {
    case trabalho, estudo
    public var rotulo: String { self == .estudo ? "Estudo" : "Trabalho" }
}

extension Agente {
    /// Sem o campo (núcleo antigo), o agente é de trabalho.
    public var tipoDele: TipoDeAgente { tipo.flatMap(TipoDeAgente.init(rawValue:)) ?? .trabalho }
    public var outraCLI: Bool { cli == "outra" }
    public var nomeDaCLI: String { ["claude": "Claude Code", "codex": "Codex"][cli ?? "claude"] ?? (command?.nadaSeVazio ?? "outra CLI") }
    /// `claude · opus`, para a lista.
    public var cliEModelo: String { (outraCLI ? command?.nadaSeVazio ?? "outra" : cli ?? "claude") + (model?.nadaSeVazio.map { " · \($0)" } ?? "") }

    /// O primeiro parágrafo do papel: o que ele faz.
    public var missao: String {
        let semTitulos = (prompt ?? "").replacingOccurrences(of: #"(?m)^#.*$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let primeiro = semTitulos.components(separatedBy: "\n\n").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Texto.corrido(primeiro.nadaSeVazio ?? description?.nadaSeVazio ?? "Sem papel escrito.", 260)
    }

    /// O que ele pode usar pela central: as contas pelo nome.
    public func conectoresPorExtenso(_ contas: [(id: String, nome: String)]) -> String {
        if outraCLI { return "nenhum (outra CLI)" }
        switch connectors ?? "" {
        case "nenhum": return "nenhum"
        case "": return contas.isEmpty ? "todas as contas" : "todas as contas (\(contas.count))"
        case let ids: return ids.split(separator: ",").map { id in contas.first { $0.id == id }?.nome ?? String(id) }.joined(separator: " · ")
        }
    }
}

// MARK: - O rascunho do editor

/// O agente em edição (`AgentBody` do núcleo).
public struct RascunhoDeAgente: Codable, Sendable, Equatable {
    public var name = ""
    public var description = ""
    public var pain = ""
    public var cli = "claude"
    public var model = ""
    public var account = ""
    public var folder = ""
    public var color = "#82a0ff"
    public var connectors = ""
    public var prompt = ""
    public var args = ""
    public var env = ""
    public var command = ""
    public var tipo = "trabalho"

    public init() {}

    public init(_ a: Agente) {
        name = a.name
        description = a.description ?? ""
        pain = a.pain ?? ""
        cli = a.cli ?? "claude"
        model = a.model ?? ""
        account = a.account ?? ""
        folder = a.folder ?? ""
        color = a.color ?? "#82a0ff"
        connectors = a.connectors ?? ""
        prompt = a.prompt ?? ""
        args = a.args ?? ""
        env = a.env ?? ""
        command = a.command ?? ""
        tipo = a.tipoDele.rawValue
    }

    /// Trocar de CLI solta a conta (é da outra), e a outra CLI não faz agente de estudo.
    public mutating func trocar(cli nova: String) {
        guard nova != cli else { return }
        cli = nova
        account = ""
        if nova == "outra" { tipo = TipoDeAgente.trabalho.rawValue }
    }

    /// Dá para gravar? A outra CLI precisa do comando.
    public var pronto: Bool { !name.vazio && (cli != "outra" || !command.vazio) }
    /// Testar sem salvar pede um papel (ou o comando da outra CLI).
    public var testavel: Bool { pronto && (cli == "outra" || !prompt.vazio) }

    // As contas de conector: todas (vazio), nenhuma ou as escolhidas.
    public var contasEscolhidas: [String] { connectors.isEmpty || connectors == "nenhum" ? [] : connectors.split(separator: ",").map(String.init) }
    public mutating func alternar(conta: String) {
        var ids = contasEscolhidas
        if let i = ids.firstIndex(of: conta) { ids.remove(at: i) } else { ids.append(conta) }
        connectors = ids.isEmpty ? "nenhum" : ids.joined(separator: ",")
    }

    public mutating func aplicar(_ s: SugestaoDeAgente) {
        name = s.name
        description = s.description
        pain = s.pain
        trocar(cli: s.cli)
        if !s.color.isEmpty { color = s.color }
        folder = s.folder
        prompt = s.prompt
    }
}

/// O que o Claude rascunhou a partir de uma frase (`POST /agents/rascunho`).
public struct SugestaoDeAgente: Codable, Sendable, Equatable {
    public var name: String
    public var description: String
    public var pain: String
    public var cli: String
    public var color: String
    public var folder: String
    public var prompt: String
    public var sprite: String
}

// MARK: - O Templo de Métis

/// Onde um agente fica: num posto do desenho ou num ponto livre (em % da largura e da altura).
public enum LugarNoTemplo: Codable, Sendable, Equatable {
    case posto(Int)
    case ponto(x: Double, y: Double)

    private struct P: Codable { var x: Double, y: Double }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { self = .posto(i); return }
        let p = try c.decode(P.self)
        self = .ponto(x: p.x, y: p.y)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .posto(let i): try c.encode(i)
        case .ponto(let x, let y): try c.encode(P(x: x, y: y))
        }
    }
}

public struct PontoDaCena: Sendable, Equatable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// O desenho do templo (3:2, 1536 × 1024): os postos em % dele, sempre nos pés de quem está lá.
public enum Templo {
    public struct Posto: Sendable {
        public var x: Double, y: Double, nome: String
        /// Tem círculo dourado no chão: puxa quem é solto perto.
        public var posto = false
        public var dono: String?
    }

    public static let largura = 1536.0, altura = 1024.0

    public static let postos: [Posto] = [
        .init(x: 24.1, y: 28.6, nome: "tesouro", posto: true, dono: "agamenon"),
        .init(x: 49.6, y: 28.2, nome: "relógio de sol", posto: true, dono: "aurora"),
        .init(x: 75.2, y: 28.8, nome: "prancheta do arquiteto", posto: true, dono: "dedalo"),
        .init(x: 26, y: 52.1, nome: "quadro de tábuas", posto: true, dono: "gerente-de-projetos"),
        .init(x: 74.9, y: 52, nome: "posto do mensageiro", posto: true, dono: "hermes"),
        .init(x: 18.8, y: 70.5, nome: "cofre", posto: true, dono: "imu"),
        .init(x: 21.3, y: 91.6, nome: "oráculo", posto: true, dono: "paladino"),
        .init(x: 50, y: 91.8, nome: "academia", posto: true, dono: "platao"),
        .init(x: 79, y: 91, nome: "vigia", posto: true, dono: "ronda"),
        .init(x: 81.2, y: 69.9, nome: "arquivo", posto: true),
        .init(x: 50, y: 69, nome: "diante da estátua"),
        .init(x: 36, y: 78, nome: "piso da esquerda"),
        .init(x: 64, y: 78, nome: "piso da direita"),
        .init(x: 36.5, y: 60, nome: "ao lado da estátua"),
        .init(x: 63.5, y: 60, nome: "ao lado da estátua"),
        .init(x: 8, y: 58, nome: "perto da oliveira"),
        .init(x: 92, y: 58, nome: "perto da oliveira"),
    ]

    /// As chamas que tremem e a água que cintila, em % (o raio em % da largura).
    public static let luzes: [(x: Double, y: Double, raio: Double, agua: Bool)] = [(77.9, 75.5, 5, false), (84.3, 58.5, 3.2, false), (50, 57.5, 9, true)]

    /// O lugar guardado vale; quem não tem ganha o posto que é dele ou o primeiro sem dono e livre.
    public static func lugares(_ ids: [String], guardados: [String: LugarNoTemplo]) -> [String: LugarNoTemplo] {
        var saida: [String: LugarNoTemplo] = [:]
        var ocupados = Set<Int>()
        for id in ids {
            switch guardados[id] {
            case .ponto(let x, let y): saida[id] = .ponto(x: x, y: y)
            case .posto(let i) where i >= 0 && !ocupados.contains(i):
                saida[id] = .posto(i)
                ocupados.insert(i)
            default: break
            }
        }
        for id in ids where saida[id] == nil {
            if let seu = postos.firstIndex(where: { $0.dono == id }), ocupados.insert(seu).inserted { saida[id] = .posto(seu) }
        }
        var proximo = 0
        for id in ids where saida[id] == nil {
            while ocupados.contains(proximo) || (proximo < postos.count && postos[proximo].dono != nil) { proximo += 1 }
            saida[id] = .posto(proximo)
            ocupados.insert(proximo)
        }
        return saida
    }

    public static func ponto(_ lugar: LugarNoTemplo) -> PontoDaCena {
        switch lugar {
        case .ponto(let x, let y): return PontoDaCena(x, y)
        case .posto(let i) where postos.indices.contains(i): return PontoDaCena(postos[i].x, postos[i].y)
        // Mais agentes que lugares: uma fileira no piso da frente.
        case .posto(let i):
            let sobra = max(0, i - postos.count)
            return PontoDaCena(30 + Double(sobra % 7) * 6.5, 85 + Double(sobra / 7) * 3)
        }
    }

    public static func nome(_ lugar: LugarNoTemplo?) -> String {
        switch lugar {
        case nil: ""
        case .ponto: "lugar livre"
        case .posto(let i): postos.indices.contains(i) ? postos[i].nome : "piso da frente"
        }
    }

    /// Até onde (em pixels do desenho) um posto puxa quem é solto perto dele.
    static let ima = 80.0

    public static func postoPerto(_ p: PontoDaCena) -> Int? {
        postos.indices.filter { postos[$0].posto }
            .map { ($0, hypot((postos[$0].x - p.x) / 100 * largura, (postos[$0].y - p.y) / 100 * altura)) }
            .filter { $0.1 < ima }.min { $0.1 < $1.1 }?.0
    }

    /// Soltou o agente: perto de um posto ele encaixa (com dono, os dois trocam); longe, fica ali.
    public static func soltar(_ id: String, em p: PontoDaCena, lugares: [String: LugarNoTemplo]) -> [String: LugarNoTemplo] {
        var novos = lugares
        guard let posto = postoPerto(p) else {
            novos[id] = .ponto(x: (p.x * 100).rounded() / 100, y: (p.y * 100).rounded() / 100)
            return novos
        }
        if let outro = lugares.first(where: { $0.key != id && $0.value == .posto(posto) })?.key { novos[outro] = lugares[id] }
        novos[id] = .posto(posto)
        return novos
    }

    /// Dia das 6h às 18h; o resto é noite.
    public static func eDia(_ data: Date = Date(), _ cal: Calendar = .current) -> Bool { (6..<18).contains(cal.component(.hour, from: data)) }

    /// O desenho na janela: cobre a sala inteira, centrado; em janela muito larga para de crescer em
    /// 112% da altura (o fundo desfocado completa). Com alguém escolhido, a câmera aproxima e o põe no
    /// meio do que a ficha não cobre.
    public struct Quadro: Sendable, Equatable {
        /// Onde o desenho começa e o tamanho dele, já com a câmera.
        public var x: Double, y: Double, w: Double, h: Double
        public var zoom: Double

        public func naTela(_ p: PontoDaCena) -> PontoDaCena { PontoDaCena(x + p.x / 100 * w, y + p.y / 100 * h) }
        public func naCena(_ p: PontoDaCena) -> PontoDaCena { w > 0 && h > 0 ? PontoDaCena((p.x - x) / w * 100, (p.y - y) / h * 100) : PontoDaCena(50, 50) }
    }

    static let aproximar = 1.5

    public static func quadro(largura lw: Double, altura lh: Double, escolhido: PontoDaCena? = nil, reservaDireita: Double = 0) -> Quadro {
        guard lw > 0, lh > 0 else { return Quadro(x: 0, y: 0, w: 0, h: 0, zoom: 1) }
        let escala = min(max(lw / largura, lh / altura), lh * 1.12 / altura)
        let (w, h) = (largura * escala, altura * escala)
        let (x, y) = ((lw - w) / 2, (lh - h) / 2)
        guard let p = escolhido else { return Quadro(x: x, y: y, w: w, h: h, zoom: 1) }
        let z = aproximar
        let encaixar = { (alvo: Double, ponto: Double, inicio: Double, tamanho: Double, espaco: Double) -> Double in
            let t = alvo - z * ponto
            let (menor, maior) = (espaco - z * (inicio + tamanho), -z * inicio)
            return menor > maior ? (menor + maior) / 2 : min(max(t, menor), maior)
        }
        let livre = max(200, lw - reservaDireita)
        let cx = encaixar(livre * 0.5, x + p.x / 100 * w, x, w, lw)
        let cy = encaixar(lh * 0.55, y + p.y / 100 * h - h * 0.06, y, h, lh)
        return Quadro(x: cx + z * x, y: cy + z * y, w: w * z, h: h * z, zoom: z)
    }

    /// O ponto com a sprite inteira à vista: espaço para ela acima dos pés e para o nome embaixo.
    public static func aVista(_ p: PontoDaCena, sprite: Double, quadro q: Quadro, largura lw: Double, altura lh: Double) -> PontoDaCena {
        guard q.w > 0, q.h > 0 else { return p }
        let lado = max(24, sprite * 0.3)
        let (x0, x1) = ((lado - q.x) / q.w * 100, (lw - q.x - lado) / q.w * 100)
        let (y0, y1) = ((sprite + 6 - q.y) / q.h * 100, (lh - q.y - 24) / q.h * 100)
        return PontoDaCena(x0 < x1 ? min(max(p.x, x0), x1) : p.x, y0 < y1 ? min(max(p.y, y0), y1) : p.y)
    }
}

// MARK: - Efeitos vivos

public enum Efeito: String, Sendable, CaseIterable, Codable {
    case raios, aura, faiscas, brilho

    public var rotulo: String { ["Raios", "Aura", "Faíscas", "Brilho"][Efeito.allCases.firstIndex(of: self)!] }
    public var dica: String {
        switch self {
        case .raios: "Raios que estalam em volta do corpo e saem da arma"
        case .aura: "Uma aura que pulsa em volta do contorno"
        case .faiscas: "Faíscas que sobem da magia (ou do corpo) e somem"
        case .brilho: "O que a sprite tem de aceso (arma, runas, olhos) pulsa e pisca"
        }
    }
    public var simbolo: String { ["bolt", "sun.max", "sparkles", "star"][Efeito.allCases.firstIndex(of: self)!] }
}

public struct EfeitosVivos: Sendable, Equatable, Hashable {
    public enum Forca: String, Sendable, CaseIterable {
        case suave, normal, forte
        public var rotulo: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
        public var peso: Double { [.suave: 0.55, .normal: 1, .forte: 1.6][self]! }
    }

    public var quais: Set<Efeito>
    /// `#rrggbb` ou vazia: a cor da magia pintada na sprite e, sem ela, a do agente.
    public var cor: String
    public var forca: Forca

    public init(_ quais: Set<Efeito> = [], cor: String = "", forca: Forca = .normal) {
        self.quais = quais
        self.cor = cor
        self.forca = forca
    }

    public init(_ a: Agente) {
        self.init(Set((a.effects ?? []).compactMap(Efeito.init(rawValue:))), cor: a.effect_color ?? "", forca: a.effect_strength.flatMap(Forca.init(rawValue:)) ?? .normal)
    }

    /// Na ordem de sempre (raios, aura, faíscas, brilho).
    public var emOrdem: [Efeito] { Efeito.allCases.filter(quais.contains) }

    /// O pedido fala em raio, fogo, aura ou magia? Os efeitos que combinam.
    public static func doPedido(_ texto: String) -> Set<Efeito> {
        let plano = texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let fala = { (padrao: String) in plano.range(of: padrao, options: .regularExpression) != nil }
        var achados = Set<Efeito>()
        if fala("raio|relampag|eletric|trovao|tempestade|zeus") { achados.formUnion([.raios, .brilho]) }
        if fala("fogo|chama|flamej|brasa|incandesc|lava|fenix|labareda") { achados.formUnion([.faiscas, .brilho]) }
        if fala("aura|energia|divin|sagrad|cosmic|estrel|halo|aureola") { achados.formUnion([.aura, .brilho]) }
        if fala("magic|arcan|runa|encantad|brilh|luminos|cajado|varinha|orbe|cristal") { achados.formUnion([.brilho, .faiscas]) }
        return achados
    }

    /// Quanto cada estado acende os efeitos: trabalhando estala mais, dormindo quase apaga.
    public static func humor(_ estado: String) -> (raios: Double, faiscas: Double, brilho: Double, aura: Double) {
        switch estado {
        case "working": (1.7, 1.6, 1.25, 1.2)
        case "waiting": (1.1, 1, 1.1, 1.1)
        case "done": (1.5, 2, 1.3, 1.3)
        case "error": (0.5, 0.4, 0.6, 0.6)
        case "sleeping": (0, 0.15, 0.35, 0.45)
        default: (1, 1, 1, 1)
        }
    }
}

// MARK: - O estúdio da sprite

/// Os dois visuais do agente, cada um com a própria imagem, as próprias poses e os próprios rascunhos
/// (`agents.LOOKS` no núcleo).
public enum VisualDoAgente: String, Sendable, CaseIterable {
    case arte, dots

    /// O endereço leva o visual só quando não é o de sempre.
    func na(_ consulta: [String: String]) -> [String: String] { self == .arte ? consulta : consulta.merging(["look": rawValue]) { $1 } }
    var naConsulta: String { self == .arte ? "" : "?look=\(rawValue)" }
}

extension Agente {
    /// Tem imagem feita pelo GPT neste visual?
    public func tem(_ v: VisualDoAgente) -> Bool { (v == .dots ? dot : sprite) == true }
    public func poses(_ v: VisualDoAgente) -> [String] { (v == .dots ? dot_poses : poses) ?? [] }
}

/// Um desenho pedido ao GPT pelo Codex (`SpriteJob`): a sprite ou a folha das poses.
public struct TrabalhoDeSprite: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var prompt: String
    public var base: String?
    public var frames: Int?
    /// `running`, `done` ou `error`.
    public var status: String
    public var error: String?
    public var note: String?
    public var created_at: Double
    public var agent: String?
    public var name: String?
    public var from_agent: Bool?
    /// Quando o GPT começou (nil: na fila, esperando a vez).
    public var started_at: Double?
    /// `sprite` ou `poses`.
    public var kind: String?
    /// O visual do desenho (nil: a arte pintada).
    public var look: String?

    public var rodando: Bool { status == "running" }
    public var pronto: Bool { status == "done" }
    public var dePoses: Bool { kind == "poses" }
    public var problema: String { error == "cancelado" ? "Cancelado." : "Não deu: \(error?.nadaSeVazio ?? "erro sem detalhe")" }

    /// O que dizer enquanto desenha.
    public func andamento(agora: Date = Date()) -> String {
        guard let inicio = started_at else { return "na fila, esperando o desenho anterior…" }
        let s = max(0, Int(agora.timeIntervalSince1970 - inicio))
        let faz = dePoses ? (look == "dots" ? "fazendo as poses" : "pintando as poses") : base != nil || from_agent == true ? "ajustando" : "desenhando"
        return "o GPT está \(faz)… \(s / 60):" + String(format: "%02d", s % 60)
    }

    public init(id: String, prompt: String = "", status: String = "running", created_at: Double = 0, started_at: Double? = nil, kind: String? = "sprite", base: String? = nil, from_agent: Bool? = nil) {
        self.id = id
        self.prompt = prompt
        self.status = status
        self.created_at = created_at
        self.started_at = started_at
        self.kind = kind
        self.base = base
        self.from_agent = from_agent
    }
}

/// De onde o próximo desenho parte.
public enum PartidaDaSprite: String, Sendable, CaseIterable {
    case atual, rascunho, zero
    public var rotulo: String { ["Sprite atual", "Rascunho", "Do zero"][PartidaDaSprite.allCases.firstIndex(of: self)!] }
    public func etiqueta(_ v: VisualDoAgente) -> String { [v == .dots ? "ajustando o atual" : "ajustando a atual", "ajustando o rascunho", "do zero"][PartidaDaSprite.allCases.firstIndex(of: self)!] }
}

public struct PedidoDeSprite: Sendable, Equatable {
    public var texto: String
    public var partida: PartidaDaSprite
    public var base: String?
    /// Imagens de referência em `data:` (até 3).
    public var referencias: [String]

    public init(texto: String, partida: PartidaDaSprite, base: String?, referencias: [String] = [], temSprite: Bool) {
        self.texto = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        // Partir do que não existe é partir do zero.
        self.partida = partida == .atual && !temSprite || partida == .rascunho && base == nil ? .zero : partida
        self.base = self.partida == .rascunho ? base : nil
        self.referencias = Array(referencias.prefix(EstudioDaSprite.maxReferencias))
    }
}

public enum EstudioDaSprite {
    public static let maxReferencias = 3
    /// Os estados com pose, na ordem da folha (parado é a própria sprite).
    public static let estados: [(id: String, rotulo: String)] = [
        ("idle", "Parado"), ("working", "Trabalhando"), ("waiting", "Esperando"), ("sleeping", "Dormindo"), ("done", "Concluiu"), ("error", "Erro"),
    ]
    public static func rotulo(_ estado: String) -> String { estados.first { $0.id == estado }?.rotulo ?? estado }

    /// Sugestões por tema: clicar põe a frase no pedido.
    public static func ideias(_ v: VisualDoAgente) -> [(tema: String, frases: [String])] { v == .dots ? ideiasDeDot : ideiasDeSprite }

    static let ideiasDeDot: [(tema: String, frases: [String])] = [
        ("Forma", ["uma nuvem fofa", "uma gota", "uma estrela de pontas redondas", "uma flor", "uma bola achatada", "com duas orelhas redondas"]),
        ("Acessório", ["óculos redondos pretos", "um monóculo com cordão", "fone de ouvido", "gravata-borboleta", "uma coroa pequena", "sem acessório"]),
        ("Olhos", ["piscando um olho", "olhos bem grandes", "olhos sorrindo", "olhar de sono"]),
        ("Pelo", ["pelo curto de veludo", "pelo longo e bagunçado", "um topete", "pelo de ovelha, enroladinho"]),
        ("Cores", ["na cor do agente", "branco", "amarelo-mostarda", "vermelho-coral", "verde-limão", "rosa-choque"]),
        ("Jeito", ["sério", "tímido", "animado", "sábio", "desconfiado"]),
    ]

    static let ideiasDeSprite: [(tema: String, frases: [String])] = [
        ("Cabelo", ["cabelo longo e cacheado", "cabelo curto e grisalho", "careca com barba trançada", "coroa de louros no cabelo", "rabo de cavalo alto"]),
        ("Roupa", ["toga branca com faixa na cor do agente", "quíton curto com cinto de couro", "manto com capuz e meandro dourado", "capa longa presa por fíbula"]),
        ("Armadura", ["couraça de bronze", "elmo coríntio com penacho", "braçadeiras e grevas douradas", "sem armadura, só tecido"]),
        ("Objeto", ["segura um pergaminho", "segura uma lira dourada", "escudo redondo e lança", "livro aberto numa mão", "uma balança de bronze"]),
        ("Asas", ["asas de anjo brancas", "asas de dragão, uma delas rasgada", "asinhas nos tornozelos, como Hermes", "sem asas"]),
        ("Cores", ["na cor do agente", "dourado e branco", "azul profundo e prata", "vermelho e bronze", "verde-oliva e ouro"]),
        ("Jeito", ["expressão serena", "sorriso confiante", "olhar sério e concentrado", "mais jovem", "mais velho e sábio"]),
        ("Magia", ["raios em volta do corpo", "espada envolta em fogo", "cajado com cristal aceso", "aura dourada divina", "runas acesas nas mãos"]),
    ]

    /// Junta a ideia ao que já estava escrito.
    public static func juntar(_ ideia: String, a texto: String, cor: String) -> String {
        let frase = ideia == "na cor do agente" ? "cores na cor do agente (\(cor))" : ideia
        var antes = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        while let fim = antes.last, ",.;".contains(fim) { antes.removeLast() }
        return antes.isEmpty ? frase : "\(antes), \(frase)"
    }

    /// Os rascunhos prontos, sem repetir: os da conversa (o mais novo primeiro) e depois os guardados.
    public static func rascunhos(daConversa: [TrabalhoDeSprite], guardados: [TrabalhoDeSprite]) -> [TrabalhoDeSprite] {
        var vistos = Set<String>()
        return (daConversa.reversed() + guardados).filter { $0.pronto && !$0.dePoses && vistos.insert($0.id).inserted }
    }
}

// MARK: - Rotas

extension Nucleo {
    public func agentes() async throws -> [Agente] { try await get("/agents") }

    /// Cria (sem id) ou grava o agente.
    @discardableResult
    public func gravar(_ rascunho: RascunhoDeAgente, id: String? = nil) async throws -> Agente {
        let corpo = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rascunho)) as? [String: Any]
        return try await enviar(id == nil ? "POST" : "PUT", id.map { "/agents/\(Nucleo.codificar($0))" } ?? "/agents", json: corpo)
    }

    /// O arquivo e a sprite vão para a lixeira dos agentes.
    public func apagarAgente(_ id: String) async throws { try await enviar("DELETE", "/agents/\(Nucleo.codificar(id))") }
    /// O Claude rascunha os campos a partir de uma frase (20 a 60 segundos).
    public func rascunhar(_ descricao: String) async throws -> SugestaoDeAgente {
        var pedido = pedido("POST", "/agents/rascunho", corpo: try JSONSerialization.data(withJSONObject: ["descricao": descricao]))
        pedido.timeoutInterval = 240
        return try JSONDecoder().decode(SugestaoDeAgente.self, from: try await enviar(pedido))
    }

    public func porSprite(_ agente: String, png: Data, visual: VisualDoAgente = .arte) async throws {
        var pedido = pedido("POST", "/agents/\(Nucleo.codificar(agente))/sprite\(visual.naConsulta)", corpo: png)
        pedido.setValue("image/png", forHTTPHeaderField: "Content-Type")
        _ = try await enviar(pedido)
    }
    public func tirarSprite(_ agente: String, visual: VisualDoAgente = .arte) async throws { try await enviar("DELETE", "/agents/\(Nucleo.codificar(agente))/sprite\(visual.naConsulta)") }
    /// O desenho vira a imagem do agente no visual em que foi feito.
    public func usarSprite(_ agente: String, trabalho: String) async throws { try await enviar("POST", "/agents/\(Nucleo.codificar(agente))/sprite/from-job", json: ["job": trabalho]) }

    public func desenhar(_ p: PedidoDeSprite, rascunho: RascunhoDeAgente, agente: String?, visual: VisualDoAgente = .arte) async throws -> TrabalhoDeSprite {
        var corpo: [String: Any] = [
            "prompt": p.texto, "name": rascunho.name, "description": rascunho.description, "color": rascunho.color,
            "base": p.base ?? NSNull(), "agent": agente ?? NSNull(), "from_agent": p.partida == .atual, "references": p.referencias,
        ]
        if visual == .dots {
            // A forma e a cor que ele já tem na tela: o de pelúcia continua sendo o mesmo.
            let dot = Dot.de(id: agente ?? NovoWorkspace.pasta(rascunho.name), cor: rascunho.color)
            corpo.merge(["look": visual.rawValue, "color": dot.cor ?? "near-black #1A1A1E", "shape": dot.forma.pedido]) { $1 }
        }
        return try await enviar("POST", "/sprites/jobs", json: corpo)
    }
    public func trabalhoDeSprite(_ id: String) async throws -> TrabalhoDeSprite { try await get("/sprites/jobs/\(Nucleo.codificar(id))") }
    public func cancelarSprite(_ id: String) async throws { try await enviar("DELETE", "/sprites/jobs/\(Nucleo.codificar(id))") }
    public func rascunhosDeSprite(_ agente: String, nome: String, visual: VisualDoAgente = .arte) async throws -> [TrabalhoDeSprite] {
        try await get("/sprites/jobs?agent=\(Nucleo.codificar(agente))&name=\(Nucleo.codificar(nome))&look=\(visual.rawValue)")
    }

    public func pintarPoses(_ agente: String, pedido: String, visual: VisualDoAgente = .arte) async throws -> TrabalhoDeSprite { try await enviar("POST", "/agents/\(Nucleo.codificar(agente))/poses/jobs", json: ["request": pedido, "look": visual.rawValue]) }
    public func usarPoses(_ agente: String, trabalho: String) async throws { try await enviar("POST", "/agents/\(Nucleo.codificar(agente))/poses", json: ["job": trabalho]) }
    public func tirarPoses(_ agente: String, visual: VisualDoAgente = .arte) async throws { try await enviar("DELETE", "/agents/\(Nucleo.codificar(agente))/poses\(visual.naConsulta)") }
    @discardableResult
    public func gravar(_ e: EfeitosVivos, agente: String) async throws -> Agente {
        try await enviar("PUT", "/agents/\(Nucleo.codificar(agente))/effects", json: ["effects": e.emOrdem.map(\.rawValue), "color": e.cor, "strength": e.forca.rawValue])
    }

    public func modeloDaSprite(_ v: VisualDoAgente = .arte) -> URL? { endereco("/sprites/modelo", query: v.na([:])) }
    public func imagem(doTrabalho id: String) -> URL? { endereco("/sprites/jobs/\(Nucleo.codificar(id))/image") }
    public func imagem(daPose estado: String, doTrabalho id: String) -> URL? { endereco("/sprites/jobs/\(Nucleo.codificar(id))/pose/\(estado)") }
}
