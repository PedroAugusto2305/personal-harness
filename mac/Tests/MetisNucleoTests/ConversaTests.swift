import Foundation
import Testing

@testable import MetisNucleo

@Suite struct ConversaTests {
    private func item(_ n: Int, _ tipo: String = "agente", v: Int = 1, categoria: String? = nil) -> ItemDaConversa {
        ItemDaConversa(id: "i\(n)", n: n, v: v, tipo: tipo, texto: "t\(n)", categoria: categoria)
    }

    private func pagina(_ itens: [ItemDaConversa], fonte: String = "f", seq: Int = 1, inicio: Int = 0, reset: Bool = false) -> PaginaDaConversa {
        PaginaDaConversa(disponivel: true, motivo: nil, cli: "claude", fonte: fonte, seq: seq, total: itens.count, inicio: inicio, reset: reset, cwd: "/p", itens: itens)
    }

    @Test func oItemQueMudouTrocaNoLugarEONovoEntraNoFim() {
        var j = JanelaDaConversa()
        j.aplicar(pagina([item(10), item(11, "ferramenta")], inicio: 10, reset: true))
        #expect(j.itens.count == 2 && j.disponivel == true)
        j.aplicar(pagina([item(11, "ferramenta", v: 2), item(12)], seq: 5, inicio: 10))
        #expect(j.itens.map(\.v) == [1, 2, 1] && j.seq == 5)
        // Buraco no meio: a janela esquece a fonte e pede tudo de novo.
        j.aplicar(pagina([item(20)], seq: 9, inicio: 10))
        #expect(j.fonte.isEmpty && j.itens.count == 3)
    }

    @Test func variasMensagensDeUmaVezNaoSaoBuraco() {
        var j = JanelaDaConversa()
        j.aplicar(pagina([item(10), item(11)], inicio: 10, reset: true))
        // Uma que mudou e três novas na mesma leitura: a janela continua, sem reler tudo (e sem perder o começo).
        j.aplicar(pagina([item(11, v: 2), item(12), item(13), item(14)], seq: 7, inicio: 11))
        #expect(j.itens.map(\.n) == [10, 11, 12, 13, 14] && j.inicio == 10 && j.seq == 7 && !j.fonte.isEmpty)
        // As duas primeiras encostam e a terceira não: falta um pedaço.
        j.aplicar(pagina([item(15), item(16), item(18)], seq: 9, inicio: 15))
        #expect(j.fonte.isEmpty)
    }

    @Test func asAnterioresEntramNaFrenteEOutraFonteRecomeca() {
        var j = JanelaDaConversa()
        j.aplicar(pagina([item(5)], inicio: 5, reset: true))
        j.aplicarAnteriores(pagina([item(3), item(4)], inicio: 3))
        #expect(j.itens.map(\.n) == [3, 4, 5] && j.inicio == 3)
        j.aplicarAnteriores(pagina([item(0)], fonte: "outra"))
        #expect(j.fonte.isEmpty)
    }

    @Test func semTranscriptAConversaAindaNaoComecou() {
        var j = JanelaDaConversa()
        var p = pagina([])
        p.disponivel = false
        p.motivo = "sem-transcript"
        j.aplicar(p)
        #expect(j.disponivel == false && j.motivo == "sem-transcript")
    }

    @Test func ferramentasSeguidasViramUmGrupoComResumo() {
        let itens = [item(0, "voce"), item(1, "pensamento"), item(2), item(3, "ferramenta", categoria: "comando"), item(4, "pensamento"),
                     item(5, "ferramenta", categoria: "leitura"), item(6, "ferramenta", categoria: "leitura"), item(7)]
        let blocos = BlocoDaConversa.agrupar(itens)
        #expect(blocos.map(\.id) == ["i0", "i1", "i2", "g:i3", "i7"])
        guard case .ferramentas(_, let grupo) = blocos[3] else { Issue.record("sem grupo"); return }
        #expect(BlocoDaConversa.resumir(grupo) == "2 leituras · 1 comando")
    }

    @Test func oDiffTiraAntesDePor() {
        let d = LinhaDoDiff.entre("a\nb\nc", "a\nB\nc\nd")
        #expect(d == [.init(.igual, "a"), .init(.tirada, "b"), .init(.posta, "B"), .init(.igual, "c"), .init(.posta, "d")])
        #expect(LinhaDoDiff.entre("", "x") == [.init(.posta, "x")])
        #expect(LinhaDoDiff.doPatch("--- a\n+++ b\n-x\n+y\n z") == [.init(.igual, "--- a"), .init(.igual, "+++ b"), .init(.tirada, "x"), .init(.posta, "y"), .init(.igual, "z")])
    }

    @Test func caminhoRelativoParteDaPastaDaSessao() {
        #expect(CaminhoDaConversa.resolver("./a/../b%20c.png", pasta: "/p/q/") == "/p/q/b c.png")
        #expect(CaminhoDaConversa.resolver("~/x.md", pasta: "/p") == "~/x.md")
        #expect(CaminhoDaConversa.resolver("file:///tmp/x.md", pasta: "/p") == "/tmp/x.md")
        #expect(CaminhoDaConversa.local("docs/a.md") && !CaminhoDaConversa.local("https://x.y") && !CaminhoDaConversa.local("JavaScript:alert(1)"))
    }

    /// O JSON é o que o núcleo devolve, com campos que o app ainda não conhece.
    @Test func leAPaginaDoNucleo() throws {
        let json = #"{"disponivel":true,"cli":"claude","fonte":"abc","seq":3,"total":2,"inicio":0,"reset":true,"cwd":"/p","novo":1,"itens":[{"id":"a","n":0,"v":1,"tipo":"voce","texto":"oi","fila":true,"anexos":[{"arquivo":"/x.pdf","nome":"x.pdf","tipo":"pdf","tamanho":10}]},{"id":"b","n":1,"v":2,"tipo":"ferramenta","categoria":"edicao","rotulo":"Editou","estado":"ok","codigo":0,"diff":[{"antes":"a","depois":"b"}]}]}"#
        let p = try JSONDecoder().decode(PaginaDaConversa.self, from: Data(json.utf8))
        #expect(p.itens[0].anexos?.first?.tipo == "pdf" && p.itens[0].fila == true)
        #expect(LinhaDoDiff.doItem(p.itens[1]) == [.init(.tirada, "a"), .init(.posta, "b")])
    }
}

@Suite struct MarkdownTests {
    private func texto(_ b: BlocoMd) -> String {
        switch b {
        case .paragrafo(let t), .titulo(_, let t): String(t.characters)
        case .codigo(_, let t), .diagrama(let t): t
        default: ""
        }
    }

    @Test func titulosParagrafosECodigo() {
        let b = Markdown.blocos("# Um\n\ntexto com **negrito** e `código`.\n\n```swift\nlet a = 1\n\nlet b = 2\n```\n\n---\n\nfim")
        #expect(b.count == 5)
        #expect(b[0] == .titulo(1, AttributedString("Um")))
        #expect(texto(b[1]) == "texto com negrito e código.")
        #expect(b[2] == .codigo(lingua: "swift", texto: "let a = 1\n\nlet b = 2"))
        #expect(b[3] == .regua)
        #expect(texto(b[4]) == "fim")
    }

    @Test func listasAninhadasETarefas() {
        let b = Markdown.blocos("1. um\n2. dois\n   - a\n   - b\n3. três\n\n- [x] feito\n- [ ] falta")
        guard case .lista(true, let itens) = b[0], case .lista(false, let tarefas) = b[1] else { Issue.record("\(b)"); return }
        #expect(itens.map(\.ordem) == [1, 2, 3])
        guard case .lista(false, let dentro) = itens[1].blocos[1] else { Issue.record("sem sublista"); return }
        #expect(dentro.count == 2 && texto(dentro[1].blocos[0]) == "b")
        #expect(tarefas.map(\.marcado) == [true, false])
        #expect(texto(tarefas[0].blocos[0]) == "feito")
    }

    @Test func tabelaGuardaACelulaVazia() {
        let b = Markdown.blocos("| a | b | c |\n|---|---|---|\n| 1 |  | 3 |\n| x | y<br>z | |")
        guard case .tabela(let cabecalho, let linhas) = b.first else { Issue.record("\(b)"); return }
        #expect(cabecalho.map { String($0.characters) } == ["a", "b", "c"])
        #expect(linhas.map { $0.map { String($0.characters) } } == [["1", "", "3"], ["x", "y\nz", ""]])
    }

    @Test func citacaoComBlocosDentro() {
        let b = Markdown.blocos("> um\n>\n> - dois")
        guard case .citacao(let dentro) = b.first else { Issue.record("\(b)"); return }
        #expect(dentro.count == 2)
    }

    @Test func enderecoSoltoViraLink() {
        let b = Markdown.blocos("veja https://metis.app/a?b=1. e [aqui](docs/x.md) e `https://nao.liga`")
        guard case .paragrafo(let t) = b.first else { Issue.record("\(b)"); return }
        let links = t.runs.compactMap { r in r.link.map { ($0.absoluteString, String(t[r.range].characters)) } }
        #expect(links.map(\.0) == ["https://metis.app/a?b=1", "docs/x.md"])
        #expect(links[0].1 == "https://metis.app/a?b=1")
    }

    @Test func mermaidPelaLinguaOuPeloComeco() {
        #expect(Markdown.blocos("```mermaid\nflowchart TD\nA-->B\n```") == [.diagrama("flowchart TD\nA-->B")])
        #expect(Markdown.ehDiagrama("", "\nsequenceDiagram\nA->>B: oi"))
        #expect(!Markdown.ehDiagrama("swift", "graph TD"))
    }

    /// A resposta chegando pela metade não pode sumir nem quebrar.
    @Test func codigoSemFecharAindaEhCodigo() {
        #expect(Markdown.blocos("antes\n\n```py\nx = 1") .last == .codigo(lingua: "py", texto: "x = 1"))
    }

    @Test func realceSeparaAsPecasESomaOTextoInteiro() {
        let codigo = "func soma(_ a: Int) -> String { // oi\n  return \"x \\\" y\" + 12.5\n}"
        let p = RealceDeCodigo.pedacos(codigo, lingua: "swift")
        #expect(p.map(\.texto).joined() == codigo)
        #expect(p.first == .init(.palavra, "func"))
        #expect(p.contains(.init(.funcao, "soma")) && p.contains(.init(.tipo, "String")))
        #expect(p.contains(.init(.comentario, "// oi")) && p.contains(.init(.texto, "\"x \\\" y\"")) && p.contains(.init(.numero, "12.5")))
        #expect(RealceDeCodigo.pedacos("a # b", lingua: "py").last == .init(.comentario, "# b"))
        #expect(RealceDeCodigo.pedacos("echo $HOME/a#b", lingua: "sh").allSatisfy { $0.tipo != .comentario })
        #expect(RealceDeCodigo.pedacos("x", lingua: "nada") == [.init(.normal, "x")])
    }
}

@Suite struct ArtefatosTests {
    @Test func linkEmMarkdownDaOTituloESemRepetir() {
        let texto = "Publiquei [Mapa do funil](https://claude.ai/code/artifact/abc-123_x). De novo: https://claude.ai/code/artifact/abc-123_x e https://claude.site/artifacts/outro99"
        let a = ArtefatoCitado.achar(texto)
        #expect(a.map(\.id) == ["abc-123_x", "outro99"])
        #expect(a[0].titulo == "Mapa do funil" && a[1].titulo == nil)
        #expect(ArtefatoCitado.achar("sem link de claude.ai aqui").isEmpty)
    }

    @Test func oTituloQueEhOProprioLinkNaoConta() {
        #expect(ArtefatoCitado.achar("[https://claude.ai/artifact/abcdef](https://claude.ai/artifact/abcdef)").first?.titulo == nil)
        #expect(ArtefatoCitado.achar("](https://claude.ai/artifact/abcdef").first?.titulo == nil)
    }

    @Test func aRespostaDaFerramentaTrazOTituloNoJSON() {
        let a = ArtefatoCitado.publicados(#"{"title":"Relatório \"A\"","url":"https://claude.ai/code/artifact/zzz999"}"#)
        #expect(a == [ArtefatoCitado(id: "zzz999", url: "https://claude.ai/code/artifact/zzz999", titulo: "Relatório \"A\"")])
        #expect(ArtefatoCitado.publica("Artifact") && ArtefatoCitado.publica("mcp__x__artifact_publish"))
        #expect(!ArtefatoCitado.publica("ArtifactComments") && !ArtefatoCitado.publica("Bash") && !ArtefatoCitado.publica(nil))
    }
}

@Suite struct TempoDaConversaTests {
    @Test func oTextoVaiDeMinutosAHoras() {
        #expect([0, 59, 60, 754, 3600, 5100, 90_000].map { TempoDaConversa.texto($0) } == ["<1min", "<1min", "1min", "12min", "1h", "1h 25min", "25h"])
    }

    @Test func correndoAndaSozinhoEParadoNao() {
        let lido = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(TempoDaConversa(segundos: 100, correndo: true, lidoEm: lido).total(em: lido.addingTimeInterval(20)) == 120)
        #expect(TempoDaConversa(segundos: 100, correndo: false, lidoEm: lido).total(em: lido.addingTimeInterval(9000)) == 100)
    }

    @Test func leituraIgualNaoTrocaEDiferenteTroca() {
        let lido = Date(timeIntervalSince1970: 1_790_000_000)
        let antes = TempoDaConversa(segundos: 100, correndo: true, lidoEm: lido)
        #expect(antes.trocar(por: .init(segundos: 121, correndo: true, lidoEm: lido.addingTimeInterval(20))) == antes)
        let parou = TempoDaConversa(segundos: 110, correndo: false, lidoEm: lido.addingTimeInterval(20))
        #expect(antes.trocar(por: parou) == parou)
        let pulou = TempoDaConversa(segundos: 300, correndo: true, lidoEm: lido.addingTimeInterval(20))
        #expect(antes.trocar(por: pulou) == pulou)
    }
}
