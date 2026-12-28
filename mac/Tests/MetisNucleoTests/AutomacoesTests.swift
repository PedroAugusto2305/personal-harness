import Foundation
@testable import MetisNucleo
import Testing

struct JSONEmOrdemTests {
    @Test func aOrdemDasChavesVoltaComoVeio() throws {
        let t = #"{"z":1,"a":[true,null,-2.5,{"nome":"é \"aspas\"\n","b":{}}],"m":"\u00e9 \ud83d\ude00"}"#
        let j = try #require(JSONEmOrdem.ler(t))
        #expect(j.campos?.chaves == ["z", "a", "m"])
        #expect(j["m"]?.texto == "é 😀")
        #expect(j.escrever() == #"{"z":1,"a":[true,null,-2.5,{"nome":"é \"aspas\"\n","b":{}}],"m":"é 😀"}"#)
        #expect(JSONEmOrdem.ler(j.escrever(identado: true)) == j)
        #expect(JSONEmOrdem.objeto(["a": .numero(1), "b": .lista([])]).escrever(identado: true) == "{\n  \"a\": 1,\n  \"b\": []\n}")
    }

    @Test func recusaOQueNaoEJSON() {
        for t in ["", "{", "[1,]", #"{"a" 1}"#, "tru", #""sem fim"#, "1 2", "{a:1}", String(repeating: "[", count: 5000)] { #expect(JSONEmOrdem.ler(t) == nil, "\(t.prefix(20))") }
        let fundo = String(repeating: "[", count: 100) + String(repeating: "]", count: 100)
        #expect(JSONEmOrdem.ler(fundo)?.escrever() == fundo)
        #expect(JSONEmOrdem.ler(" 12 ") == .numero(12))
        #expect(JSONEmOrdem.ler(#"{"a":1,"a":2}"#) == .objeto(["a": .numero(2)]))
    }

    @Test func mudarFicaNoLugar() {
        var c: JSONEmOrdem.Campos = ["a": .numero(1), "b": .numero(2)]
        c["a"] = .texto("x"); c["c"] = .bool(true); c["b"] = nil; c["nada"] = nil
        #expect(c.chaves == ["a", "c"] && c["a"] == .texto("x"))
    }
}

struct AutomacoesTests {
    private func desenho() -> DesenhoDaAutomacao {
        DesenhoDaAutomacao(JSONEmOrdem.ler(#"""
        {"nome":"Briefing","descricao":"","gatilho":{"tipo":"agendado","dias":[0,1,2,3,4],"hora":"07:30","x":0,"y":0},
         "passos":[{"id":"tarefas","tipo":"ferramenta","titulo":"Tarefas do dia","x":214,"y":0,"ferramenta":"clickup-pessoal__get_tasks","argumentos":{"list_id":"123"},"do_futuro":7},
                   {"id":"tem","tipo":"condicao","titulo":"Tem tarefa?","x":428,"y":0,"regra":"{{Tarefas do dia.total}} > 0"},
                   {"id":"escrever","tipo":"agente","titulo":"Escrever","x":642,"y":-80,"cli":"claude","pedido":"Com {{ tarefas do dia[0].nome }} e {{Tarefas do dia inteiro}}","saida":{"resumo":"texto","total":"numero"}}],
         "ligacoes":[{"de":"gatilho","para":"tarefas"},{"de":"tarefas","para":"tem"},{"de":"tem","para":"escrever","ramo":"sim"}],
         "notas":[{"id":"n1","titulo":"Por quê","texto":"…","x":0,"y":200,"w":220}]}
        """#)!)
    }

    @Test func oDesenhoVoltaIgual() {
        let d = desenho()
        #expect(DesenhoDaAutomacao(d.json) == d)
        #expect(d.json["passos"]?.itens?[0].campos?.chaves == ["id", "tipo", "titulo", "x", "y", "ferramenta", "argumentos", "do_futuro"])
        #expect(d.passos[2].saida.map(\.campo) == ["resumo", "total"])
        #expect(d.blocos.map(\.tipo) == [.gatilho, .ferramenta, .condicao, .agente] && d.blocos[0].titulo == "Seg a sex · 07:30")
        #expect(d.passos.map(\.embaixo) == ["get_tasks", "{{Tarefas do dia.total}} > 0", "claude · padrão"])
        // saídas livres: o não da condição e o agente
        #expect(d.pontas.map { "\($0.bloco.id) \($0.ramo?.rawValue ?? "")" } == ["tem não", "escrever "])
    }

    @Test func oPassoSemLugarGanhaUmPelaCamada() {
        var d = desenho()
        for i in d.passos.indices { d.passos[i]["x"] = nil; d.passos[i]["y"] = nil }
        #expect(d.blocos.map(\.x) == [0, 214, 428, 642])
    }

    @Test func renomearLevaAsExpressoes() {
        var d = desenho()
        #expect(d.renomear("tarefas", "tem tarefa?")?.contains("Já existe") == true)
        #expect(d.renomear("tarefas", "  ") != nil)
        #expect(d.renomear("tarefas", "Gatilho") != nil)
        #expect(d.renomear("tarefas", "Lista $1") == nil)
        #expect(d.passo("tarefas")?.titulo == "Lista $1")
        #expect(d.passo("tem")?.texto("regra") == "{{Lista $1.total}} > 0")
        // só o nome inteiro: "Tarefas do dia inteiro" é outro passo
        #expect(d.passo("escrever")?.texto("pedido") == "Com {{ Lista $1[0].nome }} e {{Tarefas do dia inteiro}}")
    }

    @Test func ligarNaoFechaCicloNemEntraNoGatilho() {
        var d = desenho()
        #expect(d.ligar("escrever", "tarefas")?.contains("ciclo") == true)
        #expect(d.ligar("escrever", "gatilho") != nil)
        #expect(d.ligar("tem", "tarefas") != nil)
        let id = d.por(PassoDaAutomacao(.esperar), .solto, centro: PontoDaCena(2000, 900))
        #expect(d.ligar("tem", id) == nil && d.ligacoes.last?.ramo == .nao)
        #expect(d.antes(de: id) == ["tem", "tarefas", "gatilho"])
        d.tirar("tem")
        #expect(d.ligacoes.map(\.id) == ["gatilho>tarefas>"])
    }

    @Test func oPassoNovoEntraNoLugarCerto() {
        var d = desenho()
        // no meio: empurra o que vem depois e refaz as ligações
        let meio = d.por(PassoDaAutomacao(.aprovacao), .entre(d.ligacoes[1]), centro: PontoDaCena(0, 0))
        #expect(meio == "aprovacao" && d.passo(meio)?.numero("x") == 428 && d.passo("tem")?.numero("x") == 642 && d.passo("tarefas")?.numero("x") == 214)
        #expect(d.ligacoes.map(\.id).contains("tarefas>aprovacao>") && d.ligacoes.map(\.id).contains("aprovacao>tem>") && !d.ligacoes.map(\.id).contains("tarefas>tem>"))
        // depois da condição, no ramo livre
        let nao = d.por(PassoDaAutomacao(.aprovacao), .depois("tem", nil), centro: PontoDaCena(0, 0))
        #expect(nao == "aprovacao-2" && d.passo(nao)?.titulo == "Aprovação 2" && d.ligacoes.last == LigacaoDaAutomacao("tem", nao, .nao))
        // solto no mesmo lugar: desce até caber
        let a = d.por(PassoDaAutomacao(.codigo), .solto, centro: PontoDaCena(3000, 3000)), b = d.por(PassoDaAutomacao(.codigo), .solto, centro: PontoDaCena(3000, 3000))
        #expect(d.passo(b)!.numero("y")! - d.passo(a)!.numero("y")! == 154 && b == "codigo-2")
        #expect(d.passo(a)?.campos.chaves.prefix(3) == ["id", "tipo", "titulo"])
        // um passo novo com o nome de fora do alfabeto ainda tem id
        #expect(d.idLivre("日本") == "passo" && d.idLivre("Ação & Reação!") == "acao-reacao")
    }

    @Test func oGatilhoGuardaOQueJaTinha() {
        var g = desenho().gatilho
        g.trocar(para: .sondagem)
        #expect(g.quando == "a cada 15 min" && g.texto("chave") == "id")
        g.trocar(para: .agendado)
        #expect(g.quando == "seg a sex · 07:30" && g.inteiro("recupera_min") == 60)
        g.alternar(dia: 2); g.alternar(dia: 6)
        #expect(g.dias == [0, 1, 3, 4, 6] && g.quando == "seg, ter, qui, sex, dom · 07:30")
        g.filtro = "projeto=Loja\nincompleta\n=x\nde = a=b"
        #expect(g.filtro == "projeto=Loja\nde=a=b")
        g.filtro = ""
        #expect(g.campos["filtro"] == nil)
    }

    @Test func asExpressoesViramPecas() {
        let p = Expressao.pedacos("Com {{Tarefas.total}} e {{ hoje }}.")
        #expect(p.map(\.texto) == ["Com ", "Tarefas.total", " e ", "hoje", "."] && p.map(\.expressao) == [false, true, false, true, false])
        #expect(Expressao.tem("{{x}}") && !Expressao.tem("{x}"))
    }

    @Test func oErroCabeNumaLinha() throws {
        func resumo(_ erro: String, _ modo: String = "producao") throws -> ResumoDaExecucao {
            try #require(ExecucaoDaAutomacao(.objeto(["id": .numero(1), "mode": .texto(modo), "origem": .texto("agendado"), "versao": .texto("v3"), "status": .texto("erro"), "error": .texto(erro), "flow": .objeto([:])]))).resumo
        }
        let r = try resumo("Somar o saldo: Traceback (most recent call last):\n  File \"x.py\", line 3\n    saida = 1\nKeyError: 'quantidade'\n")
        #expect(r.erroCurto == "Somar o saldo: KeyError: 'quantidade'" && r.deOnde == "v3, agendado")
        #expect(try resumo("caiu\nde novo").erroCurto == "caiu" && resumo("").erroCurto == nil && resumo("x", "teste").deOnde == "Teste do rascunho")
    }

    @Test func aExecucaoDizOQueAcendeu() throws {
        let e = try #require(ExecucaoDaAutomacao(JSONEmOrdem.ler(#"""
        {"id":4,"automation":"b","mode":"teste","origem":"teste","versao":"rascunho","status":"erro","started":100,"ended":103.3,"error":"caiu","nota":null,
         "flow":{"nome":"b","passos":[{"id":"c","tipo":"condicao","titulo":"C"},{"id":"s","tipo":"esperar","titulo":"S"},{"id":"n","tipo":"esperar","titulo":"N"}],
                 "ligacoes":[{"de":"c","para":"s","ramo":"sim"},{"de":"c","para":"n","ramo":"não"}]},
         "steps":{"c":{"status":"ok","started":100,"ended":100.2,"entrada":null,"saida":{"ramo":"sim"},"itens":null},"s":{"status":"erro","started":100.2,"ended":103,"erro":"x"},"n":{"status":"pulado"}}}
        """#)!))
        #expect(e.resumo.durou == "3,3 s" && e.resumo.resultado == "erro" && e.passo(.erro) == "s" && e.prontos == 3)
        #expect(e.desenho.ligacoes.map { e.desenho.acesa($0, e.passos) } == [true, false])
        #expect(e.passos["c"]?.durou == "200 ms" && e.passos["c"]?.itens == 1 && e.passos["c"]?.entrada == nil)
    }

    @Test func osDadosViramTabela() throws {
        let t = try #require(TabelaDeDados.de(JSONEmOrdem.ler(#"{"total":2,"itens":[{"nome":"a","n":1},{"n":2.5,"extra":{"x":[1]}}],"vazia":[]}"#)!))
        #expect(t.count == 2 && t[0].colunas == ["total", "vazia"] && t[0].linhas == [["2", "[]"]])
        #expect(t[1].titulo == "itens" && t[1].colunas == ["nome", "n", "extra"] && t[1].linhas == [["a", "1", ""], ["", "2.5", #"{"x":[1]}"#]] && t[1].numericas == [1])
        #expect(TabelaDeDados.de(.lista([.numero(1)])) == nil && TabelaDeDados.de(.objeto([:])) == nil)
    }

    @Test func aFerramentaTemNomeDeGente() throws {
        let f = try #require(FerramentaDoCatalogo(JSONEmOrdem.ler(#"""
        {"nome":"slack-pessoal__mensagem_para_mim","descricao":"[Slack] Manda para você","conta":"slack-pessoal","conta_nome":"Slack","pessoas":false,
         "esquema":{"properties":{"texto":{"type":["null","string"],"description":"o que mandar"},"cor":{"type":"string","enum":["a",2]}},"required":["texto"]}}
        """#)!))
        #expect(f.titulo == "Mensagem para mim" && f.descricao == "Manda para você" && f.argumentos.map(\.id) == ["texto", "cor"])
        #expect(f.argumentos[0].obrigatorio && f.argumentos[0].tipo == "string" && f.argumentos[0].longo && f.argumentos[1].opcoes == ["a", "2"])
        #expect(FerramentaDoCatalogo.marca(f.nome) == "slack" && FerramentaDoCatalogo.marca("brain_ler") == "brain" && FerramentaDoCatalogo.marca("tarefas") == "metis")
    }

    @Test func asDatasEAsDuracoes() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let agora = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 9))!
        let em = { (d: Int, h: Int) in cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: 5))!.timeIntervalSince1970 }
        #expect(Relogio.quando(em(28, 8), agora: agora, cal) == "hoje 08:05")
        #expect(Relogio.quando(em(27, 20), agora: agora, cal) == "ontem 20:05")
        #expect(Relogio.quando(em(25, 8), agora: agora, cal) == "sex 25/12 08:05")
        #expect(Relogio.quando(0) == "" && Relogio.quando(nil) == "")
        #expect([0.34, 3.24, 42, 125, 4800].map { Relogio.duracao($0) } == ["340 ms", "3,2 s", "42 s", "2 min 05 s", "1 h 20 min"])
    }
}
