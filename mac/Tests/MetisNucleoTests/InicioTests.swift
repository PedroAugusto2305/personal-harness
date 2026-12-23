import Foundation
@testable import MetisNucleo
import Testing

@Suite struct InicioTests {
    private let agora = Date(timeIntervalSince1970: 1_766_500_000)
    private func sessao(_ id: String, _ status: String, agente: String? = nil, kind: String = "claude", desde: Double? = nil, atencao: String? = nil, codigo: Int? = nil) -> Sessao {
        var s = Sessao(id: id, title: "T\(id)", kind: kind, status: status, cwd: "/p/\(id)", agent: agente)
        s.status_desde = desde
        s.atencao = atencao
        s.exit_code = codigo
        return s
    }

    @Test func aEntradaPoeOMaisUrgentePrimeiro() {
        let aurora = Agente(id: "a1", name: "Aurora")
        let itens = Entrada.montar(
            aprovacoes: [Aprovacao(id: "x", tool: "slack_post", account: "Seller", session: "s3", who: "Aurora (loja)", summary: "Mandar no canal", created: 10)],
            sessoes: [sessao("s1", "waiting", desde: 50, atencao: "terminou"), sessao("s2", "waiting", agente: "a1", desde: 40), sessao("s3", "working"),
                      sessao("s4", "exited", kind: "codex", desde: 5, codigo: 2), sessao("s5", "exited", codigo: 0), sessao("s6", "waiting", kind: "shell")],
            agentes: [aurora], eventos: [EventoDeAgente(id: 1, ts: 1, session: "s2", who: "Aurora", kind: "pergunta", preview: "**Posso** apagar\n a pasta?")],
            hoje: nil, precedentes: [])
        #expect(itens.map(\.id) == ["ap-x", "s-s2", "s-s4", "s-s1"])
        #expect(itens[0].agente == aurora && itens[0].sessao?.id == "s3" && itens[0].titulo == "Mandar no canal")
        #expect(itens[1].trecho == "Posso apagar a pasta?" && itens[1].quem == "Aurora")
        #expect(itens[2].trecho == "Saiu com código 2." && itens[2].quem == "Codex")
        #expect(itens.filter(FiltroDaEntrada.voce.passa).count == 3 && itens.filter(FiltroDaEntrada.entregas.passa).map(\.id) == ["s-s1"])
        #expect(Entrada.resumo(trabalhando: 1, itens: itens, conversas: 3, acoes: 1) == "1 trabalhando, 3 coisas esperando você e 1 entrega para revisar. 3 conversas abertas e 1 ação aberta nos projetos.")
        #expect(Entrada.resumo(trabalhando: 0, itens: [], conversas: 0, acoes: 4) == "Nada pede você agora. 4 ações abertas nos projetos.")
    }

    @Test func aRotinaQuePulouEntraNaEntrada() throws {
        let json = #"""
        {"now":"2025-12-23T10:00:00-03:00","slots":[
          {"routine":{"id":"r1","name":"Check-in","agent":"","cli":"claude","folder":"","days":[0,1,2,3,4],"time":"09:00","catchup":60,"notify":true,"active":true,"prompt":"oi","created":1,"updated_at":1},
           "slot":"2025-12-23T09:00:00-03:00","run":{"id":7,"routine":"r1","slot":1,"ts":9,"status":"pulou","session":"","detail":""}},
          {"routine":{"id":"r2","name":"Outra","agent":"","cli":"claude","folder":"","days":[0],"time":"09:00","catchup":60,"notify":true,"active":true,"prompt":"oi"},"slot":"2025-12-23T09:00:00-03:00","run":null}],
         "study":{"today":12.5,"floor":30,"rest_day":false,"risk":true,"week":[]}}
        """#
        let hoje = try JSONDecoder().decode(Hoje.self, from: Data(json.utf8))
        let itens = Entrada.montar(aprovacoes: [], sessoes: [], agentes: [], eventos: [], hoje: hoje, precedentes: [])
        #expect(itens.map(\.titulo) == ["Check-in pulou"] && itens[0].trecho.hasPrefix("O Mac estava dormindo"))
        #expect(hoje.slots[0].routine.diasPorExtenso == "seg a sex" && hoje.study?.risk == true)
    }

    @Test func aMesaSegueASessaoQueConta() {
        let a = Agente(id: "a1", name: "Aurora")
        let ts = agora.timeIntervalSince1970
        let trabalhando = MesaDoAgente.de(a, sessoes: [sessao("s1", "running", agente: "a1"), sessao("s2", "working", agente: "a1", desde: ts - 300)], eventos: [], rotinas: [], agora: agora)
        #expect(trabalhando.estado == "working" && trabalhando.situacao == "trabalhando · 5 min" && trabalhando.balao == "trabalhando…")
        let erro = MesaDoAgente.de(a, sessoes: [sessao("s1", "exited", agente: "a1", codigo: 3)], eventos: [], rotinas: [], agora: agora)
        #expect(erro.estado == "error" && erro.situacao == "erro · saiu com código 3")
        let dormindo = MesaDoAgente.de(a, sessoes: [], eventos: [], rotinas: [Rotina(name: "Check-in", agent: "a1", next: nil)], agora: agora)
        #expect(dormindo.estado == "sleeping" && dormindo.balao == "zzz…" && dormindo.mensagem == "Dormindo até 09:00: Check-in.")
        let livre = MesaDoAgente.de(a, sessoes: [], eventos: [], rotinas: [], agora: agora)
        let palco = MesaDoAgente.palco([livre, dormindo, erro, trabalhando])
        #expect(palco.noPalco.map(\.estado) == ["working", "error"])
    }

    @Test func semNinguemEmAcaoOPalcoMostraQuemDescansa() {
        let mesas = (0..<7).map { MesaDoAgente.de(Agente(id: "a\($0)", name: "N\($0)"), sessoes: [], eventos: [], rotinas: []) }
        let p = MesaDoAgente.palco(mesas)
        #expect(p.noPalco.map(\.id) == ["a0", "a1", "a2", "a3", "a4"] && p.descansando.map(\.id) == ["a5", "a6"])
    }

    @Test func colunasESessoesDoProjeto() {
        let p = { (n: String, e: String, u: String) in ProjetoDoQuadro(name: n, path: "", stage: e, area: "", updated: u, directory: "~/orca/loja", tasks: ["pendente": 2, "em-teste": 1, "concluida": 9], next: ["Fechar [[Nota longa|a nota]] de **venda**"]) }
        let colunas = ProjetoDoQuadro.colunas([p("A", "construindo", "2025-01-01"), p("B", "construindo", "2025-02-01")])
        #expect(colunas.map(\.rotulo) == ["Planejando", "Construindo", "Em produção", "Pausado"] && colunas[1].projetos.map(\.name) == ["B", "A"])
        #expect(p("A", "", "").abertas == 3 && p("A", "", "").proxima == "Fechar a nota de venda")
        var s = sessao("s1", "working")
        s.cwd = "/Users/x/orca/loja/app"
        #expect(p("A", "", "").sessoes(em: [s, sessao("s2", "working")]).map(\.id) == ["s1"])
    }

    @Test func textos() {
        #expect(Texto.lista(["a", "b", "c"]) == "a, b e c" && Texto.corrido("um dois três", 8) == "um dois…")
        #expect(Texto.corrido("Veja [a *nota*](https://x.y/z) e [0]", 90) == "Veja a nota e [0]")
        #expect(Texto.faz(agora.timeIntervalSince1970 - 30 * 3600, agora: agora) == "1 d" && Texto.faz(agora.timeIntervalSince1970 - 5400, agora: agora) == "2 h")
        #expect(Texto.quando(nil) == nil && Texto.data("2025-12-23T09:00:00.123456") != nil && Texto.data("2025-12-23T09:00:00-03:00") != nil)
        #expect(Texto.quando(ISO8601DateFormatter().string(from: agora.addingTimeInterval(86400)), agora: agora)?.hasPrefix("amanhã ") == true)
    }

    @Test func tempoQueFalta() {
        let t = agora.timeIntervalSince1970
        let casos: [(Double, String)] = [(30, "30 min"), (180, "3 h"), (130, "2 h 10 min"), (4334, "3 d"), (6000, "4 d 4 h")]
        for (minutos, esperado) in casos { #expect(Formato.falta(ate: t + minutos * 60, agora: agora) == esperado) }
        #expect(Formato.falta(ate: t - 5, agora: agora) == "agora")
    }

    @Test func eventosDoInicio() {
        #expect(Evento.ler(Data(#"{"type":"approval.done","id":"x"}"#.utf8)) == .aprovacaoDecidida("x"))
        #expect(Evento.ler(Data(#"{"type":"kanban.tarefa","project":"A"}"#.utf8)) == .mudou(.brain))
        #expect(Evento.ler(Data(#"{"type":"activity.event","item":{"id":3,"ts":1,"session":"s","who":"A","kind":"terminou","title":"t","preview":"p"}}"#.utf8))
            == .atividade(EventoDeAgente(id: 3, ts: 1, session: "s", who: "A", kind: "terminou", title: "t", preview: "p")))
    }

    @Test func oGrafoCabeNoQuadroESepara() {
        let notas = ["Loja", "Funis", "Brain"].flatMap { p in [GrafoDoBrain.Nota(path: p, title: p, tipo: "projeto", projeto: p)] + (0..<6).map { .init(path: "\(p)/\($0)", title: "\($0)", tipo: "decisao", projeto: p, degree: $0) } }
        let dados = GrafoDoBrain(nodes: notas, edges: [[1, 8], [2, 9], [8, 15], [1, 2]])
        let g = GrafoDeProjetos.montar(dados, satelites: 3, largura: 400, altura: 260)
        #expect(g.nos.count == 12 && g.lacos.count { $0.entre } == 2 && g.lacos.first { $0.entre }?.peso == 2)
        #expect(g.nos.allSatisfy { $0.x >= 0 && $0.x <= 400 && $0.y >= 0 && $0.y <= 260 })
        let centros = g.nos.filter(\.ehProjeto)
        #expect(hypot(centros[0].x - centros[1].x, centros[0].y - centros[1].y) > 60)
        #expect(g == GrafoDeProjetos.montar(dados, satelites: 3, largura: 400, altura: 260))  // sem sorteio
        #expect(GrafoDeProjetos.montar(.init(nodes: [], edges: []), largura: 400, altura: 260).nos.isEmpty)
    }
}
