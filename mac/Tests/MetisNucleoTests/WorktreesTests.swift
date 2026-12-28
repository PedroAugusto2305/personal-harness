import Foundation
@testable import MetisNucleo
import Testing

struct WorktreesTests {
    private func agente(_ id: String, cli: String?) -> Agente {
        var a = Agente(id: id, name: id.capitalized)
        a.cli = cli
        return a
    }

    @Test func oNomeESoObrigatorioSemBranch() {
        var w = NovoWorkspace(projeto: "p1")
        #expect(!w.pronto)
        w.nome = "  "
        #expect(!w.pronto)
        w.nome = "Login com Google"
        #expect(w.pronto)
        w.origem = .branch
        w.nome = ""
        #expect(!w.pronto)
        w.base = "feature/login"
        #expect(w.pronto)
        // Trocar a origem solta o que foi escolhido: um branch não serve de commit.
        w.origem = .commit
        #expect(w.base == nil && !w.pronto)
        w.base = "abc123"
        #expect(!w.pronto)
        w.nome = "correção"
        #expect(w.pronto)
        w.projeto = ""
        #expect(!w.pronto)
    }

    @Test func aPastaSaiComoNoNucleo() {
        #expect(NovoWorkspace.pasta("Correção do Login_v2.1!") == "correcao-do-login-v2-1")
        #expect(NovoWorkspace.pasta("feature/login") == "feature-login")
        #expect(NovoWorkspace.pasta(" -- ") == "")
    }

    @Test func oCorpoVaiComoONucleoEspera() throws {
        var w = NovoWorkspace(projeto: "p1")
        w.nome = " login "
        #expect(w.corpo["name"] as? String == "login")
        #expect(w.corpo["base"] is NSNull)
        #expect(w.corpo["modo"] as? String == "nova")
        #expect(w.corpo["copy_env"] as? Bool == true)
        w.origem = .branch
        w.base = "origin/x"
        #expect(w.corpo["base"] as? String == "origin/x")
    }

    @Test func oQueAbreNaWorktree() throws {
        let casa = [agente("aurora", cli: "codex"), agente("hermes", cli: nil)]
        var w = NovoWorkspace(projeto: "p1", abrir: "aurora")
        w.pedido = " Implemente o login. \n"
        let daAurora = try #require(w.sessao(em: "/w", agentes: casa))
        #expect(daAurora.kind == "codex" && daAurora.agent == "aurora" && daAurora.prompt == "Implemente o login." && daAurora.cwd == "/w")
        w.abrir = "shell"
        #expect(!w.aceitaPedido(casa))
        #expect(w.sessao(em: "/w", agentes: casa)?.prompt == nil)
        w.abrir = "nada"
        #expect(w.sessao(em: "/w", agentes: casa) == nil && !w.aceitaPedido(casa))
        // O agente guardado da última vez foi apagado: abre o Claude, sem agente.
        w.abrir = "sumiu"
        #expect(w.sessao(em: "/w", agentes: casa)?.kind == "claude" && w.sessao(em: "/w", agentes: casa)?.agent == nil)
    }

    @Test func criarMaisGuardaOProjetoEOQueAbre() {
        var w = NovoWorkspace(projeto: "p1", abrir: "codex")
        w.nome = "a"
        w.pedido = "b"
        w.copiarEnv = false
        w.recomecar()
        #expect(w.projeto == "p1" && w.abrir == "codex" && !w.copiarEnv && w.nome.isEmpty && w.pedido.isEmpty)
    }

    @Test func osRecadosDizemOQueAconteceu() {
        #expect(WorktreeCriada(path: "/w/login", branch: "login", copied: [".env", ".env.local"], setup: "s1").recado == "Workspace login criado, com .env e .env.local; o script de setup roda num terminal à vista.")
        #expect(WorktreeCriada(path: "/w/login", branch: nil, copied: [], setup_erro: "sem zsh").recado == "Workspace login criado; o script de setup não abriu (sem zsh).")
        #expect(WorktreeApagada(branch: "x", branch_deleted: true).recado == "Worktree apagada, com o branch x.")
        #expect(WorktreeApagada(branch: "x", branch_deleted: false, branch_kept: "error: not fully merged").recado.contains("ficou guardado"))
        #expect(WorktreeApagada().recado == "Worktree apagada.")
    }

    @Test func aRecusaDizOQueFazer() {
        let t = RecusaDeApagar("feche antes os terminais desta worktree: Claude, Shell")
        #expect(!t.forca && t.texto == "Feche antes os terminais desta worktree: Claude, Shell.")
        let s = RecusaDeApagar("o script de arquivamento falhou: docker: not found")
        #expect(s.forca && s.texto.hasSuffix("a worktree sai mesmo com o script falhando."))
        let m = RecusaDeApagar("a worktree tem 3 mudança(s) sem commit")
        #expect(m.forca && m.texto.hasSuffix("essas mudanças se perdem."))
    }

    @Test func aCorDoProjeto() {
        let barra = BarraLateral(cores: ["a": "#50fa7b", "b": "vermelho"])
        #expect(Worktrees.cor("a", posicao: 3, barra: barra) == "#50fa7b")
        #expect(Worktrees.cor("b", posicao: 1, barra: barra) == "#8be9fd")
        #expect(Worktrees.cor("c", posicao: 6, barra: barra) == "#82a0ff")
        #expect(Set(Worktrees.cores).count == 9)
    }

    @Test func aPastaDoCloneEAListaDoMac() {
        #expect(Worktrees.pastaDoClone("https://github.com/dono/repo.git") == "repo")
        #expect(Worktrees.pastaDoClone("git@github.com:dono/outro.git/") == "outro")
        #expect(Worktrees.pastaDoClone("  ") == "")
        let lista = [RepositorioAchado(path: "/Users/x/Documents/Gráfica", name: "Gráfica"), RepositorioAchado(path: "/Users/x/projetos/loja", name: "loja")]
        #expect(Worktrees.filtrar(lista, "grafica docu").map(\.name) == ["Gráfica"])
        #expect(Worktrees.filtrar(lista, "").count == 2)
    }

    @Test func oNovoWorkspaceTemOComandoN() {
        #expect(Atalhos.acao("workspace.novo")?.padrao == "Meta+KeyN")
        #expect(Set(Atalhos.acoes.map(\.padrao).filter { !$0.isEmpty }).count == Atalhos.acoes.filter { !$0.padrao.isEmpty }.count)
    }
}
