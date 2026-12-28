import Foundation
@testable import MetisNucleo
import Testing

@Suite struct UsoDosModelosTests {
    @Test func aFamiliaVemDoNomeOuDoProvedor() {
        #expect(UsoDosModelos.Familia.de("Opus 5.6") == .opus)
        #expect(UsoDosModelos.Familia.de("Mythos 5") == .fable)
        #expect(UsoDosModelos.Familia.de("gpt-6-codex") == .codex)
        #expect(UsoDosModelos.Familia.de("o4 mini") == .codex)
        #expect(UsoDosModelos.Familia.de("Opus 5.6", provedor: "codex") == .codex)
        #expect(UsoDosModelos.Familia.de("outro modelo") == .outros)
    }

    @Test func leORelatorioEMontaAsBarras() throws {
        let json = """
        {"dias":7,"desde":"2026-12-18","ate":"2026-12-24","total":{"custo":40,"tokens":9000,"respostas":12,"sessoes":2,"entrada":1,"saida":2,"cache_5m":3,"cache_1h":4,"cache_lido":5},
         "hoje":{"custo":10,"tokens":100,"respostas":3},
         "por_dia":[{"dia":"2026-12-23","custo":30,"tokens":8000,"modelos":{"Opus 5.6":20,"Opus 5.5":5,"Haiku 5.5":5},"tokens_modelos":{"Opus 5.6":8000}},{"dia":"2026-12-24","custo":0,"tokens":0,"modelos":{},"tokens_modelos":{}}],
         "por_modelo":[{"provedor":"codex","modelo":"gpt-6","nome":"GPT-6","custo":0,"tokens":700,"respostas":1,"sessoes":1,"entrada":0,"saida":0,"cache_5m":0,"cache_1h":0,"cache_lido":0,"com_preco":false},
                       {"provedor":"claude","modelo":"claude-opus-5-6","nome":"Opus 5.6","custo":30,"tokens":8000,"respostas":11,"sessoes":1,"entrada":1,"saida":2,"cache_5m":3,"cache_1h":4,"cache_lido":5,"com_preco":true}],
         "por_projeto":[{"projeto":"loja","custo":30,"tokens":8000,"respostas":4,"modelos":{"Haiku 5.5":1,"Opus 5.6":20,"Sonnet 5.6":9}}],"sem_preco":["GPT-6"],"atualizado":1.5}
        """
        let r = try JSONDecoder().decode(UsoDosModelos.self, from: Data(json.utf8))
        let barras = r.barras(.custo)
        #expect(barras[0].partes == [.opus: 25, .haiku: 5] && barras[0].total == 30 && barras[1].total == 0)
        #expect(r.barras(.tokens)[0].partes == [.opus: 8000])
        #expect(r.maisGastou?.modelo.nome == "Opus 5.6" && r.maisGastou?.parte == 75)
        #expect(r.por_modelo[0].soOTotal && !r.por_modelo[1].soOTotal && r.por_modelo[1].gravado == 7 && r.total?.gravado == 7)
        #expect(r.por_projeto?[0].principais == "Opus 5.6, Sonnet 5.6")
        // A barra de status segue lendo a resposta curta.
        #expect(try JSONDecoder().decode(UsoDosModelos.self, from: Data(#"{"por_modelo":[],"atualizado":1}"#.utf8)).barras(.custo).isEmpty)
    }

    @Test func oEixoEOsNumeros() {
        #expect(UsoDosModelos.eixo(0) == [0, 1] && UsoDosModelos.eixo(23.4) == [0, 5, 10, 15, 20, 25] && UsoDosModelos.eixo(480) == [0, 100, 200, 300, 400, 500])
        for maior in [0.03, 0.7, 1, 1.2, 9.9, 10, 26, 900, 4_800_000] {
            let e = UsoDosModelos.eixo(maior)
            #expect((3...6).contains(e.count) && e.last! >= maior * 0.999 && e[e.count - 2] < maior)
        }
        #expect(Formato.dolarCurto(12.5) == "US$ 12,50" && Formato.dolarCurto(1234.4) == "US$ 1.234")
        #expect(Formato.diaCurto("2026-12-24") == "24/12")
    }

    @Test func quandoOLimiteZera() throws {
        let agora = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 10)))
        let t = agora.timeIntervalSince1970
        #expect(Formato.zera(t + 5400, agora: agora) == "zera às 11:30")
        #expect(Formato.zera(t + 86400, agora: agora) == "zera amanhã às 10:00")
        #expect(Formato.zera(t + 4 * 86400 + 6 * 3600, agora: agora) == "zera em 4 d 6 h")
        #expect(Formato.zera(nil, agora: agora) == "" && Formato.zera(t - 3 * 86400, agora: agora) == "")
    }
}

@Suite struct AtalhosTests {
    @Test func oArquivoDaMetisAtualValeAqui() {
        let vale = Atalhos.emVigor(["dividir.baixo": "Meta+Shift+KeyE", "ditar": "", "workspace.zzz": "Meta+KeyY"])
        #expect(vale["dividir.baixo"] == "Meta+Shift+KeyE" && vale["ditar"] == "" && vale["paleta"] == "Meta+KeyK")
        #expect(vale["workspace.zzz"] == nil)
    }

    @Test func nuncaHaDuasAcoesNaMesmaTecla() {
        // Ninguém nasce repetido, e nenhum padrão é recusado pela própria regra.
        let padroes = Atalhos.acoes.map(\.padrao).filter { !$0.isEmpty }
        #expect(Set(padroes).count == padroes.count && Set(Atalhos.acoes.map(\.id)).count == Atalhos.acoes.count)
        for a in Atalhos.acoes where !a.padrao.isEmpty { #expect(Atalhos.problema(a.padrao) == nil, "\(a.id)") }
        // No arquivo, ⌘T foi dado a outra ação: o padrão do terminal novo cede, venha antes ou depois na lista.
        #expect(Atalhos.emVigor(["web.voltar": "Meta+KeyT"])["terminal.novo"] == "")
        #expect(Atalhos.emVigor(["paleta": "Meta+KeyT"])["terminal.novo"] == "")
    }

    @Test func mudarTiraDaOutraEGuardaSoOQueMuda() {
        let (novos, de) = Atalhos.mudar("ditar", para: "Meta+KeyD", em: ["workspace.zzz": "Meta+KeyY"])
        #expect(de?.id == "dividir.direita")
        #expect(novos == ["ditar": "Meta+KeyD", "dividir.direita": "", "workspace.zzz": "Meta+KeyY"])
        // De volta ao padrão, sai do arquivo; o que é só da outra janela fica.
        #expect(Atalhos.mudar("ditar", para: "Meta+Shift+KeyM", em: novos).mudados == ["dividir.direita": "", "workspace.zzz": "Meta+KeyY"])
        #expect(Atalhos.mudar("ditar", para: "", em: [:]) == (["ditar": ""], nil))
    }

    @Test func daTeclaFisicaAoRotulo() {
        #expect(Atalhos.combo(tecla: 2, [.command, .shift]) == "Meta+Shift+KeyD")
        #expect(Atalhos.combo(tecla: 50, .control) == "Ctrl+Backquote" && Atalhos.combo(tecla: 122, []) == "F1" && Atalhos.combo(tecla: 55, .command) == nil)
        #expect(Atalhos.rotulo("Meta+Shift+KeyD") == "⇧⌘D" && Atalhos.rotulo("Meta+Ctrl+Alt+ArrowUp") == "⌃⌥⌘↑" && Atalhos.rotulo("") == "")
        #expect(Set(Atalhos.codigos.values).count == Atalhos.codigos.count)
    }

    @Test func oQueNaoServe() {
        #expect(Atalhos.problema("KeyD") != nil && Atalhos.problema("Shift+KeyD") != nil && Atalhos.problema("Meta+KeyQ") != nil && Atalhos.problema("Meta+Digit3") != nil)
        #expect(Atalhos.problema("F5") == nil && Atalhos.problema("Meta+Alt+Digit3") == nil)
    }
}

@Suite struct SinoTests {
    private func regras(terminou: Bool = true) throws -> Ajustes.Avisos {
        try JSONDecoder().decode(Ajustes.Avisos.self, from: Data(#"{"terminou":\#(terminou),"espera":true,"aprovacao":true,"erro":true,"som":true,"volume":0.6,"silencio":false}"#.utf8))
    }

    @Test func guardaOsUltimosCinquentaERespeitaOsAjustes() throws {
        var caixa = CaixaDeAvisos()
        for i in 0..<60 { #expect(caixa.receber(AvisoDoSino(.terminou, "t\(i)", ""), regras: try regras())) }
        #expect(caixa.avisos.count == 50 && caixa.avisos[0].titulo == "t59" && caixa.porLer == 50)
        #expect(!caixa.receber(AvisoDoSino(.terminou, "calado", ""), regras: try regras(terminou: false)))
        #expect(caixa.receber(AvisoDoSino(.versao, "nova", ""), regras: try regras(terminou: false)))
    }

    @Test func lerResolverENaoRepetir() throws {
        var caixa = CaixaDeAvisos()
        let nova = AvisoDoSino(.versao, "v2 pronta", "", acao: .atualizar("v2"), chave: "atualizar:v2")
        #expect(caixa.receber(nova, regras: nil) && !caixa.receber(nova, regras: nil))
        _ = caixa.receber(AvisoDoSino(.espera, "a", "", sessao: "s1"), regras: nil)
        _ = caixa.receber(AvisoDoSino(.terminou, "b", "", sessao: "s2"), regras: nil)
        caixa.ler(sessao: "s1")
        #expect(caixa.porLer == 2)
        caixa.resolver("atualizar:v2")
        #expect(caixa.avisos.last?.acao == nil && caixa.avisos.last?.lido == true && caixa.porLer == 1)
        // Vai e volta do disco igual.
        #expect(try JSONDecoder().decode(CaixaDeAvisos.self, from: JSONEncoder().encode(caixa)) == caixa)
    }

    @Test func oAlvoDoClique() {
        #expect(AvisoDoSino(.aprovacao, "", "", sessao: "s", aprovacao: "a").alvo == "aprovacao:a")
        #expect(AvisoDoSino(.terminou, "", "", sessao: "s").alvo == "sessao:s" && AvisoDoSino(.versao, "", "").alvo == "versao:" && AvisoDoSino(.erro, "", "").alvo == "")
    }

    @Test func oFimDoLancamento() throws {
        let evento = Evento.ler(Data(#"{"type":"lancamento","lancamento":{"estado":"publicar","versao":"v1.22.0","push_erro":"  sem\n rede "}}"#.utf8))
        guard case .lancamento(let l)? = evento else { Issue.record("não leu"); return }
        let aviso = try #require(l.aviso)
        #expect(aviso.acao == .publicar("v1.22.0") && aviso.chave == "publicar:v1.22.0" && aviso.texto.hasSuffix("O push: sem rede"))
        #expect(Lancamento(estado: "publicada", versao: "v2", titulo: "tudo novo").aviso?.texto == "O main e a tag estão no GitHub: tudo novo.")
        #expect(Lancamento(estado: "erro").aviso?.titulo == "Lançamento da MÊTIS parou" && Lancamento(estado: "lancando").aviso == nil && Lancamento().aviso == nil)
    }

    @Test func oToqueTemUmaOuDuasNotasENaoEstoura() {
        #expect(Toque.amostras(notas: 1, volume: 0).isEmpty)
        let uma = Toque.amostras(notas: 1, volume: 1), duas = Toque.amostras(notas: 2, volume: 1)
        #expect(uma.count == 14112 && duas.count == Int(0.67 * Toque.taxa))
        #expect(duas.allSatisfy { abs($0) <= 0.2501 } && (uma.max() ?? 0) > 0.2 && abs(uma.last ?? 1) < 0.001)
    }

    @Test func osEventosNovos() {
        #expect(Evento.ler(Data(#"{"type":"atalhos"}"#.utf8)) == .atalhos && Evento.ler(Data(#"{"type":"comandos"}"#.utf8)) == .comandos)
        #expect(Evento.ler(Data(#"{"type":"automation.run","automation":"a1","run":7,"status":"erro","error":"caiu"}"#.utf8)) == .execucao(7, automacao: "a1", estado: "erro", erro: "caiu"))
        #expect(Evento.ler(Data(#"{"type":"automation.run","automation":"a1","run":8,"status":"rodando"}"#.utf8)) == .execucao(8, automacao: "a1", estado: "rodando", erro: nil))
    }
}

@Suite struct TelasDosAjustesTests {
    @Test func aBuscaAchaPorNomeSinonimoEOutraLingua() {
        #expect(BuscaNosAjustes.achar("hibern").first?.rotulo == "Hibernar agente parado")
        #expect(BuscaNosAjustes.achar("dark").first?.rotulo == "Tema")
        #expect(BuscaNosAjustes.achar("PERMISSAO").first?.rotulo == "Modo de permissão das sessões novas")
        #expect(BuscaNosAjustes.achar("letra terminal").first?.rotulo == "Letra do terminal")
        #expect(BuscaNosAjustes.achar("  ").isEmpty && BuscaNosAjustes.achar("xyzw").isEmpty)
        let comandos = [ComandoSalvo(id: "1", nome: "Rodar os testes", texto: "uv run pytest")]
        #expect(BuscaNosAjustes.achar("pytest", extras: BuscaNosAjustes.extras(comandos: comandos)).first?.secao == .comandos)
        #expect(BuscaNosAjustes.achar("dividir para baixo", extras: BuscaNosAjustes.extras(comandos: [])).first?.secao == .atalhos)
    }

    @Test func todaSecaoEstaNumGrupoESeAcha() {
        #expect(Set(SecaoAjustes.grupos.flatMap(\.secoes)) == Set(SecaoAjustes.allCases))
        #expect(Set(BuscaNosAjustes.fixos.map(\.secao)) == Set(SecaoAjustes.allCases))
        #expect(Set(BuscaNosAjustes.fixos.map(\.id)).count == BuscaNosAjustes.fixos.count)
    }

    @Test func asSkillsDoProjetoVemPrimeiro() throws {
        let json = """
        [{"nome":"Zelo","descricao":"revisa","origem":"usuário","pasta":"/c/.claude/skills/zelo","arquivo":"/c/z","destino":"claude","fonte":{"tipo":"git","origem":"https://x"}},
         {"nome":"abrir","descricao":"","origem":"usuário","pasta":"/c/outra conta/abrir","arquivo":"/c/a","destino":null,"fonte":null},
         {"nome":"Loja","descricao":"Só daqui","origem":"projeto","pasta":"/p/.claude/skills/loja nova","arquivo":"/p/l","destino":"projeto","fonte":null}]
        """
        let lista = try JSONDecoder().decode([Skill].self, from: Data(json.utf8))
        #expect(Skill.filtrar(lista, "").map(\.nome) == ["Loja", "abrir", "Zelo"])
        #expect(Skill.filtrar(lista, "so DAQUI").map(\.nome) == ["Loja"] && lista[2].naRota == "loja%20nova" && lista[0].doGit)
    }

    @Test func oTextoDaAtualizacao() throws {
        func info(_ s: String) throws -> InfoVersao { try JSONDecoder().decode(InfoVersao.self, from: Data(#"{"versao":"1.0.0","instalada":true,\#(s)}"#.utf8)) }
        #expect(try info(#""nova":null,"ultima":"v1.0.0""#).textoDaAtualizacao.hasPrefix("Esta é a mais nova (v1.0.0)."))
        #expect(try info(#""nova":"v2","ocioso_min":5,"preparo":{"estado":"pronta","versao":"v2"}"#).textoDaAtualizacao.contains("depois de 5 min"))
        #expect(try !info(#""nova":"v2","ocioso_min":0,"preparo":{"estado":"pronta","versao":"v2"}"#).textoDaAtualizacao.contains("depois de"))
        #expect(try info(#""nova":"v2","preparo":{"estado":"erro","erro":"faltou espaço"}"#).textoDaAtualizacao.contains("faltou espaço"))
        #expect(try info(#""nova":"v2","preparando":true"#).textoDaAtualizacao.contains("(montando)"))
        #expect(InfoVersao.daParaForcar(["um agente trabalhando"]) && !InfoVersao.daParaForcar(["não há versão nova"]) && !InfoVersao.daParaForcar([]))
    }

    @Test func osAjustesNovosDoNucleo() throws {
        let a = try JSONDecoder().decode(Ajustes.self, from: Data(#"{"permissao_claude":"auto","confiar_pastas":true,"manter_acordado":"agente","vista_agente":"conversa","avisos":{"terminou":true,"espera":true,"aprovacao":true,"erro":true,"som":true,"volume":0.45,"silencio":false}}"#.utf8))
        #expect(a.permissao_claude == "auto" && a.confiar_pastas == true && a.avisos?.volume == 0.45)
        #expect(ComandoSalvo.daqui([.init(id: "a"), .init(id: "b", projeto: "/p"), .init(id: "c", projeto: "/q")], projeto: "/p").map(\.id) == ["a", "b"])
    }
}
