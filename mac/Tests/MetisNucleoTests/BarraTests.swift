import Foundation
import Testing

@testable import MetisNucleo

@Suite struct BarraTests {
    @Test func aMensagemLevaOTextoEOsCaminhosNoFim() {
        #expect(RegrasDaBarra.mensagem(" olha isso ", anexos: ["/a/b.png", "/c d/e's.pdf"]) == "olha isso /a/b.png '/c d/e'\\''s.pdf'")
        #expect(RegrasDaBarra.mensagem("", anexos: ["/a.png"]) == "/a.png")
    }

    @Test func oBalaoTiraSoOsCaminhosDasPontas() {
        #expect(RegrasDaBarra.semCaminhos("olha '/c d/x.png' /a.png", ["/c d/x.png", "/a.png"]) == "olha")
        #expect(RegrasDaBarra.semCaminhos("/a.png o que é?", ["/a.png"]) == "o que é?")
        #expect(RegrasDaBarra.semCaminhos("mude /a.png para b", ["/a.png"]) == "mude /a.png para b")
        #expect(RegrasDaBarra.semCaminhos("/a.png", ["/a.png"]).isEmpty)
    }

    @Test func oGatilhoDaSugestao() {
        #expect(RegrasDaBarra.gatilho("/cle") == .comando("cle"))
        #expect(RegrasDaBarra.gatilho("/") == .comando(""))
        #expect(RegrasDaBarra.gatilho("oi /cle") == nil)
        #expect(RegrasDaBarra.gatilho("veja @Personal") == .nota("Personal"))
        #expect(RegrasDaBarra.gatilho("fulano@gmail") == nil)
        #expect(RegrasDaBarra.gatilho("/a/b") == nil)
        #expect(RegrasDaBarra.gatilho("") == nil)
    }

    @Test func oComandoIgualVemPrimeiro() {
        let c = ["/clear-all", "/x-clear", "/clear"].map { ComandoDaBarra(nome: $0, descricao: "", origem: "") }
        #expect(RegrasDaBarra.filtrar(c, "clear").map(\.nome) == ["/clear", "/clear-all", "/x-clear"])
    }

    @Test func tipoETamanho() {
        #expect(RegrasDaBarra.tipo("Foto.HEIC") == "imagem" && RegrasDaBarra.tipo("a.xlsx") == "planilha" && RegrasDaBarra.tipo("semextensao") == "arquivo")
        #expect(RegrasDaBarra.tamanho(12) == "12 B" && RegrasDaBarra.tamanho(1536) == "1,5 KB" && RegrasDaBarra.tamanho(50 * 1024 * 1024) == "50 MB")
    }

    @Test func modeloEForcaDaBarra() throws {
        let json = #"{"cli":"claude","modelos":[{"id":"opus","nome":"Opus","descricao":"","esforcos":["low","high"],"esforco_padrao":"high","origem":"cli"},{"id":"haiku","nome":"Haiku","descricao":"","esforcos":[],"esforco_padrao":null,"origem":"cli"}],"esforcos":["low","medium"],"padrao":{"modelo":"opus","esforco":"high","do_agente":false},"atual":{"modelo":null,"esforco":null}}"#
        let m = try JSONDecoder().decode(ModelosDaSessao.self, from: Data(json.utf8))
        var s = Sessao(id: "s", title: "t", kind: "claude", status: "running", cwd: "/")
        #expect(RegrasDaBarra.escolha(s, m) == ("Opus", "Alta"))
        s.statusline = LinhaDeEstado(model: "Opus 4.9", effort: "low")
        #expect(RegrasDaBarra.escolha(s, m) == ("Opus 4.9", "Baixa"))
        s.modelo = "haiku"
        s.esforco = "max"
        #expect(RegrasDaBarra.escolha(s, m) == ("Opus 4.9", "Baixa"))  // o que a CLI diz que está em uso
        s.statusline = nil  // acabou de trocar: a CLI ainda não disse nada
        #expect(RegrasDaBarra.escolha(s, m) == ("Haiku", "Máxima"))
        #expect(m.forcas(nil) == ["low", "high"] && m.forcas("haiku") == ["low", "medium"])
    }

    /// O que o núcleo devolve com a lista do Claude Code.
    private func versoes(atual: String = "null", aviso: String = "null") throws -> ModelosDaSessao {
        let todas = #"["low","medium","high","xhigh","max"]"#
        let json = """
        {"cli":"claude","da_cli":true,"esforcos":\(todas),"padrao":{"modelo":"claude-opus-5-5","esforco":"xhigh"},"atual":{"modelo":\(atual),"esforco":null},"aviso":\(aviso),"modelos":[
        {"id":"opus","nome":"Opus","familia":"Opus","resolve":"claude-opus-5-6","sem_forca":false,"esforcos":\(todas),"esforco_padrao":null},
        {"id":"claude-opus-5-6","nome":"Opus 5.6","familia":"Opus","resolve":null,"sem_forca":false,"esforcos":\(todas),"esforco_padrao":null},
        {"id":"claude-opus-5-5","nome":"Opus 5.5","familia":"Opus","resolve":null,"sem_forca":false,"esforcos":\(todas),"esforco_padrao":null},
        {"id":"claude-opus-4-6","nome":"Opus 4.6","familia":"Opus","resolve":null,"sem_forca":false,"esforcos":["low","medium","high","max"],"esforco_padrao":null},
        {"id":"claude-haiku-4-5-20251001","nome":"Haiku 4.5","familia":"Haiku","resolve":null,"sem_forca":true,"esforcos":[],"esforco_padrao":null}]}
        """
        return try JSONDecoder().decode(ModelosDaSessao.self, from: Data(json.utf8))
    }

    @Test func cadaVersaoEUmaOpcao() throws {
        let m = try versoes()
        #expect(m.modelos.map(\.rotulo) == ["Opus, sempre a mais nova (hoje 5.6)", "Opus 5.6", "Opus 5.5", "Opus 4.6", "Haiku 4.5"])
        #expect(m.familias.map(\.count) == [4, 1])
        #expect(m.nome("opus") == "Opus 5.6" && m.nome("Opus") == "Opus 5.6" && m.nome("claude-opus-4-1") == "Opus 4.1")
        #expect(m.forcas("claude-opus-4-6") == ["low", "medium", "high", "max"] && m.forcas("claude-haiku-4-5").isEmpty && m.forcas(nil).count == 5)
        #expect(m.foraDaLista("claude-opus-4-1") && m.foraDaLista("fable") && !m.foraDaLista("opusplan") && !m.foraDaLista("OPUS") && !m.foraDaLista(""))
        #expect(RegrasDaBarra.nomeDoModelo("claude-sonnet-4-20250514") == "Sonnet 4" && RegrasDaBarra.nomeDoModelo("gpt-6.2-sol") == "gpt-6.2-sol")
    }

    @Test func avisaQuandoAVersaoNaoEAEscolhida() throws {
        var s = Sessao(id: "s", title: "t", kind: "claude", status: "waiting", cwd: "/")
        s.modelo = "claude-opus-4-1"
        let m = try versoes(atual: #""claude-opus-4-1""#, aviso: #""fora da lista""#)
        #expect(RegrasDaBarra.avisoDoModelo(s, m) == "fora da lista")
        // A CLI trocou a aposentada pela mais nova sem dizer nada.
        s.statusline = LinhaDeEstado(model: "Opus 5.6", model_id: "claude-opus-5-6")
        #expect(RegrasDaBarra.avisoDoModelo(s, m) == "Você escolheu o Opus 4.1, mas quem está respondendo é o Opus 5.6.")
        s.modelo = "claude-opus-5-6"
        #expect(RegrasDaBarra.avisoDoModelo(s, m) == nil)  // o aviso lido era o da escolha anterior
        s.statusline?.model_id = "claude-opus-5-6[1m]"
        #expect(RegrasDaBarra.avisoDoModelo(s, m) == nil)
        s.modelo = "opus"
        s.statusline?.model_id = "claude-opus-7"
        #expect(RegrasDaBarra.avisoDoModelo(s, m) == nil)  // o apelido acompanha a mais nova
        s.modelo = "claude-haiku-4-5-20251001"
        s.esforco = "high"
        s.statusline = nil
        #expect(RegrasDaBarra.escolha(s, m) == ("Haiku 4.5", ""))
    }

    @Test func oKanbanOfereceAsVersoesEAsForcasDeCadaUma() throws {
        let m = try versoes()
        var jeito = JeitoDeRodar(modelo: "claude-opus-4-6", esforco: "xhigh")
        #expect(jeito.opcoesDeModelo(m).first?.rotulo == "padrão da CLI (Opus 5.5)" && jeito.opcoesDeModelo(m).count == 6)
        #expect(jeito.opcoesDeModelo(nil).map(\.rotulo) == ["padrão da CLI", "Opus 4.6"])  // a lista ainda não chegou
        #expect(jeito.comForcaAceita(m).esforco.isEmpty && jeito.comForcaAceita(nil).esforco == "xhigh")
        jeito.esforco = "max"
        #expect(jeito.comForcaAceita(m) == jeito && jeito.opcoesDeForca(m).map(\.valor) == ["", "low", "medium", "high", "max"])
        jeito.modelo = "claude-opus-4-1"
        #expect(jeito.opcoesDeModelo(m).last?.rotulo == "Opus 4.1 (indisponível)" && jeito.modeloPorExtenso([]) == "Claude · Opus 4.1 · máximo")
    }

    @Test func wavDe16BitsMono() {
        let d = WAV.montar([0, 1, -1, 2])
        #expect(d.count == 52 && d.prefix(4) == Data("RIFF".utf8))
        #expect([UInt8](d.suffix(8)) == [0, 0, 0xFF, 0x7F, 0x00, 0x80, 0xFF, 0x7F])
        #expect([UInt8](d[24..<28]) == [0x80, 0x3E, 0, 0])
    }

    @Test func tokensEDolar() {
        #expect(Formato.tokens(950) == "950" && Formato.tokens(12_340) == "12,3k" && Formato.tokens(1_200_000) == "1,2M" && Formato.tokens(nil) == "–")
        #expect(Formato.dolar(3.456) == "US$ 3,46")
    }
}

@Suite struct TelaDoAgenteTests {
    private let traco = String(repeating: "─", count: 40)
    private func ler(_ linhas: [String]) -> TelaDoAgente { TelaDoAgente.ler(linhas.map { .init($0) }) }

    @Test func caixaVaziaDoClaude() {
        #expect(ler(["oi", traco, "❯ ", traco, "  ? for shortcuts"]).caixa)
        #expect(!ler(["oi", traco, "❯ escrevendo", traco]).caixa)
        // A dica apagada dentro da caixa não é texto seu.
        let dica = TelaDoAgente.ler([.init(traco), .init("❯ Try \"edit x\"", forte: "❯              "), .init(traco)])
        #expect(dica.caixa)
        #expect(ler([traco + " minha sessão ─", "❯", traco]).caixa)
    }

    @Test func menuDePermissaoSeguraAMensagem() {
        let t = ler(["Do you want to proceed?", "❯ 1. Yes", "  2. No", "", "Esc to cancel · Tab to amend"])
        #expect(t.opcao && t.dica && !t.textoLivre)
        #expect(t.segura(tipo: "claude") && t.segura(tipo: "codex"))
        #expect(t.menu(tipo: "claude", caixaVista: false))
    }

    /// Sessão nova num painel alto: o menu está em cima e o resto da tela está em branco.
    @Test func menuNoAltoDeUmaTelaVaziaTambemSegura() {
        let t = ler(["Do you trust this folder?", "❯ 1. Yes", "  2. No", "Enter to confirm · Esc to cancel"] + Array(repeating: "", count: 40))
        #expect(t.segura(tipo: "claude") && t.menu(tipo: "claude", caixaVista: false))
    }

    @Test func aOpcaoDeEscreverNaoSegura() {
        let t = ler(["  1. Azul", "❯ 2. Type something.", "Enter to select · Esc to cancel"])
        #expect(t.textoLivre && !t.segura(tipo: "claude"))
    }

    @Test func listaDaRespostaNaoEhMenu() {
        #expect(!ler(["1. Yes", "2. No", "escolha uma"]).opcao)
        // Mensagem sua que começa com número, com o Codex trabalhando: tem opção, não tem dica.
        let t = ler(["› 1. arrume o botão", "", "Working"])
        #expect(t.opcao && !t.dica && !t.menu(tipo: "codex", caixaVista: false))
        #expect(!ler(["❯ oi", "esc to interrupt"]).opcao)
    }

    @Test func menuSemNumeroEHooksDoCodex() {
        #expect(ler(["❯ No, exit", "  Yes, I accept", "Enter to confirm · Esc to cancel"]).segura(tipo: "claude"))
        #expect(ler(["Hooks need review", "Press t to trust all"]).segura(tipo: "codex"))
    }

    @Test func noClaudeACaixaQueSumiuTrocaPeloTerminal() {
        #expect(ler(["alguma tela"]).menu(tipo: "claude", caixaVista: true))
        #expect(!ler(["alguma tela"]).menu(tipo: "claude", caixaVista: false))
    }
}
