import Foundation
import Testing
@testable import MetisNucleo

@Suite struct NotasTests {
    static let nota = """
    # Embeddings

    Um vetor por texto. Veja [[RAG|o RAG]] e ![[figura.png]].

    > [!tip] Atalho
    > Normalize antes.
    > - vale para [[Cosseno]]

    ```md
    > [!pergunta] isto é código [[x]]
    ```

    > [!pergunta] Previsão
    > O que muda com
    > mais dimensões?
    > - [ ] nada
    > - [ ] custo e nuance

    > citação comum
    """

    @Test func aNotaViraPedacosNaOrdem() {
        let p = Nota.pedacos(Self.nota)
        guard p.count == 5, case .markdown(let comeco) = p[0], case .callout(let tipo, let titulo, let corpo) = p[1], case .markdown(let codigo) = p[2], case .pergunta(let q) = p[3], case .markdown(let fim) = p[4] else { Issue.record("\(p)"); return }
        #expect(comeco.hasPrefix("Um vetor") && tipo == "tip" && titulo == "Atalho" && corpo == "Normalize antes.\n- vale para [[Cosseno]]")
        #expect(codigo.contains("[!pergunta] isto é código") && fim == "> citação comum")
        #expect(q.ordem == 0 && q.titulo == "Previsão" && q.pergunta == "O que muda com mais dimensões?" && q.opcoes.map(\.texto) == ["nada", "custo e nuance"] && q.respondida == nil)
    }

    @Test func osLinksDoObsidian() {
        #expect(Nota.preparar("Veja [[RAG|o RAG]] e ![[figura.png]] e [[Nota#Parte]].") == "Veja [o RAG](metis-nota:RAG) e `figura.png` e [Nota#Parte](metis-nota:Nota).")
        #expect(Nota.preparar("a\n```\n[[fica]]\n```\n[[vira]]") == "a\n```\n[[fica]]\n```\n[vira](metis-nota:vira)")
        #expect(Texto.nota(URL(string: Nota.endereco("Ação & Reação"))!) == "Ação & Reação")
        #expect(Nota.alvo("\"[[Personal Harness|PH]]\"") == "Personal Harness" && Nota.alvo("solto") == nil)
        #expect(Nota.etiquetas("[ia, \"#rag\"]") == ["ia", "rag"])
    }

    @Test func aRespostaFicaNaNota() throws {
        let marcada = Nota.marcar(Self.nota, pergunta: 0, opcao: "custo e nuance", resumo: "B · confiança 70%\n · porque sim")
        #expect(marcada.contains("> - [x] custo e nuance\n> Resposta: B · confiança 70% · porque sim\n"))
        #expect(marcada.contains("> - [ ] nada") && Nota.marcar(Self.nota, pergunta: 3, opcao: "x", resumo: "y") == Self.nota)
        guard case .pergunta(let q) = Nota.pedacos(marcada)[3] else { Issue.record("sem pergunta"); return }
        #expect(q.respondida == 1 && q.resposta.hasPrefix("B · confiança 70%"))
    }

    @Test func oTrechoMarcaOAchado() {
        let t = Nota.trecho("> [!abstract] # O \u{02}núcleo\u{03} manda")
        #expect(t.map(\.texto) == ["O ", "núcleo", " manda"] && t.map(\.achou) == [false, true, false])
    }

    @Test func aBuscaNaArvoreGuardaAsPastas() {
        let arvore = [NoDoVault(nome: "01", caminho: "01", filhos: [NoDoVault(nome: "Ação", caminho: "01/Ação.md"), NoDoVault(nome: "Outra", caminho: "01/Outra.md")]), NoDoVault(nome: "HOME", caminho: "HOME.md")]
        let r = NoDoVault.filtrar(arvore, "acao")
        #expect(r.count == 1 && r[0].filhos?.map(\.nome) == ["Ação"] && NoDoVault.filtrar(arvore, " ").count == 2)
    }
}

@Suite struct CorteDaConversaTests {
    @Test func oFimFicaInteiroEQuemLeNaoPula() {
        let ids = (0..<100).map { "b\($0)" }
        #expect(CorteDaConversa.novo(Array(ids.prefix(20)), noFim: true, ancora: nil) == 0)
        let corte = CorteDaConversa.novo(ids, noFim: true, ancora: "b10")
        #expect(corte == 72 && ids.count - corte >= 24)
        // Anda de 12 em 12: uma mensagem nova não troca a divisão a cada vez.
        #expect(CorteDaConversa.novo(ids + ["x"], noFim: true, ancora: nil) == 72)
        // Lendo acima, chegaram 40 antigas: o corte segue no mesmo bloco.
        #expect(CorteDaConversa.novo((0..<40).map { "a\($0)" } + ids, noFim: false, ancora: "b72") == 112)
        #expect(CorteDaConversa.novo(ids, noFim: false, ancora: "sumiu") == 72)
    }
}

@Suite struct EstudoTests {
    private func conceito(_ titulo: String, dominio: Int = 0, acertos: Int = 0, erros: Int = 0, confianca: Double? = nil, vencido: Bool = false, semana: JSONValor? = nil) -> Conceito {
        Conceito(titulo: titulo, caminho: titulo, dominio: dominio, confianca_media: confianca, calibracao: nil, proxima_revisao: "2026-12-30", vencido: vencido, acertos: acertos, erros: erros, semana: semana)
    }

    @Test func oMedidoContraOQueVoceAchava() {
        let c = conceito("RAG", dominio: 3, acertos: 1, erros: 3, confianca: 4)
        #expect(c.medido == 0.25 && c.achava == 0.75 && c.recado == "achava que sabia mais")
        let sem = conceito("X", dominio: 3, confianca: 5)
        #expect(sem.medido == 0.75 && sem.achava == nil && sem.recado == nil && conceito("Y", vencido: true).recado == "revisar hoje")
        #expect(conceito("Z", acertos: 1, erros: 0, confianca: 2).recado == "sabe mais do que acha" && c.detalhe == "faço sozinho · 1 acerto e 3 erros · você achava 75% · revisão 30/12")
    }

    @Test func osDestaquesDoHoje() {
        let m = MapaDoEstudo(projeto: "P", conceitos: [conceito("B"), conceito("Semana", semana: .numero(3)), conceito("A"), conceito("Vencido", vencido: true)], resumo: .init(total: 4, vencidos: 1, calibracao_media: 0.3))
        #expect(m.destaques(semana: 3, limite: 3).map(\.titulo) == ["Vencido", "Semana", "A"] && m.calibracao == "um pouco descalibrada")
        #expect(m.porDominio.map(\.nivel) == [0] && m.porDominio[0].conceitos.first?.titulo == "Vencido")
    }

    @Test func asDatasEOCronograma() throws {
        #expect(DiaIso.somar("2026-12-28", 7) == "2027-01-04" && DiaIso.curto("2026-11-16") == "16/11" && DiaIso.inteiro("2026-11-16") == "16/11/2026" && DiaIso.curto("") == "sem data")
        let uma = SemanaEmEdicao.seguinte([], inicioDoPlano: "2026-11-16")
        #expect(uma.inicio == "2026-11-16" && uma.fim == "2026-11-22")
        #expect(SemanaEmEdicao.seguinte([uma], inicioDoPlano: nil).inicio == "2026-11-23" && SemanaEmEdicao.seguinte([], inicioDoPlano: "?", hoje: "2026-12-01").inicio == "2026-12-01")
        var r = RascunhoDePlano(hoje: "2026-12-28")
        #expect(r.fim == "2027-02-21" && !r.pronto)
        r.nome = "Inglês"
        #expect(r.pronto)
        r.fim = "2026-01-01"
        #expect(!r.pronto)
    }

    @Test func oPlanoSabeSeDaParaRecomecar() throws {
        var p = try JSONDecoder().decode(PlanoDeEstudo.self, from: Data(#"{"nome":"P","estado":"ativo","em_foco":true,"tema":"","inicio":"2026-11-16","fim":"2027-01-10","semanas":8,"horas_semana":"2,5","cronograma":[{"numero":1,"inicio":"2026-11-16","fim":"2026-11-22","foco":"a"},{"numero":2,"inicio":"2026-12-28","fim":"2027-01-03","foco":"b","atual":true}]}"#.utf8))
        #expect(p.metaDaSemana == 150 && p.andado(hoje: "2026-12-28") == 0.5 && p.podeRecomecar(hoje: "2026-12-28"))
        p.semana_atual = p.cronograma?[0]
        #expect(!p.podeRecomecar(hoje: "2026-11-17"))
        p.semanas = 0
        #expect(!p.podeRecomecar(hoje: "2027-12-28"))
    }

    @Test func aRevisaoSoLevaOMarcado() throws {
        let json = #"{"plano":"P","autor":"Platão","criada":1,"pedido":"","resumo":"","semanas":[{"inicio":"2026-12-28","fim":"2027-01-03","foco":"RAG","entrega":"demo","atual":[],"igual":false,"do_pedro":false,"mudou_depois":false,"marcada":true},{"inicio":"2027-01-04","fim":"2027-01-10","foco":"X","entrega":"","atual":[{"inicio":"2027-01-04","fim":"2027-01-10","foco":"meu","entrega":"e"}],"igual":false,"do_pedro":true,"mudou_depois":false,"marcada":false}],"sobram":[{"inicio":"2027-02-01","fim":"2027-02-07","foco":"s","entrega":"","do_pedro":true}]}"#
        let p = try JSONDecoder().decode(PropostaDeCronograma.self, from: Data(json.utf8))
        var r = RevisaoDaProposta(p)
        #expect(p.mudancas == 2 && r.entram.map(\.foco) == ["RAG"] && r.linhas[0].hoje == "Semana nova: o plano não tem nada nessas datas." && r.linhas[1].hoje == "Hoje: meu · e. Fica como está.")
        r.linhas[1].semana.foco = "Y"
        r.linhas[1].entra = true
        #expect(r.linhas[1].editada && r.entram.map(\.foco) == ["RAG", "Y"] && r.linhas[1].hoje?.hasSuffix("Será trocada.") == true)
        r.marcar(false)
        #expect(!r.aplicavel)
        r.tirar = ["2027-02-01"]
        #expect(r.aplicavel)
    }

    @Test func aRespostaVaiComLetraEConfianca() {
        let p = PerguntaDaNota(ordem: 0, titulo: "P", pergunta: "Qual?", opcoes: [("a", false), ("b", false)], resposta: "")
        let r = Estudo.responder(p, nota: "RAG", opcao: 1, confianca: 70, raciocinio: " porque ")
        #expect(r.mensagem == "Minha resposta à pergunta «Qual?» (nota RAG): B) b. Confiança: 4 de 5 (70%). Raciocínio: porque" && r.resumo == "B · confiança 70% · porque")
        #expect(Estudo.responder(p, nota: "RAG", opcao: 0, confianca: 10, raciocinio: "").resumo == "A · confiança 10%")
        #expect(Estudo.minutos(35) == "35 min" && Estudo.minutos(250) == "4 h 10" && Estudo.minutos(120) == "2 h")
    }

    @Test func oPomodoroContaOFocoEAPausa() throws {
        let zero = Date(timeIntervalSince1970: 0), em = { (min: Double) in zero.addingTimeInterval(min * 60) }
        var p = Pomodoro()
        #expect(p.rotulo(zero) == "25:00" && !p.correndo)
        p.comecar(" RAG ", plano: "IA", agora: zero)
        #expect(p.assunto == "RAG" && p.rotulo(em(1)) == "24:00")
        let antes = p.andar(em(24))
        #expect(antes == nil)
        let passo = p.andar(em(25))
        let fim = try #require(passo)
        #expect(fim.acabou == .foco && fim.bloco == .init(minutos: 25, assunto: "RAG", plano: "IA") && p.fase == .pausa && p.rotulo(em(26)) == "04:00")
        let depois = p.andar(em(30))
        #expect(depois?.acabou == .pausa && !p.correndo)
        // Parar cedo não conta; com cinco minutos, conta o feito.
        p.comecar("x", plano: "", agora: zero)
        let cedo = p.parar(em(4))
        #expect(cedo == nil && !p.correndo)
        p.comecar("x", plano: "", agora: zero)
        let doze = p.parar(em(12))
        #expect(doze?.minutos == 12)
        // O Mac dormiu: o foco conta uma vez e a pausa não fica presa no passado.
        p.comecar("x", plano: "", agora: zero)
        let tarde = p.andar(em(200))
        #expect(tarde?.bloco?.minutos == 25 && !p.correndo)
    }

    @Test func oNotebookDizOQueFalta() throws {
        var s = try JSONDecoder().decode(SituacaoDoNotebook.self, from: Data(#"{"instalado":true,"versao":"1","versao_ok":true,"logado":false,"erro":null,"host":"x","entrando":{"rodando":false},"caderno":{"id":"","titulo":"","url":"https://notebook.google.com"}}"#.utf8))
        #expect(s.podeEntrar && s.recado == "Entre para o agente de estudo responder com base num caderno.")
        s.entrando?.rodando = true
        #expect(!s.podeEntrar && s.recado?.contains("Chromium") == true)
        s.logado = true
        #expect(s.recado == nil)
    }
}
