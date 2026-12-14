import Foundation
import Testing
@testable import MetisNucleo

// Lote 947ff489: a junção dos terminais (tarefa 22e36179) com o navegador (tarefa a32f0a40) na MÊTIS
// nativa. Os dois traziam um `Worktree` público no MetisNucleo (o modelo da worktree e a regra da raiz
// das abas): a regra virou extensão do modelo. E a tela de Terminais leva `.terminal` e `.projeto` para
// `.terminais`, então o painel do navegador acha a worktree pela aba em foco ou pela worktree aberta.

@Suite struct JuncaoTerminaisNavegadorTests {
    /// Um projeto com o main e uma worktree dentro dele (como em `~/metis/worktrees` do repositório).
    let projeto = Projeto(id: "p", name: "MÊTIS", path: "/r/metis")
    var mapa: [String: [Worktree]] {
        ["p": [Worktree(path: "/r/metis", branch: "main", main: true), Worktree(path: "/r/metis/worktrees/x", branch: "x")]]
    }
    let existe: (String) -> Bool = { ["/r/metis/.git", "/r/metis/worktrees/x/.git"].contains($0) }

    @Test func oModeloDaWorktreeEARegraDoNavegadorSaoOMesmoTipo() throws {
        let lido = try JSONDecoder().decode(Worktree.self, from: Data(#"{"path":"/r/metis/worktrees/x","branch":"x","changes":2}"#.utf8))
        #expect(lido.rotulo == "x")
        #expect(Worktree.raiz(de: lido.path + "/mac", existe: existe) == lido.path)
    }

    @Test func aAbaEmFocoDaOPainelDaWorktreeDela() {
        // O agente roda numa subpasta da worktree x; a tela de Terminais está nela, com a aba dele em foco.
        let lugar = Lugar.de("/r/metis/worktrees/x/core", projetos: [projeto], worktrees: mapa)!.worktree.path
        let painel = Worktree.raizDosTerminais(cwdDaAba: "/r/metis/worktrees/x/core", lugar: lugar, existe: existe)
        #expect(painel == "/r/metis/worktrees/x")
        // a aba que o agente abre (`navegador_abrir` com o cwd dele) cai no mesmo painel
        #expect(Worktree.raiz(de: "/r/metis/worktrees/x/core", existe: existe) == painel)
        // e a do main não se mistura com a da worktree de dentro dele
        #expect(Worktree.raizDosTerminais(cwdDaAba: "/r/metis/app", lugar: lugar, existe: existe) == "/r/metis")
    }

    @Test func semAbaValeAWorktreeAbertaNaColuna() {
        #expect(Worktree.raizDosTerminais(cwdDaAba: nil, lugar: "/r/metis/worktrees/x", existe: existe) == "/r/metis/worktrees/x")
        #expect(Worktree.raizDosTerminais(cwdDaAba: "", lugar: "/r/metis/worktrees/x/", existe: existe) == "/r/metis/worktrees/x")
        // fora dos projetos e sem aba: o painel mostra todas as abas
        #expect(Worktree.raizDosTerminais(cwdDaAba: nil, lugar: "", existe: existe) == "")
    }
}
