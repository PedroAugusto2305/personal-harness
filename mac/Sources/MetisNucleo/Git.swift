import Foundation

// O painel da worktree (etapa 7c): o git, o GitHub e o lugar da pasta no Brain. Portado de `types.ts`,
// `lib/core.ts` e das regras do `GitPanel.tsx`.

public struct ArquivoDoGit: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var x: String
    public var y: String
    public var staged: Bool
    public var unstaged: Bool
    public var untracked: Bool
    public var conflict: Bool
    public var id: String { path }

    public var nome: String { path.split(separator: "/").last.map(String.init) ?? path }
    public var pasta: String { path.split(separator: "/").dropLast().joined(separator: "/") }

    /// A letra e a cor (token do tema) do estado, no estilo do VS Code.
    public func marca(marcado: Bool) -> (letra: String, cor: String) {
        if conflict { return ("!", "err") }
        if untracked { return ("U", "run") }
        let codigo = marcado ? x : y
        return (codigo, ArquivoMudado.cores[codigo] ?? "mut")
    }
}

public struct EstadoDoGit: Codable, Sendable, Equatable {
    public struct UltimoCommit: Codable, Sendable, Equatable {
        public var sha: String
        public var assunto: String
        public var subiu: Bool
    }
    public var branch: String?
    public var upstream: String?
    public var ahead: Int
    public var behind: Int
    public var files: [ArquivoDoGit]
    /// `merge`, `rebase`, `cherry-pick` ou `revert`, parado no meio.
    public var operacao: String?
    public var ultimo_commit: UltimoCommit?

    public var conflitos: [ArquivoDoGit] { files.filter(\.conflict) }
    public var marcados: [ArquivoDoGit] { files.filter { $0.staged && !$0.conflict } }
    public var soltos: [ArquivoDoGit] { files.filter { $0.unstaged && !$0.conflict } }

    /// O botão do branch: muda com o estado. `parado`: não há o que fazer.
    public var sincronia: (rotulo: String, ajuda: String, parado: Bool) {
        if upstream == nil { return ("Publicar branch", "Sobe o branch e passa a seguir o origin", false) }
        if ahead > 0, behind > 0 { return ("Sincronizar ↓\(behind) ↑\(ahead)", "Puxa o remoto com rebase, guardando o que não foi commitado, e sobe os seus commits", false) }
        if ahead > 0 { return ("Subir ↑\(ahead)", "git push", false) }
        if behind > 0 { return ("Puxar ↓\(behind)", "git pull --rebase", false) }
        return ("Em dia", "Nada para subir nem puxar", true)
    }

    public var nomeDaOperacao: String { operacao.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "" }

    /// O pedido ao agente para resolver os conflitos da operação em andamento.
    public var pedidoDosConflitos: String {
        let op = operacao ?? "merge"
        return """
        Há um \(op) em andamento nesta worktree com conflitos em: \(conflitos.map(\.path).joined(separator: ", ")).
        Resolva cada conflito mantendo a intenção dos dois lados, rode os testes que houver, marque os arquivos (git add) e continue o \(op) (git \(op == "merge" ? "commit --no-edit" : "\(op) --continue")).
        Se a escolha entre os lados não for óbvia, me pergunte antes.
        """
    }
}

public struct RefsDoGit: Codable, Sendable, Equatable {
    public var branches: [String]
    public var remotos: [String]
    public var tags: [String]
    public var padrao: String
    public var atual: String?
    public var todas: [String] { branches + remotos + tags }
}

public struct ArquivoMudado: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var status: String
    public var id: String { path }
    static let cores = ["M": "wait", "A": "run", "D": "err", "R": "acct", "C": "acct", "T": "wait"]
    public var marca: (letra: String, cor: String) {
        let letra = String(status.prefix(1))
        return (letra, Self.cores[letra] ?? "mut")
    }
}

public struct ComparacaoDoGit: Codable, Sendable, Equatable {
    public var ref: String
    public var base: String
    public var files: [ArquivoMudado]
}

/// O que o diff compara: tudo contra o último commit, o marcado, o não marcado ou uma ref.
public enum ModoDoDiff: String, Codable, Sendable, CaseIterable {
    case head, staged, worktree, ref
    public var rotulo: String { ["head": "Tudo", "staged": "Marcado", "worktree": "Não marcado", "ref": "Comparar"][rawValue]! }
}

public struct BlocoDeConflito: Codable, Sendable, Equatable, Identifiable {
    public enum Escolha: String, Sendable, CaseIterable {
        case nosso, deles, ambos, base
        public var rotulo: String { ["nosso": "o nosso", "deles": "o deles", "ambos": "os dois", "base": "a base"][rawValue]! }
    }
    public var indice: Int
    public var nosso: String
    public var deles: String
    public var base: String?
    public var rotulo_nosso: String
    public var rotulo_deles: String
    public var id: Int { indice }
    public var escolhas: [Escolha] { base == nil ? [.nosso, .deles, .ambos] : Escolha.allCases }
}

public struct PullRequest: Codable, Sendable, Equatable {
    public struct Checks: Codable, Sendable, Equatable {
        public var ok: Int
        public var falhou: Int
        public var pendente: Int
    }
    public var numero: Int
    public var titulo: String
    public var url: String
    /// `OPEN`, `MERGED` ou `CLOSED`.
    public var estado: String
    public var rascunho: Bool
    public var base: String
    public var cabeca: String
    public var checks: Checks
    public var revisao: String?
    public var mesclavel: String
    public var conflita: Bool { mesclavel == "CONFLICTING" }
}

public struct EstadoDoGitHub: Codable, Sendable, Equatable {
    public var gh: Bool
    public var repo: String?
    public var pr: PullRequest?
}

/// Uma nota sua numa linha do diff, para o agente.
public struct NotaDeRevisao: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var arquivo: String
    public var linha: Int
    /// A linha é do lado de antes (foi apagada).
    public var antes: Bool
    public var codigo: String
    public var texto: String

    public init(arquivo: String, linha: Int, antes: Bool, codigo: String, texto: String) {
        id = UUID().uuidString
        self.arquivo = arquivo
        self.linha = linha
        self.antes = antes
        self.codigo = String(codigo.trimmingCharacters(in: .whitespaces).prefix(160))
        self.texto = texto
    }

    public func fica(em l: LinhaDoGit) -> Bool { antes ? l.depois == nil && l.antes == linha : l.depois == linha }

    public static func pedido(_ notas: [NotaDeRevisao], branch: String) -> String {
        (["Notas da revisão do diff (\(branch)):"] + notas.map { "- \($0.arquivo):\($0.linha): \($0.texto)" + ($0.codigo.isEmpty ? "" : "\n  linha: \($0.codigo)") }
            + ["Ajuste o código conforme cada nota e me diga o que mudou."]).joined(separator: "\n")
    }
}

/// O grafo do código (graphify) de uma worktree.
public struct GrafoDoCodigo: Codable, Sendable, Equatable {
    public var existe: Bool
    public var atualizado: Double?
    public var nos: Int?
    public var graphify: Bool
}

/// O que ocupa a janela de contexto do Claude (`ContextWindow`).
public struct JanelaDeContexto: Codable, Sendable, Equatable {
    public struct Parte: Codable, Sendable, Equatable, Identifiable {
        public var key: String
        public var label: String
        public var tokens: Int
        public var id: String { key }
    }
    public struct Peso: Codable, Sendable, Equatable {
        public var label: String
        public var tokens: Int
        public var times: Int
    }
    public var available: Bool
    public var reason: String?
    public var used: Int?
    public var size: Int?
    public var pct: Double?
    public var free: Int?
    public var categories: [Parte]?
    public var top: [Peso]?
    public var compacted: Bool?
}

/// Um registro de outro projeto que bate com o momento deste (`BrainHit`).
public struct AchadoDoBrain: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var title: String
    public var tipo: String
    public var projeto: String
    public var status: String
    public var data: String?
    public var resumo: String
    /// Trecho da busca, com `\u{02}`…`\u{03}` em volta das palavras achadas.
    public var snippet: String?
    public var via: [String]?
    public var id: String { path }

    /// O resumo ou o trecho achado, sem as marcas da busca.
    public var trecho: String { String((resumo.isEmpty ? snippet ?? "" : resumo).filter { $0 != "\u{02}" && $0 != "\u{03}" }.prefix(200)) }
    public var simbolo: String { ["decisao": "scalemass", "incidente": "flame", "aprendizado": "lightbulb", "entrega": "shippingbox", "projeto": "scope"][tipo] ?? "doc.text" }
    public var familia: String { ["decisao": "decisões", "aprendizado": "aprendizados", "incidente": "incidentes", "entrega": "entregas"][tipo] ?? tipo }
}

public struct LugarNoBrain: Codable, Sendable, Equatable {
    /// A tarefa como a nota a tem: sem o projeto nem o número, que só o quadro dá.
    public struct Aberta: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var text: String
        public var state: EstadoDaTarefa
        public var titulo: String { Texto.semRotulos(text) }
    }
    public var project: ProjetoDoQuadro?
    public var tasks: [Aberta]?
    public var precedents: [AchadoDoBrain]?

    /// As abertas, na ordem em que interessam: andando, em teste e pendentes.
    public var abertas: [Aberta] {
        let ordem: [EstadoDaTarefa] = [.emAndamento, .emTeste, .pendente]
        return ordem.flatMap { e in (tasks ?? []).filter { $0.state == e } }
    }
}

extension Nucleo {
    private func consulta(_ caminho: String, _ itens: [(String, String)]) -> String {
        caminho + "?" + itens.map { "\($0.0)=\(Nucleo.codificar($0.1))" }.joined(separator: "&")
    }
    /// Rede e hooks de commit demoram: até 3 minutos.
    private func demorado(_ caminho: String, _ json: [String: Any]) async throws -> Data {
        var p = pedido("POST", caminho, corpo: try JSONSerialization.data(withJSONObject: json))
        p.timeoutInterval = 180
        return try await enviar(p)
    }

    public func git(_ pasta: String) async throws -> EstadoDoGit { try await get(consulta("/git/status", [("path", pasta)])) }
    public func diff(_ pasta: String, _ arquivo: String, modo: ModoDoDiff, solto: Bool = false, ref: String = "") async throws -> String {
        String(decoding: try await enviar(pedido("GET", consulta("/git/diff", [("path", pasta), ("file", arquivo), ("mode", modo.rawValue), ("untracked", String(solto)), ("ref", ref)]))), as: UTF8.self)
    }
    public func refs(_ pasta: String) async throws -> RefsDoGit { try await get(consulta("/git/refs", [("path", pasta)])) }
    public func comparar(_ pasta: String, com ref: String) async throws -> ComparacaoDoGit { try await get(consulta("/git/changed", [("path", pasta), ("ref", ref)])) }
    public func marcar(_ pasta: String, _ arquivos: [String], _ marcar: Bool) async throws { try await enviar("POST", marcar ? "/git/stage" : "/git/unstage", json: ["path": pasta, "files": arquivos]) }
    /// Os que foram para a Lixeira (os que o git não seguia).
    public func descartar(_ pasta: String, _ arquivos: [String]) async throws -> [String] {
        struct R: Decodable { var lixeira: [String] }
        return try await enviar("POST", "/git/discard", json: ["path": pasta, "files": arquivos], como: R.self).lixeira
    }
    public func aplicar(_ pasta: String, patch: String, noIndice: Bool, aoContrario: Bool) async throws {
        try await enviar("POST", "/git/apply", json: ["path": pasta, "patch": patch, "cached": noIndice, "reverse": aoContrario])
    }
    public func commit(_ pasta: String, _ mensagem: String, corrigir: Bool) async throws { _ = try await demorado("/git/commit", ["path": pasta, "message": mensagem, "amend": corrigir]) }
    public func buscarRemoto(_ pasta: String) async throws { _ = try await demorado("/git/fetch", ["path": pasta]) }
    /// `nada`, `push`, `pull` ou os dois.
    public func sincronizar(_ pasta: String) async throws -> String {
        struct R: Decodable { var feito: String }
        return try JSONDecoder().decode(R.self, from: try await demorado("/git/sync", ["path": pasta])).feito
    }
    public func forcarSubida(_ pasta: String) async throws { _ = try await demorado("/git/push", ["path": pasta, "force": true]) }
    /// `continuar` ou `abortar` o merge, o rebase…
    public func operacao(_ pasta: String, _ acao: String) async throws { _ = try await demorado("/git/operacao", ["path": pasta, "acao": acao]) }
    public func conflito(_ pasta: String, _ arquivo: String) async throws -> [BlocoDeConflito] {
        struct R: Decodable { var blocos: [BlocoDeConflito] }
        return try await get(consulta("/git/conflito", [("path", pasta), ("file", arquivo)]), como: R.self).blocos
    }
    /// true: não sobrou marcador e o arquivo foi marcado.
    public func resolver(_ pasta: String, _ arquivo: String, _ escolhas: [BlocoDeConflito.Escolha]) async throws -> Bool {
        struct R: Decodable { var resolvido: Bool }
        return try await enviar("POST", "/git/conflito", json: ["path": pasta, "file": arquivo, "escolhas": escolhas.map(\.rawValue)], como: R.self).resolvido
    }
    public func resolver(_ pasta: String, _ arquivo: String, lado: String) async throws { try await enviar("POST", "/git/conflito", json: ["path": pasta, "file": arquivo, "lado": lado]) }
    public func versao(_ pasta: String, _ arquivo: String, ref: String) -> URL? { endereco("/git/blob", query: ["path": pasta, "file": arquivo, "ref": ref]) }

    // GitHub, pelo `gh` já logado
    public func github(_ pasta: String) async throws -> EstadoDoGitHub { try await get(consulta("/github/estado", [("path", pasta)])) }
    public func criarPR(_ pasta: String, titulo: String, corpo: String, base: String, rascunho: Bool) async throws -> PullRequest {
        try JSONDecoder().decode(PullRequest.self, from: try await demorado("/github/pr", ["path": pasta, "titulo": titulo, "corpo": corpo, "base": base, "rascunho": rascunho]))
    }
    public func juntarPR(_ pasta: String, _ numero: Int, metodo: String) async throws { _ = try await demorado("/github/pr/juntar", ["path": pasta, "numero": numero, "metodo": metodo]) }
    public func prPronto(_ pasta: String, _ numero: Int) async throws { _ = try await demorado("/github/pr/pronto", ["path": pasta, "numero": numero]) }
    /// O pedido ao agente com os logs dos checks que falharam.
    public func pedidoDosChecks(_ pasta: String) async throws -> String {
        struct R: Decodable { var pedido: String }
        return try JSONDecoder().decode(R.self, from: try await demorado("/github/checks-falhos/pedido", ["root": pasta])).pedido
    }
    /// Abre um agente que só lê, para revisar o PR.
    public func revisarPR(_ pasta: String, cli: String) async throws -> Sessao { try JSONDecoder().decode(Sessao.self, from: try await demorado("/github/revisao", ["root": pasta, "cli": cli])) }

    public func grafoDoCodigo(_ pasta: String) async throws -> GrafoDoCodigo { try await get(consulta("/codigo/grafo", [("root", pasta)])) }
    public func atualizarGrafo(_ pasta: String) async throws { try await enviar("POST", "/codigo/grafo/atualizar", json: ["root": pasta]) }
    public func abrirNoEditor(_ editor: String, _ pasta: String) async throws { try await enviar("POST", "/sistema/abrir-em", json: ["editor": editor, "path": pasta]) }
    public func contexto(_ sessao: String) async throws -> JanelaDeContexto { try await get("/sessions/\(Nucleo.codificar(sessao))/contexto") }
    public func lugarNoBrain(_ pasta: String) async throws -> LugarNoBrain { try await get(consulta("/brain/place", [("cwd", pasta)])) }
}

/// Achar um arquivo pelo nome no ⌘K: todas as palavras no caminho; o nome que começa com a busca vem antes, depois o que
/// a contém, depois os que só batem pela pasta. Empate: o caminho mais curto.
public enum BuscaDeArquivo {
    public static func achar(_ busca: String, em caminhos: [String], maximo: Int) -> [String] {
        let palavras = busca.lowercased().split(separator: " ").map(String.init)
        guard let primeira = palavras.first else { return [] }
        let achados = caminhos.compactMap { c -> (peso: Int, caminho: String)? in
            let baixo = c.lowercased()
            guard palavras.allSatisfy({ baixo.contains($0) }) else { return nil }
            let nome = baixo.split(separator: "/").last.map(String.init) ?? baixo
            return (nome.hasPrefix(primeira) ? 0 : nome.contains(primeira) ? 1 : 2, c)
        }
        return achados.sorted { ($0.peso, $0.caminho.count, $0.caminho) < ($1.peso, $1.caminho.count, $1.caminho) }.prefix(maximo).map(\.caminho)
    }
}
