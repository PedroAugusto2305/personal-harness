import Foundation
@testable import MetisNucleo
import Testing

/// Passar o trabalho entre as CLIs, copiar a conversa e o que o ⌘K acha conforme se digita.
@Suite struct PassagemTests {
    private func sessao(_ cli: String, conta: String? = nil) -> Sessao {
        var s = Sessao(id: "s", title: "t", kind: cli, status: "running", cwd: "/p")
        s.account = conta
        return s
    }

    private func uso(_ claude: Double?, _ codex: Double?) -> Uso {
        func limite(_ p: Double?) -> LimitesDaConta { LimitesDaConta(five_hour: JanelaDeUso(used_pct: p, resets_at: nil)) }
        return ["claude": ["padrao": limite(claude), "trabalho": limite(95)], "codex": ["padrao": limite(codex)]]
    }

    private let contas: Contas = ["claude": ContasDaCLI(active: "padrao"), "codex": ContasDaCLI(active: "padrao")]

    @Test func soClaudeECodexPassam() {
        #expect(Passagem.outra("claude") == "codex" && Passagem.outra("codex") == "claude")
        #expect(Passagem.outra("shell") == nil && Passagem.outra("opencode") == nil)
    }

    @Test func avisaPertoDoLimiteSeAOutraTemFolga() {
        #expect(Passagem.aviso(sessao("claude"), uso: uso(86.4, 20), contas: contas) == "Claude a 86%")
        #expect(Passagem.aviso(sessao("claude"), uso: uso(79, 20), contas: contas) == nil)
        #expect(Passagem.aviso(sessao("claude"), uso: uso(86, 80), contas: contas) == nil)
        // Sem notícia da outra, avisa; a conta da sessão vale mais que a em uso.
        #expect(Passagem.aviso(sessao("codex"), uso: uso(nil, 90), contas: contas) == "Codex a 90%")
        #expect(Passagem.aviso(sessao("claude", conta: "trabalho"), uso: uso(10, 10), contas: contas) == "Claude a 95%")
        #expect(Passagem.aviso(sessao("shell"), uso: uso(99, 0), contas: contas) == nil)
    }

    @Test func oQueCopiarDaConversa() throws {
        let c = try JSONDecoder().decode(ConversaParaCopiar.self, from: Data(#"{"cli":"claude","id_conversa":"abc","transcript":null,"cwd":"/p","texto":"  \n"}"#.utf8))
        #expect(c.parte(.id) == "abc" && c.parte(.transcript) == nil && c.parte(.mensagens) == nil)
    }

    @Test func linkSobOMouse() {
        let linha = "veja (https://exemplo.com/a?b=1). e http://localhost:3000/x, ok"
        #expect(LinkNaLinha.em(linha, coluna: 10)?.absoluteString == "https://exemplo.com/a?b=1")
        #expect(LinkNaLinha.em(linha, coluna: 6)?.absoluteString == "https://exemplo.com/a?b=1")
        #expect(LinkNaLinha.em(linha, coluna: 2) == nil && LinkNaLinha.em(linha, coluna: 32) == nil)
        #expect(LinkNaLinha.em(linha, coluna: 40)?.absoluteString == "http://localhost:3000/x")
        #expect(LinkNaLinha.em("https://pt.wikipedia.org/wiki/Atena_(deusa)", coluna: 40)?.absoluteString == "https://pt.wikipedia.org/wiki/Atena_(deusa)")
        #expect(LinkNaLinha.em("", coluna: 0) == nil && LinkNaLinha.em("https://a.b", coluna: 90) == nil)
    }

    @Test func arquivoPeloNome() {
        let todos = ["app/src/lib/core.ts", "core/src/harness_core/app.py", "docs/core.md", "app/src/components/CoreView.tsx", "README.md"]
        #expect(BuscaDeArquivo.achar("core", em: todos, maximo: 10) == ["docs/core.md", "app/src/lib/core.ts", "app/src/components/CoreView.tsx", "core/src/harness_core/app.py"])
        #expect(BuscaDeArquivo.achar("app core.ts", em: todos, maximo: 10) == ["app/src/lib/core.ts"])
        #expect(BuscaDeArquivo.achar("core", em: todos, maximo: 1).count == 1 && BuscaDeArquivo.achar("  ", em: todos, maximo: 5).isEmpty)
    }

    @Test func enderecoOuPalavras() {
        #expect(Endereco.parece("exemplo.com") && Endereco.parece(":3000") && Endereco.parece("localhost:8080/x"))
        #expect(!Endereco.parece("como fazer merge") && !Endereco.parece("kanban") && !Endereco.parece("  "))
    }
}
