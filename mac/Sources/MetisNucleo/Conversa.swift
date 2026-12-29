import Foundation

// A conversa do agente (etapa 6), lida do transcript pelo núcleo (`GET /sessions/{id}/conversa/itens`)
// e desenhada em Swift. Aqui ficam os tipos e as regras sem tela, portados de `app/src/lib/chat.ts`.

/// Imagem na conversa: dentro do transcript (`ref`) ou num arquivo do disco (`arquivo`).
public struct ImagemDaConversa: Codable, Sendable, Hashable {
    public var ref: String?
    public var arquivo: String?
    public var nome: String?

    public init(ref: String? = nil, arquivo: String? = nil, nome: String? = nil) {
        self.ref = ref
        self.arquivo = arquivo
        self.nome = nome
    }
}

/// Anexo que não é imagem (vídeo, PDF, documento) citado na sua mensagem.
public struct AnexoDaConversa: Codable, Sendable, Hashable {
    public var arquivo: String
    public var nome: String
    public var tipo: String
    public var tamanho: Int?
}

public struct PassoDoPlano: Codable, Sendable, Hashable {
    public var texto: String
    /// `pendente`, `andamento` ou `feito`.
    public var estado: String
}

public struct TrechoEditado: Codable, Sendable, Hashable {
    public var antes: String
    public var depois: String
}

/// Um item da conversa. `n` é a posição (não muda) e `v` a versão (sobe quando o item muda, como o
/// resultado da ferramenta que chega depois): dois itens com o mesmo `id`, `n` e `v` são o mesmo.
public struct ItemDaConversa: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var n: Int
    public var v: Int
    /// `voce`, `agente`, `pensamento`, `ferramenta`, `plano` ou `evento`.
    public var tipo: String
    public var hora: String?
    public var texto: String?
    public var imagens: [ImagemDaConversa]?
    public var anexos: [AnexoDaConversa]?
    /// Mensagem sua que entrou na fila enquanto o agente trabalhava.
    public var fila: Bool?
    public var nome: String?
    public var categoria: String?
    public var rotulo: String?
    public var detalhe: String?
    public var lingua: String?
    public var saida: String?
    /// `rodando`, `ok` ou `erro`.
    public var estado: String?
    public var codigo: Int?
    public var arquivo: String?
    public var url: String?
    public var diff: [TrechoEditado]?
    public var patch: String?
    public var voce: Bool?
    public var passos: [PassoDoPlano]?
    /// `compactada`, `duracao`, `comando`, `interrompido` ou `resumo`.
    public var evento: String?

    public init(id: String, n: Int, v: Int = 1, tipo: String, texto: String? = nil, categoria: String? = nil, estado: String? = nil) {
        self.id = id
        self.n = n
        self.v = v
        self.tipo = tipo
        self.texto = texto
        self.categoria = categoria
        self.estado = estado
    }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.n == b.n && a.v == b.v }
}

public struct PaginaDaConversa: Codable, Sendable {
    public var disponivel: Bool
    public var motivo: String?
    public var cli: String
    public var fonte: String
    public var seq: Int
    public var total: Int
    public var inicio: Int
    public var reset: Bool
    public var cwd: String
    public var itens: [ItemDaConversa]
}

/// Quantas mensagens do começo ainda não estão montadas na tela. A conversa abre só com o fim e completa para
/// cima aos pedaços, sempre com a altura de verdade: uma lista preguiçosa estima as alturas, e quando erra joga
/// a tela para outro lugar.
public enum CorteDaConversa {
    static let abertura = 24, pedaco = 24, montadas = 96, maximo = 200

    /// `ancora`: onde está agora o bloco que era o primeiro montado (nil: a conversa está abrindo).
    public static func novo(_ total: Int, noFim: Bool, ancora: Int?) -> Int {
        guard let ancora else { return max(0, total - abertura) }
        // Uma sessão de horas: acompanhando o fim, as do alto saem da tela.
        return noFim && total - ancora > maximo ? total - montadas : ancora
    }

    /// O próximo pedaço para cima, com a rolagem parada.
    public static func completar(_ corte: Int, total: Int, pertoDoTopo: Bool) -> Int {
        total - corte < montadas || pertoDoTopo ? max(0, corte - pedaco) : corte
    }
}

/// A rolagem da conversa num instante: o topo do que se vê, a altura de tudo e a da parte à vista.
public struct MedidaDaRolagem: Sendable, Equatable {
    public var topo: Double, altura: Double, janela: Double
    public init(topo: Double, altura: Double, janela: Double) { self.topo = topo; self.altura = altura; self.janela = janela }
    public var ateOFim: Double { altura - topo - janela }
}

/// Quando a conversa acompanha o fim. Só a sua mão a solta, subindo: uma mensagem que chega com a rolagem no
/// embalo também afasta o fim, e o SwiftUI às vezes joga a tela para cima ao trocar de lista. Tomar isso por
/// "subiu" deixava a tela parada enquanto a conversa crescia.
public enum FimDaConversa {
    public enum Passo: Sendable { case nada, prende, solta, desce }
    /// Até aqui ainda é o fim, e quanto é preciso subir para soltar.
    static let folga = 48.0, subida = 24.0

    /// `mao`: a rolagem é sua (trackpad, roda, barra ou tecla). `subiu` soma o que você já subiu desde o fim.
    public static func decidir(antes: MedidaDaRolagem, agora: MedidaDaRolagem, noFim: Bool, mao: Bool, subiu: inout Double) -> Passo {
        guard noFim else {
            // Sem a sua mão é a busca indo a um achado: chegar perto do fim não é acompanhar.
            guard mao, agora.ateOFim < folga else { return .nada }
            subiu = 0
            return .prende
        }
        guard mao else {
            subiu = 0
            return agora.ateOFim > 1 ? .desce : .nada
        }
        // Durante a rolagem quem manda é você; se a conversa cresceu nesse meio, `aoParar` leva ao fim.
        guard antes.altura == agora.altura, antes.janela == agora.janela else {
            // Cresceu com a tela esticada além do fim: a volta do elástico não é subida.
            if antes.ateOFim < 0 { subiu = antes.ateOFim }
            return .nada
        }
        if agora.ateOFim <= 0 { subiu = 0 } else { subiu = max(min(subiu, 0), subiu + antes.topo - agora.topo) }
        return agora.ateOFim >= folga && subiu >= subida ? .solta : .nada
    }

    /// A rolagem parou: ainda acompanhando e longe do fim, foi a conversa que cresceu.
    public static func aoParar(_ agora: MedidaDaRolagem, noFim: Bool) -> Passo {
        noFim ? agora.ateOFim >= folga ? .desce : .nada : agora.ateOFim < folga ? .prende : .nada
    }
}

/// A janela da conversa que a tela tem na mão, e como cada resposta do núcleo entra nela.
public struct JanelaDaConversa: Sendable, Equatable {
    public var fonte = ""
    public var seq = 0
    public var inicio = 0
    public var itens: [ItemDaConversa] = []
    public var cwd = ""
    /// nil: ainda não se sabe; false: a conversa só começa na primeira mensagem.
    public var disponivel: Bool?
    public var motivo: String?

    public init() {}

    /// Aplica a resposta de "o que mudou". Buraco no meio (perdeu um pedaço) zera a fonte: a próxima
    /// pergunta pede tudo de novo.
    public mutating func aplicar(_ p: PaginaDaConversa) {
        guard p.disponivel else {
            self = JanelaDaConversa()
            disponivel = false
            motivo = p.motivo
            cwd = p.cwd
            return
        }
        if p.reset || p.fonte != fonte {
            fonte = p.fonte
            seq = p.seq
            inicio = p.inicio
            itens = p.itens
            cwd = p.cwd
            disponivel = true
            motivo = nil
            return
        }
        // As novas chegam em ordem, várias de uma vez: buraco é só a que não encosta na anterior.
        var fim = inicio + itens.count
        let falta = p.itens.contains { item in
            if item.n == fim { fim += 1 }
            return item.n > fim
        }
        if falta {
            fonte = ""
            seq = 0
            return
        }
        seq = p.seq
        cwd = p.cwd
        itens = JanelaDaConversa.juntar(itens, inicio: inicio, novos: p.itens)
    }

    /// As mensagens anteriores (rolar para cima) entram na frente.
    public mutating func aplicarAnteriores(_ p: PaginaDaConversa) {
        guard p.fonte == fonte else {
            fonte = ""
            seq = 0
            return
        }
        inicio = p.inicio
        itens = p.itens + itens
    }

    static func juntar(_ atuais: [ItemDaConversa], inicio: Int, novos: [ItemDaConversa]) -> [ItemDaConversa] {
        guard !novos.isEmpty else { return atuais }
        var lista = atuais
        for item in novos {
            let i = item.n - inicio
            if i < 0 { continue }  // antes da janela: aparece quando rolar para cima
            if i < lista.count { lista[i] = item } else if i == lista.count { lista.append(item) }
        }
        return lista
    }
}

/// Um bloco da tela: uma mensagem, ou um grupo de ferramentas (e pensamentos) seguidos.
public enum BlocoDaConversa: Identifiable, Equatable, Sendable {
    case item(ItemDaConversa)
    case ferramentas(chave: String, itens: [ItemDaConversa])

    public var id: String {
        switch self {
        case .item(let i): i.id
        case .ferramentas(let chave, _): "g:" + chave
        }
    }

    /// O primeiro item do bloco: o grupo muda de id quando ganha uma ferramenta antes, o item não.
    public var primeiro: String {
        switch self {
        case .item(let i): i.id
        case .ferramentas(let chave, _): chave
        }
    }

    public func tem(_ item: String) -> Bool {
        switch self {
        case .item(let i): i.id == item
        case .ferramentas(_, let itens): itens.contains { $0.id == item }
        }
    }

    public static func agrupar(_ itens: [ItemDaConversa]) -> [BlocoDaConversa] {
        var blocos: [BlocoDaConversa] = []
        var grupo: [ItemDaConversa] = []
        func fechar() {
            guard let primeiro = grupo.first else { return }
            // Pensamento sozinho entre duas mensagens não é grupo de ferramentas.
            if grupo.allSatisfy({ $0.tipo == "pensamento" }) { blocos += grupo.map { .item($0) } } else {
                blocos.append(.ferramentas(chave: primeiro.id, itens: grupo))
            }
            grupo = []
        }
        for item in itens {
            if item.tipo == "ferramenta" || item.tipo == "pensamento" { grupo.append(item) } else {
                fechar()
                blocos.append(.item(item))
            }
        }
        fechar()
        return blocos
    }

    private static let nomes: [String: (String, String)] = [
        "comando": ("comando", "comandos"), "leitura": ("leitura", "leituras"), "edicao": ("edição", "edições"),
        "busca": ("busca", "buscas"), "web": ("pesquisa na web", "pesquisas na web"), "mcp": ("ferramenta MCP", "ferramentas MCP"),
        "agente": ("subagente", "subagentes"), "skill": ("skill", "skills"), "imagem": ("imagem", "imagens"),
        "pergunta": ("pergunta", "perguntas"), "plano": ("plano", "planos"), "outra": ("outra", "outras"),
    ]

    /// "3 comandos · 2 leituras · 1 edição" de um grupo (na ordem de quantidade; empate, a de chegada).
    public static func resumir(_ itens: [ItemDaConversa]) -> String {
        var ordem: [String] = []
        var conta: [String: Int] = [:]
        for item in itens where item.tipo == "ferramenta" {
            let chave = item.categoria ?? "outra"
            if conta[chave] == nil { ordem.append(chave) }
            conta[chave, default: 0] += 1
        }
        return ordem.enumerated().sorted { (conta[$0.element]!, -$0.offset) > (conta[$1.element]!, -$1.offset) }.map { _, chave in
            let n = conta[chave]!, nome = nomes[chave] ?? (chave, chave)
            return "\(n) \(n == 1 ? nome.0 : nome.1)"
        }.joined(separator: " · ")
    }
}

// MARK: - Diff

public struct LinhaDoDiff: Sendable, Equatable {
    public enum Tipo: Sendable { case tirada, posta, igual }
    public var tipo: Tipo
    public var texto: String

    public init(_ tipo: Tipo, _ texto: String) {
        self.tipo = tipo
        self.texto = texto
    }

    /// Diff por linha entre o antes e o depois de uma edição (LCS). Trecho grande demais sai inteiro
    /// como tirado e posto, para não travar a tela.
    public static func entre(_ antes: String, _ depois: String) -> [LinhaDoDiff] {
        let a = antes.isEmpty ? [] : antes.components(separatedBy: "\n")
        let b = depois.isEmpty ? [] : depois.components(separatedBy: "\n")
        if a.count * b.count > 160_000 { return a.map { .init(.tirada, $0) } + b.map { .init(.posta, $0) } }
        var tabela = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                tabela[i][j] = a[i] == b[j] ? tabela[i + 1][j + 1] + 1 : max(tabela[i + 1][j], tabela[i][j + 1])
            }
        }
        var linhas: [LinhaDoDiff] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                linhas.append(.init(.igual, a[i]))
                i += 1
                j += 1
            } else if i < a.count, j >= b.count || tabela[i + 1][j] >= tabela[i][j + 1] {
                linhas.append(.init(.tirada, a[i]))  // o que saiu vem antes do que entrou, como no git
                i += 1
            } else {
                linhas.append(.init(.posta, b[j]))
                j += 1
            }
        }
        return linhas
    }

    /// Linhas de um patch (apply_patch do Codex, diff unificado), sem o sinal na frente.
    public static func doPatch(_ patch: String) -> [LinhaDoDiff] {
        patch.components(separatedBy: "\n").map { linha in
            if linha.hasPrefix("+"), !linha.hasPrefix("+++") { return .init(.posta, String(linha.dropFirst())) }
            if linha.hasPrefix("-"), !linha.hasPrefix("---") { return .init(.tirada, String(linha.dropFirst())) }
            return .init(.igual, linha.hasPrefix(" ") ? String(linha.dropFirst()) : linha)
        }
    }

    /// O diff de um item de edição (nil: o item não é uma edição).
    public static func doItem(_ item: ItemDaConversa) -> [LinhaDoDiff]? {
        if let trechos = item.diff, !trechos.isEmpty {
            return Array(trechos.map { entre($0.antes, $0.depois) }.joined(separator: [.init(.igual, "⋯")]))
        }
        return item.patch.map(doPatch)
    }
}

/// Caminhos citados na conversa.
public enum CaminhoDaConversa {
    /// Caminho local num link do Markdown (nem http, nem âncora, nem data:).
    public static func local(_ ref: String) -> Bool {
        guard !ref.isEmpty, !ref.hasPrefix("#") else { return false }
        let baixo = ref.lowercased()
        return !["http:", "https:", "mailto:", "data:", "blob:", "javascript:", "vbscript:"].contains { baixo.hasPrefix($0) }
    }

    /// Caminho absoluto a partir da pasta da sessão. O `~` fica: o núcleo entende.
    public static func resolver(_ ref: String, pasta: String) -> String {
        var p = ref.hasPrefix("file://") ? String(ref.dropFirst(7)) : ref
        p = p.removingPercentEncoding ?? p
        if p.hasPrefix("~") { return p }
        if !p.hasPrefix("/"), !pasta.isEmpty { p = (pasta.hasSuffix("/") ? String(pasta.dropLast()) : pasta) + "/" + p }
        var partes: [Substring] = []
        for parte in p.split(separator: "/") {
            if parte == ".." { _ = partes.popLast() } else if parte != "." { partes.append(parte) }
        }
        return "/" + partes.joined(separator: "/")
    }
}

extension Nucleo {
    /// Sem `fonte`, as últimas; com `fonte` e `apos`, só o que mudou; com `antes`, as anteriores a esse item.
    public func conversa(_ id: String, fonte: String = "", apos: Int? = nil, antes: Int? = nil, limite: Int? = nil) async throws -> PaginaDaConversa {
        var partes = URLComponents()
        var itens: [URLQueryItem] = []
        if !fonte.isEmpty { itens.append(.init(name: "fonte", value: fonte)) }
        if let apos { itens.append(.init(name: "apos", value: String(apos))) }
        if let antes { itens.append(.init(name: "antes", value: String(antes))) }
        if let limite { itens.append(.init(name: "limite", value: String(limite))) }
        partes.queryItems = itens
        return try await get("/sessions/\(Nucleo.codificar(id))/conversa/itens?\(partes.percentEncodedQuery ?? "")")
    }

    /// O endereço da imagem; `versao` muda quando o item muda (o arquivo foi gravado de novo).
    public func imagem(_ i: ImagemDaConversa, fonte: String, versao: Int? = nil) -> URL? {
        if let ref = i.ref { return endereco("/conversa/imagem", query: ["fonte": fonte, "ref": ref]) }
        var q = ["caminho": i.arquivo ?? ""]
        if let versao { q["v"] = String(versao) }
        return endereco("/conversa/arquivo", query: q)
    }
}
