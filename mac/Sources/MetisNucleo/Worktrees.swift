import Foundation

/// A coluna dos Terminais (etapa 7e): o workspace novo (⌘N), apagar worktree, fixar, apelidar e colorir, e a lista de projetos.
/// As regras são as de `ProjectDialogs.tsx`, `Sidebar.tsx` e `confirmDelete`, do `App.tsx`.

/// Os branches e commits de onde uma worktree pode sair (`GET /projects/{id}/refs`).
public struct OrigensDeWorktree: Codable, Sendable, Equatable {
    public struct Branch: Codable, Sendable, Equatable, Identifiable {
        public var nome: String
        public var remoto: Bool?
        public var atual: Bool?
        /// A pasta em que ele já está aberto: o git não abre o mesmo branch duas vezes.
        public var em_uso: String?
        public var quando: String?
        public var titulo: String?
        public var id: String { nome }
    }

    public struct Commit: Codable, Sendable, Equatable, Identifiable {
        public var sha: String
        public var curto: String
        public var titulo: String
        public var autor: String?
        public var quando: String?
        public var id: String { sha }
    }

    public var branches: [Branch]
    public var commits: [Commit]

    public init(branches: [Branch] = [], commits: [Commit] = []) { self.branches = branches; self.commits = commits }
}

/// O que o diálogo Novo workspace pede: uma worktree e o que abre nela.
public struct NovoWorkspace: Sendable, Equatable {
    public enum Origem: String, Sendable, CaseIterable {
        case nova, branch, commit
        public var rotulo: String { switch self { case .nova: "Branch novo"; case .branch: "Branch existente"; case .commit: "Commit" } }
    }

    public var projeto = ""
    public var nome = ""
    /// Mudar a origem solta o branch ou o commit escolhido.
    public var origem = Origem.nova { didSet { if origem != oldValue { base = nil } } }
    public var base: String?
    public var copiarEnv = true
    /// `claude`, `codex`, `shell`, `nada` ou o id de um agente da casa.
    public var abrir = "claude"
    public var pedido = ""

    public init(projeto: String = "", abrir: String = "claude") {
        self.projeto = projeto
        self.abrir = abrir
    }

    /// O branch existente empresta o nome dele à pasta; nos outros, o nome vira o branch.
    public var precisaDeNome: Bool { origem != .branch }
    public var pronto: Bool { !projeto.isEmpty && (!precisaDeNome || !aparado(nome).isEmpty) && (origem == .nova || base != nil) }

    /// O nome da pasta e do branch, como o núcleo os escreve (`slugify`).
    public static func pasta(_ nome: String) -> String {
        Kanban.dobrar(nome).lowercased().replacing(/[^a-z0-9]+/, with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// O pedido inicial não vai para um terminal comum nem para uma worktree vazia.
    public func aceitaPedido(_ agentes: [Agente]) -> Bool { cli(agentes).map { $0 != "shell" } ?? false }

    /// A CLI do que abre; nil quando nada abre. Um agente que sumiu dá lugar ao Claude.
    private func cli(_ agentes: [Agente]) -> String? {
        switch abrir {
        case "nada": nil
        case "claude", "codex", "shell": abrir
        default: agentes.first { $0.id == abrir }?.cli ?? "claude"
        }
    }

    public func sessao(em pasta: String, agentes: [Agente]) -> NovaSessao? {
        guard let cli = cli(agentes) else { return nil }
        var nova = NovaSessao(kind: cli, cwd: pasta, agent: agentes.contains { $0.id == abrir } ? abrir : nil)
        if cli != "shell" { nova.prompt = aparado(pedido).nadaSeVazio }
        return nova
    }

    var corpo: [String: Any] { ["name": aparado(nome), "base": base ?? NSNull(), "copy_env": copiarEnv, "modo": origem.rawValue] }

    /// Depois de criar, com "Criar mais" ligado: o projeto e o que abre ficam; o resto recomeça.
    public mutating func recomecar() {
        nome = ""
        pedido = ""
        base = nil
    }
}

/// A resposta de criar: o branch, o que foi copiado e a sessão do script de setup, se o projeto tem um.
public struct WorktreeCriada: Codable, Sendable, Equatable {
    public var path: String
    public var branch: String?
    public var copied: [String]?
    public var setup: String?
    public var setup_erro: String?

    public var recado: String {
        let copiados = copied?.isEmpty == false ? ", com \(Texto.lista(copied!))" : ""
        let script = setup != nil ? "; o script de setup roda num terminal à vista" : setup_erro.map { "; o script de setup não abriu (\($0))" } ?? ""
        return "Workspace \(branch ?? URL(fileURLWithPath: path).lastPathComponent) criado\(copiados)\(script)."
    }
}

public struct WorktreeApagada: Codable, Sendable, Equatable {
    public var branch: String?
    public var branch_deleted: Bool?
    /// Por que o branch ficou (tem commits que não foram para lugar nenhum).
    public var branch_kept: String?

    public var recado: String {
        guard let branch else { return "Worktree apagada." }
        if branch_kept != nil { return "Worktree apagada. O branch \(branch) ficou guardado: tem commits que não foram juntados." }
        return branch_deleted == true ? "Worktree apagada, com o branch \(branch)." : "Worktree apagada."
    }
}

/// Por que o núcleo não apagou (409), e o que o segundo clique faz.
public enum RecusaDeApagar: Sendable, Equatable {
    case terminais(String), arquivamento(String), mudancas(String)

    public init(_ detalhe: String) {
        self = detalhe.contains("terminais") ? .terminais(detalhe) : detalhe.contains("arquivamento") ? .arquivamento(detalhe) : .mudancas(detalhe)
    }

    public var texto: String {
        func frase(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
        return switch self {
        case .terminais(let d): frase(d) + "."
        case .arquivamento(let d): frase(d) + ". Apagando mesmo assim, a worktree sai mesmo com o script falhando."
        case .mudancas(let d): frase(d) + ". Apagando mesmo assim, essas mudanças se perdem."
        }
    }

    /// Terminal aberto se fecha antes; só os outros dois passam por cima.
    public var forca: Bool { if case .terminais = self { false } else { true } }
}

/// Um repositório do Mac que ainda não é projeto (`GET /projects/sugestoes`).
public struct RepositorioAchado: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var name: String
    public var atualizado: Double?
    public var id: String { path }
}

public struct ScriptsDaWorktree: Codable, Sendable, Equatable {
    public var setup: String
    public var arquivar: String
    public init(setup: String = "", arquivar: String = "") { self.setup = setup; self.arquivar = arquivar }
}

public enum Worktrees {
    /// As cores de projeto da tela atual, na ordem.
    public static let cores = ["#82a0ff", "#8be9fd", "#50fa7b", "#f1fa8c", "#ffb86c", "#ff79c6", "#bd93f9", "#ff5555", "#a9aec9"]
    /// O canvas do Obsidian guarda a cor pelo número.
    static let doObsidian = ["1": "#ff5555", "2": "#ffb86c", "3": "#f1fa8c", "4": "#50fa7b", "5": "#8be9fd", "6": "#bd93f9"]
    /// A cor de quem não escolheu uma, pela posição na lista.
    static let porPosicao = ["#82a0ff", "#8be9fd", "#ff79c6", "#bd93f9", "#ffb86c", "#a9aec9"]
    public static let limiteDoApelido = 60

    public static func cor(_ projeto: String, posicao: Int, barra: BarraLateral) -> String {
        if let escolhida = barra.cores[projeto] {
            if Tema.rgb(escolhida) != nil { return escolhida }
            if let cor = doObsidian[escolhida] { return cor }
        }
        return porPosicao[max(0, posicao) % porPosicao.count]
    }

    /// A pasta que um clone cria: o fim do endereço, sem o `.git`.
    public static func pastaDoClone(_ url: String) -> String {
        let fim = aparado(url).trimmingCharacters(in: CharacterSet(charactersIn: "/")).split(whereSeparator: { "/:".contains($0) }).last.map(String.init) ?? ""
        return fim.hasSuffix(".git") ? String(fim.dropLast(4)) : fim
    }

    /// Por nome ou caminho, sem ligar para acento nem maiúscula.
    public static func filtrar(_ lista: [RepositorioAchado], _ texto: String) -> [RepositorioAchado] {
        let palavras = Kanban.dobrar(texto).lowercased().split(separator: " ")
        return lista.filter { r in palavras.allSatisfy { Kanban.dobrar("\(r.name) \(r.path)").lowercased().contains($0) } }
    }
}

private func aparado(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

extension Nucleo {
    private func doProjeto(_ id: String, _ resto: String = "") -> String { "/projects/\(Nucleo.codificar(id))\(resto)" }

    public func origens(_ projeto: String, busca: String = "") async throws -> OrigensDeWorktree { try await get(doProjeto(projeto, "/refs?q=\(Nucleo.codificar(busca))")) }

    /// Num repositório grande o git leva mais que os 15 s de costume para escrever a pasta.
    public func criar(_ w: NovoWorkspace) async throws -> WorktreeCriada {
        var p = pedido("POST", doProjeto(w.projeto, "/worktrees"), corpo: try JSONSerialization.data(withJSONObject: w.corpo))
        p.timeoutInterval = 150
        return try JSONDecoder().decode(WorktreeCriada.self, from: try await enviar(p))
    }

    /// O script de arquivamento do projeto roda antes e pode levar até 2 minutos.
    public func apagarWorktree(_ projeto: String, pasta: String, forcar: Bool) async throws -> WorktreeApagada {
        var p = pedido("DELETE", doProjeto(projeto, "/worktrees?path=\(Nucleo.codificar(pasta))&force=\(forcar)"))
        p.timeoutInterval = 150
        return try JSONDecoder().decode(WorktreeApagada.self, from: try await enviar(p))
    }

    // Um `PATCH /barra` por ação: o núcleo devolve a barra inteira e avisa as duas MÊTIS.
    public func fixar(_ pasta: String, _ fixo: Bool) async throws -> BarraLateral { try await enviar("PATCH", "/barra", json: ["fixar": ["caminho": pasta, "fixo": fixo]]) }
    /// Vazio tira o apelido.
    public func apelidar(_ pasta: String, _ nome: String) async throws -> BarraLateral {
        try await enviar("PATCH", "/barra", json: ["nome": ["caminho": pasta, "nome": String(aparado(nome).prefix(Worktrees.limiteDoApelido))]])
    }
    /// Vazio tira a cor.
    public func colorir(_ projeto: String, _ cor: String) async throws -> BarraLateral { try await enviar("PATCH", "/barra", json: ["cor": ["projeto": projeto, "cor": cor.lowercased()]]) }

    /// Só sai da lista: a pasta fica no disco.
    public func tirarProjeto(_ id: String) async throws { try await enviar("DELETE", doProjeto(id)) }

    public func repositoriosNoMac() async throws -> (achados: [RepositorioAchado], pasta: String) {
        struct R: Decodable { var repositorios: [RepositorioAchado]; var pasta_padrao: String }
        let r = try await get("/projects/sugestoes", como: R.self)
        return (r.repositorios, r.pasta_padrao)
    }

    /// O clone vai pela rede: até 10 minutos.
    public func clonar(_ url: String, em pasta: String) async throws -> Projeto {
        var p = pedido("POST", "/projects/clone", corpo: try JSONSerialization.data(withJSONObject: ["url": aparado(url), "pasta": aparado(pasta)]))
        p.timeoutInterval = 600
        return try JSONDecoder().decode(Projeto.self, from: try await enviar(p))
    }

    public func criarRepositorio(_ nome: String, em pasta: String) async throws -> Projeto { try await enviar("POST", "/projects/criar", json: ["nome": aparado(nome), "pasta": aparado(pasta)]) }

    public func scripts(_ projeto: String) async throws -> ScriptsDaWorktree { try await get(doProjeto(projeto, "/scripts")) }
    public func gravar(_ s: ScriptsDaWorktree, projeto: String) async throws { try await enviar("PUT", doProjeto(projeto, "/scripts"), json: ["setup": s.setup, "arquivar": s.arquivar]) }

    public func pastaDasWorktrees() async throws -> String {
        struct R: Decodable { var worktrees: String }
        return try await get("/pastas", como: R.self).worktrees
    }
}
