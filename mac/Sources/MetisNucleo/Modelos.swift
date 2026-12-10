import Foundation

/// Uma sessão de terminal do núcleo (`GET /sessions`). Só os campos que a prova usa; o
/// resto do JSON é ignorado, então a API pode crescer sem quebrar o app (regra 4.2 do plano).
public struct Sessao: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var title: String
    public var kind: String
    public var status: String
    public var cwd: String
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
