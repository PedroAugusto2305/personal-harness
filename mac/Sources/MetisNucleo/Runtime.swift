import Foundation

/// Onde o núcleo da MÊTIS está no ar: o `runtime.json` que ele grava ao subir
/// (`~/.harness/runtime.json`, ou `$HARNESS_HOME/runtime.json`). A MÊTIS atual acha o núcleo
/// do mesmo jeito; os dois apps se ligam ao mesmo processo.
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

    /// Endereço do WebSocket do PTY de uma sessão (o token vai na query, como na tela React).
    /// F2: `cliente` diz de que app é o terminal (o núcleo deixa a sessão aberta num só) e `tomar`
    /// a traz deste app, fechando o terminal dela no outro. Sem `cliente`, o núcleo toma por `janela`.
    public func enderecoPTY(sessao: String, cliente: String? = nil, tomar: Bool = false) -> URL? {
        guard var partes = URLComponents(string: url) else { return nil }
        partes.scheme = partes.scheme == "https" ? "wss" : "ws"
        partes.path = "/sessions/\(sessao)/pty"
        var itens = [URLQueryItem(name: "token", value: token)]
        if let cliente { itens.append(URLQueryItem(name: "cliente", value: cliente)) }
        if tomar { itens.append(URLQueryItem(name: "tomar", value: "1")) }
        partes.queryItems = itens
        return partes.url
    }
}
