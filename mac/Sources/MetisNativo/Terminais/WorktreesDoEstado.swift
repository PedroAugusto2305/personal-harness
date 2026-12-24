import AppKit
import MetisNucleo

/// O que a coluna dos Terminais e os diálogos fazem com projetos e worktrees (etapa 7e).
extension EstadoApp {
    /// `--acao workspace:<nome>` e `--acao apagar-worktree`.
    func provarWorktree(_ acao: String) async {
        guard acao.hasPrefix("workspace:") || acao == "apagar-worktree" else { return }
        while terminais.lugarAtual == nil { try? await Task.sleep(for: .milliseconds(200)) }
        guard let aqui = terminais.lugarAtual else { return }
        do {
            if acao == "apagar-worktree" { return try await terminais.apagar(aqui.projeto, aqui.worktree, forcar: true) }
            var novo = NovoWorkspace(projeto: aqui.projeto.id)
            novo.nome = String(acao.dropFirst(10))
            novo.pedido = "Comece pelo README."
            try await terminais.criar(novo)
        } catch { avisarAqui(error.localizedDescription) }
    }
}

extension TerminaisEstado {
    func fixar(_ w: Worktree, _ fixo: Bool) { app.pedir { [app] in app.barra = try await $0.fixar(w.path, fixo) } }
    func apelidar(_ w: Worktree, _ nome: String) {
        guard nome.trimmingCharacters(in: .whitespaces) != app.barra.nomes[w.path] ?? "" else { return }
        app.pedir { [app] in app.barra = try await $0.apelidar(w.path, nome) }
    }
    func colorir(_ projeto: Projeto, _ cor: String) { app.pedir { [app] in app.barra = try await $0.colorir(projeto.id, cor) } }

    /// Sai só da lista. Os scripts dele somem com ele, então pergunta antes.
    func tirar(_ projeto: Projeto) {
        let alerta = NSAlert()
        alerta.messageText = "Tirar \(projeto.name) da lista?"
        alerta.informativeText = "A pasta e as worktrees ficam no disco, e os terminais seguem abertos em Fora dos projetos. Os scripts da worktree deste projeto se apagam."
        alerta.addButton(withTitle: "Tirar da lista")
        alerta.addButton(withTitle: "Cancelar")
        guard alerta.runModal() == .alertFirstButtonReturn else { return }
        let aqui = lugarAtual?.projeto.id == projeto.id
        app.pedir { [self] nucleo in
            try await nucleo.tirarProjeto(projeto.id)
            app.projetos.removeAll { $0.id == projeto.id }
            worktrees[projeto.id] = nil
            if aqui { lugar = "" }
            app.avisarAqui("\(projeto.name) saiu da lista. A pasta segue no disco.")
        }
    }

    /// O projeto entrou: fica escolhido e, se veio do Novo workspace, volta para ele.
    func entrou(_ projeto: Projeto, voltar: Bool) async {
        if !app.projetos.contains(where: { $0.id == projeto.id }) { app.projetos.append(projeto) }
        await lerWorktrees()
        if voltar { dialogo = .workspace(projeto: projeto.id) } else { abrirProjeto(projeto.id) }
        app.avisarAqui("\(projeto.name) entrou nos projetos.")
    }

    /// A worktree e o que abre nela. O erro de criar sobe para o diálogo; daí em diante a worktree já existe, e o que falhar vira aviso.
    func criar(_ novo: NovoWorkspace) async throws {
        guard let nucleo = app.nucleo else { throw ErroNucleo.semRuntime("ele está fora do ar") }
        let criada = try await nucleo.criar(novo)
        await lerWorktrees()
        // O evento da sessão do setup pode chegar depois da resposta.
        if let id = criada.setup, app.sessoes[id] == nil { app.sessoes[id] = try? await nucleo.sessoes().first { $0.id == id } }
        irPara(criada.path)
        app.avisarAqui(criada.recado)
        guard let nova = novo.sessao(em: criada.path, agentes: app.agentes) else {
            if let id = criada.setup { selecionar(id, lugar: criada.path) }
            return
        }
        do {
            let sessao = try await nucleo.criarSessao(nova)
            app.sessoes[sessao.id] = sessao
            selecionar(sessao.id, lugar: criada.path)
        } catch { aviso = "O workspace foi criado, mas o agente não abriu: \(error.localizedDescription)" }
    }

    /// Fecha os terminais de lá, apaga e tira da tela o que era dela.
    func apagar(_ projeto: Projeto, _ w: Worktree, forcar: Bool) async throws {
        guard let nucleo = app.nucleo else { throw ErroNucleo.semRuntime("ele está fora do ar") }
        for s in abas where lugarDaAba(s.id) == w.path { try await nucleo.fecharSessao(s.id) }
        let apagada = try await nucleo.apagarWorktree(projeto.id, pasta: w.path, forcar: forcar)
        if lugar == w.path { lugar = projeto.path }
        esquecer(w.path)
        // O apelido e o alfinete são do caminho: uma worktree nova com o mesmo nome não pode herdá-los.
        if app.barra.fixados.contains(w.path), let b = try? await nucleo.fixar(w.path, false) { app.barra = b }
        if app.barra.nomes[w.path] != nil, let b = try? await nucleo.apelidar(w.path, "") { app.barra = b }
        await lerWorktrees()
        app.avisarAqui(apagada.recado)
    }
}
