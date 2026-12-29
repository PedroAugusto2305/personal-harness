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

@Suite struct FimDaConversaTests {
    private func m(_ topo: Double, _ altura: Double, _ janela: Double = 600) -> MedidaDaRolagem { .init(topo: topo, altura: altura, janela: janela) }

    /// Passa por uma sequência de medidas, como a tela faz, e devolve o que ela fez em cada uma.
    private func passar(_ medidas: [MedidaDaRolagem], mao: Bool, noFim: Bool = true) -> [FimDaConversa.Passo] {
        var subiu = 0.0, noFim = noFim
        return zip(medidas, medidas.dropFirst()).map { antes, agora in
            let p = FimDaConversa.decidir(antes: antes, agora: agora, noFim: noFim, mao: mao, subiu: &subiu)
            if p == .solta { noFim = false } else if p == .prende { noFim = true }
            return p
        }
    }

    @Test func mensagemNovaNoEmbaloDaRolagemNaoSoltaDoFim() {
        // As medidas do defeito: o trackpad ainda no embalo, a tela no mesmo lugar e a conversa 76 pontos mais alta.
        #expect(passar([m(2550, 3129), m(2543, 3129), m(2543, 3205)], mao: true) == [.nada, .nada])
        #expect(FimDaConversa.aoParar(m(2543, 3205), noFim: true) == .desce)
        // O elástico ainda voltando quando ela cresce: 90 pontos para cima que não são subida.
        #expect(passar([m(2619, 3129), m(2619, 3300), m(2560, 3300), m(2530, 3300)], mao: true) == [.nada, .nada, .nada])
    }

    @Test func soASuaMaoSoltaEVoltarAoFimPrende() {
        #expect(passar([m(1400, 2000), m(1370, 2000), m(1340, 2000)], mao: true) == [.nada, .solta])
        // De pouquinho em pouquinho também, mesmo com mensagem nova no meio.
        #expect(passar([m(1400, 2000), m(1385, 2000), m(1385, 2100), m(1370, 2100)], mao: true) == [.nada, .nada, .solta])
        // Descendo até o fim novo.
        #expect(passar([m(1400, 2100), m(1420, 2100), m(1440, 2100)], mao: true) == [.nada, .nada])
        #expect(passar([m(900, 2000), m(900, 2300)], mao: false, noFim: false) == [.nada])
        #expect(FimDaConversa.aoParar(m(900, 2300), noFim: false) == .nada)
        #expect(passar([m(1600, 2300), m(1690, 2300)], mao: true, noFim: false) == [.prende])
        #expect(FimDaConversa.aoParar(m(1690, 2300), noFim: false) == .prende)
        // A busca que passa perto do fim não volta a acompanhar.
        #expect(passar([m(1700, 2300), m(1690, 2300)], mao: false, noFim: false) == [.nada])
    }

    @Test func semASuaMaoATelaVoltaAoFim() {
        #expect(passar([m(1400, 2000), m(1400, 2090), m(1490, 2090)], mao: false) == [.desce, .nada])
        // A barra de entrada cresceu: a parte à vista encolheu.
        #expect(passar([m(1400, 2000), m(1400, 2000, 540)], mao: false) == [.desce])
        // O pulo do SwiftUI para o começo, sem a altura mudar.
        #expect(passar([m(4998, 5598), m(738, 5598)], mao: false) == [.desce])
    }
}

@Suite struct CorteDaConversaTests {
    @Test func abreNoFimECompletaParaCimaAosPedacos() {
        #expect(CorteDaConversa.novo(20, noFim: true, ancora: nil) == 0)
        var corte = CorteDaConversa.novo(107, noFim: true, ancora: nil)
        #expect(corte == 83)
        var vistos: [Int] = []
        while true {
            let novo = CorteDaConversa.completar(corte, total: 107, pertoDoTopo: false)
            if novo == corte { break }
            vistos.append(novo)
            corte = novo
        }
        #expect(vistos == [59, 35, 11])
        // Dali para cima, só com você chegando perto.
        #expect(CorteDaConversa.completar(11, total: 107, pertoDoTopo: true) == 0)
    }

    @Test func mensagemNovaNaoMexeNoQueEstaMontado() {
        #expect(CorteDaConversa.novo(150, noFim: true, ancora: 10) == 10)
        // Uma sessão de horas: só acompanhando o fim as do alto saem da tela.
        #expect(CorteDaConversa.novo(230, noFim: true, ancora: 10) == 134)
        #expect(CorteDaConversa.novo(230, noFim: false, ancora: 10) == 10)
    }

    @Test func aAncoraEOItemENaoOGrupo() {
        func f(_ n: Int) -> ItemDaConversa { ItemDaConversa(id: "i\(n)", n: n, v: 1, tipo: "ferramenta") }
        // Chegou uma ferramenta antes: o grupo muda de id e continua sendo o mesmo lugar.
        let antes = BlocoDaConversa.agrupar([f(3), f(4)])[0], depois = BlocoDaConversa.agrupar([f(2), f(3), f(4)])[0]
        #expect(antes.id != depois.id && depois.tem(antes.primeiro))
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
