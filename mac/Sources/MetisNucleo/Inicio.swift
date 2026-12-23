import Foundation

// O Início e a Entrada (etapa 7a, o `TodayView.tsx`): o que pede o Pedro, quem está em ação, as
// rotinas de hoje e o quadro de projetos. As regras moram aqui, sem tela, para ter teste.

// MARK: - Formatos do núcleo

/// Uma linha da atividade dos agentes (`AgentEvent`, `GET /atividade/eventos` e o evento `activity.event`).
public struct EventoDeAgente: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var ts: Double
    public var session: String
    public var who: String
    /// `inicio`, `terminou`, `pergunta`, `saiu`, `hibernou` ou `acordou`.
    public var kind: String
    public var title: String
    public var preview: String

    public init(id: Int, ts: Double, session: String, who: String, kind: String, title: String = "", preview: String = "") {
        self.id = id
        self.ts = ts
        self.session = session
        self.who = who
        self.kind = kind
        self.title = title
        self.preview = preview
    }
}

/// Um agente agendado (`Routine`). Dias: 0 = segunda … 6 = domingo.
public struct Rotina: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var agent: String
    public var cli: String
    public var folder: String
    public var days: [Int]
    public var time: String
    /// Minutos depois da hora em que ainda roda se o Mac estava dormindo.
    public var catchup: Int
    public var notify: Bool
    public var active: Bool
    public var prompt: String
    public var next: String?

    /// Uma rotina nova (o id vazio pede para criar).
    public init(id: String = "", name: String = "", agent: String = "", cli: String = "claude", folder: String = "", days: [Int] = [0, 1, 2, 3, 4, 5],
                time: String = "09:00", catchup: Int = 60, notify: Bool = true, active: Bool = true, prompt: String = "", next: String? = nil) {
        self.id = id
        self.name = name
        self.agent = agent
        self.cli = cli
        self.folder = folder
        self.days = days
        self.time = time
        self.catchup = catchup
        self.notify = notify
        self.active = active
        self.prompt = prompt
        self.next = next
    }

    public var pronta: Bool { !name.vazio && !prompt.vazio && !days.isEmpty }

    var corpo: [String: Any] {
        ["name": name, "agent": agent, "cli": cli, "folder": folder, "days": days, "time": time, "catchup": catchup, "notify": notify, "active": active, "prompt": prompt]
    }

    /// "todo dia", "seg a sáb", "seg a sex" ou a lista dos dias.
    public var diasPorExtenso: String {
        switch days {
        case _ where days.count == 7: "todo dia"
        case [0, 1, 2, 3, 4, 5]: "seg a sáb"
        case [0, 1, 2, 3, 4]: "seg a sex"
        default: days.compactMap { Rotina.dias.indices.contains($0) ? Rotina.dias[$0] : nil }.joined(separator: ", ")
        }
    }

    public static let dias = ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"]
}

public struct ExecucaoDeRotina: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var routine: String
    public var ts: Double
    /// `rodou`, `recuperada`, `manual`, `pulou` ou `erro`.
    public var status: String
    public var session: String
    public var detail: String

    public var rodou: Bool { ["rodou", "recuperada", "manual"].contains(status) }
    public var rotulo: String {
        ["rodou": "rodou", "recuperada": "rodou ao acordar", "manual": "rodou (manual)", "pulou": "pulou", "erro": "erro"][status] ?? status
    }
}

/// `GET /hoje`: as rotinas do dia e o estudo.
public struct Hoje: Codable, Sendable, Equatable {
    public struct Vaga: Codable, Sendable, Equatable, Identifiable {
        public var routine: Rotina
        public var slot: String
        public var run: ExecucaoDeRotina?
        public var id: String { routine.id + slot }
    }
    public struct Estudo: Codable, Sendable, Equatable {
        public var today: Double
        public var floor: Double
        public var rest_day: Bool
        public var risk: Bool
    }
    public var slots: [Vaga]
    public var study: Estudo?
}

/// Um projeto do Brain com as ações contadas (`BoardProject`, `GET /brain/projects`).
public struct ProjetoDoQuadro: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var path: String
    public var stage: String
    public var area: String
    public var updated: String
    public var directory: String
    /// Estado da tarefa (`pendente`, `em-andamento`, `em-teste`, `concluida`…) → quantas.
    public var tasks: [String: Int]
    public var next: [String]
    /// Decisões, incidentes, entregas e aprendizados na pasta do projeto.
    public var records: [String: Int]?
    public var deadline: String?
    /// Só no `GET /projetos` (a tela Projetos).
    public var objetivo: String?
    public var roadmap: ResumoDoRoadmap?
    public var id: String { name }

    public struct ResumoDoRoadmap: Codable, Sendable, Equatable {
        public var existe: Bool
        public var preenchidas: Int
    }

    public var abertas: Int { ["pendente", "em-andamento", "em-teste"].reduce(0) { $0 + (tasks[$1] ?? 0) } }

    /// A primeira ação aberta, sem os `[[links]]`, o Markdown e os rótulos.
    public var proxima: String? {
        next.first.map(Texto.semRotulos)
    }

    public static let estagios: [(chave: String, rotulo: String)] = [
        ("", "Sem estágio"), ("ideia", "Ideia"), ("planejando", "Planejando"), ("construindo", "Construindo"), ("em-producao", "Em produção"), ("pausado", "Pausado"),
    ]

    /// As colunas do quadro: "Sem estágio" e "Ideia" só aparecem com projeto dentro.
    public static func colunas(_ projetos: [ProjetoDoQuadro]) -> [(chave: String, rotulo: String, projetos: [ProjetoDoQuadro])] {
        estagios.compactMap { e in
            let dentro = projetos.filter { $0.stage == e.chave }.sorted { $0.updated > $1.updated }
            return dentro.isEmpty && (e.chave.isEmpty || e.chave == "ideia") ? nil : (e.chave, e.rotulo, dentro)
        }
    }

    /// As conversas abertas na pasta do projeto.
    public func sessoes(em vivas: [Sessao]) -> [Sessao] {
        let pasta = directory.hasPrefix("~") ? String(directory.dropFirst()) : directory
        guard !pasta.isEmpty else { return [] }
        return vivas.filter { $0.cwd.hasSuffix(pasta) || $0.cwd.contains(pasta + "/") }
    }
}

/// Um precedente de outro projeto que o juiz achou que vale aqui (`Suggestion`, `GET /brain/sugestoes`).
public struct Precedente: Codable, Sendable, Equatable, Identifiable {
    public struct Parecida: Codable, Sendable, Equatable {
        public var title: String
        public var path: String
    }
    public var id: Int
    public var created: Double
    public var source_title: String
    public var source_project: String
    public var target_project: String
    public var title: String
    public var resumo: String
    public var motivo: String
    public var matches: [Parecida]
    /// `pendente`, `aceita` ou `recusada`.
    public var status: String
}

/// O fim da conversa de uma sessão (`SessionGlance`, `GET /sessions/{id}/resumo`).
public struct OlharDaSessao: Codable, Sendable, Equatable {
    public struct Fala: Codable, Sendable, Equatable {
        /// `voce` ou `agente`.
        public var role: String
        public var text: String
    }
    public var ultimas: [Fala]
    public var linhas: [String]
}

/// Uma conta ligada à central de conectores (`ConnectorAccount`).
public struct ContaDeConector: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// `slack`, `clickup`, `notion`, `github`, `google` ou `mcp`.
    public var kind: String
    public var name: String
}

// MARK: - A mesa de cada agente

/// O que um agente está fazendo agora (o `deskOf` do `AgentsRoom.tsx`): a sessão que conta, o estado
/// da sprite, o balão curto e a última fala.
public struct MesaDoAgente: Sendable, Equatable, Identifiable {
    /// `waiting`, `working`, `error`, `done`, `idle` ou `sleeping` (os estados da sprite).
    public var estado: String
    public var agente: Agente
    public var sessao: Sessao?
    public var situacao: String
    public var balao: String
    public var mensagem: String
    public var id: String { agente.id }

    static let ordem = ["waiting": 0, "working": 1, "error": 2, "done": 3, "idle": 4, "sleeping": 5]
    /// Em ação: de pé no Início. O resto descansa.
    public var emAcao: Bool { estado != "idle" && estado != "sleeping" }

    public static func de(_ agente: Agente, sessoes: [Sessao], eventos: [EventoDeAgente], rotinas: [Rotina], agora: Date = Date()) -> MesaDoAgente {
        let proprias = sessoes.filter { $0.agent == agente.id }
        let peso = { (s: Sessao) in ["waiting": 3, "working": 2, "exited": 0][s.status] ?? 1 }
        let sessao = proprias.max { a, b in peso(a) != peso(b) ? peso(a) < peso(b) : (a.created_at ?? 0) < (b.created_at ?? 0) }
        let ids = Set(proprias.map(\.id))
        let ultimo = eventos.first { ids.contains($0.session) || $0.who == agente.name || $0.who.hasPrefix(agente.name + " ") }
        let rotina = rotinas.first { $0.active && ($0.agent == agente.id || $0.agent == agente.name) }
        let fala = ultimo.map { Texto.corrido($0.preview, 160) } ?? ""
        let proxima = Texto.quando(rotina?.next, agora: agora)
        var mesa = MesaDoAgente(estado: "idle", agente: agente, sessao: sessao, situacao: "parado", balao: fala.isEmpty ? "livre agora" : Texto.corrido(fala, 26),
                                mensagem: !fala.isEmpty ? fala : rotina.map { "Dormindo até \(proxima ?? $0.time): \($0.name)." } ?? "Sem conversa ainda. Abra o terminal para chamar.")
        switch sessao?.status {
        case "waiting":
            mesa.estado = "waiting"
            mesa.situacao = sessao?.atencao == "terminou" ? "terminou · esperando você" : "esperando você"
            if fala.isEmpty { mesa.balao = "esperando você" }
        case "working":
            mesa.estado = "working"
            let min = sessao?.status_desde.map { max(0, Int(((agora.timeIntervalSince1970 - $0) / 60).rounded())) } ?? 0
            mesa.situacao = min > 0 ? "trabalhando · \(min) min" : "trabalhando"
            if fala.isEmpty { mesa.balao = "trabalhando…" }
        case "exited":
            let codigo = sessao?.exit_code ?? 0
            mesa.estado = codigo != 0 ? "error" : "done"
            mesa.situacao = codigo != 0 ? "erro · saiu com código \(codigo)" : "concluiu"
        case .some: mesa.situacao = sessao?.hibernando == true ? "hibernando" : "parado"
        case nil:
            if rotina != nil {
                mesa.estado = "sleeping"
                mesa.situacao = "dormindo"
                mesa.balao = proxima.map { "zzz… \($0)" } ?? "zzz…"
            }
        }
        return mesa
    }

    /// Quem pede você primeiro, depois quem trabalha. `noPalco` são até cinco; o resto descansa.
    public static func palco(_ mesas: [MesaDoAgente], ate limite: Int = 5) -> (noPalco: [MesaDoAgente], descansando: [MesaDoAgente]) {
        let ordenadas = mesas.enumerated().sorted { a, b in
            let (x, y) = (ordem[a.element.estado] ?? 9, ordem[b.element.estado] ?? 9)
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
        let ativas = ordenadas.filter(\.emAcao)
        let palco = Array((ativas.isEmpty ? ordenadas : ativas).prefix(limite))
        let ids = Set(palco.map(\.id))
        return (palco, ordenadas.filter { !ids.contains($0.id) })
    }
}

// MARK: - A Entrada

/// Uma coisa que pede o Pedro.
public struct ItemDaEntrada: Sendable, Equatable, Identifiable {
    public enum Tipo: Int, Sendable, CaseIterable {
        case aprovacao, pergunta, erro, entrega, rotina, precedente

        public var rotulo: String { ["aprovação", "pergunta", "erro", "entrega", "rotina", "precedente"][rawValue] }
        /// A cor do tema (`Tema`).
        public var cor: String { ["wait", "wait", "err", "ok", "warn", "acct"][rawValue] }
    }

    public var id: String
    public var tipo: Tipo
    public var agente: Agente?
    public var quem: String
    public var ts: Double
    public var titulo: String
    public var trecho: String
    public var sessao: Sessao?
    public var aprovacao: Aprovacao?
    public var precedente: Precedente?
    public var rotina: Rotina?
}

public enum FiltroDaEntrada: String, Sendable, CaseIterable {
    case tudo, voce, entregas, brain

    public var rotulo: String { ["tudo": "Tudo", "voce": "Pedem você", "entregas": "Entregas", "brain": "Do Brain"][rawValue]! }

    public func passa(_ item: ItemDaEntrada) -> Bool {
        switch self {
        case .tudo: true
        case .voce: [.aprovacao, .pergunta, .erro].contains(item.tipo)
        case .entregas: [.entrega, .rotina].contains(item.tipo)
        case .brain: item.tipo == .precedente
        }
    }
}

public enum Entrada {
    /// Junta aprovações, conversas esperando, saídas com erro, rotinas que falharam e precedentes. Mais urgente
    /// primeiro e, dentro do mesmo tipo, o mais novo.
    public static func montar(aprovacoes: [Aprovacao], sessoes: [Sessao], agentes: [Agente], eventos: [EventoDeAgente], hoje: Hoje?, precedentes: [Precedente]) -> [ItemDaEntrada] {
        let porId = { (id: String?) in id.flatMap { id in agentes.first { $0.id == id } } }
        let porNome = { (quem: String) in agentes.first { $0.name == quem || quem.hasPrefix($0.name + " ") } }
        var itens: [ItemDaEntrada] = aprovacoes.map { a in
            let sessao = sessoes.first { $0.id == a.session }
            let quem = a.who ?? "Um agente"
            return ItemDaEntrada(id: "ap-\(a.id)", tipo: .aprovacao, agente: porNome(quem) ?? porId(sessao?.agent), quem: quem, ts: a.created ?? 0,
                                 titulo: (a.summary ?? "").vazio ? a.tool ?? "ação" : a.summary!, trecho: "quer agir em \(a.account ?? "?") · \(a.tool ?? "?")", sessao: sessao, aprovacao: a)
        }
        for s in sessoes where s.kind == "claude" || s.kind == "codex" {
            let agente = porId(s.agent)
            let quem = agente?.name ?? (s.kind == "claude" ? "Claude Code" : "Codex")
            let titulo = s.title.vazio ? Formato.caminhoCurto(s.cwd) : s.title
            let ts = s.status_desde ?? s.created_at ?? 0
            if s.status == "waiting" {
                let terminou = s.atencao == "terminou"
                let fala = eventos.first { $0.session == s.id }.map { Texto.corrido($0.preview, 200) } ?? ""
                itens.append(.init(id: "s-\(s.id)", tipo: terminou ? .entrega : .pergunta, agente: agente, quem: quem, ts: ts, titulo: titulo,
                                   trecho: !fala.isEmpty ? fala : terminou ? "Terminou e espera você revisar." : "Espera uma resposta sua.", sessao: s))
            } else if s.status == "exited", let codigo = s.exit_code, codigo != 0 {
                itens.append(.init(id: "s-\(s.id)", tipo: .erro, agente: agente, quem: quem, ts: ts, titulo: titulo, trecho: "Saiu com código \(codigo).", sessao: s))
            }
        }
        for vaga in hoje?.slots ?? [] {
            guard let run = vaga.run, run.status == "erro" || run.status == "pulou" else { continue }
            let agente = porId(vaga.routine.agent) ?? (vaga.routine.agent.isEmpty ? nil : porNome(vaga.routine.agent))
            let motivo = run.status == "pulou" ? "O Mac estava dormindo na hora e passou do tempo de recuperar." : "A rotina não abriu."
            itens.append(.init(id: "r-\(run.id)", tipo: .rotina, agente: agente, quem: agente?.name ?? "Rotina", ts: run.ts, titulo: "\(vaga.routine.name) \(run.rotulo)",
                               trecho: run.detail.isEmpty ? motivo : run.detail, rotina: vaga.routine))
        }
        for p in precedentes {
            itens.append(.init(id: "sg-\(p.id)", tipo: .precedente, quem: "Brain · \(p.source_project)", ts: p.created, titulo: p.title,
                               trecho: Texto.corrido(p.motivo.isEmpty ? p.resumo : p.motivo, 200), precedente: p))
        }
        return itens.sorted { a, b in a.tipo != b.tipo ? a.tipo.rawValue < b.tipo.rawValue : a.ts > b.ts }
    }

    /// A frase embaixo da saudação.
    public static func resumo(trabalhando: Int, itens: [ItemDaEntrada], conversas: Int, acoes: Int) -> String {
        let pedem = itens.count { FiltroDaEntrada.voce.passa($0) }
        let entregas = itens.count { $0.tipo == .entrega }
        let partes = [trabalhando > 0 ? "\(trabalhando) trabalhando" : nil,
                      pedem > 0 ? Texto.plural(pedem, "coisa esperando", "coisas esperando") + " você" : nil,
                      entregas > 0 ? Texto.plural(entregas, "entrega para revisar", "entregas para revisar") : nil].compactMap { $0 }
        let abertas = Texto.plural(acoes, "ação aberta", "ações abertas") + " nos projetos."
        if partes.isEmpty { return "Nada pede você agora. \(abertas)" }
        return "\(Texto.lista(partes)). \(Texto.plural(conversas, "conversa aberta", "conversas abertas")) e \(abertas)"
    }
}

// MARK: - Texto

public enum Texto {
    /// Sem os `[[links]]` do Obsidian (fica o texto deles) e sem as marcas do Markdown.
    public static func limpo(_ texto: String) -> String {
        texto.replacing(/\[\[([^\]|]+)\|?([^\]]*)\]\]/) { m in m.2.isEmpty ? m.1 : m.2 }.replacing(/[*_`]/, with: "")
    }

    /// O texto limpo e sem os `#rótulos`: o título de uma tarefa fora do quadro.
    public static func semRotulos(_ texto: String) -> String {
        limpo(texto).replacing(/(^|\s)#[\p{L}\d_\/-]*\p{L}[\p{L}\d_\/-]*/, with: "").trimmingCharacters(in: .whitespaces)
    }

    /// Os `[[links]]` do Obsidian viram links do Markdown com o esquema `metis-nota:`, que o app abre no Brain.
    public static func comNotas(_ texto: String) -> String {
        texto.replacing(/\[\[([^\]|]+)\|?([^\]]*)\]\]/) { m in
            let nome = String(m.1).trimmingCharacters(in: .whitespaces)
            return "[\(m.2.isEmpty ? m.1 : m.2)](metis-nota:\(nome.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))"
        }
    }

    /// O título da nota de um link `metis-nota:` (nil: é outro link).
    public static func nota(_ url: URL) -> String? {
        url.scheme == "metis-nota" ? url.absoluteString.dropFirst("metis-nota:".count).removingPercentEncoding : nil
    }

    /// Texto de uma linha com negrito, código e links (o título de um cartão, uma linha da atividade).
    public static func emLinha(_ texto: String) -> AttributedString {
        let opcoes = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: comNotas(texto), options: opcoes)) ?? AttributedString(texto)
    }

    /// Numa linha só, sem Markdown (do link fica o texto), cortado com reticências.
    public static func corrido(_ texto: String, _ limite: Int) -> String {
        let uma = texto.replacing(/!?\[([^\]\n]+)\]\([^)\s]+\)/) { $0.1 }.replacing(/\s+/, with: " ").replacing(/[*_`#>]/, with: "").trimmingCharacters(in: .whitespaces)
        guard uma.count > limite else { return uma }
        return uma.prefix(limite - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// "Aurora, Imu e Paladino"
    public static func lista(_ itens: [String]) -> String {
        itens.count <= 1 ? itens.first ?? "" : itens.dropLast().joined(separator: ", ") + " e " + itens.last!
    }

    public static func plural(_ n: Int, _ um: String, _ muitos: String) -> String { "\(n) \(n == 1 ? um : muitos)" }

    public static func saudacao(_ data: Date, _ cal: Calendar = .current) -> String {
        switch cal.component(.hour, from: data) {
        case 5..<12: "Bom dia"
        case 12..<18: "Boa tarde"
        default: "Boa noite"
        }
    }

    /// "agora", "5 min", "3 h", "4 d".
    public static func faz(_ ts: Double, agora: Date = Date()) -> String {
        let min = max(0, Int(((agora.timeIntervalSince1970 - (ts > 1e12 ? ts / 1000 : ts)) / 60).rounded()))
        if min < 1 { return "agora" }
        if min < 60 { return "\(min) min" }
        let h = Int((Double(min) / 60).rounded())
        return h < 24 ? "\(h) h" : "\(Int((Double(h) / 24).rounded())) d"
    }

    /// Uma data do núcleo: com fuso, com frações ou sem fuso (a hora daqui).
    public static func data(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        for o: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            f.formatOptions = o
            if let d = f.date(from: iso) { return d }
        }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        for formato in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = formato
            if let d = local.date(from: iso) { return d }
        }
        return nil
    }

    public static func hora(_ data: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: data)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "hoje 09:00", "amanhã 09:00", "qui 25/12 09:00" (nil: sem data).
    public static func quando(_ iso: String?, agora: Date = Date()) -> String? {
        guard let d = data(iso) else { return nil }
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: agora) { return "hoje \(hora(d))" }
        if let amanha = cal.date(byAdding: .day, value: 1, to: agora), cal.isDate(d, inSameDayAs: amanha) { return "amanhã \(hora(d))" }
        let c = cal.dateComponents([.weekday, .day, .month], from: d)
        return "\(Rotina.dias[((c.weekday ?? 2) + 5) % 7]) \(String(format: "%02d/%02d", c.day ?? 0, c.month ?? 0)) \(hora(d))"
    }

    /// "qua, 23 de dezembro"
    public static func dia(_ data: Date) -> String {
        let c = Calendar.current.dateComponents([.weekday, .day, .month], from: data)
        let meses = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]
        return "\(Rotina.dias[((c.weekday ?? 2) + 5) % 7]), \(c.day ?? 0) de \(meses[(c.month ?? 1) - 1])"
    }
}

extension String {
    var vazio: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

// MARK: - Rotas

extension Nucleo {
    public func hoje() async throws -> Hoje { try await get("/hoje") }

    public func rotinas() async throws -> [Rotina] {
        struct R: Decodable { var routines: [Rotina] }
        return try await get("/rotinas", como: R.self).routines
    }

    /// Cria (id vazio) ou grava a rotina.
    public func gravar(_ rotina: Rotina) async throws -> Rotina {
        try await enviar(rotina.id.isEmpty ? "POST" : "PUT", rotina.id.isEmpty ? "/rotinas" : "/rotinas/\(Nucleo.codificar(rotina.id))", json: rotina.corpo)
    }

    public func apagarRotina(_ id: String) async throws { try await enviar("DELETE", "/rotinas/\(Nucleo.codificar(id))") }
    public func rodarRotina(_ id: String) async throws -> ExecucaoDeRotina { try await enviar("POST", "/rotinas/\(Nucleo.codificar(id))/rodar") }

    public func quadroDeProjetos() async throws -> [ProjetoDoQuadro] { try await get("/brain/projects") }

    /// Muda o estágio do projeto no Brain.
    public func estagio(_ projeto: String, _ estagio: String) async throws -> ProjetoDoQuadro {
        try await enviar("PUT", "/brain/projects/\(Nucleo.codificar(projeto))/stage", json: ["stage": estagio])
    }

    public func eventosDosAgentes(_ limite: Int = 150) async throws -> [EventoDeAgente] {
        struct R: Decodable { var eventos: [EventoDeAgente] }
        return try await get("/atividade/eventos?limite=\(limite)&sessao=", como: R.self).eventos
    }

    public func precedentes() async throws -> [Precedente] { try await get("/brain/sugestoes?project=&status=pendente&nota=") }

    /// Aceitar vira decisão no projeto alvo, pelo `brain.py`.
    public func aceitar(_ precedente: Int, titulo: String, resumo: String) async throws -> Precedente {
        try await enviar("POST", "/brain/sugestoes/\(precedente)/aceitar", json: ["titulo": titulo, "resumo": resumo])
    }

    public func recusar(_ precedente: Int) async throws -> Precedente { try await enviar("POST", "/brain/sugestoes/\(precedente)/recusar") }

    public func olhar(_ sessao: String) async throws -> OlharDaSessao { try await get("/sessions/\(Nucleo.codificar(sessao))/resumo") }

    public func mensagem(_ sessao: String, _ texto: String) async throws {
        try await enviar("POST", "/sessions/\(Nucleo.codificar(sessao))/mensagem", json: ["texto": texto])
    }

    public func aprovacoes() async throws -> [Aprovacao] { try await get("/aprovacoes") }
    public func decidir(_ aprovacao: String, aprovar: Bool) async throws { try await enviar("POST", "/aprovacoes/\(Nucleo.codificar(aprovacao))", json: ["aprovar": aprovar]) }

    public func conectores() async throws -> [ContaDeConector] {
        struct R: Decodable { var accounts: [ContaDeConector] }
        return try await get("/conectores", como: R.self).accounts
    }

    public func grafoDoBrain() async throws -> GrafoDoBrain { try await get("/brain/graph") }

    /// A pose pintada do estado (v1.12.0) ou, sem ela, a sprite parada.
    public func sprite(agente: Agente, estado: String) -> URL? {
        guard agente.sprite == true else { return nil }
        guard agente.poses?.contains(estado) == true else { return sprite(agente: agente) }
        return endereco("/agents/\(Nucleo.codificar(agente.id))/pose/\(estado)", query: ["v": String(Int(agente.updated_at ?? 0))])
    }
}
