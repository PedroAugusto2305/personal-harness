import AppKit
import MetisNucleo
import SwiftUI

/// O que o Kanban leu do núcleo e o recorte escolhido. Fica no app: a fila do Auto e os lotes chegam por
/// evento com a tela fechada, e voltar ao Kanban mostra o de antes na hora.
@MainActor @Observable
final class KanbanEstado {
    enum Modo: String, CaseIterable {
        case tarefas, projetos, agentes
        var rotulo: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }
    struct Rascunho: Equatable {
        var texto = ""
        var projeto: String
    }

    @ObservationIgnored unowned let app: EstadoApp

    // Do núcleo
    private(set) var tarefas: [Tarefa] = []
    private(set) var lido = false
    var fila = FilaDoAuto()
    var lotes: [Lote] = []
    private(set) var github: ItensDoGitHub?

    // O recorte
    var modo = Modo.tarefas
    /// nil: todos os projetos.
    var projeto: String? {
        didSet {
            guard projeto != oldValue else { return }
            rotulos = []
            github = nil
        }
    }
    var busca = ""
    var buscando = false
    var rotulos: [String] = []
    var recolhidas: Set<EstadoDaTarefa> = []
    var todasConcluidas = false
    /// O cartão marcado pelas setas.
    var cursor: String?

    // O que está aberto
    var nova: Rascunho?
    var aberta: String?
    var rodar: Tarefa?
    var excluindo: Tarefa?
    var escolhendo = false { didSet { if !escolhendo { escolhidas = []; montandoLote = false } } }
    var escolhidas: [String] = []
    var montandoLote = false

    /// O jeito de rodar guardado: vale para o Executar agora, o Auto e o cartão aberto.
    var jeito = KanbanEstado.jeitoGuardado {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(jeito), forKey: "kanban.jeito") }
    }

    private static var jeitoGuardado: JeitoDeRodar {
        UserDefaults.standard.data(forKey: "kanban.jeito").flatMap { try? JSONDecoder().decode(JeitoDeRodar.self, from: $0) } ?? JeitoDeRodar()
    }

    init(app: EstadoApp) { self.app = app }

    /// Há busca ou rótulo escondendo cartões.
    var recortado: Bool { !busca.isEmpty || !rotulos.isEmpty }
    var projetos: [ProjetoDoQuadro] { app.inicio.projetos }
    func projeto(de t: Tarefa) -> ProjetoDoQuadro? { projetos.first { $0.name == t.projeto } }
    func temPasta(_ t: Tarefa) -> Bool { projeto(de: t)?.directory.isEmpty == false }
    func tarefa(_ chave: String?) -> Tarefa? { chave.flatMap { c in tarefas.first { $0.chave == c } } }

    // MARK: - Ler

    func ler() async {
        guard let nucleo = app.nucleo else { return }
        async let quadro: Void = app.inicio.lerQuadro(nucleo)
        await lerTarefas(nucleo)
        await quadro
    }

    private func lerTarefas(_ nucleo: Nucleo) async {
        do {
            let lidas = try await nucleo.tarefas()
            if lidas != tarefas { tarefas = lidas }
            lido = true
        } catch { if !Task.isCancelled { app.avisarAqui(error.localizedDescription) } }
    }

    func lerAuto(_ nucleo: Nucleo) async {
        if let lida = try? await nucleo.filaDoAuto() { fila = lida }
        if let lidos = try? await nucleo.lotes() { lotes = lidos }
    }

    func lerGitHub() async {
        guard let nucleo = app.nucleo, let p = projetos.first(where: { $0.name == projeto }), !p.directory.isEmpty else { github = nil; return }
        let lidos = try? await nucleo.itensDoGitHub(p.directory)
        if !Task.isCancelled { github = lidos.flatMap { $0.issues.isEmpty && $0.prs.isEmpty ? nil : $0 } }
    }

    // MARK: - Mudar

    /// Uma mudança na nota: pede ao núcleo e relê o quadro.
    func mudar(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        app.pedir { nucleo in
            try await acao(nucleo)
            await self.lerTarefas(nucleo)
        }
    }

    /// Muda na tela na hora; se o núcleo recusar, volta.
    func mover(_ t: Tarefa, para estado: EstadoDaTarefa) {
        guard t.state != estado, let nucleo = app.nucleo, let i = tarefas.firstIndex(where: { $0.chave == t.chave }) else { return }
        let antes = tarefas
        withAnimation(.easeOut(duration: 0.18)) { tarefas[i].state = estado }
        Task {
            do {
                try await nucleo.mover(t, para: estado)
                await lerTarefas(nucleo)
            } catch {
                tarefas = antes
                app.avisarAqui(error.localizedDescription)
            }
        }
    }

    func comecarNova() {
        abrir()
        recolhidas.remove(.pendente)
        nova = nova ?? Rascunho(projeto: projeto ?? projetos.first?.name ?? "")
    }

    func gravarNova() {
        guard let r = nova, !r.texto.vazio, !r.projeto.isEmpty else { return }
        mudar { nucleo in
            try await nucleo.novaTarefa(r.projeto, r.texto.trimmingCharacters(in: .whitespacesAndNewlines))
            self.nova = nil
        }
    }

    func excluir(_ t: Tarefa) {
        mudar { nucleo in
            try await nucleo.excluir(t)
            if self.aberta == t.chave { self.aberta = nil }
            self.escolhidas.removeAll { $0 == t.chave }
        }
    }

    // MARK: - Coluna Auto e lote

    func pedirParaRodar(_ t: Tarefa) {
        if temPasta(t) { rodar = t } else { app.avisarAqui("\(t.projeto) não tem diretorio: na nota; a coluna Auto precisa da pasta do código.") }
    }

    func porNaFila(_ t: Tarefa) {
        let jeito = jeito.valido(app.agentes)
        app.pedir { nucleo in
            try await nucleo.porNaFila(t, jeito)
            self.fila = try await nucleo.filaDoAuto()
        }
    }

    func tirarDaFila(_ item: ItemDoAuto) {
        app.pedir { nucleo in
            try await nucleo.tirarDaFila(item.id)
            self.fila = try await nucleo.filaDoAuto()
        }
    }

    func limite(_ n: Int) { app.pedir { self.fila = try await $0.limiteDoAuto(n) } }
    func limparErros() { app.pedir { try await $0.limparAuto(); self.fila = try await $0.filaDoAuto() } }

    func alternarEscolha(_ chave: String) {
        if let i = escolhidas.firstIndex(of: chave) { escolhidas.remove(at: i) } else { escolhidas.append(chave) }
    }

    func porQueNao(_ t: Tarefa, _ item: ItemDoAuto?) -> String? {
        Kanban.foraDoLote(t, item: item, temPasta: temPasta(t), projetoDoLote: tarefa(escolhidas.first)?.projeto, lotes: lotes, escolhidas: escolhidas.count)
    }

    func comecar(_ lote: PedidoDeLote, _ pronto: @escaping (Bool) -> Void) {
        app.pedir { nucleo in
            var foi = false
            defer { pronto(foi) }
            try await nucleo.comecar(lote)
            foi = true
            self.escolhendo = false
            await self.lerAuto(nucleo)
        }
    }

    func noLote(_ lote: Lote, _ acao: String) {
        app.pedir { nucleo in
            try await nucleo.lote(lote.id, acao)
            self.lotes = try await nucleo.lotes()
        }
    }

    // MARK: - Executar agora

    /// A tarefa vai para Em andamento e o pedido, para a barra do agente: você revisa e manda.
    func executar(_ t: Tarefa) {
        guard let p = projeto(de: t), !p.directory.isEmpty else { return app.avisarAqui("\(t.projeto) não tem diretorio: na nota.") }
        aberta = nil
        abrirAgente(p, worktree: Kanban.nomeDaWorktree("tarefa", t.text), jeito) { nucleo in
            let detalhes = (try? await nucleo.detalhes(de: t)) ?? ""
            try? await nucleo.mover(t, para: .emAndamento)
            return Kanban.pedido(t, detalhes: detalhes)
        }
    }

    func executar(_ i: ItensDoGitHub.Issue, em p: ProjetoDoQuadro) {
        abrirAgente(p, worktree: Kanban.nomeDaWorktree("issue-\(i.numero)", i.titulo, ate: 30), jeito) { _ in Kanban.pedido(daIssue: i) }
    }

    func executar(_ t: QuadroDoClickUp.Tarefa, em p: ProjetoDoQuadro) {
        abrirAgente(p, worktree: Kanban.nomeDaWorktree("tarefa", t.nome), jeito) { _ in Kanban.pedido(doClickUp: t, projeto: p.name) }
    }

    /// Abre o agente na worktree em foco dos Terminais, sem pedido.
    /// Uma conversa nova com o agente, na pasta de agora ou na de um projeto; o pedido fica na barra, para revisar.
    func abrirAgente(_ a: Agente, pasta: String? = nil, pedido: String? = nil) {
        let app = app, pasta = pasta?.nadaSeVazio ?? app.terminais.pastaAqui
        app.pedir { nucleo in
            let sessao = try await nucleo.criarSessao(NovaSessao(kind: a.cli ?? "claude", cwd: pasta, agent: a.id))
            app.sessoes[sessao.id] = sessao
            if let pedido { app.terminais.barra(sessao.id).texto = pedido }
            app.terminais.selecionar(sessao.id)
            if pedido != nil { app.avisarAqui("\(a.name) aberto. O pedido está na barra: revise e mande.") }
        }
    }

    private func abrirAgente(_ p: ProjetoDoQuadro, worktree nome: String, _ jeito: JeitoDeRodar, pedido: @escaping (Nucleo) async -> String) {
        let app = app, jeito = jeito.valido(app.agentes)
        app.avisarAqui("Abrindo \(jeito.quem(app.agentes))…")
        app.pedir { nucleo in
            var pasta = p.directory, onde = "na pasta do projeto"
            if jeito.onde == "worktree" {
                do {
                    let cadastrado = try await nucleo.cadastrarProjeto(p.directory)
                    let criada = try await nucleo.criarWorktree(cadastrado.id, nome: nome)
                    if !app.projetos.contains(where: { $0.id == cadastrado.id }) { app.projetos.append(cadastrado) }
                    await app.terminais.lerWorktrees()
                    pasta = criada.path
                    onde = "na worktree \(criada.rotulo)"
                } catch { onde += " (sem worktree: \(error.localizedDescription))" }
            }
            let texto = await pedido(nucleo)
            let sessao = try await nucleo.criarSessao(NovaSessao(kind: jeito.cli, cwd: pasta, agent: jeito.agente.nadaSeVazio, model: jeito.modelo.nadaSeVazio,
                                                                 effort: jeito.esforco.nadaSeVazio, permissao: jeito.permissao))
            app.sessoes[sessao.id] = sessao
            app.terminais.barra(sessao.id).texto = texto
            app.terminais.selecionar(sessao.id)
            app.avisarAqui("\(jeito.quem(app.agentes)) aberto \(onde). O pedido está na barra: revise e mande.")
        }
    }

    // MARK: - Chegar aqui

    func abrir(projeto nome: String? = nil, modo: Modo = .tarefas) {
        self.modo = modo
        if let nome { projeto = nome }
        app.tela = .kanban
    }

    func abrir(_ t: Tarefa) {
        abrir()
        aberta = t.chave
    }

    /// O que a linha de comando pediu (`--modo`, `--cartao`, `--buscar`), com as tarefas já lidas.
    func atender(_ pedido: Pedido) {
        if let modo = pedido.modo.flatMap(Modo.init(rawValue:)) { self.modo = modo }
        if let p = pedido.projeto { projeto = p }
        if let texto = pedido.buscar { busca = texto; buscando = true }
        if let trecho = pedido.cartao { aberta = Kanban.filtrar(tarefas, projeto: nil, rotulos: [], busca: trecho).first?.chave }
        switch pedido.dialogo {
        case "rodar": rodar = tarefas.first(where: temPasta)
        case "lote":
            escolhendo = true
            escolhidas = tarefas.filter { $0.state != .concluida && temPasta($0) }.prefix(3).map(\.chave)
            montandoLote = pedido.cartao == nil
        case "escolher": escolhendo = true
        case "nova": comecarNova()
        default: break
        }
    }
}

extension String {
    var nadaSeVazio: String? { isEmpty ? nil : self }
    var vazio: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
