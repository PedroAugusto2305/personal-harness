import Foundation

// O navegador embutido do lado sem tela (F2): os formatos do núcleo (`browser_bridge.py`, que segue
// dono do protocolo), a regra de quem atende os comandos dos agentes com as duas MÊTIS abertas e as
// contas que não precisam do WebKit (endereço, aparelhos, texto do modo de design, destino do
// download, cofre do perfil). O WebKit mora no alvo do app.

/// Um valor JSON qualquer: os argumentos dos comandos e o que a página devolve ao agente.
public enum JSONValor: Codable, Sendable, Hashable {
    case nulo
    case bool(Bool)
    case numero(Double)
    case texto(String)
    case lista([JSONValor])
    case objeto([String: JSONValor])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nulo }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .numero(v) }
        else if let v = try? c.decode(String.self) { self = .texto(v) }
        else if let v = try? c.decode([JSONValor].self) { self = .lista(v) }
        else { self = .objeto(try c.decode([String: JSONValor].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .nulo: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .numero(let v):
            if v.rounded() == v, abs(v) < 9e15 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case .texto(let v): try c.encode(v)
        case .lista(let v): try c.encode(v)
        case .objeto(let v): try c.encode(v)
        }
    }

    /// Lê um texto JSON (nil: não é JSON).
    public static func ler(_ texto: String) -> JSONValor? {
        try? JSONDecoder().decode(JSONValor.self, from: Data(texto.utf8))
    }

    public subscript(_ chave: String) -> JSONValor? {
        if case .objeto(let o) = self { return o[chave] }
        return nil
    }

    public var texto: String? {
        if case .texto(let v) = self { return v }
        return nil
    }

    public var numero: Double? {
        switch self {
        case .numero(let v): v
        case .texto(let v): Double(v)
        default: nil
        }
    }

    public var bool: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    /// Verdadeiro como o JavaScript entende (`!!valor`).
    public var verdadeiro: Bool {
        switch self {
        case .nulo: false
        case .bool(let v): v
        case .numero(let v): v != 0 && !v.isNaN
        case .texto(let v): !v.isEmpty
        case .lista, .objeto: true
        }
    }

    /// O texto como `String(valor)` do JavaScript (o "feito" das ações).
    public var comoTexto: String {
        switch self {
        case .nulo: "null"
        case .bool(let v): v ? "true" : "false"
        case .numero(let v): v.rounded() == v && abs(v) < 9e15 ? String(Int64(v)) : String(v)
        case .texto(let v): v
        case .lista, .objeto:
            (try? String(decoding: JSONEncoder().encode(self), as: UTF8.self)) ?? ""
        }
    }

    /// O JSON em texto, para pôr dentro de um script (`JSON.stringify`).
    public var json: String {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? String(decoding: codificador.encode(self), as: UTF8.self)) ?? "null"
    }
}

/// Um pedido de agente pela central (`{"type": "browser.command", …}`, `BrowserCommand`).
public struct ComandoNavegador: Codable, Sendable, Equatable {
    public var id: String
    public var session: String
    public var who: String
    public var cwd: String?
    public var action: String
    public var args: [String: JSONValor]

    public init(id: String, session: String = "", who: String = "", cwd: String?, action: String, args: [String: JSONValor] = [:]) {
        self.id = id
        self.session = session
        self.who = who
        self.cwd = cwd
        self.action = action
        self.args = args
    }
}

/// Um perfil do navegador (`BrowserProfile`): o Padrão não tem identificador (é o cofre de sempre).
public struct PerfilNavegador: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var nome: String
    /// 32 hex do cofre do WebKit; nil no Padrão.
    public var identificador: String?

    public init(id: String, nome: String, identificador: String? = nil) {
        self.id = id
        self.nome = nome
        self.identificador = identificador
    }

    public static let padrao = PerfilNavegador(id: "padrao", nome: "Padrão")
}

/// Um navegador do Mac com cookies para importar (`CookieSource`).
public struct FonteDeCookies: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var navegador: String
    public var perfil: String
}

/// Um cookie decifrado pelo núcleo (`ImportedCookie`). Nunca vai para registro.
public struct CookieImportado: Codable, Sendable {
    public var nome: String
    public var valor: String
    public var dominio: String
    public var caminho: String?
    public var expira: Double?
    public var seguro: Bool
    public var http_only: Bool
    public var same_site: String?

    public init(nome: String, valor: String, dominio: String, caminho: String? = "/", expira: Double? = nil, seguro: Bool = false, http_only: Bool = false, same_site: String? = nil) {
        self.nome = nome
        self.valor = valor
        self.dominio = dominio
        self.caminho = caminho
        self.expira = expira
        self.seguro = seguro
        self.http_only = http_only
        self.same_site = same_site
    }

    /// Os de localhost ficam de fora, a não ser que se peça: o Chrome junta cookies de todo projeto
    /// local, e o servidor de desenvolvimento responde 431 com o cabeçalho grande demais.
    public var local: Bool {
        ["localhost", "127.0.0.1", "[::1]"].contains(dominio.hasPrefix(".") ? String(dominio.dropFirst()) : dominio)
    }
}

/// `GET /navegador/dono`: quem atende os comandos `navegador_*` e o `metis web`.
public struct DonoDoNavegador: Codable, Sendable, Equatable {
    /// `atual` ou `nativa`.
    public var dono: String
    /// O ajuste `navegador_app`.
    public var ajuste: String
    public var nativa_aberta: Bool

    public init(dono: String, ajuste: String, nativa_aberta: Bool) {
        self.dono = dono
        self.ajuste = ajuste
        self.nativa_aberta = nativa_aberta
    }
}

// MARK: - A regra dos dois apps

/// A regra de quem atende os comandos dos agentes com as duas MÊTIS abertas (F2): a ponte do núcleo
/// manda o pedido a todas as janelas, e cada uma pergunta ao núcleo quem é o dono antes de agir.
/// A nativa atende quando o ajuste `navegador_app` é `nativa` e ela está aberta; senão, a atual.
/// Quem não é o dono recusa na hora, e a ponte só fica com a recusa se todas recusarem.
public enum RegraDoNavegador {
    public static let recusaDaNativa = "o navegador dos agentes está na MÊTIS atual (na MÊTIS nativa: Ajustes → Navegador → Navegador dos agentes)"
    public static let semResposta = "a MÊTIS nativa não conseguiu saber do núcleo quem atende o navegador"

    /// Esta janela (a nativa) atende? Um núcleo de antes da F2 não tem a rota: a atual atende.
    public static func nativaAtende(_ dono: DonoDoNavegador?) -> Bool { dono?.dono == "nativa" }
}

/// Uma página do histórico do navegador (`GET /navegador/historico`).
public struct VisitaDoNavegador: Codable, Sendable, Equatable {
    public var url: String
    public var titulo: String?
}

// MARK: - Endereço, aparelhos e modo de design

public enum Endereco {
    /// "localhost:3000" e ":3000" → http://localhost…; "exemplo.com" → https://…; frase → busca no
    /// Google (o `normalizeUrl` da tela React).
    public static func normalizar(_ entrada: String) -> String {
        let texto = entrada.trimmingCharacters(in: .whitespacesAndNewlines)
        if texto.isEmpty { return "about:blank" }
        func casa(_ padrao: String) -> Bool { texto.range(of: padrao, options: [.regularExpression, .caseInsensitive]) != nil }
        if casa(#"^(https?|file|about):"#) { return texto }
        if casa(#"^(localhost|127\.0\.0\.1|\[::1\]|0\.0\.0\.0)(:\d+)?(/.*)?$"#) || casa(#"^[\w.-]+\.local(:\d+)?(/.*)?$"#) {
            return "http://\(texto)"
        }
        if casa(#"^:\d+(/.*)?$"#) { return "http://localhost\(texto)" }
        if !texto.contains(where: \.isWhitespace), casa(#"^[\w-]+(\.[\w-]+)+(:\d+)?(/.*)?$"#) { return "https://\(texto)" }
        let busca = texto.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? texto
        return "https://www.google.com/search?q=\(busca)"
    }

    /// O que foi digitado é um endereço (e não palavras para procurar).
    public static func parece(_ entrada: String) -> Bool {
        let e = normalizar(entrada)
        return e != "about:blank" && !e.hasPrefix("https://www.google.com/search?q=")
    }

    /// Só http, https e about:blank vão para a aba (o `metis web` e os agentes).
    public static func aceito(_ url: String) -> Bool {
        url == "about:blank" || url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://")
    }

    /// O endereço sem o esquema, para a barra e os títulos.
    public static func curto(_ url: String) -> String {
        url.replacingOccurrences(of: #"^https?://"#, with: "", options: .regularExpression)
    }
}

/// Os aparelhos da emulação (`DEVICES` do browser.ts): tamanho da tela em pontos e o user agent.
public struct Aparelho: Sendable, Identifiable, Hashable {
    public var id: String
    public var nome: String
    public var largura: Double
    public var altura: Double
    public var userAgent: String?

    static let iphone = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    public static let lista: [Aparelho] = [
        Aparelho(id: "", nome: "Tela inteira", largura: 0, altura: 0, userAgent: nil),
        Aparelho(id: "iphone", nome: "iPhone 15", largura: 393, altura: 852, userAgent: iphone),
        Aparelho(id: "iphone-se", nome: "iPhone SE", largura: 375, altura: 667, userAgent: iphone),
        Aparelho(id: "android", nome: "Android (Pixel 8)", largura: 412, altura: 915,
                 userAgent: "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"),
        Aparelho(id: "ipad", nome: "iPad Air", largura: 820, altura: 1180,
                 userAgent: "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"),
        Aparelho(id: "notebook", nome: "Notebook 1280 × 800", largura: 1280, altura: 800, userAgent: nil),
    ]

    public static func com(_ id: String) -> Aparelho { lista.first { $0.id == id } ?? lista[0] }

    /// Onde o aparelho fica no painel e com que zoom: centrado no alto, encolhido (com o zoom da
    /// página) quando não cabe. Tela inteira: o painel todo, zoom 1.
    public func encaixe(em painel: CGSize) -> (tamanho: CGSize, zoom: Double) {
        guard largura > 0, altura > 0, painel.width > 0, painel.height > 0 else { return (painel, 1) }
        let escala = min(1, painel.width / largura, painel.height / altura)
        return (CGSize(width: (largura * escala).rounded(), height: (altura * escala).rounded()), (escala * 1000).rounded() / 1000)
    }
}

/// O que o modo de design manda quando se clica num elemento (`DesignPick`, do browser.js).
public struct EscolhaDeDesign: Codable, Sendable, Equatable {
    public struct Origem: Codable, Sendable, Equatable {
        public var file: String?
        public var line: JSONValor?
        public var components: [String]
        public var approx: Bool?
    }
    public var url: String
    public var title: String
    public var selector: String
    public var element: String
    public var text: String
    public var html: String
    public var styles: [String]
    public var size: String
    public var position: String
    public var source: Origem

    /// O texto que vai para o agente (o `describePick` da tela React): de onde, o componente, o
    /// arquivo, o seletor, o texto, o tamanho, o estilo e o HTML, e a linha para dizer o que mudar.
    public func descrever(raiz: String?) -> String {
        var linhas = ["No navegador (\(Endereco.curto(url))), este elemento:"]
        if !source.components.isEmpty { linhas.append("- componente: \(source.components.joined(separator: " ‹ "))") }
        if var arquivo = source.file, !arquivo.isEmpty {
            if let raiz, !raiz.isEmpty, arquivo.hasPrefix(raiz) {
                arquivo = String(arquivo.dropFirst(raiz.count))
                while arquivo.hasPrefix("/") { arquivo.removeFirst() }
            }
            var onde = ""
            if let linha = source.line, linha != .nulo, linha.verdadeiro {
                onde = source.approx == true ? " (perto da linha \(linha.comoTexto))" : ":\(linha.comoTexto)"
            }
            linhas.append("- arquivo: \(arquivo)\(onde)")
        }
        linhas.append("- seletor: \(selector)")
        if !text.isEmpty { linhas.append("- texto: \"\(String(text.prefix(160)))\"") }
        linhas.append("- tamanho: \(size) em (\(position))")
        if !styles.isEmpty { linhas.append("- estilo: \(styles.joined(separator: "; "))") }
        linhas.append(contentsOf: ["- HTML:", "```html", html, "```", "O que mudar: "])
        return linhas.joined(separator: "\n")
    }
}

// MARK: - Download, cofre e worktree

public enum Downloads {
    /// `~/Downloads/<nome>`, sem sobrescrever o que já estiver lá: "relatorio (1).pdf", "(2)"…
    public static func destino(sugerido: String?, url: URL?, pasta: URL, existe: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        var nome = (sugerido ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        nome = nome.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if nome.isEmpty || nome == "." || nome == ".." {
            let ultimo = url?.lastPathComponent ?? ""
            nome = ultimo.isEmpty || ultimo == "/" ? "download" : ultimo
        }
        var alvo = pasta.appendingPathComponent(nome)
        let ponto = nome.lastIndex(of: ".")
        let (base, extensao) = ponto.map { $0 == nome.startIndex ? (nome, "") : (String(nome[..<$0]), String(nome[$0...])) } ?? (nome, "")
        var n = 1
        while existe(alvo) {
            alvo = pasta.appendingPathComponent("\(base) (\(n))\(extensao)")
            n += 1
        }
        return alvo
    }
}

public enum Cofre {
    /// 32 hex (o identificador do perfil, `secrets.token_bytes(16).hex()`) → o UUID do cofre do WebKit,
    /// o mesmo que a casca Tauri passa em `data_store_identifier`.
    public static func uuid(_ hex: String?) -> UUID? {
        guard let hex, hex.count == 32, hex.allSatisfy(\.isHexDigit) else { return nil }
        let h = Array(hex.lowercased())
        let texto = "\(String(h[0..<8]))-\(String(h[8..<12]))-\(String(h[12..<16]))-\(String(h[16..<20]))-\(String(h[20..<32]))"
        return UUID(uuidString: texto)
    }
}

// O `Worktree` é o modelo da worktree da tela de Terminais (Terminais.swift): a regra do navegador
// mora numa extensão dele, para os dois falarem da mesma coisa com o mesmo nome.
extension Worktree {
    /// A raiz da worktree (ou do repositório) de uma pasta: a primeira acima com `.git`. Fora de um
    /// repositório, a própria pasta. Os agentes de uma worktree usam as abas dela.
    public static func raiz(de pasta: String?, existe: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String {
        guard var atual = pasta?.trimmingCharacters(in: .whitespacesAndNewlines), !atual.isEmpty else { return "" }
        while atual.count > 1 && atual.hasSuffix("/") { atual.removeLast() }
        let inicio = atual
        var caminho = atual
        while !caminho.isEmpty && caminho != "/" {
            if existe(caminho + "/.git") { return caminho }
            caminho = (caminho as NSString).deletingLastPathComponent
        }
        return inicio
    }
}

extension Worktree {
    /// Lote 947ff489 (junção dos terminais com o navegador): a raiz das abas do painel do navegador
    /// na tela de Terminais. É a worktree da aba em foco (`cwdDaAba`) ou, sem aba, a worktree aberta
    /// na coluna (`lugar`, o caminho que a tela de Terminais guarda; vazio fora dos projetos), pela
    /// mesma regra dos comandos dos agentes: a aba que um agente abre aparece no painel da worktree dele.
    public static func raizDosTerminais(cwdDaAba: String?, lugar: String,
                                        existe: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String {
        if let cwd = cwdDaAba, !cwd.isEmpty { return raiz(de: cwd, existe: existe) }
        return raiz(de: lugar, existe: existe)
    }
}

// MARK: - Rotas do navegador

extension Nucleo {
    public func donoDoNavegador() async throws -> DonoDoNavegador { try await get("/navegador/dono") }

    /// `navegador_app`: `atual` ou `nativa` (vale para as duas MÊTIS).
    public func gravarDonoDoNavegador(_ app: String) async throws {
        try await enviar("PUT", "/ajustes", json: ["navegador_app": app])
    }

    /// A resposta ao agente (`POST /navegador/resposta/{id}`).
    public func responderNavegador(_ id: String, ok: Bool, resultado: JSONValor? = nil, erro: String? = nil) async throws {
        struct Corpo: Encodable { var ok: Bool; var resultado: JSONValor?; var erro: String? }
        let corpo = try JSONEncoder().encode(Corpo(ok: ok, resultado: resultado ?? .nulo, erro: erro))
        _ = try await enviar(pedido("POST", "/navegador/resposta/\(id)", corpo: corpo))
    }

    public func perfisDoNavegador() async throws -> [PerfilNavegador] {
        struct Lista: Decodable { var perfis: [PerfilNavegador] }
        return try await get("/navegador/perfis", como: Lista.self).perfis
    }

    public func criarPerfilDoNavegador(_ nome: String) async throws -> PerfilNavegador {
        try await enviar("POST", "/navegador/perfis", json: ["nome": nome])
    }

    public func renomearPerfilDoNavegador(_ id: String, _ nome: String) async throws {
        try await enviar("PATCH", "/navegador/perfis/\(id)", json: ["nome": nome])
    }

    public func apagarPerfilDoNavegador(_ id: String) async throws {
        _ = try await enviar(pedido("DELETE", "/navegador/perfis/\(id)"))
    }

    /// A página carregou: entra no histórico (o ⌘K das duas MÊTIS sugere dele).
    public func visitou(_ url: String, titulo: String?) async throws {
        var corpo: [String: Any] = ["url": url]
        if let titulo { corpo["titulo"] = titulo }
        try await enviar("POST", "/navegador/historico", json: corpo)
    }

    /// As páginas visitadas que batem com o texto, nas duas MÊTIS.
    public func visitas(_ busca: String, limite: Int = 6) async throws -> [VisitaDoNavegador] {
        struct R: Decodable { var itens: [VisitaDoNavegador] }
        var partes = URLComponents()
        partes.queryItems = [URLQueryItem(name: "q", value: busca), URLQueryItem(name: "limite", value: String(limite))]
        return try await get("/navegador/historico?\(partes.percentEncodedQuery ?? "")", como: R.self).itens
    }

    public func apagarHistoricoDoNavegador() async throws {
        _ = try await enviar(pedido("DELETE", "/navegador/historico"))
    }

    public func fontesDeCookies() async throws -> [FonteDeCookies] {
        struct Lista: Decodable { var fontes: [FonteDeCookies] }
        return try await get("/navegador/importar", como: Lista.self).fontes
    }

    /// Os cookies decifrados de um perfil do Chrome (o macOS pede licença ao núcleo para ler a chave).
    public func lerCookies(fonte: String, dominios: [String]) async throws -> (cookies: [CookieImportado], ignorados: Int) {
        struct Resposta: Decodable { var cookies: [CookieImportado]; var ignorados: Int? }
        var corpo: [String: Any] = ["fonte": fonte]
        corpo["dominios"] = dominios.isEmpty ? NSNull() : dominios
        let r: Resposta = try await enviar("POST", "/navegador/importar", json: corpo)
        return (r.cookies, r.ignorados ?? 0)
    }
}
