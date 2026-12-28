import Foundation

/// Uso do plano: provedor (`claude`, `codex`) → conta → limites (`Usage`).
public typealias Uso = [String: [String: LimitesDaConta]]
/// Contas por provedor (`Accounts`).
public typealias Contas = [String: ContasDaCLI]

/// Os eventos do núcleo (`CoreEvent` do `types.ts`, publicados no WebSocket `/events`) que a base
/// do app usa. O resto chega como `.outro(tipo)` e é ignorado: a lista só cresce, tela a tela.
public enum Evento: Sendable, Equatable {
    case ola(versao: String?, sessoes: [Sessao], projetos: [Projeto], agentes: [Agente], uso: Uso, contas: Contas)
    case sessaoCriada(Sessao)
    case sessaoFechada(String)
    case sessaoEstado(id: String, status: String, desde: Double?, atencao: String?)
    case sessaoRenomeada(id: String, titulo: String)
    case sessaoHibernada(id: String, hibernando: Bool)
    /// F2: o app em que o terminal está aberto agora (`janela`, `nativa` ou nil).
    case sessaoDono(id: String, dono: String?)
    /// Etapa 6: a linha de estado do Claude (contexto usado, custo, modelo e força).
    case sessaoLinha(id: String, linha: LinhaDeEstado)
    /// Hook do agente: `Stop` (terminou) ou `Notification` (espera você), com o aviso pronto (v1.16.0).
    case gancho(id: String, nome: String, mensagem: String?, aviso: TextoDoAviso?)
    case projetos([Projeto])
    case agentes([Agente])
    case barra(BarraLateral)
    case ajustes(Ajustes)
    case uso(Uso)
    case contas(Contas)
    case aplicar(Aplicar)
    case atualizacao(nova: String, versao: String)
    case aprovacao(Aprovacao, aviso: TextoDoAviso?)
    /// Etapa 7a: a aprovação foi decidida (aqui ou na outra janela).
    case aprovacaoDecidida(String)
    case conectores([ContaDeConector])
    /// Etapa 7a: uma linha nova da atividade dos agentes (`activity.event`).
    case atividade(EventoDeAgente)
    /// Etapa 9a: um desenho do estúdio andou (`sprite.job`).
    case sprite(TrabalhoDeSprite)
    /// Etapa 7a: algo mudou no núcleo e quem mostra relê (o tique do `useHarness`).
    case mudou(Assunto)
    /// Etapa 7b: a fila da coluna Auto e os lotes do Kanban, inteiros a cada mudança.
    case auto(FilaDoAuto)
    case lotes([Lote])
    /// Etapa 7c: as portas abertas de cada sessão.
    case portas([String: [Int]])
    /// O `graphify update` de uma worktree acabou (o erro, se deu).
    case grafoDoCodigo(raiz: String, erro: String?)
    case perfis
    case temas
    /// Etapa 7d: os atalhos ou os comandos salvos mudaram (aqui, na outra janela ou no arquivo).
    case atalhos
    case comandos
    /// A versão nova sendo montada em segundo plano, e o fim de um lançamento.
    case preparo(InfoVersao.Preparo)
    case lancamento(Lancamento)
    /// Etapa 9e: uma execução começou ou acabou, um passo dela andou, uma versão entrou no ar, ou o YAML não abre.
    case execucao(Int, automacao: String, estado: String, erro: String?)
    case passoDaExecucao(Int)
    case automacaoPublicada(String)
    case automacaoQuebrada(String, erro: String)
    /// F2: um agente pede o navegador pela central (`browser.command`).
    case navegadorComando(ComandoNavegador)
    /// F2: o `metis web <endereço>` de um terminal (`open-web`).
    case abrirWeb(url: String, cwd: String?)
    /// F2: os perfis do navegador mudaram (`navegador.perfis`).
    case navegadorPerfis
    case outro(String)

    /// O que mudou, para cada tela reler só o que usa.
    public enum Assunto: Sendable, Hashable { case brain, rotinas, precedentes, artefatos, worktrees, estudo, notebook }

    private struct Envelope: Decodable { var type: String }

    /// Lê um evento do texto JSON do WebSocket (nil: não é um evento).
    public static func ler(_ dados: Data) -> Evento? {
        let leitor = JSONDecoder()
        guard let tipo = try? leitor.decode(Envelope.self, from: dados).type else { return nil }
        func ler<T: Decodable>(_: T.Type) -> T? { try? leitor.decode(T.self, from: dados) }
        switch tipo {
        case "hello":
            struct Ola: Decodable {
                var version: String?
                var sessions: [Sessao]
                var usage: Uso?
                var accounts: Contas?
                var projects: [Projeto]?
                var agents: [Agente]?
            }
            guard let o = ler(Ola.self) else { return nil }
            return .ola(versao: o.version, sessoes: o.sessions, projetos: o.projects ?? [], agentes: o.agents ?? [],
                        uso: o.usage ?? [:], contas: o.accounts ?? [:])
        case "session.created":
            struct E: Decodable { var session: Sessao }
            return ler(E.self).map { .sessaoCriada($0.session) }
        case "session.closed":
            struct E: Decodable { var id: String }
            return ler(E.self).map { .sessaoFechada($0.id) }
        case "session.status":
            struct E: Decodable { var id: String; var status: String; var status_desde: Double?; var atencao: String? }
            return ler(E.self).map { .sessaoEstado(id: $0.id, status: $0.status, desde: $0.status_desde, atencao: $0.atencao) }
        case "session.renamed":
            struct E: Decodable { var id: String; var title: String }
            return ler(E.self).map { .sessaoRenomeada(id: $0.id, titulo: $0.title) }
        case "session.hibernate":
            struct E: Decodable { var id: String; var hibernando: Bool }
            return ler(E.self).map { .sessaoHibernada(id: $0.id, hibernando: $0.hibernando) }
        case "session.dono":
            struct E: Decodable { var id: String; var dono: String? }
            return ler(E.self).map { .sessaoDono(id: $0.id, dono: $0.dono) }
        case "session.statusline":
            struct E: Decodable { var id: String; var statusline: LinhaDeEstado }
            return ler(E.self).map { .sessaoLinha(id: $0.id, linha: $0.statusline) }
        case "session.hook":
            struct E: Decodable { var id: String; var name: String; var message: String?; var aviso: TextoDoAviso? }
            return ler(E.self).map { .gancho(id: $0.id, nome: $0.name, mensagem: $0.message, aviso: $0.aviso) }
        case "projects":
            struct E: Decodable { var projects: [Projeto] }
            return ler(E.self).map { .projetos($0.projects) }
        case "agents":
            struct E: Decodable { var agents: [Agente] }
            return ler(E.self).map { .agentes($0.agents) }
        case "barra":
            struct E: Decodable { var barra: BarraLateral }
            return ler(E.self).map { .barra($0.barra) }
        case "prefs":
            struct E: Decodable { var prefs: Ajustes }
            return ler(E.self).map { .ajustes($0.prefs) }
        case "usage":
            struct E: Decodable { var usage: Uso }
            return ler(E.self).map { .uso($0.usage) }
        case "accounts":
            struct E: Decodable { var accounts: Contas }
            return ler(E.self).map { .contas($0.accounts) }
        case "aplicar":
            struct E: Decodable { var aplicar: Aplicar }
            return ler(E.self).map { .aplicar($0.aplicar) }
        case "atualizacao":
            struct E: Decodable { var nova: String; var versao: String }
            return ler(E.self).map { .atualizacao(nova: $0.nova, versao: $0.versao) }
        case "approval":
            struct E: Decodable { var approval: Aprovacao; var aviso: TextoDoAviso? }
            return ler(E.self).map { .aprovacao($0.approval, aviso: $0.aviso) }
        case "approval.done":
            struct E: Decodable { var id: String }
            return ler(E.self).map { .aprovacaoDecidida($0.id) }
        case "connectors":
            struct E: Decodable { var accounts: [ContaDeConector] }
            return ler(E.self).map { .conectores($0.accounts) }
        case "activity.event":
            struct E: Decodable { var item: EventoDeAgente }
            return ler(E.self).map { .atividade($0.item) }
        case "brain.changed", "kanban.tarefa": return .mudou(.brain)
        case "sprite.job":
            struct E: Decodable { var job: TrabalhoDeSprite }
            return ler(E.self).map { .sprite($0.job) }
        case "routines", "routine.run": return .mudou(.rotinas)
        case "study", "estudo.mudou", "estudo.agente": return .mudou(.estudo)
        case "notebooklm", "notebooklm.caderno": return .mudou(.notebook)
        case "suggestions": return .mudou(.precedentes)
        case "artefatos": return .mudou(.artefatos)
        case "worktrees": return .mudou(.worktrees)
        case "ports":
            struct E: Decodable { var ports: [String: [Int]] }
            return ler(E.self).map { .portas($0.ports) }
        case "codigo.grafo":
            struct E: Decodable { var root: String; var status: String; var detalhe: String? }
            return ler(E.self).map { .grafoDoCodigo(raiz: $0.root, erro: $0.status == "erro" ? $0.detalhe ?? "o graphify update falhou" : nil) }
        case "kanban.auto": return ler(FilaDoAuto.self).map { .auto($0) }
        case "kanban.lotes":
            struct E: Decodable { var lotes: [Lote] }
            return ler(E.self).map { .lotes($0.lotes) }
        case "perfis":
            return .perfis
        case "temas-app":
            return .temas
        case "atalhos": return .atalhos
        case "comandos": return .comandos
        case "preparo":
            struct E: Decodable { var preparo: InfoVersao.Preparo }
            return ler(E.self).map { .preparo($0.preparo) }
        case "lancamento":
            struct E: Decodable { var lancamento: Lancamento }
            return ler(E.self).map { .lancamento($0.lancamento) }
        case "automation.run":
            struct E: Decodable { var run: Int; var automation: String; var status: String; var error: String? }
            return ler(E.self).map { .execucao($0.run, automacao: $0.automation, estado: $0.status, erro: $0.error) }
        case "automation.step":
            struct E: Decodable { var run: Int }
            return ler(E.self).map { .passoDaExecucao($0.run) }
        case "automation.published":
            struct E: Decodable { var automation: String }
            return ler(E.self).map { .automacaoPublicada($0.automation) }
        case "automation.error":
            struct E: Decodable { var automation: String; var error: String? }
            return ler(E.self).map { .automacaoQuebrada($0.automation, erro: $0.error ?? "") }
        case "browser.command":
            return ler(ComandoNavegador.self).map { .navegadorComando($0) }
        case "open-web":
            struct E: Decodable { var url: String?; var cwd: String? }
            return ler(E.self).map { .abrirWeb(url: $0.url ?? "", cwd: $0.cwd) }
        case "navegador.perfis":
            return .navegadorPerfis
        default:
            return .outro(tipo)
        }
    }
}

/// O WebSocket `/events?token=…`: o `hello` primeiro, depois cada evento. Quem consome trata a
/// queda (o núcleo reiniciou ou saiu) relendo o `runtime.json` e abrindo de novo.
public final class ConexaoEventos: NSObject, @unchecked Sendable, URLSessionWebSocketDelegate {
    private let endereco: URL
    private var tarefa: URLSessionWebSocketTask?
    private var sessao: URLSession?

    public init?(runtime: Runtime) {
        guard var partes = URLComponents(string: runtime.url) else { return nil }
        partes.scheme = partes.scheme == "https" ? "wss" : "ws"
        partes.path = "/events"
        partes.queryItems = [URLQueryItem(name: "token", value: runtime.token)]
        guard let url = partes.url else { return nil }
        endereco = url
    }

    /// Os eventos até a ligação cair (o fluxo termina com o erro).
    public func eventos() -> AsyncThrowingStream<Evento, Error> {
        let sessao = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        let tarefa = sessao.webSocketTask(with: endereco)
        tarefa.maximumMessageSize = 32 * 1024 * 1024  // o hello traz todas as sessões e o uso
        self.sessao = sessao
        self.tarefa = tarefa
        tarefa.resume()
        return AsyncThrowingStream { continuacao in
            @Sendable func ler() {
                tarefa.receive { resultado in
                    switch resultado {
                    case .success(let mensagem):
                        let dados: Data? = switch mensagem {
                        case .string(let texto): Data(texto.utf8)
                        case .data(let dados): dados
                        @unknown default: nil
                        }
                        if let dados, let evento = Evento.ler(dados) { continuacao.yield(evento) }
                        ler()
                    case .failure(let erro):
                        continuacao.finish(throwing: erro)
                    }
                }
            }
            ler()
            continuacao.onTermination = { _ in
                tarefa.cancel(with: .goingAway, reason: nil)
                sessao.invalidateAndCancel()
            }
        }
    }

    public func fechar() {
        tarefa?.cancel(with: .goingAway, reason: nil)
        sessao?.invalidateAndCancel()
    }
}
