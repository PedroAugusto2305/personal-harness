import Foundation

/// O roadmap de um projeto (`Roadmap`, a nota "Roadmap de <Projeto>" na pasta dele).
public struct Roadmap: Codable, Sendable, Equatable {
    public struct Secao: Codable, Sendable, Equatable, Identifiable {
        /// `anotacoes`, `documentacao`, `proximos` ou `ideias`.
        public var chave: String
        public var titulo: String
        public var dica: String
        public var texto: String
        public var id: String { chave }

        /// Sem o emoji da nota: na tela o símbolo é do sistema.
        public var nome: String { titulo.replacing(/^[^\p{L}]+/, with: "") }
        public var simbolo: String {
            ["anotacoes": "note.text", "documentacao": "books.vertical", "proximos": "signpost.right", "ideias": "lightbulb"][chave] ?? "doc.text"
        }
        public var convite: String { dica.prefix(1).uppercased() + dica.dropFirst() + "." }
    }
    public var projeto: String
    /// O caminho da nota, relativo ao cofre.
    public var caminho: String
    public var existe: Bool
    public var atualizado: String
    public var secoes: [Secao]

    public var preenchidas: Int { secoes.count { !$0.texto.isEmpty } }
}

/// Um papel da tela Projetos (gerente, arquiteto) e o agente que o faz ("" = nenhum).
public struct PapelNoProjeto: Codable, Sendable, Equatable, Identifiable {
    public var papel: String
    public var nome: String
    public var faz: String
    public var agente: String
    public var id: String { papel }
}

public struct NovoProjeto: Sendable, Equatable {
    /// Onde o código mora: só no Brain, um repositório novo ou uma pasta que já existe.
    public enum Codigo: String, Sendable, CaseIterable { case nenhum, criar, pasta }
    public var nome = ""
    public var objetivo = ""
    public var estagio = "ideia"
    public var codigo = Codigo.nenhum
    public var pasta = ""

    public init() {}
    private func aparado(_ t: String) -> String { t.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var pronto: Bool { !aparado(nome).isEmpty && (codigo != .pasta || !aparado(pasta).isEmpty) }
    /// A pasta do repositório novo, como o núcleo a cria.
    public var nomeDaPasta: String {
        let s = Kanban.dobrar(nome).lowercased().replacing(/[^a-z0-9]+/, with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return s.isEmpty ? "nome-do-projeto" : s
    }
    var corpo: [String: Any] { ["nome": aparado(nome), "objetivo": aparado(objetivo), "estagio": estagio, "codigo": codigo.rawValue, "pasta": aparado(pasta)] }
}

public enum Projetos {
    public struct Grupo: Sendable, Equatable, Identifiable {
        public var chave: String
        public var rotulo: String
        public var projetos: [ProjetoDoQuadro]
        public var id: String { chave }
    }

    /// O que está em obra primeiro; a ordem dos estágios nesta lista não é a do quadro.
    private static let ordem = ["construindo", "planejando", "ideia", "em-producao", "pausado", ""]
    public static let cores = ["construindo": "run", "planejando": "wait", "ideia": "fnt", "em-producao": "acc"]
    public static func cor(_ estagio: String) -> String { cores[estagio] ?? "line2" }
    public static func rotulo(_ estagio: String) -> String { ProjetoDoQuadro.estagios.first { $0.chave == estagio }?.rotulo ?? "Sem estágio" }

    /// Os projetos por estágio, com a busca por nome e objetivo. Estágio desconhecido conta como nenhum.
    public static func grupos(_ projetos: [ProjetoDoQuadro], busca: String) -> [Grupo] {
        let q = Kanban.dobrar(busca.trimmingCharacters(in: .whitespaces))
        let achados = projetos.filter { q.isEmpty || Kanban.dobrar("\($0.name) \($0.objetivo ?? "")").contains(q) }
        let por = Dictionary(grouping: achados) { ordem.contains($0.stage) ? $0.stage : "" }
        return ordem.compactMap { e in por[e].map { Grupo(chave: e, rotulo: rotulo(e), projetos: $0) } }
    }

    /// O projeto a abrir: o último escolhido, senão o primeiro em construção.
    public static func aAbrir(_ projetos: [ProjetoDoQuadro], ultimo: String?) -> String? {
        projetos.first { $0.name == ultimo }?.name ?? (projetos.first { $0.stage == "construindo" } ?? projetos.first)?.name
    }
}

extension Nucleo {
    private func doProjeto(_ nome: String) -> String { "/projetos/\(Nucleo.codificar(nome))" }

    /// Os projetos do Brain com o objetivo e o estado do roadmap.
    public func projetosComRoadmap() async throws -> [ProjetoDoQuadro] { try await get("/projetos") }
    public func roadmap(_ projeto: String) async throws -> Roadmap { try await get(doProjeto(projeto) + "/roadmap") }
    public func criarRoadmap(_ projeto: String) async throws -> Roadmap { try await enviar("POST", doProjeto(projeto) + "/roadmap") }
    public func gravarSecao(_ projeto: String, _ chave: String, _ texto: String) async throws -> Roadmap {
        try await enviar("PUT", doProjeto(projeto) + "/roadmap/\(chave)", json: ["texto": texto])
    }
    public func papeisDosProjetos() async throws -> [PapelNoProjeto] { try await get("/projetos/agentes") }
    public func escolherPapel(_ papel: String, agente: String) async throws { try await enviar("PUT", "/ajustes", json: ["projetos_agentes": [papel: agente]]) }
    /// O pedido do papel e a pasta em que o agente abre.
    public func pedidoDoPapel(_ projeto: String, _ papel: String) async throws -> (texto: String, pasta: String) {
        struct R: Decodable { var texto: String; var pasta: String }
        let r: R = try await get(doProjeto(projeto) + "/pedido?papel=\(papel)")
        return (r.texto, r.pasta)
    }
    /// O nome do projeto criado.
    public func criarProjeto(_ novo: NovoProjeto) async throws -> String {
        struct R: Decodable { var projeto: String }
        return try await enviar("POST", "/projetos", json: novo.corpo, como: R.self).projeto
    }
    public func pastaDeProjetos() async throws -> String {
        struct R: Decodable { var projetos: String }
        return try await get("/pastas", como: R.self).projetos
    }
}
