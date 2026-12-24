import AppKit
import MetisNucleo
import SwiftUI

/// As telas da barra lateral. As que ainda não foram portadas mostram de que fase elas são.
enum Tela: Hashable {
    case inicio, projetos, kanban, quadros, artefatos, brain, agentes, estudo, automacoes, conectores
    case ajustes(SecaoAjustes)
    /// F2: a tela de Terminais (cartões de worktree, abas e divisão). `.terminal` e `.projeto` são
    /// pedidos para ela: viram `.terminais` com a aba ou a worktree escolhida.
    case terminais
    case terminal(String)
    case projeto(String)

    static let navegacao: [(tela: Tela, rotulo: String, simbolo: String, atalho: Character)] = [
        (.inicio, "Início", "house", "1"),
        (.projetos, "Projetos", "map", "2"),
        (.kanban, "Kanban", "rectangle.split.3x1", "3"),
        (.quadros, "Quadros", "square.on.square.dashed", "4"),
        (.artefatos, "Artefatos", "doc.richtext", "5"),
        (.brain, "Brain", "brain", "6"),
        (.agentes, "Agentes", "person.3", "7"),
        (.estudo, "Estudo", "graduationcap", "8"),
        (.automacoes, "Automações", "point.3.connected.trianglepath.dotted", "9"),
        (.conectores, "Conectores", "powerplug", "0"),
    ]

    var rotulo: String {
        switch self {
        case .ajustes: "Ajustes"
        case .terminais: "Terminais"
        case .terminal: "Terminal"
        case .projeto: "Projeto"
        default: Tela.navegacao.first { $0.tela == self }?.rotulo ?? ""
        }
    }

    /// Em que fase do plano (docs/MIGRACAO-SWIFT.md, seção 6) a tela chega ao app nativo.
    var fase: String {
        switch self {
        case .terminais, .terminal, .projeto: "F2"
        case .inicio, .projetos, .kanban, .artefatos, .conectores: "F3"
        default: "F4"
        }
    }
}

enum SecaoAjustes: String, CaseIterable, Hashable {
    case nucleo, aparencia, app, navegador, recursos, sobre

    var rotulo: String {
        switch self {
        case .nucleo: "Núcleo e perfis"
        case .aparencia: "Aparência"
        case .app: "Este app"
        case .navegador: "Navegador"
        case .recursos: "Recursos"
        case .sobre: "Sobre"
        }
    }

    var simbolo: String {
        switch self {
        case .nucleo: "server.rack"
        case .aparencia: "paintpalette"
        case .app: "macwindow"
        case .navegador: "globe"
        case .recursos: "cpu"
        case .sobre: "info.circle"
        }
    }
}

enum Conexao: Equatable {
    case conectando, noAr, fora

    var rotulo: String {
        switch self {
        case .conectando: "conectando"
        case .noAr: "núcleo no ar"
        case .fora: "núcleo fora do ar"
        }
    }
}

/// O estado do app ligado ao núcleo (o `useHarness` da tela React, no que a base usa): a ligação,
/// os eventos ao vivo, o tema, os perfis e a troca de versão. Uma instância só, da janela e dos menus.
@MainActor @Observable
final class EstadoApp {
    let pedido: Pedido

    // Ligação
    var conexao: Conexao = .conectando
    var nucleo: Nucleo?
    var perfil: Perfil = .ativo()
    var erro: String?
    /// O que está acontecendo agora (reiniciando o núcleo, trocando de perfil), para a tela travar.
    var ocupado: String?
    var versaoNucleo: String?
    /// O perfil escolhido no menu, esperando a confirmação em Ajustes → Núcleo e perfis.
    var perfilPedido: String?

    // Dados ao vivo
    var sessoes: [String: Sessao] = [:]
    var agentes: [Agente] = []
    var projetos: [Projeto] = []
    var barra = BarraLateral()
    var uso: Uso = [:]
    var contas: Contas = [:]
    var perfis: EstadoDosPerfis?
    var ajustes: Ajustes?
    var temas: [TemaDoNucleo] = []

    // Etapa 7a: o que pede o Pedro (a Entrada), a atividade dos agentes e o que mudou no núcleo.
    var aprovacoes: [Aprovacao] = []
    var conectores: [ContaDeConector] = []
    var atividade: [EventoDeAgente] = []
    /// Sobe quando o assunto muda no núcleo: quem mostra relê com `.task(id:)`.
    private(set) var mudancas: [Evento.Assunto: Int] = [:]
    /// Um aviso curto no pé da janela, que some sozinho.
    private(set) var recado: String?
    @ObservationIgnored private var apagarRecado: Task<Void, Never>?
    let inicio = InicioEstado()
    /// Etapa 7c: as cópias dos artefatos que os agentes publicaram.
    let artefatos = ArtefatosEstado()
    /// Etapa 7c: o painel da worktree (Mudanças, Arquivos, Portas, Brain, Contexto) e as notas da revisão.
    @ObservationIgnored private(set) var painel: PainelEstado!
    /// Etapa 7b: o Kanban (as tarefas, a coluna Auto, os lotes e o cartão aberto).
    @ObservationIgnored private(set) var kanban: KanbanEstado!

    // Tela
    var tela: Tela = .inicio {
        didSet {
            switch tela {
            case .terminal(let id): tela = .terminais; terminais.selecionar(id)
            case .projeto(let id): tela = .terminais; terminais.abrirProjeto(id)
            default: break
            }
        }
    }
    /// F2: a tela de Terminais (as worktrees, as abas, a divisão e os terminais abertos aqui).
    @ObservationIgnored private(set) var terminais: TerminaisEstado!
    var tema: Tema = .dracula
    var temaNome = "dracula"
    var barraRecolhida = Preferencias.casa.bool(forKey: "barra.recolhida") {
        didSet { Preferencias.casa.set(barraRecolhida, forKey: "barra.recolhida") }
    }

    // A troca de versão (A4)
    var aplicar: Aplicar?
    private var acompanhando = false
    /// O núcleo separa a janela da nativa da do app atual (F1); sem isso, ela só olha.
    var entendeNativa = false

    // Ajustes deste app, guardados nele (não no núcleo): a MÊTIS atual segue dona deles até a troca.
    var avisosLigados = Preferencias.casa.bool(forKey: "avisos.ligados") {
        didSet {
            Preferencias.casa.set(avisosLigados, forKey: "avisos.ligados")
            if avisosLigados { Avisos.pedirPermissao() }
        }
    }
    var capturaLigada = Preferencias.casa.bool(forKey: "captura.ligada") {
        didSet {
            Preferencias.casa.set(capturaLigada, forKey: "captura.ligada")
            Captura.compartilhada.ligar(capturaLigada, estado: self)
        }
    }

    /// F2: o navegador embutido (abas, perfis, comandos dos agentes).
    let navegador = Navegador()

    private var eventos: ConexaoEventos?
    private var laco: Task<Void, Never>?
    private let freio = Atualizacao.Freio(intervalo: 20)
    private var abriu = false
    private var abriuWeb = false
    private var acaoFeita = false
    /// Já ligou alguma vez nesta abertura (daí em diante, só sobe núcleo depois de três falhas).
    private var jaLigou = false
    /// Muda a cada troca de núcleo de propósito: a ligação que cai por causa dela não é queda.
    private var geracao = 0
    private var monitor: Any?

    init(pedido: Pedido) {
        self.pedido = pedido
        terminais = TerminaisEstado(app: self)
        painel = PainelEstado(app: self)
        kanban = KanbanEstado(app: self)
        // No init o `didSet` da tela não roda: o pedido de aba ou de projeto vai direto aos Terminais.
        switch pedido.telaInicial {
        case .terminal(let id)?: tela = .terminais; terminais.selecionar(id)
        case .projeto(let id)?: tela = .terminais; terminais.abrirProjeto(id)
        case let outra?: tela = outra
        case nil: break
        }
        navegador.estado = self
    }

    /// A worktree da tela em que você está: o painel do navegador mostra as abas dela. Vazio: todas.
    /// Na tela de Terminais (F2, para onde `.terminal` e `.projeto` vão), é a worktree da aba em foco
    /// ou, sem aba, a worktree aberta na coluna; a raiz sai pela mesma regra dos comandos dos agentes
    /// (`Worktree.raiz(de:)`), para a aba que um agente abre aparecer no painel da worktree dele.
    var raizDoContexto: String {
        switch tela {
        case .terminais:
            return Worktree.raizDosTerminais(cwdDaAba: terminais.focada.flatMap { sessoes[$0]?.cwd }, lugar: terminais.lugar)
        case .terminal(let id): return sessoes[id].map { Worktree.raiz(de: $0.cwd) } ?? ""
        case .projeto(let id): return projetos.first { $0.id == id }.map { Worktree.raiz(de: $0.path) } ?? ""
        default: return ""
        }
    }

    var executavel: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }
    var pid: Int32 { ProcessInfo.processInfo.processIdentifier }
    var emPacote: Bool { executavel.contains(".app/") }

    var sessoesVivas: [Sessao] {
        sessoes.values.filter(\.viva).sorted { ($0.created_at ?? 0) < ($1.created_at ?? 0) }
    }

    // MARK: - Ligar

    func iniciar() {
        guard laco == nil else { return }
        if capturaLigada { Captura.compartilhada.ligar(true, estado: self) }
        if avisosLigados { Avisos.pedirPermissao() }
        Avisos.aoClicar = { [weak self] alvo in self?.abrirAlvo(alvo) }
        olharAtividade()
        laco = Task { await manterLigado() }
    }

    /// Liga, ouve os eventos e, quando a ligação cai, procura o núcleo de novo (o mesmo endereço, o
    /// que o ajudante da versão nova subiu ou o que a outra janela reiniciou, com outro token).
    private func manterLigado() async {
        var falhas = 0
        while !Task.isCancelled {
            if nucleo == nil {
                let perfil = Perfil.ativo()
                // Ao abrir, sobe na hora (como a MÊTIS atual); depois de uma queda, espera 30 s, como o
                // `core_reconnect` da casca Tauri: quem derrubou (o Reiniciar ou a troca de perfil da
                // outra janela, o ajudante da versão nova) sobe outro, e subir antes duplicaria o núcleo.
                let podeSubir = (!jaLigou || falhas >= 30) && !trocando
                do {
                    let runtime = try await Task.detached { () throws -> Runtime? in
                        if let achado = Ligacao.noAr(perfil) { return achado }
                        return podeSubir ? try Ligacao.ligar(perfil).runtime : nil
                    }.value
                    // Enquanto procurava, a troca de perfil (ou o Reiniciar) pode ter entregado outro.
                    if let runtime, nucleo == nil {
                        self.perfil = perfil
                        nucleo = Nucleo(runtime: runtime)
                        erro = nil
                    }
                } catch {
                    self.erro = error.localizedDescription
                }
            }
            let geracaoDaLigacao = geracao
            if let nucleo, let conexao = ConexaoEventos(runtime: nucleo.runtime) {
                eventos = conexao
                do {
                    for try await evento in conexao.eventos() {
                        if self.conexao != .noAr {
                            self.conexao = .noAr
                            jaLigou = true
                            falhas = 0
                        }
                        receber(evento)
                    }
                } catch {}
            }
            // O núcleo foi trocado de propósito (perfil, Reiniciar): liga no novo, sem contar queda.
            if geracao != geracaoDaLigacao {
                falhas = 0
                continue
            }
            conexao = .fora
            falhas += 1
            // Na primeira queda, a ligação pode ter caído só por um instante: tenta o mesmo endereço.
            if falhas > 1 { nucleo = nil }
            try? await Task.sleep(for: .milliseconds(falhas == 1 ? 300 : 1000))
        }
    }

    /// Durante a troca de versão (e a de perfil), quem sobe o núcleo é outro: o app só espera.
    private var trocando: Bool { aplicar?.estado == "aplicando" || ocupado != nil }

    // MARK: - Eventos

    func receber(_ evento: Evento) {
        switch evento {
        case .ola(let versao, let lista, let projetos, let agentes, let uso, let contas):
            sessoes = Dictionary(uniqueKeysWithValues: lista.map { ($0.id, $0) })
            self.projetos = projetos
            self.agentes = agentes
            self.uso = uso
            self.contas = contas
            versaoNucleo = versao
            terminais.comecarLeitura()
            terminais.sessoesMudaram()
            Task { await aoLigar() }
        case .sessaoCriada(let sessao):
            sessoes[sessao.id] = sessao
            terminais.sessoesMudaram()
        case .sessaoFechada(let id):
            sessoes[id] = nil
            terminais.sessoesMudaram()
        case .sessaoEstado(let id, let status, let desde, let atencao):
            sessoes[id]?.status = status
            if let desde { sessoes[id]?.status_desde = desde }
            sessoes[id]?.atencao = atencao
        case .sessaoRenomeada(let id, let titulo):
            sessoes[id]?.title = titulo
        case .sessaoHibernada(let id, let hibernando):
            sessoes[id]?.hibernando = hibernando
        case .sessaoLinha(let id, let linha): sessoes[id]?.statusline = linha
        case .sessaoDono(let id, let dono):
            sessoes[id]?.dono = dono
            terminais.donoMudou(id, dono)
        case .gancho(let id, let nome, let mensagem, let aviso):
            avisarGancho(sessao: id, nome: nome, mensagem: mensagem, aviso: aviso)
        case .projetos(let lista):
            projetos = lista
            Task { await terminais.lerWorktrees() }
        case .agentes(let lista): agentes = lista
        case .barra(let estado): barra = estado
        case .ajustes(let novos): aplicarAjustes(novos)
        case .uso(let novo): uso = novo
        case .contas(let novas): contas = novas
        case .aplicar(let estado):
            aplicar = estado
            acompanharTroca()
        case .atualizacao(let nova, let versao):
            avisar(titulo: "MÊTIS \(nova) pronta", subtitulo: "Atualização da MÊTIS",
                   texto: "Você usa a v\(versao). Entra sozinha quando ninguém estiver trabalhando, ou ao abrir a MÊTIS.",
                   alvo: "versao:", grupo: "versao", tipo: nil)
        case .aprovacaoDecidida(let id): aprovacoes.removeAll { $0.id == id }
        case .conectores(let contas): conectores = contas
        case .atividade(let evento): atividade = Array(([evento] + atividade.filter { $0.id != evento.id }).prefix(300))
        case .mudou(let assunto):
            mudancas[assunto, default: 0] += 1
            if assunto == .artefatos { Task { await artefatosMudaram() } }
        case .portas(let portas): for (id, lista) in portas where sessoes[id] != nil && sessoes[id]?.ports != lista { sessoes[id]?.ports = lista }
        case .grafoDoCodigo(let raiz, let erro): painel.grafo = (raiz, erro, (painel.grafo?.vez ?? 0) + 1)
        case .aprovacao(let aprovacao, let aviso):
            let id = aprovacao.id
            aprovacoes = aprovacoes.filter { $0.id != id } + [aprovacao]
            if let aviso { avisar(titulo: aviso.titulo, subtitulo: aviso.subtitulo, texto: aviso.texto ?? "", alvo: "aprovacao:\(id)", grupo: "aprovacao", tipo: "aprovacao") }
        case .auto(let fila): kanban.fila = fila
        case .lotes(let lotes): kanban.lotes = lotes
        case .perfis:
            Task { perfis = try? await nucleo?.perfis() }
        case .temas:
            Task { await carregarTema() }
        case .navegadorComando(let comando):
            navegador.receber(comando)
        case .abrirWeb(let url, let cwd):
            Task { await navegador.abrirWeb(url: url, cwd: cwd) }
        case .navegadorPerfis:
            Task { await navegador.carregarPerfis() }
        case .outro: break
        }
    }

    /// Ao (re)ligar: a janela se apresenta, os dados que o hello não traz e, na primeira ligação
    /// desta abertura do app, o gatilho `abertura` da versão pronta (A4).
    private func aoLigar() async {
        guard let nucleo else { return }
        // Cada leitura por si: uma resposta lenta não segura o tema nem o resto da tela.
        async let tema: Void = carregarTema()
        async let leituras: Void = lerAoLigar(nucleo)
        await tema
        terminais.atender(pedido)
        let estado = try? await nucleo.estadoAplicar()
        // Um núcleo de antes da F1 tomaria esta janela pela da MÊTIS atual (e a troca de versão
        // trocaria o app errado): a ele, a nativa não se apresenta, não manda atividade nem pede troca.
        entendeNativa = estado?.clientes?.contains("nativa") == true
        if entendeNativa { try? await nucleo.apresentarJanela(pid: pid, executavel: executavel) }
        await leituras
        if let web = pedido.web, !abriuWeb {
            abriuWeb = true
            let aba = navegador.abrir(web, raiz: raizDoContexto)
            navegador.aberto = true
            if pedido.design { aba.ligarDesign(true) }
        }
        if let e = estado, aplicar == nil || aplicar?.estado != "aplicando" {
            aplicar = e
            acompanharTroca()
        }
        if let paleta = pedido.paleta, !acaoFeita { terminais.paleta = paleta == "pular" ? .pular : .tudo }
        if let arquivo = pedido.eventos, !acaoFeita, let texto = try? String(contentsOfFile: arquivo, encoding: .utf8) {
            texto.split(separator: "\n").compactMap { Evento.ler(Data($0.utf8)) }.forEach(receber)
        }
        if let acao = pedido.acao, !acaoFeita {
            acaoFeita = true
            if acao == "reiniciar" { reiniciarNucleo() }
            if acao.hasPrefix("perfil:") { trocarPerfil(String(acao.dropFirst(7))) }
        }
        guard !abriu, entendeNativa else { return }
        abriu = true
        if emPacote && !pedido.semAbertura {
            if let resposta = try? await nucleo.aplicar(gatilho: "abertura", pid: pid, executavel: executavel), let estado = resposta.aplicar {
                aplicar = estado
                acompanharTroca()
            }
        }
    }

    private func lerAoLigar(_ nucleo: Nucleo) async {
        async let barra = try? nucleo.barra()
        async let perfis = try? nucleo.perfis()
        async let aprovacoes = try? nucleo.aprovacoes()
        async let contas = try? nucleo.conectores()
        async let eventos = try? nucleo.eventosDosAgentes()
        async let auto: Void = kanban.lerAuto(nucleo)
        async let dosPerfis: Void = navegador.carregarPerfis()
        if let b = await barra { self.barra = b }
        self.perfis = await perfis
        if let lidas = await aprovacoes { self.aprovacoes = lidas }
        if let c = await contas { conectores = c }
        if let e = await eventos { atividade = e }
        _ = await (auto, dosPerfis)
        await navegador.lerDono()
    }

    // MARK: - Recados e aprovações

    func avisarAqui(_ texto: String) {
        recado = texto
        apagarRecado?.cancel()
        apagarRecado = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { recado = nil }
        }
    }

    /// Um pedido ao núcleo a partir de um botão: o erro vira recado.
    func pedir(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo else { return avisarAqui("O núcleo está fora do ar.") }
        Task {
            do { try await acao(nucleo) } catch { avisarAqui(error.localizedDescription) }
        }
    }

    func decidir(_ aprovacao: Aprovacao, aprovar: Bool) {
        pedir { nucleo in
            try await nucleo.decidir(aprovacao.id, aprovar: aprovar)
            self.aprovacoes.removeAll { $0.id == aprovacao.id }
        }
    }

    /// Abre uma nota do Brain pelo título. A tela do Brain chega na etapa 9: até lá, no Obsidian.
    func abrirNota(_ titulo: String) {
        pedir { nucleo in
            let cofre = try await nucleo.pastaDoBrain()
            var endereco = URLComponents(string: "obsidian://open")!
            endereco.queryItems = [.init(name: "vault", value: URL(fileURLWithPath: cofre).lastPathComponent), .init(name: "file", value: titulo)]
            if let url = endereco.url { NSWorkspace.shared.open(url) }
        }
    }

    /// O terminal de uma sessão do Auto ou de um lote, se ela ainda está aberta.
    func verTerminal(_ id: String) {
        if sessoes[id] != nil { tela = .terminal(id) } else { avisarAqui("Essa sessão já foi fechada.") }
    }

    /// Um link clicado: `[[nota]]` abre no Brain; endereço, no navegador da MÊTIS (ou no do Mac, com `fora`).
    func abrirLink(_ url: URL, fora: Bool = false) {
        if let nota = Texto.nota(url) { return abrirNota(nota) }
        // Artefato com cópia aqui abre num painel ao lado; sem cópia, segue como um link qualquer.
        if !fora, let copia = CopiaDeArtefato.achar(artefatos.copias, url.absoluteString), copia.pronto {
            return terminais.abrirArtefato(copia.url.isEmpty ? url.absoluteString : copia.url, aoLado: tela == .terminais ? terminais.focada.flatMap { sessoes[$0]?.id } : nil)
        }
        guard !fora, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { NSWorkspace.shared.open(url); return }
        navegador.abrir(url.absoluteString, raiz: raizDoContexto)
        navegador.aberto = true
    }

    /// Artefato novo (ou com versão nova) de um terminal aberto entra sozinho ao lado dele. A primeira leitura só
    /// marca o que já existia.
    private func artefatosMudaram() async {
        let antes = artefatos.lido ? Dictionary(artefatos.copias.map { ($0.id, $0.edicao) }) { a, _ in a } : nil
        await artefatos.ler(nucleo)
        guard let antes else { return }
        for a in artefatos.copias where antes[a.id] != a.edicao && a.pronto && !a.url.isEmpty {
            guard let de = a.transcript, !de.isEmpty, let s = sessoes.values.first(where: { $0.statusline?.transcript == de }) else { continue }
            terminais.abrirArtefato(a.url, aoLado: s.id, quieto: true)
            if tela != .terminais || terminais.lugarDaAba(s.id) != terminais.lugar { avisarAqui("\(s.title) publicou “\(a.nome)”: está ao lado do terminal dele.") }
        }
    }

    // MARK: - Tema

    func carregarTema() async {
        guard let nucleo else { return }
        if let ajustes = try? await nucleo.ajustes() { self.ajustes = ajustes }
        temas = (try? await nucleo.temas()) ?? temas
        // Núcleo de antes da F1 (sem o ajuste `tema`): fica o último escolhido aqui.
        let doNucleo = ajustes?.tema.flatMap { $0.isEmpty ? nil : $0 }
        escolherTema(pedido.tema ?? doNucleo ?? Preferencias.casa.string(forKey: "tema"))
    }

    /// Relê os ajustes do núcleo (depois de gravar um; o evento `prefs` também chega).
    func lerAjustes() async {
        guard let nucleo, let novos = try? await nucleo.ajustes() else { return }
        aplicarAjustes(novos)
    }

    private func aplicarAjustes(_ novos: Ajustes) {
        let mudouTema = novos.tema != ajustes?.tema
        let mudouTerminal = novos.tema_terminal != ajustes?.tema_terminal
        ajustes = novos
        if mudouTema && pedido.tema == nil { escolherTema(novos.tema) }
        if mudouTerminal { terminais.repintar() }
    }

    /// `dracula`, `grafite`, `claro` ou `tema:<id>` (o nome da tela React; aceita o id sem o prefixo).
    func escolherTema(_ nome: String?) {
        let nome = (nome ?? "").isEmpty ? "dracula" : nome!
        let id = nome.hasPrefix("tema:") ? String(nome.dropFirst(5)) : nome
        if let daCasa = Tema.daCasa.first(where: { $0.id == id }) {
            tema = daCasa
        } else if let doNucleo = temas.first(where: { $0.id == id }),
                  let dados = try? JSONEncoder().encode(doNucleo), let lido = try? Tema.doNucleo(dados) {
            tema = lido
        } else {
            tema = Tema.escolher(id, pasta: perfil.pasta)
        }
        temaNome = Tema.daCasa.contains { $0.id == tema.id } ? tema.id : "tema:\(tema.id)"
        terminais?.repintar()
    }

    var opcoesDeTema: [(nome: String, rotulo: String)] {
        Tema.daCasa.map { ($0.id, $0.nome) } + temas.map { ("tema:\($0.id)", $0.nome) }
    }

    /// Troca o tema e grava no núcleo: a MÊTIS atual aberta ao lado segue (o ajuste `tema`).
    func trocarTema(_ nome: String) {
        escolherTema(nome)
        Preferencias.casa.set(temaNome, forKey: "tema")
        Task { try? await nucleo?.gravarTema(temaNome) }
    }

    func proximoTema() {
        let lista = opcoesDeTema.map(\.nome)
        let atual = lista.firstIndex(of: temaNome) ?? -1
        trocarTema(lista[(atual + 1) % max(lista.count, 1)])
    }

    // MARK: - Núcleo e perfis

    /// Reinicia o núcleo (versão nova do código): os agentes seguem vivos no guardião, e o novo sobe no
    /// mesmo endereço e com o mesmo token (a MÊTIS atual se religa sozinha).
    func reiniciarNucleo() {
        guard let runtime = nucleo?.runtime, ocupado == nil else { return }
        ocupado = "Reiniciando o núcleo…"
        let perfil = perfil
        Task {
            do {
                let novo = try await Task.detached { try Ligacao.reiniciar(runtime, perfil: perfil) }.value
                trocarNucleo(Nucleo(runtime: novo))
            } catch {
                erro = error.localizedDescription
            }
            ocupado = nil
        }
    }

    /// Troca de perfil: fecha os terminais deste e abre o núcleo do outro.
    func trocarPerfil(_ id: String) {
        guard let runtime = nucleo?.runtime, ocupado == nil else { return }
        ocupado = "Trocando de perfil…"
        Task {
            do {
                let novo = try await Task.detached { try Ligacao.trocarPerfil(runtime, para: id) }.value
                perfil = .ativo()
                sessoes = [:]
                trocarNucleo(Nucleo(runtime: novo))
            } catch {
                erro = error.localizedDescription
            }
            ocupado = nil
        }
    }

    /// Passa a falar com outro núcleo: a ligação de eventos de agora fecha e o laço abre a do novo.
    private func trocarNucleo(_ novo: Nucleo) {
        geracao += 1
        nucleo = novo
        abriu = true  // a abertura já passou: a troca não é gatilho
        eventos?.fechar()
    }

    /// Outra janela (ou o ajudante) trocou o núcleo: procura o que está no ar agora.
    func religar() {
        geracao += 1
        nucleo = nil
        eventos?.fechar()
    }

    var outrasJanelas: Bool {
        // Sem como saber pelo núcleo quem mais está ligado, a pergunta é pelo app da MÊTIS atual.
        NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.lastPathComponent == "MÊTIS.app" }
    }

    // MARK: - Versão nova (A4)

    func atualizarAgora(forcar: Bool = false) async -> [String] {
        guard let nucleo else { return ["o núcleo está fora do ar"] }
        guard entendeNativa else { return ["este núcleo é de antes da MÊTIS nativa: atualize pela MÊTIS atual"] }
        do {
            let resposta = try await nucleo.aplicar(gatilho: "agora", pid: pid, executavel: executavel, forcar: forcar)
            if let estado = resposta.aplicar {
                aplicar = estado
                acompanharTroca()
            }
            return resposta.motivos
        } catch {
            return [error.localizedDescription]
        }
    }

    func fecharNovidades() {
        aplicar?.visto = true
        Task { try? await nucleo?.aplicarVisto() }
    }

    /// Com a troca andando, o passo vem do arquivo do ajudante (o núcleo cai no meio). No `abrindo`,
    /// a nativa fecha sozinha se o app dela foi trocado; no fim, se segue aberta, se religa.
    private func acompanharTroca() {
        guard Atualizacao.modo(aplicar) == .passos, !acompanhando else { return }
        acompanhando = true
        let pasta = perfil.pasta
        Task {
            defer { acompanhando = false }
            while let atual = aplicar, atual.estado == "aplicando" {
                try? await Task.sleep(for: .milliseconds(500))
                if let lido = Atualizacao.lerArquivo(pasta) { aplicar = lido }
                guard let agora = aplicar else { break }
                if Atualizacao.deveFechar(agora, pid: pid) {
                    try? await Task.sleep(for: .milliseconds(600))
                    NSApp.terminate(nil)
                    return
                }
            }
            if let fim = aplicar, Atualizacao.deveReligar(fim) { religar() }
        }
    }

    // MARK: - Atividade e avisos

    /// A4: tecla ou clique na janela conta como atividade (no máximo um aviso a cada 20 s).
    private func olharAtividade() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] evento in
            if let self, self.entendeNativa, self.freio.pode() { Task { try? await self.nucleo?.atividade() } }
            return evento
        }
    }

    private func avisarGancho(sessao id: String, nome: String, mensagem: String?, aviso: TextoDoAviso?) {
        guard let sessao = sessoes[id], sessao.kind != "shell" else { return }
        let pasta = URL(fileURLWithPath: sessao.cwd).lastPathComponent
        if nome == "Stop" {
            avisar(titulo: aviso?.titulo ?? "\(sessao.title) terminou", subtitulo: aviso?.subtitulo, texto: aviso?.texto ?? pasta,
                   alvo: "sessao:\(id)", grupo: id, tipo: "terminou")
        } else if nome == "Notification", !(mensagem ?? "").lowercased().hasPrefix("claude is waiting for your input") {
            avisar(titulo: aviso?.titulo ?? "\(sessao.title) espera você", subtitulo: aviso?.subtitulo,
                   texto: aviso?.texto ?? (mensagem ?? pasta), alvo: "sessao:\(id)", grupo: id, tipo: "espera")
        }
    }

    /// Aviso do Mac por este app, só com o ajuste ligado e a janela sem foco (com ela na frente, a
    /// tela já mostra). Respeita os ajustes de avisos do núcleo (os mesmos da MÊTIS atual).
    private func avisar(titulo: String, subtitulo: String?, texto: String, alvo: String, grupo: String, tipo: String?) {
        guard avisosLigados, !NSApp.isActive else { return }
        let regras = ajustes?.avisos
        if regras?.silencio == true { return }
        switch tipo {
        case "terminou": if regras?.terminou == false { return }
        case "espera": if regras?.espera == false { return }
        case "aprovacao": if regras?.aprovacao == false { return }
        default: break
        }
        Avisos.mostrar(Avisos.Aviso(titulo: titulo, texto: texto, subtitulo: subtitulo ?? "", som: regras?.som ?? true, alvo: alvo, grupo: grupo))
    }

    /// Clicar num aviso traz a janela e abre o que ele avisou.
    func abrirAlvo(_ alvo: String) {
        NSApp.activate()
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        if alvo.hasPrefix("sessao:") {
            tela = .terminal(String(alvo.dropFirst(7)))
        } else if alvo.hasPrefix("versao:") {
            tela = .ajustes(.sobre)
        }
    }
}
