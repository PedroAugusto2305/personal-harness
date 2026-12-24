import Foundation

// Conectores (etapa 7d, o `ConnectorsView.tsx` e o `ConnectorsExtra.tsx`): as contas ligadas à central de MCP,
// o que cada ferramenta pode fazer sozinha, quais agentes usam cada conta, o catálogo e a atividade.
// O segredo de cada conta mora no Keychain e nunca passa por aqui: o núcleo só devolve o resumo.

public enum ModoDaFerramenta: String, Codable, Sendable, CaseIterable {
    case livre, aprovacao, desligada

    public var rotulo: String {
        switch self {
        case .livre: "livre"
        case .aprovacao: "pede aprovação"
        case .desligada: "desligada"
        }
    }
}

/// Uma conta conectada (`ConnectorAccount`).
public struct ContaDeConector: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// `slack`, `clickup`, `notion`, `github`, `google` ou `mcp`.
    public var kind: String
    public var name: String
    /// O que o núcleo conta da conta (equipe, login, endereço, número de ferramentas), sem segredo.
    public var meta: [String: JSONValor]?
    public var approve_writes: Bool?
    public var reminders: Bool?

    public init(id: String, kind: String, name: String, meta: [String: JSONValor] = [:], approve_writes: Bool = true, reminders: Bool = false) {
        self.id = id
        self.kind = kind
        self.name = name
        self.meta = meta
        self.approve_writes = approve_writes
        self.reminders = reminders
    }

    public var escritaPedeAprovacao: Bool { approve_writes ?? true }

    /// Um dado da conta em texto (número sem casas, vazio some).
    public func dado(_ chave: String) -> String? {
        switch meta?[chave] {
        case .texto(let t): t.isEmpty ? nil : t
        case .numero(let n): String(Int(n))
        default: nil
        }
    }

    /// O que cabe no cartão: equipe, login ou e-mail da conta.
    public var etiquetas: [String] {
        var saida: [String] = []
        if let t = dado("team") { saida.append(t) }
        if let l = dado("login") { saida.append("@\(l)") }
        if kind != "slack", let e = dado("email") { saida.append(e) }
        if kind == "mcp", let t = dado("transporte") { saida.append(t) }
        if reminders == true { saida.append("lembretes") }
        return Array(saida.prefix(3))
    }

    public var resumo: String {
        var partes: [String] = []
        if let n = dado("ferramentas") ?? dado("tools") { partes.append(n == "1" ? "1 ferramenta" : "\(n) ferramentas") }
        if kind == "slack" { partes.append("DM com \(dado("user_name") ?? dado("email") ?? "você")") }
        if kind == "mcp", let onde = dado("url") ?? dado("comando") { partes.append(onde) }
        partes.append(escritaPedeAprovacao ? "escrita pede aprovação" : "escrita livre")
        return partes.joined(separator: " · ")
    }

    /// A marca que ela mostra: pelo tipo, e o MCP próprio pelo nome, servidor, endereço ou comando.
    public var marca: String { Marcas.de(kind, pistas: [name, dado("servidor"), dado("url"), dado("comando")]) }
}

/// Uma ferramenta da conta e o que ela pode fazer sozinha (`ConnectorTool`).
public struct FerramentaDeConector: Codable, Sendable, Equatable, Identifiable {
    public var nome: String
    public var descricao: String?
    public var escrita: Bool
    public var modo: ModoDaFerramenta
    /// Escolhido na tela; sem isso, segue o padrão da conta.
    public var escolhido: Bool
    public var id: String { nome }

    public init(nome: String, descricao: String? = nil, escrita: Bool, modo: ModoDaFerramenta, escolhido: Bool = false) {
        self.nome = nome
        self.descricao = descricao
        self.escrita = escrita
        self.modo = modo
        self.escolhido = escolhido
    }

    /// Sem o prefixo do servidor (`linear__create_issue` vira `create_issue`).
    public var curto: String {
        guard let r = nome.range(of: "__") else { return nome }
        return String(nome[r.upperBound...])
    }

    public func padrao(_ conta: ContaDeConector) -> ModoDaFerramenta { escrita && conta.escritaPedeAprovacao ? .aprovacao : .livre }

    /// Com o modo escolhido (nil: volta a seguir a conta).
    public func com(_ novo: ModoDaFerramenta?, _ conta: ContaDeConector) -> FerramentaDeConector {
        var f = self
        (f.modo, f.escolhido) = (novo ?? padrao(conta), novo != nil)
        return f
    }
}

public struct TesteDeConexao: Codable, Sendable, Equatable {
    public var ok: Bool
    public var ms: Int?
    public var detalhe: String?
    public var ferramentas: Int?

    public var frase: String {
        [detalhe?.nadaSeVazio, ferramentas.map { $0 == 1 ? "1 ferramenta" : "\($0) ferramentas" }, ms.map { "\($0) ms" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Uma chamada que passou pela central (`ActivityItem`).
public struct ChamadaDaCentral: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var ts: Double
    public var who: String?
    public var tool: String
    public var account: String?
    public var args: JSONValor?
    public var status: String
    public var detail: String?

    /// O que a chamada levou, em uma linha.
    public var argumentos: String {
        switch args {
        case .texto(let t): t
        case .objeto(let o):
            String(o.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.comoTexto)" }.joined(separator: " · ").prefix(220))
        default: ""
        }
    }

    public var rotulo: String { status == "rodando" ? "rodando…" : status }
}

/// Um Claude ou Codex aberto agora (`AgentPanelItem`).
public struct AgenteAberto: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var titulo: String
    public var cli: String
    public var cwd: String
    public var coluna: String?
    public var custo_usd: Double?
    public var duracao_s: Double?
}

/// Um servidor do catálogo oficial de MCP (`RegistryServer`).
public struct ServidorDoCatalogo: Codable, Sendable, Equatable, Identifiable {
    public struct Remoto: Codable, Sendable, Equatable { public var tipo: String; public var url: String }
    public struct Pacote: Codable, Sendable, Equatable {
        public struct Variavel: Codable, Sendable, Equatable { public var nome: String }
        public var comando: String
        public var env: [Variavel]?
    }

    public var nome: String
    public var titulo: String?
    public var descricao: String?
    public var versao: String?
    public var remotos: [Remoto]?
    public var pacotes: [Pacote]?
    public var id: String { "\(nome)@\(versao ?? "")" }

    public var chamado: String { titulo?.nadaSeVazio ?? nome.split(separator: "/").last.map(String.init) ?? nome }
    public var onde: String { remotos?.first.map { "remoto · \($0.url)" } ?? pacotes?.first?.comando ?? "sem forma de instalar" }
}

/// Um MCP que o Claude ou o Codex tem por conta própria, fora da central (`CliMcp`).
public struct McpDaCLI: Codable, Sendable, Equatable, Identifiable {
    public var nome: String
    public var tipo: String?
    public var comando: String?
    public var args: [String]?
    public var url: String?
    /// `usuario`, ou `projeto:<pasta>`.
    public var escopo: String?
    public var id: String { "\(escopo ?? ""):\(nome)" }

    public var ehDoUsuario: Bool { escopo == "usuario" }
    public var marca: String { Marcas.de("mcp", pistas: [nome, url, comando] + (args ?? [])) }
    public var onde: String {
        let linha = ((comando.map { [$0] } ?? []) + (args ?? [])).joined(separator: " ")
        let lugar = url ?? String(linha.prefix(60))
        return [tipo ?? "", lugar].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public struct McpsDasCLIs: Codable, Sendable, Equatable {
    public var claude: [McpDaCLI]
    public var codex: [McpDaCLI]
    public var avisos: [String]?
}

public struct ClienteDoGoogle: Codable, Sendable, Equatable {
    public var configurado: Bool
    public var client_id_fim: String?
}

/// Um MCP próprio para conectar, como o formulário o monta.
public struct NovoMcp: Sendable, Equatable {
    public enum Transporte: String, Sendable, CaseIterable { case http, stdio }
    public enum Entrada: String, Sendable, CaseIterable { case oauth, token, nenhuma }

    public var nome = ""
    public var transporte = Transporte.http
    public var url = ""
    public var entrada = Entrada.oauth
    public var token = ""
    public var comando = ""
    public var ambiente = ""

    public init() {}

    /// Preenche pelo catálogo: o endereço remoto vence o pacote que roda no Mac.
    public mutating func usar(_ s: ServidorDoCatalogo) {
        nome = s.chamado
        if let r = s.remotos?.first(where: { $0.tipo.contains("http") }) ?? s.remotos?.first {
            (transporte, url, entrada) = (.http, r.url, .oauth)
        } else if let p = s.pacotes?.first {
            transporte = .stdio
            comando = p.comando
            ambiente = (p.env ?? []).map { "\($0.nome)=" }.joined(separator: "\n")
        }
    }

    private func limpo(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var pronto: Bool {
        guard !limpo(nome).isEmpty else { return false }
        return transporte == .stdio ? !limpo(comando).isEmpty : !limpo(url).isEmpty && (entrada != .token || !limpo(token).isEmpty)
    }

    var corpo: [String: Any] {
        var c: [String: Any] = ["nome": limpo(nome), "transporte": transporte.rawValue]
        if transporte == .http {
            (c["url"], c["auth"]) = (limpo(url), entrada.rawValue)
            if entrada == .token { c["token"] = limpo(token) }
        } else {
            c["comando"] = limpo(comando)
            if !limpo(ambiente).isEmpty { c["env"] = limpo(ambiente) }
        }
        return c
    }
}

public enum Conectores {
    public struct Servico: Sendable, Identifiable {
        public let id: String
        public let nome: String
        public let como: String
        public let descricao: String
    }

    public static let servicos = [
        Servico(id: "slack", nome: "Slack", como: "bot da MÊTIS", descricao: "Bot da MÊTIS no workspace: avisos e lembretes na sua DM, que tocam no iPhone."),
        Servico(id: "clickup", nome: "ClickUp", como: "MCP remoto com login", descricao: "Tarefas, documentos e chat pelo MCP oficial do ClickUp. A lista de um projeto aparece no kanban."),
        Servico(id: "notion", nome: "Notion", como: "MCP remoto com login", descricao: "Páginas e bancos de dados pelo MCP oficial do Notion."),
        Servico(id: "github", nome: "GitHub", como: "gh CLI + MCP", descricao: "Issues, PRs, código e Actions pelo MCP oficial do GitHub, com o login do gh."),
        Servico(id: "google", nome: "Google", como: "Gmail, Agenda e Drive", descricao: "Buscar e ler, rascunho de e-mail e evento novo (com a sua aprovação)."),
        Servico(id: "mcp", nome: "MCP próprio", como: "URL ou comando", descricao: "Qualquer servidor MCP, por endereço ou por comando, ou um do catálogo oficial."),
    ]

    public static func servico(_ tipo: String) -> Servico { servicos.first { $0.id == tipo } ?? Servico(id: tipo, nome: tipo, como: "", descricao: "") }

    /// O agente usa a conta pela central? Uma CLI de fora (`outra`) não recebe a central.
    public static func permite(_ agente: Agente, _ conta: String) -> Bool {
        if agente.cli == "outra" || agente.connectors == "nenhum" { return false }
        guard let lista = agente.connectors?.nadaSeVazio else { return true }
        return lista.split(separator: ",").contains { $0 == conta }
    }

    /// O campo `connectors` do agente depois de ligar ou tirar uma conta.
    public static func alternar(_ agente: Agente, _ conta: String, contas: [ContaDeConector]) -> String {
        let ids = contas.map(\.id)
        let agora = ids.filter { permite(agente, $0) }
        let depois = ids.filter { $0 == conta ? !agora.contains($0) : agora.contains($0) }
        return depois.count == ids.count ? "" : depois.isEmpty ? "nenhum" : depois.joined(separator: ",")
    }
}

/// A marca de cada ferramenta (o `BrandIcon.tsx`): devolve o nome dela no `marcas.json`, `slack` ou `metis`.
public enum Marcas {
    private static let doTipo = ["slack": "slack", "clickup": "clickup", "notion": "notion", "github": "github", "google": "google", "brain": "metis"]

    /// Trecho (no nome, servidor, endereço ou comando) → marca. A primeira que bater vence, então a mais específica vem antes.
    static let regras: [(trechos: [String], marca: String)] = [
        (["slack"], "slack"), (["google drive", "googledrive", "gdrive", "drive.google"], "googledrive"), (["gmail"], "gmail"),
        (["google calendar", "googlecalendar", "calendar.google", "gcal"], "googlecalendar"), (["google sheets", "googlesheets", "sheets.google", "planilha"], "googlesheets"),
        (["google docs", "googledocs", "docs.google"], "googledocs"), (["google"], "google"), (["github"], "github"), (["gitlab"], "gitlab"), (["notion"], "notion"),
        (["clickup"], "clickup"), (["n8n"], "n8n"), (["linear"], "linear"), (["figma"], "figma"), (["supabase"], "supabase"), (["vercel"], "vercel"), (["stripe"], "stripe"),
        (["sentry"], "sentry"), (["jira"], "jira"), (["confluence"], "confluence"), (["atlassian"], "atlassian"), (["asana"], "asana"), (["airtable"], "airtable"),
        (["hubspot"], "hubspot"), (["cloudflare"], "cloudflare"), (["postgres"], "postgresql"), (["obsidian"], "obsidian"), (["trello"], "trello"), (["discord"], "discord"),
        (["whatsapp"], "whatsapp"), (["telegram"], "telegram"), (["shopify"], "shopify"), (["zapier"], "zapier"), (["todoist"], "todoist"), (["docker"], "docker"),
        (["mongo"], "mongodb"), (["redis"], "redis"), (["firebase"], "firebase"), (["brave"], "brave"), (["perplexity"], "perplexity"), (["youtube"], "youtube"),
        (["mercadopago", "mercado pago"], "mercadopago"), (["wordpress"], "wordpress"), (["anthropic", "claude"], "anthropic"),
    ]

    public static func de(_ tipo: String, pistas: [String?] = []) -> String {
        guard tipo == "mcp" else { return doTipo[tipo] ?? "modelcontextprotocol" }
        let texto = pistas.compactMap { $0 }.joined(separator: " ").lowercased()
        // Palavra inteira: "metis" e "brain" cabem dentro de nomes que não são da casa.
        let palavras = Set(texto.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if !palavras.isDisjoint(with: ["metis", "mêtis", "brain"]) { return "metis" }
        return regras.first { $0.trechos.contains { texto.contains($0) } }?.marca ?? "modelcontextprotocol"
    }

    /// Marca escura demais (Notion, GitHub, Vercel) some no tema escuro: usa a cor do texto.
    public static func escura(_ hex: String) -> Bool {
        guard let n = Int(hex, radix: 16) else { return true }
        let c = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map { v -> Double in
            let x = Double(v) / 255
            return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] < 0.06
    }
}

extension Formato {
    /// "14:30" hoje, "23/12 14:30" nos outros dias.
    public static func momento(_ ts: Double, agora: Date = Date()) -> String {
        let quando = Date(timeIntervalSince1970: ts), cal = Calendar.current
        let c = cal.dateComponents([.day, .month, .hour, .minute], from: quando)
        let hora = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        return cal.isDate(quando, inSameDayAs: agora) ? hora : String(format: "%02d/%02d ", c.day ?? 0, c.month ?? 0) + hora
    }
}

// MARK: - Rotas

/// Conectou na hora, ou falta terminar o login na página que o serviço abriu.
public enum ComoConectou: Sendable, Equatable {
    case pronta(ContaDeConector)
    case login(URL)
}

extension Nucleo {
    private func daConta(_ id: String) -> String { "/conectores/\(Nucleo.codificar(id))" }
    private struct Pagina: Decodable { var url: String }

    private func login(_ rota: String, _ corpo: [String: Any]) async throws -> URL {
        let p: Pagina = try await enviar("POST", rota, json: corpo)
        guard let url = URL(string: p.url) else { throw ErroNucleo.http(0, "O serviço devolveu um endereço de login que não abre.") }
        return url
    }

    public func conectores() async throws -> [ContaDeConector] {
        struct R: Decodable { var accounts: [ContaDeConector] }
        return try await get("/conectores", como: R.self).accounts
    }

    public func manifestoDoSlack() async throws -> String { String(decoding: try await enviar("GET", "/conectores/slack/manifesto"), as: UTF8.self) }
    public func conectarSlack(_ nome: String, token: String, email: String) async throws -> ContaDeConector {
        try await enviar("POST", "/conectores/slack", json: ["name": nome, "token": token, "email": email])
    }
    public func conectarGitHub(_ nome: String, token: String) async throws -> ContaDeConector { try await enviar("POST", "/conectores/github", json: ["nome": nome, "token": token]) }
    public func entrar(_ servico: String, nome: String) async throws -> URL { try await login("/conectores/oauth/\(Nucleo.codificar(servico))", ["name": nome]) }

    public func clienteDoGoogle() async throws -> ClienteDoGoogle { try await get("/conectores/google/cliente") }
    public func gravarClienteDoGoogle(_ id: String, _ chave: String) async throws -> ClienteDoGoogle {
        try await enviar("PUT", "/conectores/google/cliente", json: ["client_id": id, "client_secret": chave])
    }
    public func entrarNoGoogle(_ nome: String) async throws -> URL { try await login("/conectores/google/iniciar", ["nome": nome]) }

    public func conectar(_ novo: NovoMcp) async throws -> ComoConectou {
        let dados = try await enviar("POST", "/conectores/mcp", json: novo.corpo)
        if let conta = try? JSONDecoder().decode(ContaDeConector.self, from: dados) { return .pronta(conta) }
        guard let url = URL(string: try JSONDecoder().decode(Pagina.self, from: dados).url) else { throw ErroNucleo.http(0, "O servidor devolveu um endereço de login que não abre.") }
        return .login(url)
    }

    public func catalogoDeMcp(_ busca: String) async throws -> [ServidorDoCatalogo] {
        struct R: Decodable { var servidores: [ServidorDoCatalogo] }
        return try await get("/conectores/catalogo-mcp?q=\(Nucleo.codificar(busca))", como: R.self).servidores
    }

    public func ferramentas(_ conta: String) async throws -> [FerramentaDeConector] {
        struct R: Decodable { var ferramentas: [FerramentaDeConector] }
        return try await get(daConta(conta) + "/ferramentas", como: R.self).ferramentas
    }

    @discardableResult
    public func mudarConta(_ id: String, nome: String? = nil, escritaPede: Bool? = nil, lembretes: Bool? = nil) async throws -> ContaDeConector {
        var corpo: [String: Any] = [:]
        if let nome { corpo["name"] = nome }
        if let escritaPede { corpo["approve_writes"] = escritaPede }
        if let lembretes { corpo["reminders"] = lembretes }
        return try await enviar("PATCH", daConta(id), json: corpo)
    }

    /// `nil` tira o modo escolhido: a ferramenta volta a seguir a conta.
    @discardableResult
    public func modo(_ conta: String, _ ferramenta: String, _ modo: ModoDaFerramenta?) async throws -> ContaDeConector {
        try await enviar("PATCH", daConta(conta), json: ["tool_modes": [ferramenta: modo?.rawValue ?? "padrao"]])
    }

    public func desconectar(_ conta: String) async throws { try await enviar("DELETE", daConta(conta)) }
    public func testar(_ conta: String) async throws -> TesteDeConexao { try await enviar("POST", daConta(conta) + "/testar") }

    public func lembrar(_ texto: String, _ quando: String) async throws -> String {
        struct R: Decodable { var message: String }
        return try await enviar("POST", "/lembretes", json: ["texto": texto, "quando": quando, "conta": ""], como: R.self).message
    }

    public func chamadasDaCentral() async throws -> [ChamadaDaCentral] { try await get("/atividade?limit=100") }

    public func agentesAbertos() async throws -> [AgenteAberto] {
        struct R: Decodable { var agentes: [AgenteAberto] }
        return try await get("/agentes/painel", como: R.self).agentes
    }

    public func mcpsDasCLIs() async throws -> McpsDasCLIs { try await get("/mcps-cli") }
    public func copiarMcp(_ nome: String, de: String, para: String) async throws -> McpsDasCLIs {
        try await enviar("POST", "/mcps-cli/copiar", json: ["de": de, "para": para, "nome": nome])
    }

    /// Troca só as contas do agente. O núcleo grava o agente inteiro, então ele é lido agora e devolvido com esse campo mudado:
    /// mandar só o que a nativa conhece apagaria o resto (a dor, o prompt, as variáveis).
    public func conectoresDoAgente(_ id: String, _ contas: String) async throws {
        let dados = try await enviar("GET", "/agents")
        guard let todos = try JSONSerialization.jsonObject(with: dados) as? [[String: Any]], var agente = todos.first(where: { $0["id"] as? String == id }) else {
            throw ErroNucleo.http(404, "Esse agente não existe mais.")
        }
        agente["connectors"] = contas
        try await enviar("PUT", "/agents/\(Nucleo.codificar(id))", json: agente)
    }
}

extension String {
    /// Nil no lugar do texto vazio, para encadear com `??`.
    public var nadaSeVazio: String? { isEmpty ? nil : self }
}
