import AppKit
import MetisNucleo
import SwiftUI

/// O estado da tela de Terminais (F2), a parte do `App.tsx` da MÊTIS atual que cuida dos terminais:
/// a worktree em que se está, a divisão da tela de cada uma (guardada), as abas recentes (⌘J), o
/// terminal flutuante e os terminais abertos aqui (os hóspedes).
///
/// **Um app por sessão:** a sessão que aparece num painel daqui é trazida da MÊTIS atual (o núcleo
/// fecha o terminal dela lá) e fica aqui enquanto o hóspede existir: até fechar a sessão, escolher
/// "Devolver à MÊTIS atual", sair do app ou ela ser a mais antiga fora da tela passando de
/// `maximoAbertos`. Solta, a MÊTIS atual religa sozinha.
@MainActor @Observable
final class TerminaisEstado {
    enum Paleta: Equatable { case tudo, pular }

    @ObservationIgnored unowned let app: EstadoApp

    /// A worktree escolhida ("" = fora dos projetos).
    var lugar: String = UserDefaults.standard.string(forKey: "terminais.lugar") ?? "" {
        didSet { UserDefaults.standard.set(lugar, forKey: "terminais.lugar") }
    }
    /// A divisão de cada worktree, no formato da tela React.
    var divisoes: [String: Divisao] = TerminaisEstado.lerDivisoes() {
        didSet { TerminaisEstado.gravar(divisoes, "terminais.divisoes") }
    }
    var recentes: [String] = UserDefaults.standard.stringArray(forKey: "terminais.recentes") ?? [] {
        didSet { UserDefaults.standard.set(recentes, forKey: "terminais.recentes") }
    }
    var recolhidos: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "terminais.recolhidos") ?? []) {
        didSet { UserDefaults.standard.set(Array(recolhidos), forKey: "terminais.recolhidos") }
    }
    /// Worktrees de cada projeto (id do projeto → lista), lidas a cada 15 s.
    var worktrees: [String: [Worktree]] = [:]
    var flutuanteAberto = false
    var flutuanteFocado = false
    var paleta: Paleta?
    var historicoAberto = false
    var filtro = ""
    var filtroEstado: Set<String> = []
    var aviso: String?
    /// Mudou o tema ou a letra: os hóspedes se repintam.
    var aparencia: AparenciaDoTerminal

    @ObservationIgnored private(set) var hospedes: [String: HospedeDoTerminal] = [:]
    /// Etapa 6: a conversa e a barra de entrada de cada agente, guardadas enquanto a sessão existe.
    @ObservationIgnored private var conversas: [String: ConversaDaSessao] = [:]
    @ObservationIgnored private var barras: [String: BarraDoAgente] = [:]
    /// Conversa ou terminal, escolhido à mão em cada sessão; sem escolha, vale o padrão deste Mac.
    private(set) var vistas: [String: VistaDoAgente] = [:]
    /// O menu do agente que você mandou voltar para a conversa (some quando ele fecha).
    private(set) var menuDispensado: Set<String> = []
    var vistaPadrao = VistaDoAgente(rawValue: UserDefaults.standard.string(forKey: "terminais.vista") ?? "") ?? .conversa {
        didSet { UserDefaults.standard.set(vistaPadrao.rawValue, forKey: "terminais.vista") }
    }
    @ObservationIgnored private var lendo: Task<Void, Never>?
    @ObservationIgnored private var abaPedida: String?
    @ObservationIgnored private var projetoPedido: String?
    @ObservationIgnored private var atendeu = false

    /// Quantos terminais ficam ligados aqui fora da tela antes de o mais antigo voltar à MÊTIS atual.
    static let maximoAbertos = 12

    init(app: EstadoApp) {
        self.app = app
        aparencia = AparenciaDoTerminal(tema: app.tema, terminal: nil, tamanho: CGFloat(UserDefaults.standard.double(forKey: "terminal.letra").nonZero ?? 13))
    }

    // MARK: - Leitura

    /// As abas: as sessões vivas e encerradas, menos o flutuante, na ordem em que nasceram.
    var abas: [Sessao] {
        app.sessoes.values.filter { $0.tag != "float" }.sorted { ($0.created_at ?? 0, $0.id) < ($1.created_at ?? 0, $1.id) }
    }

    var flutuante: Sessao? { app.sessoes.values.first { $0.tag == "float" } }

    func lugarDe(_ pasta: String) -> Lugar? { Lugar.de(pasta, projetos: app.projetos, worktrees: worktrees) }

    /// A worktree de uma aba ("" = fora dos projetos).
    func lugarDaAba(_ id: String) -> String? {
        guard let sessao = app.sessoes[id] else { return nil }
        return lugarDe(sessao.cwd)?.worktree.path ?? ""
    }

    var lugarAtual: Lugar? {
        for projeto in app.projetos {
            if let w = worktrees[projeto.id]?.first(where: { $0.path == lugar }) { return Lugar(projeto: projeto, worktree: w) }
        }
        return nil
    }

    var rotuloDoLugar: String {
        guard let l = lugarAtual else { return "Fora dos projetos" }
        return "\(app.barra.nomes[l.projeto.id] ?? l.projeto.name) · \(app.barra.nomes[l.worktree.path] ?? l.worktree.rotulo)"
    }

    /// A aba mais nova de uma worktree que não esteja na lista.
    func maisNova(em lugar: String, exceto: Set<String> = []) -> String? {
        abas.reversed().first { !exceto.contains($0.id) && lugarDaAba($0.id) == lugar }?.id
    }

    /// A divisão de uma worktree; a que nunca foi mexida mostra a aba mais nova dela num painel só
    /// (id fixo, para o foco não se perder a cada desenho).
    func divisao(_ lugar: String) -> Divisao {
        divisoes[lugar] ?? Divisao.uma(maisNova(em: lugar), id: "base:\(lugar)")
    }

    var atual: Divisao { divisao(lugar) }

    /// A aba em foco: a do flutuante (com ele focado) ou a do painel em foco.
    var focada: String? {
        if flutuanteFocado, flutuanteAberto, let f = flutuante { return f.id }
        return Divisao.aba(atual.raiz, folha: atual.foco)
    }

    func mudar(_ lugar: String, _ f: (Divisao) -> Divisao) {
        let antes = divisao(lugar)
        let depois = f(antes)
        if depois != antes || divisoes[lugar] == nil { divisoes[lugar] = depois }
    }

    // MARK: - Hóspedes (os terminais abertos aqui)

    /// O hóspede da sessão, ligado (tomando a sessão da MÊTIS atual) na primeira vez que aparece.
    func hospede(_ id: String) -> HospedeDoTerminal {
        if let h = hospedes[id] {
            h.ultimaVez = Date()
            return h
        }
        let h = HospedeDoTerminal(sessao: id, tipo: app.sessoes[id]?.kind ?? "shell", runtimeAtual: { [weak app] in app?.nucleo?.runtime }, aparencia: aparencia)
        h.vista.aoSoltarArquivos = { [weak self, weak h] caminhos in
            guard let self, let h else { return }
            // No agente, o arquivo vira anexo da barra; no shell, o caminho colado.
            if h.tipo == "shell" { h.colar(Caminhos.citar(caminhos) + " ") } else { barra(id).anexar(caminhos) }
        }
        h.aoAbrirLink = { [weak self] url in self?.abrirLink(url, fora: false) }
        hospedes[id] = h
        h.ligar(tomar: true)
        soltarAntigos(mantendo: id)
        return h
    }

    /// Solta os hóspedes mais antigos que não estão à vista, acima do máximo.
    private func soltarAntigos(mantendo id: String) {
        guard hospedes.count > Self.maximoAbertos else { return }
        let visiveis = Set(divisoes.values.flatMap { Divisao.abasVisiveis($0.raiz) } + [id] + (flutuante.map { [$0.id] } ?? []))
        let candidatos = hospedes.values.filter { !visiveis.contains($0.sessaoId) }.sorted { $0.ultimaVez < $1.ultimaVez }
        for h in candidatos.prefix(hospedes.count - Self.maximoAbertos) { devolver(h.sessaoId) }
    }

    /// "Devolver à MÊTIS atual": solta o terminal daqui (a MÊTIS atual religa quando a folga passar).
    func devolver(_ id: String) {
        hospedes.removeValue(forKey: id)?.desligar()
    }

    /// Volta a mostrar a sessão aqui, tomando da MÊTIS atual.
    func trazer(_ id: String) { hospedes[id]?.ligar(tomar: true) }

    func repintar() {
        aparencia = AparenciaDoTerminal(tema: app.tema, terminal: app.ajustes?.tema_terminal, tamanho: aparencia.tamanho)
        for h in hospedes.values { h.aplicar(aparencia) }
    }

    func mudarLetra(_ tamanho: CGFloat) {
        UserDefaults.standard.set(Double(tamanho), forKey: "terminal.letra")
        aparencia.tamanho = min(24, max(9, tamanho))
        for h in hospedes.values { h.aplicar(aparencia) }
    }

    // MARK: - Eventos do núcleo

    /// A lista de sessões mudou: aba fechada sai da divisão de todas as worktrees (a vizinha cresce),
    /// e o terminal dela sai daqui. Só com o núcleo no ar e sem troca andando (A2: reiniciando, as
    /// sessões fecham e voltam com o mesmo id; a divisão fica como está).
    func sessoesMudaram() {
        guard app.conexao == .noAr, app.ocupado == nil else { return }
        for id in hospedes.keys where app.sessoes[id] == nil { devolver(id) }
        conversas = conversas.filter { app.sessoes[$0.key] != nil }
        barras = barras.filter { app.sessoes[$0.key] != nil }
        let existe: (String) -> Bool = { [app] id in app.sessoes[id] != nil && app.sessoes[id]?.tag != "float" }
        var novas = divisoes
        var mudou = false
        for (lugar, d) in divisoes {
            let depois = Divisao.podar(d, existe: existe) { [self] visiveis in maisNova(em: lugar, exceto: visiveis) }
            if depois != d { novas[lugar] = depois; mudou = true }
        }
        if mudou { divisoes = novas }
        if flutuante == nil { flutuanteAberto = false; flutuanteFocado = false }
        let lugaresLidos = !worktrees.isEmpty || app.projetos.isEmpty
        if let pedida = abaPedida, app.sessoes[pedida] != nil, lugaresLidos {
            abaPedida = nil
            selecionar(pedida)
        }
        if let pedido = projetoPedido, lugaresLidos {
            projetoPedido = nil
            abrirProjeto(pedido)
        }
    }

    /// `session.dono`: a MÊTIS atual largou a sessão (religa aqui, se estava lá) ou a tomou.
    func donoMudou(_ id: String, _ dono: String?) {
        if dono != "janela" { hospedes[id]?.outroAppLargou() }
    }

    // MARK: - Worktrees

    func comecarLeitura() {
        guard lendo == nil else { return }
        lendo = Task { [weak self] in
            while !Task.isCancelled {
                await self?.lerWorktrees()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    func lerWorktrees() async {
        guard let nucleo = app.nucleo else { return }
        var lidas: [String: [Worktree]] = [:]
        await withTaskGroup(of: (String, [Worktree]?).self) { grupo in
            for projeto in app.projetos {
                grupo.addTask { (projeto.id, try? await nucleo.worktrees(projeto: projeto.id)) }
            }
            for await (id, lista) in grupo { lidas[id] = lista ?? worktrees[id] ?? [] }
        }
        if lidas != worktrees { worktrees = lidas }
        sessoesMudaram()
    }

    // MARK: - Ações

    /// Vai para a tela de outra worktree ("" = fora dos projetos).
    func irPara(_ lugar: String) {
        self.lugar = lugar
        flutuanteFocado = false
        app.tela = .terminais
    }

    func abrirProjeto(_ id: String) {
        guard let projeto = app.projetos.first(where: { $0.id == id }), worktrees[id] != nil else {
            projetoPedido = id
            app.tela = .terminais
            return
        }
        let lista = worktrees[id] ?? []
        if lista.contains(where: { $0.path == lugar }) { return irPara(lugar) }
        irPara(lista.first(where: { $0.main == true })?.path ?? lista.first?.path ?? projeto.path)
    }

    /// Mostra a aba: na tela da worktree dela; se já está num painel, foca o painel; senão, ocupa o
    /// painel em foco. A aba de uma sessão que ainda não chegou fica pedida até chegar.
    func selecionar(_ id: String, lugar pedido: String? = nil) {
        if flutuante?.id == id {
            flutuanteAberto = true
            flutuanteFocado = true
            app.tela = .terminais
            return
        }
        guard app.sessoes[id] != nil, pedido != nil || !worktrees.isEmpty || app.projetos.isEmpty else {
            abaPedida = id
            app.tela = .terminais
            return
        }
        flutuanteFocado = false
        let onde = pedido ?? lugarDaAba(id) ?? lugar
        if onde != lugar { lugar = onde }
        mudar(onde) { d in
            if let ali = Divisao.folhaComAba(d.raiz, id) { return Divisao(raiz: d.raiz, foco: ali) }
            return Divisao(raiz: Divisao.porAba(d.raiz, folha: d.foco, id), foco: d.foco)
        }
        tocar(id)
        app.tela = .terminais
        focarDepois(id)
    }

    func tocar(_ id: String) {
        recentes = Recentes.tocar(recentes, id)
        if app.sessoes[id]?.hibernando == true, let nucleo = app.nucleo {
            Task { try? await nucleo.acordar(id) }
        }
    }

    func focarFolha(_ folha: String) {
        flutuanteFocado = false
        mudar(lugar) { d in d.foco == folha ? d : Divisao(raiz: d.raiz, foco: folha) }
        if let aba = Divisao.aba(atual.raiz, folha: folha) { tocar(aba); focarDepois(aba) }
    }

    /// Clique do mouse na janela: se caiu num terminal daqui, o painel dele vira o painel em foco
    /// (o SwiftTerm fica com o clique, e o SwiftUI não o vê).
    func clique(_ evento: NSEvent) {
        for (id, h) in hospedes where h.vista.window === evento.window && h.vista.window != nil && !h.vista.isHidden {
            let ponto = h.vista.convert(evento.locationInWindow, from: nil)
            if h.vista.bounds.contains(ponto) { return focouTerminal(id) }
        }
    }

    /// O clique no terminal (ou na conversa, ou na barra) pôs o foco nele: o painel dele vira o painel em foco.
    func focouTerminal(_ id: String) {
        if flutuante?.id == id {
            if !flutuanteFocado { flutuanteFocado = true }
            return
        }
        if let folha = Divisao.folhaComAba(atual.raiz, id), folha != atual.foco || flutuanteFocado {
            flutuanteFocado = false
            mudar(lugar) { Divisao(raiz: $0.raiz, foco: folha) }
            tocar(id)
        }
    }

    func focarDepois(_ id: String) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.mostraConversa(id) { self.barras[id]?.focar() } else { self.hospedes[id]?.focar() }
            }
        }
    }

    /// Divide o painel em foco; o novo puxa a aba mais nova desta worktree que não está à vista.
    func dividir(_ lado: Lado) {
        mudar(lugar) { d in
            let proxima = maisNova(em: lugar, exceto: Set(Divisao.abasVisiveis(d.raiz)))
            let (raiz, criada) = Divisao.dividir(d.raiz, folha: d.foco, lado: lado, aba: proxima)
            return Divisao(raiz: raiz, foco: criada)
        }
        if let aba = focada { focarDepois(aba) }
    }

    /// Tira o painel da divisão (a sessão continua aberta, em outra aba).
    func tirarPainel(_ folha: String? = nil) {
        mudar(lugar) { d in
            let alvo = folha ?? d.foco
            guard let raiz = Divisao.tirar(d.raiz, folha: alvo) else { return d }
            let perto = Lado.allCases.compactMap { Divisao.vizinho(d.raiz, de: alvo, lado: $0) }.first { Divisao.temFolha(raiz, $0) }
            let foco = d.foco != alvo && Divisao.temFolha(raiz, d.foco) ? d.foco : (perto ?? Divisao.folhas(raiz)[0].id)
            return Divisao(raiz: raiz, foco: foco)
        }
        if let aba = focada { focarDepois(aba) }
    }

    func juntarTudo() {
        mudar(lugar) { d in
            if case .folha = d.raiz { return d }
            return Divisao.uma(Divisao.aba(d.raiz, folha: d.foco))
        }
    }

    func moverFoco(_ lado: Lado) {
        if let outro = Divisao.vizinho(atual.raiz, de: atual.foco, lado: lado) { focarFolha(outro) }
    }

    /// Soltar uma aba num painel: no meio troca, na borda divide.
    func soltar(_ aba: String, em folha: String, lado: Lado?) {
        mudar(lugar) { d in
            let propria = Divisao.folhaComAba(d.raiz, aba)
            if propria == folha { return Divisao(raiz: d.raiz, foco: folha) }
            guard let lado else { return Divisao(raiz: Divisao.porAba(d.raiz, folha: folha, aba), foco: folha) }
            let base = propria.flatMap { Divisao.tirar(d.raiz, folha: $0) } ?? d.raiz
            guard Divisao.temFolha(base, folha) else { return d }
            let (raiz, criada) = Divisao.dividir(base, folha: folha, lado: lado, aba: aba)
            return Divisao(raiz: raiz, foco: criada)
        }
        focarDepois(aba)
    }

    func mudarRazao(_ divisao: String, _ razao: Double) {
        mudar(lugar) { d in Divisao(raiz: Divisao.mudarRazao(d.raiz, divisao: divisao, para: razao), foco: d.foco) }
    }

    /// ⌘1 a ⌘9: a aba de número n desta worktree (as abas daqui primeiro, como a barra mostra).
    func irParaAba(_ n: Int) {
        let daqui = abas.filter { lugarDaAba($0.id) == lugar }
        if n - 1 < daqui.count { selecionar(daqui[n - 1].id) }
    }

    /// A pasta onde o terminal novo nasce: a worktree escolhida, ou a pasta pessoal.
    var pastaAqui: String { lugar.isEmpty ? NSHomeDirectory() : lugar }

    /// Terminal novo (Claude, Codex ou shell) na worktree escolhida, já num painel.
    func criar(_ tipo: String) {
        guard let nucleo = app.nucleo else { return }
        let onde = lugar
        let pasta = pastaAqui
        Task {
            do {
                let sessao = try await nucleo.criarSessao(NovaSessao(kind: tipo, cwd: pasta))
                app.sessoes[sessao.id] = sessao
                selecionar(sessao.id, lugar: onde)
            } catch {
                aviso = "Não deu para abrir o terminal: \(error.localizedDescription)"
            }
        }
    }

    /// ⌃`: o terminal flutuante (um shell fora das worktrees, por cima da tela).
    func alternarFlutuante() {
        if flutuanteAberto {
            flutuanteAberto = false
            flutuanteFocado = false
            if let aba = focada { focarDepois(aba) }
            return
        }
        app.tela = .terminais
        if let f = flutuante {
            flutuanteAberto = true
            flutuanteFocado = true
            focarDepois(f.id)
            return
        }
        guard let nucleo = app.nucleo else { return }
        let pasta = pastaAqui
        Task {
            do {
                let sessao = try await nucleo.criarSessao(NovaSessao(kind: "shell", cwd: pasta, title: "Flutuante", tag: "float"))
                app.sessoes[sessao.id] = sessao
                flutuanteAberto = true
                flutuanteFocado = true
                focarDepois(sessao.id)
            } catch {
                aviso = "Não deu para abrir o terminal flutuante: \(error.localizedDescription)"
            }
        }
    }

    /// Fecha a sessão (o processo termina). Agente vivo pede confirmação.
    func fechar(_ id: String) {
        guard let sessao = app.sessoes[id], let nucleo = app.nucleo else { return }
        if sessao.kind != "shell" && sessao.viva {
            let alerta = NSAlert()
            alerta.messageText = "Fechar \(sessao.title)?"
            alerta.informativeText = "O agente para agora. A conversa fica no histórico (Retomar uma conversa)."
            alerta.addButton(withTitle: "Fechar")
            alerta.addButton(withTitle: "Cancelar")
            guard alerta.runModal() == .alertFirstButtonReturn else { return }
        }
        Task { try? await nucleo.fecharSessao(id) }
    }

    /// O agente saiu: sessão nova na mesma pasta e conta, no mesmo lugar da tela.
    func reiniciar(_ id: String, continuar: Bool) {
        guard let nucleo = app.nucleo else { return }
        Task {
            do {
                let nova = try await nucleo.reiniciarSessao(id, continuar: continuar)
                trocarSessao(id, por: nova)
            } catch {
                aviso = "Não deu para reiniciar: \(error.localizedDescription)"
            }
        }
    }

    /// Uma sessão nova toma o lugar de outra na tela (reiniciou, trocou o modelo): o painel, o rascunho
    /// da barra e a vista escolhida passam para ela.
    func trocarSessao(_ id: String, por nova: Sessao) {
        app.sessoes[nova.id] = nova
        guard nova.id != id else { return }
        if let barra = barras.removeValue(forKey: id) {
            barra.mudarPara(nova.id)
            barras[nova.id] = barra
        }
        if let conversa = conversas.removeValue(forKey: id) {
            conversa.esquecerEnviada()
            conversas[nova.id] = conversa
        }
        vistas[nova.id] = vistas.removeValue(forKey: id)
        var novas = divisoes
        for (l, d) in divisoes { novas[l] = Divisao(raiz: Divisao.trocarAba(d.raiz, de: id, para: nova.id), foco: d.foco) }
        divisoes = novas
        selecionar(nova.id)
    }

    // MARK: - Conversa e barra (etapa 6)

    func conversa(_ id: String) -> ConversaDaSessao {
        if let c = conversas[id] { return c }
        let c = ConversaDaSessao()
        conversas[id] = c
        return c
    }

    func barra(_ id: String) -> BarraDoAgente {
        if let b = barras[id] { return b }
        let b = BarraDoAgente(sessao: id, app: app)
        barras[id] = b
        return b
    }

    /// A conversa está na frente do terminal? Um menu do agente traz o terminal até ele fechar (ou até
    /// você voltar à conversa).
    func mostraConversa(_ id: String) -> Bool {
        guard let s = app.sessoes[id], s.kind != "shell", (vistas[id] ?? vistaPadrao) == .conversa else { return false }
        return hospedes[id]?.menuAberto != true || menuDispensado.contains(id)
    }

    /// O terminal está na frente só por causa do menu do agente.
    func menuTrouxeOTerminal(_ id: String) -> Bool {
        (vistas[id] ?? vistaPadrao) == .conversa && hospedes[id]?.menuAberto == true && !menuDispensado.contains(id)
    }

    func mostrar(_ vista: VistaDoAgente, em id: String) {
        vistas[id] = vista
        if vista == .conversa, hospedes[id]?.menuAberto == true { menuDispensado.insert(id) } else { menuDispensado.remove(id) }
        focarDepois(id)
    }

    /// ⌘⇧T: alterna conversa e terminal no agente em foco.
    func alternarVista() {
        guard let id = focada, app.sessoes[id]?.kind != "shell" else { return }
        mostrar(mostraConversa(id) ? .terminal : .conversa, em: id)
    }

    func menuFechou(_ id: String) { menuDispensado.remove(id) }

    /// ⌘F: busca no que está à vista no painel em foco.
    func buscar(_ pedido: String? = nil) {
        guard let id = pedido ?? focada else { return }
        if mostraConversa(id) { conversa(id).buscaAberta = true } else { hospedes[id]?.buscar() }
    }

    /// Link da conversa ou do terminal: numa aba do navegador embutido; `fora`, no navegador do Mac.
    func abrirLink(_ url: URL, fora: Bool) {
        if fora { NSWorkspace.shared.open(url); return }
        app.navegador.abrir(url.absoluteString, raiz: app.raizDoContexto)
        app.navegador.aberto = true
    }

    func renomear(_ id: String, _ titulo: String) {
        let limpo = titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !limpo.isEmpty, let nucleo = app.nucleo else { return }
        Task { try? await nucleo.renomear(id, titulo: limpo) }
    }

    /// Retoma uma conversa do histórico na pasta e na conta dela.
    func retomar(_ item: ItemDoHistorico) async -> String? {
        guard let nucleo = app.nucleo else { return "O núcleo está fora do ar." }
        let titulo = item.titulo.count > 32 ? String(item.titulo.prefix(31)).trimmingCharacters(in: .whitespaces) + "…" : item.titulo
        do {
            let sessao = try await nucleo.criarSessao(NovaSessao(kind: item.cli, cwd: item.cwd, title: titulo.isEmpty ? nil : titulo,
                                                                 account: contaDe(item), resume: item.id))
            app.sessoes[sessao.id] = sessao
            selecionar(sessao.id, lugar: lugarDe(sessao.cwd)?.worktree.path ?? "")
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// A conta da conversa: o id que o núcleo manda; "padrão" é a pasta de sempre (sem conta cadastrada).
    private func contaDe(_ item: ItemDoHistorico) -> String? {
        let lista = app.contas[item.cli]?.accounts ?? []
        if let id = item.conta_id, lista.contains(where: { $0.id == id }) { return id }
        if let porNome = lista.first(where: { $0.name == item.conta }) { return porNome.id }
        if item.conta == "padrão" { return lista.first { $0.dir == nil }?.id }
        return nil
    }

    /// O que a linha de comando pediu para o agente em foco (`Pedido`), uma vez, com a tela já montada.
    func atender(_ pedido: Pedido) {
        guard let id = pedido.sessao, !atendeu, pedido.vista != nil || pedido.buscar != nil || pedido.escrever != nil || !(pedido.mandar + pedido.anexar).isEmpty else { return }
        atendeu = true
        if let vista = pedido.vista { vistas[id] = vista }
        Task {
            try? await Task.sleep(for: .seconds(2))
            for texto in pedido.mandar {
                barra(id).texto = texto
                barra(id).enviar()
                try? await Task.sleep(for: .seconds(2))
            }
            if !pedido.anexar.isEmpty { barra(id).anexar(pedido.anexar) }
            if let texto = pedido.escrever {
                barra(id).focar()
                // Pelo campo, como quem digita: é o que abre as sugestões.
                barra(id).campo?.insertText(texto, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            if let texto = pedido.buscar {
                buscar(id)
                if mostraConversa(id) { conversa(id).busca = texto } else { hospedes[id]?.busca?.texto = texto }
            }
        }
    }

    // MARK: - Guardar

    private static func lerDivisoes() -> [String: Divisao] {
        guard let dados = UserDefaults.standard.data(forKey: "terminais.divisoes"),
              let lidas = try? JSONDecoder().decode([String: Divisao].self, from: dados) else { return [:] }
        return lidas
    }

    private static func gravar(_ divisoes: [String: Divisao], _ chave: String) {
        if let dados = try? JSONEncoder().encode(divisoes) { UserDefaults.standard.set(dados, forKey: chave) }
    }
}

/// O que o painel de um agente mostra.
enum VistaDoAgente: String { case conversa, terminal }

extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}
