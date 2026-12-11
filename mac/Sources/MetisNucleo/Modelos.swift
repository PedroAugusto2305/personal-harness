import Foundation

/// Uma sessão de terminal do núcleo (`Session` do `types.ts`, `GET /sessions` e o `hello`). Só os
/// campos que o app usa; o resto do JSON é ignorado, então a API pode crescer sem quebrar o app
/// (regra 4.2 do plano). O que veio depois da v0.9 é opcional: o app funciona com núcleo mais velho.
public struct Sessao: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var title: String
    /// `claude`, `codex` ou `shell`.
    public var kind: String
    /// `starting`, `running`, `working`, `waiting` ou `exited`.
    public var status: String
    public var cwd: String
    public var agent: String?
    public var created_at: Double?
    public var status_desde: Double?
    /// `pergunta` (Notification) ou `terminou` (Stop).
    public var atencao: String?
    public var hibernando: Bool?

    public init(id: String, title: String, kind: String, status: String, cwd: String, agent: String? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.status = status
        self.cwd = cwd
        self.agent = agent
    }

    public var viva: Bool { status != "exited" }
}

/// Ajustes → Recursos (`GET /recursos`): memória e CPU do núcleo e de cada terminal.
public struct Recursos: Codable, Sendable, Equatable {
    public struct Nucleo: Codable, Sendable, Equatable {
        public var mb: Double
        public var cpu: Double
        public var com_sessoes_mb: Double
    }
    public struct SessaoUso: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var kind: String
        public var status: String
        public var cwd: String
        public var mb: Double
        public var cpu: Double
        public var processos: Int
        public var comandos: [String]
    }
    public struct Modelo: Codable, Sendable, Equatable {
        public var model: String
        public var state: String
        public var disk_mb: Double?
        public var error: String?
    }
    public struct Acordado: Codable, Sendable, Equatable {
        public var modo: String
        public var ativo: Bool
    }
    public var nucleo: Nucleo
    public var sessoes: [SessaoUso]
    public var janelas: Int
    public var modelo: Modelo
    public var acordado: Acordado
}

/// Pedido de sessão nova (`POST /sessions`), no mesmo formato do `NewSession` do núcleo.
public struct NovaSessao: Codable, Sendable {
    public var kind: String
    public var cwd: String?
    public var cols: Int
    public var rows: Int
    public var title: String?

    public init(kind: String, cwd: String?, cols: Int = 120, rows: Int = 32, title: String? = nil) {
        self.kind = kind
        self.cwd = cwd
        self.cols = cols
        self.rows = rows
        self.title = title
    }
}
