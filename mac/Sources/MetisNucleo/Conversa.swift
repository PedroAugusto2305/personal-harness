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

/// Onde a conversa se divide na tela: o que veio antes é montado só quando rola para lá; o fim, inteiro.
/// Uma lista toda preguiçosa estima as alturas, e presa ao fim ela pula para um lugar sem nada desenhado.
public enum CorteDaConversa {
    static let inteiros = 24, passo = 12

    /// Lendo mais acima (`noFim` falso), o corte fica no mesmo bloco, para nada pular debaixo dos olhos.
    public static func novo(_ ids: [String], noFim: Bool, ancora: String?) -> Int {
        if !noFim, let ancora, let i = ids.firstIndex(of: ancora) { return i }
        return max(0, (ids.count - inteiros) / passo * passo)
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
        if p.itens.contains(where: { $0.n - inicio > itens.count }) {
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
