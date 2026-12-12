import Foundation

// O que a tela de Terminais usa do núcleo (F2): worktrees, histórico de conversas, tema do terminal
// e as rotas das sessões. Portado à mão de `app/src/types.ts` e `lib/core.ts`, como na F1.

/// Uma worktree de um projeto (`Worktree`), com as mudanças e o quanto está à frente ou atrás.
public struct Worktree: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var path: String
    public var head: String?
    public var branch: String?
    public var detached: Bool?
    public var main: Bool?
    public var changes: Int?
    public var ahead: Int?
    public var behind: Int?
    public var missing: Bool?
    public var id: String { path }

    public init(path: String, branch: String? = nil, main: Bool = false) {
        self.path = path
        self.branch = branch
        self.main = main
    }

    /// O nome da worktree: o branch, ou o fim da pasta (`worktreeLabel`).
    public var rotulo: String { branch ?? URL(fileURLWithPath: path).lastPathComponent }
}

/// Uma conversa do Claude ou do Codex no disco (`HistoryItem`), para retomar.
public struct ItemDoHistorico: Codable, Sendable, Equatable, Identifiable {
    public var cli: String
    public var id: String
    public var cwd: String
    public var titulo: String
    public var primeiro: String
    public var conta: String
    public var conta_id: String?
    public var inicio: String?
    public var atualizado: Double
    public var tamanho: Int?
}

/// O tema do terminal (`TerminalTheme`): o nome e as cores com as chaves do xterm.js.
public struct TemaDoTerminal: Codable, Sendable, Equatable {
    public var nome: String
    public var cores: [String: String]

    public init(nome: String, cores: [String: String]) {
        self.nome = nome
        self.cores = cores
    }

    /// As 16 cores ANSI na ordem do terminal (as que faltam ficam com as do tema da janela).
    public static let chavesANSI = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white",
                                    "brightBlack", "brightRed", "brightGreen", "brightYellow",
                                    "brightBlue", "brightMagenta", "brightCyan", "brightWhite"]

    public func ansi(base: [String]) -> [String] {
        TemaDoTerminal.chavesANSI.enumerated().map { i, chave in cores[chave] ?? base[i] }
    }
}

/// `GET /ghostty`: a configuração do Ghostty do Mac e os temas que dá para escolher.
public struct InfoGhostty: Codable, Sendable, Equatable {
    public struct Config: Codable, Sendable, Equatable {
        public var arquivo: String
        public var tema: String?
        public var cores_proprias: Bool?
    }
    public struct Item: Codable, Sendable, Equatable, Identifiable {
        public var nome: String
        public var origem: String
        public var id: String { nome }
    }
    public var config: Config?
    public var temas: [Item]
}

/// Onde uma pasta mora: o projeto e a worktree que a contém (`placeOf`).
public struct Lugar: Equatable, Sendable {
    public var projeto: Projeto
    public var worktree: Worktree

    public init(projeto: Projeto, worktree: Worktree) {
        self.projeto = projeto
        self.worktree = worktree
    }

    /// A worktree que contém a pasta (a mais funda, se uma estiver dentro da outra).
    public static func de(_ pasta: String, projetos: [Projeto], worktrees: [String: [Worktree]]) -> Lugar? {
        var melhor: Lugar?
        for projeto in projetos {
            for worktree in worktrees[projeto.id] ?? [] {
                let raiz = worktree.path.hasSuffix("/") ? String(worktree.path.dropLast()) : worktree.path
                if pasta == raiz || pasta.hasPrefix(raiz + "/") {
                    if melhor == nil || raiz.count > melhor!.worktree.path.count { melhor = Lugar(projeto: projeto, worktree: worktree) }
                }
            }
        }
        return melhor
    }
}

/// As abas na ordem em que tiveram o foco, mais recente primeiro (⌘J), no máximo 40.
public enum Recentes {
    public static func tocar(_ lista: [String], _ chave: String, maximo: Int = 40) -> [String] {
        if lista.first == chave { return lista }
        return Array(([chave] + lista.filter { $0 != chave }).prefix(maximo))
    }
}

extension Nucleo {
    public func worktrees(projeto: String) async throws -> [Worktree] {
        try await get("/projects/\(Nucleo.codificar(projeto))/worktrees")
    }

    public func historico(busca: String = "", pasta: String = "", limite: Int = 80) async throws -> [ItemDoHistorico] {
        var partes = URLComponents()
        partes.queryItems = [URLQueryItem(name: "q", value: busca), URLQueryItem(name: "cwd", value: pasta),
                             URLQueryItem(name: "limit", value: String(limite))]
        return try await get("/historico?\(partes.percentEncodedQuery ?? "")")
    }

    /// Acorda o agente hibernado (SIGCONT).
    public func acordar(_ id: String) async throws { try await enviar("POST", "/sessions/\(Nucleo.codificar(id))/acordar") }

    public func renomear(_ id: String, titulo: String) async throws {
        try await enviar("PATCH", "/sessions/\(Nucleo.codificar(id))", json: ["titulo": titulo])
    }

    /// O agente saiu: sessão nova na mesma pasta e conta (com `continuar`, retomando a conversa).
    public func reiniciarSessao(_ id: String, continuar: Bool) async throws -> Sessao {
        try await enviar("POST", "/sessions/\(Nucleo.codificar(id))/reiniciar", json: ["continuar": continuar])
    }

    public func ghostty() async throws -> InfoGhostty { try await get("/ghostty") }

    public func temaDoGhostty(_ nome: String) async throws -> TemaDoTerminal {
        var partes = URLComponents()
        partes.queryItems = [URLQueryItem(name: "nome", value: nome)]
        return try await get("/ghostty/tema?\(partes.percentEncodedQuery ?? "")")
    }

    /// Grava o tema do terminal no núcleo (nil: volta às cores do tema da janela). A MÊTIS atual segue.
    public func gravarTemaDoTerminal(_ tema: TemaDoTerminal?) async throws {
        let valor: Any = tema.map { ["nome": $0.nome, "cores": $0.cores] as [String: Any] } ?? NSNull()
        try await enviar("PUT", "/ajustes", json: ["tema_terminal": valor])
    }

    static func codificar(_ parte: String) -> String {
        parte.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? parte
    }
}
