import Foundation

/// Onde o núcleo da MÊTIS está no ar: o `runtime.json` que ele grava ao subir
/// (`~/.harness/runtime.json`, ou `$HARNESS_HOME/runtime.json`).
public struct Runtime: Codable, Sendable, Equatable {
    public var url: String
    public var token: String
    public var pid: Int?
    public var version: String?

    public init(url: String, token: String, pid: Int? = nil, version: String? = nil) {
        self.url = url
        self.token = token
        self.pid = pid
        self.version = version
    }

    /// A pasta de dados do núcleo: a do perfil ativo (F1), ou o `HARNESS_HOME` do ambiente, como o Python.
    public static func pasta(ambiente: [String: String] = ProcessInfo.processInfo.environment,
                             casa: URL = Perfil.casa()) -> URL {
        Perfil.ativo(ambiente: ambiente, casa: casa).pasta
    }

    public static func ler(de pasta: URL = Runtime.pasta()) throws -> Runtime {
        let dados = try Data(contentsOf: pasta.appendingPathComponent("runtime.json"))
        return try JSONDecoder().decode(Runtime.self, from: dados)
    }

    /// Endereço do WebSocket do PTY de uma sessão (o token vai na query).
    public func enderecoPTY(sessao: String) -> URL? {
        guard var partes = URLComponents(string: url) else { return nil }
        partes.scheme = partes.scheme == "https" ? "wss" : "ws"
        partes.path = "/sessions/\(sessao)/pty"
        partes.queryItems = [URLQueryItem(name: "token", value: token)]
        return partes.url
    }
}
