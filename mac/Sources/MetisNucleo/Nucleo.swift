import Foundation

public enum ErroNucleo: Error, LocalizedError {
    case semRuntime(String)
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .semRuntime(let motivo): "Núcleo da MÊTIS não encontrado: \(motivo)"
        case .http(let codigo, let corpo): corpo.isEmpty ? "O núcleo respondeu \(codigo)." : corpo
        }
    }

    /// O que o núcleo disse: o `detail` do FastAPI (texto, ou um objeto com `mensagem`), senão o corpo.
    static func motivo(_ dados: Data) -> String {
        let objeto = (try? JSONSerialization.jsonObject(with: dados)) as? [String: Any]
        let dito = objeto?["detail"] as? String ?? (objeto?["detail"] as? [String: Any])?["mensagem"] as? String
        return String((dito ?? String(decoding: dados.prefix(400), as: UTF8.self)).prefix(12_000)).trimmingCharacters(in: .whitespacesAndNewlines)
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
            throw ErroNucleo.http(codigo, ErroNucleo.motivo(dados))
        }
        return dados
    }

    public func get<T: Decodable>(_ caminho: String, como: T.Type = T.self) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await enviar(pedido("GET", caminho)))
    }

    /// Pedido com corpo JSON (um dicionário: a API recebe objetos soltos em muitas rotas).
    @discardableResult
    public func enviar(_ metodo: String, _ caminho: String, json: [String: Any]? = nil) async throws -> Data {
        let corpo = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await enviar(pedido(metodo, caminho, corpo: corpo ?? (metodo == "GET" ? nil : Data("{}".utf8))))
    }

    public func enviar<T: Decodable>(_ metodo: String, _ caminho: String, json: [String: Any]? = nil, como: T.Type = T.self) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await enviar(metodo, caminho, json: json))
    }

    /// Endereço de uma imagem do núcleo (o token vai na query, como no `<img src>` da tela React).
    public func endereco(_ caminho: String, query: [String: String] = [:]) -> URL? {
        guard var partes = URLComponents(string: runtime.url + caminho) else { return nil }
        partes.queryItems = [URLQueryItem(name: "token", value: runtime.token)] + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return partes.url
    }

    // MARK: - Rotas da base (F1)

    public func saude() async throws -> String? {
        struct Saude: Decodable { var version: String? }
        return try await get("/health", como: Saude.self).version
    }

    public func projetos() async throws -> [Projeto] { try await get("/projects") }
    public func barra() async throws -> BarraLateral { try await get("/barra") }
    public func perfis() async throws -> EstadoDosPerfis { try await get("/perfis") }
    public func ajustes() async throws -> Ajustes { try await get("/ajustes") }
    public func versao() async throws -> InfoVersao { try await get("/sistema/versao") }

    public func temas() async throws -> [TemaDoNucleo] {
        struct Lista: Decodable { var temas: [TemaDoNucleo] }
        return try await get("/temas-app", como: Lista.self).temas
    }

    public func gravarTema(_ nome: String) async throws {
        try await enviar("PUT", "/ajustes", json: ["tema": nome])
    }

    public func sprite(agente: Agente, visual: VisualDoAgente = .arte) -> URL? {
        guard agente.tem(visual) else { return nil }
        return endereco("/agents/\(agente.id)/sprite", query: visual.na(["v": String(Int(agente.updated_at ?? 0))]))
    }

    /// A4: a janela se apresenta (pid e executável): é por ela que o ajudante da versão nova espera.
    public func apresentarJanela(pid: Int32, executavel: String) async throws {
        try await enviar("POST", "/sistema/janela", json: ["pid": Int(pid), "exe": executavel])
    }

    /// Com a janela fechada, o núcleo avisa o Mac por este executável (`--aviso`); vazio: por ninguém.
    public func registrarAvisador(_ executavel: String) async throws {
        try await enviar("PUT", "/avisos/app", json: ["exe": executavel])
    }

    /// A4: tecla ou clique na janela conta como atividade (a versão pronta só entra sozinha sem ninguém mexer).
    public func atividade() async throws { try await enviar("POST", "/sistema/atividade") }

    public func estadoAplicar() async throws -> Aplicar { try await get("/sistema/aplicar") }

    /// A4: `abertura`, `agora` ou `voltar` (com a versão); `forcar` passa por cima do que segura.
    public func aplicar(gatilho: String, pid: Int32, executavel: String, versao: String? = nil, forcar: Bool = false) async throws -> RespostaAplicar {
        var corpo: [String: Any] = ["gatilho": gatilho, "pid": Int(pid), "exe": executavel, "forcar": forcar]
        if let versao { corpo["versao"] = versao }
        return try await enviar("POST", "/sistema/aplicar", json: corpo)
    }

    public func aplicarVisto() async throws { try await enviar("POST", "/sistema/aplicar/visto") }

    /// A captura rápida (⌥Espaço): o núcleo entende se é lembrete, tarefa, nota ou pedido ao Hermes.
    public func capturar(_ texto: String) async throws -> String {
        struct Resposta: Decodable { var acao: String; var mensagem: String }
        return try await enviar("POST", "/captura", json: ["texto": texto], como: Resposta.self).mensagem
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
