import Foundation

public enum ErroNucleo: Error, LocalizedError {
    case semRuntime(String)
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .semRuntime(let motivo): "Núcleo da MÊTIS não encontrado: \(motivo)"
        case .http(let codigo, let corpo): "O núcleo respondeu \(codigo): \(corpo)"
        }
    }
}

/// Cliente HTTP do núcleo: mesmas rotas e o mesmo cabeçalho `X-Harness-Token` da tela React.
public struct Nucleo: Sendable {
    public let runtime: Runtime
    let sessao: URLSession

    public init(runtime: Runtime, sessao: URLSession = .shared) {
        self.runtime = runtime
        self.sessao = sessao
    }

    /// Acha o núcleo que está no ar pelo `runtime.json`.
    public static func noAr() throws -> Nucleo {
        do {
            return Nucleo(runtime: try Runtime.ler())
        } catch {
            throw ErroNucleo.semRuntime(error.localizedDescription)
        }
    }

    func pedido(_ metodo: String, _ caminho: String, corpo: Data? = nil) -> URLRequest {
        var pedido = URLRequest(url: URL(string: runtime.url + caminho)!)
        pedido.httpMethod = metodo
        pedido.setValue(runtime.token, forHTTPHeaderField: "X-Harness-Token")
        pedido.timeoutInterval = 15
        if let corpo {
            pedido.httpBody = corpo
            pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return pedido
    }

    func enviar(_ pedido: URLRequest) async throws -> Data {
        let (dados, resposta) = try await sessao.data(for: pedido)
        let codigo = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(codigo) else {
            throw ErroNucleo.http(codigo, String(decoding: dados.prefix(400), as: UTF8.self))
        }
        return dados
    }

    public func get<T: Decodable>(_ caminho: String, como: T.Type = T.self) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await enviar(pedido("GET", caminho)))
    }

    public func sessoes() async throws -> [Sessao] { try await get("/sessions") }
    public func recursos() async throws -> Recursos { try await get("/recursos") }

    public func criarSessao(_ nova: NovaSessao) async throws -> Sessao {
        let corpo = try JSONEncoder().encode(nova)
        return try JSONDecoder().decode(Sessao.self, from: try await enviar(pedido("POST", "/sessions", corpo: corpo)))
    }

    public func fecharSessao(_ id: String) async throws {
        _ = try await enviar(pedido("DELETE", "/sessions/\(id)"))
    }
}
