import Foundation
@testable import MetisNucleo
import Testing

@Suite struct KanbanTests {
    private func item(_ id: String, _ tarefa: String, _ status: String, criado: Double = 1, lote: String = "", onde: String = "worktree", erro: String = "") throws -> ItemDoAuto {
        let json = #"{"id":"\#(id)","projeto":"Loja","tarefa":"\#(tarefa)","texto":"t","criado":\#(criado),"cli":"claude","agente":"","modelo":"opus","esforco":"high","permissao":"auto","onde":"\#(onde)","status":"\#(status)","sessao":"","pasta":"","erro":"\#(erro)","inicio":0,"fim":0,"lote":"\#(lote)","paralelo":0}"#
        return try JSONDecoder().decode(ItemDoAuto.self, from: Data(json.utf8))
    }
    private func lote(_ status: String, _ estados: [String], ativo: Bool? = nil) throws -> Lote {
        let partes = estados.enumerated().map { #"{"tarefa":"t\#($0)","texto":"x","item":"i\#($0)","estado":"\#($1)","branch":"","pasta":"","sessao":"","nota":"","terminou":0,"integrada":0}"# }.joined(separator: ",")
        let extra = ativo.map { #","ativo":\#($0)"# } ?? ""
        let json = #"{"id":"l1","projeto":"Loja","criado":1,"estrategia":"no-fim","paralelo":2,"status":"\#(status)","base":"main","base_oid":"a","repo":"/r","branch":"lote-l1","pasta":"/w","sessao":"","atual":"","aviso":"","fim":0,"tarefas":[\#(partes)],"contagem":{}\#(extra)}"#
        return try JSONDecoder().decode(Lote.self, from: Data(json.utf8))
    }
    private func projeto(_ nome: String, _ abertas: Int) throws -> ProjetoDoQuadro {
        let json = #"{"name":"\#(nome)","path":"","stage":"","area":"","updated":"","directory":"","tasks":{"pendente":\#(abertas)},"next":[]}"#
        return try JSONDecoder().decode(ProjetoDoQuadro.self, from: Data(json.utf8))
    }

    @Test func leATarefaDoNucleo() throws {
        let json = #"""
        {"id":"a1b2","text":"Trocar o [[Checkout|checkout]] #bug","texto":"Trocar o [[Checkout|checkout]]","state":"em-andamento","line":9,"subtasks_done":1,"subtasks_total":2,"cancelled":false,"done_on":"",
         "rotulos":["bug"],"subtarefas":[{"indice":0,"texto":"Ler","feita":true},{"indice":1,"texto":"Trocar","feita":false}],"prioridade":"alta","inicio":"","entrega":"2025-12-20","criada":"","descricao":"","projeto":"Loja","n":3,"comentarios":2,"anexos":0}
        """#
        let t = try JSONDecoder().decode(Tarefa.self, from: Data(json.utf8))
        #expect(t.chave == "Loja::a1b2" && t.state == .emAndamento && t.prioridade == .alta && t.subtarefas?.count == 2)
        #expect(t.atrasada(hoje: "2025-12-23") && !t.atrasada(hoje: "2025-12-20"))
        #expect(Texto.limpo(t.titulo) == "Trocar o checkout")
        let link = Texto.emLinha("Ver [[Entrega da mensagem|a entrega]] **já**").runs.compactMap(\.link).first
        #expect(link.flatMap(Texto.nota) == "Entrega da mensagem")
        let normal = try JSONDecoder().decode(Tarefa.self, from: Data(json.replacingOccurrences(of: "\"alta\"", with: "\"\"").utf8))
        #expect(normal.prioridade == .normal)
    }

    @Test func oRecorteSomaProjetoRotuloETexto() {
        let ts = [Tarefa(id: "1", projeto: "Loja", n: 1, text: "Atenção ao checkout", rotulos: ["bug", "front"]), Tarefa(id: "2", projeto: "Loja", n: 2, text: "Medir", rotulos: ["bug"]),
                  Tarefa(id: "3", projeto: "Funis", n: 1, text: "Página de obrigado", rotulos: ["front"])]
        #expect(Kanban.filtrar(ts, projeto: nil, rotulos: [], busca: "ATENCAO").map(\.id) == ["1"])
        #expect(Kanban.filtrar(ts, projeto: "Loja", rotulos: ["bug", "front"], busca: "").map(\.id) == ["1"])
        #expect(Kanban.filtrar(ts, projeto: nil, rotulos: [], busca: "loja #2").map(\.id) == ["2"])
        #expect(Kanban.rotulos(ts, projeto: nil) == ["bug", "front"] && Kanban.rotulos(ts, projeto: "Funis") == ["front"])
    }

    @Test func aFilaTiraAPendenteDeOndeEstava() throws {
        var emTeste = Tarefa(id: "c", projeto: "Loja", text: "C")
        emTeste.state = .emTeste
        let ts = [Tarefa(id: "a", projeto: "Loja", text: "A"), Tarefa(id: "b", projeto: "Loja", text: "B"), emTeste, Tarefa(id: "d", projeto: "Loja", text: "D")]
        let fila = FilaDoAuto(itens: [try item("i0", "a", "erro", criado: 1), try item("i1", "a", "fila", criado: 2), try item("i2", "b", "fila", lote: "l1"), try item("i3", "c", "fila"), try item("i4", "d", "erro", erro: "sem git")])
        let c = Kanban.colunas(ts, fila: fila, lotes: [try lote("rodando", ["rodando"]), try lote("concluido", ["integrada"])], projeto: nil)
        #expect(c.auto.map(\.id) == ["a", "c"])  // a do lote fica no painel do lote
        #expect(c.lista(.pendente).map(\.id) == ["d"] && c.lista(.emTeste).map(\.id) == ["c"])
        #expect(c.erros.map(\.id) == ["i0", "i4"] && c.lotes.map(\.status) == [.rodando])
        #expect(Kanban.colunas(ts, fila: fila, lotes: [], projeto: "Funis").erros.isEmpty)
    }

    @Test func asConcluidasAparecemDaMaisNova() {
        let ts = (0..<20).map { n in var t = Tarefa(id: "\(n)", projeto: "P", text: "x"); t.state = .concluida; return t }
        let c = Kanban.colunas(ts, fila: .init(), lotes: [], projeto: nil)
        #expect(c.concluidas(todas: false).count == 15 && c.concluidas(todas: false).first?.id == "19" && c.concluidas(todas: false).last?.id == "5")
        #expect(c.concluidas(todas: true).count == 20)
    }

    @Test func asPilulasGuardamOEscolhido() throws {
        let ps = try [projeto("Vazio", 0)] + (1...8).map { try projeto("P\($0)", $0) }
        let (aVista, outros) = Kanban.pilulas(ps, escolhido: "Vazio")
        #expect(aVista.map(\.name) == ["P8", "P7", "P6", "P5", "P4", "P3", "Vazio"] && outros.map(\.name) == ["P1", "P2"])
    }

    @Test func oLoteDizPorQueOCartaoNaoEntra() throws {
        let t = Tarefa(id: "a", projeto: "Loja", text: "A")
        let fora = { (item: ItemDoAuto?, pasta: Bool, lote: String?, lotes: [Lote], n: Int) in Kanban.foraDoLote(t, item: item, temPasta: pasta, projetoDoLote: lote, lotes: lotes, escolhidas: n) }
        #expect(fora(nil, true, "Loja", [], 2) == nil)
        #expect(fora(try item("i", "a", "rodando"), true, nil, [], 0) == "Já está na fila do Auto")
        #expect(fora(try item("i", "a", "feito"), true, nil, [], 0) == nil)
        #expect(fora(nil, false, nil, [], 0) == "O projeto não tem diretorio: na nota")
        #expect(fora(nil, true, "Funis", [], 1) == "O lote é de um projeto só (Funis)")
        #expect(fora(nil, true, nil, [try lote("esperando", ["conflito"])], 0) == "Loja já tem um lote em andamento")
        #expect(fora(nil, true, nil, [], 8) == "No máximo 8 tarefas por lote")
    }

    @Test func oLoteSabeQuandoDaParaLevar() throws {
        let l = try lote("esperando", ["integrada", "conflito", "sem-mudanca"])
        #expect(l.podeLevar && l.integradas == 1 && l.resolvidas == 3 && l.naColuna)
        #expect(try !lote("esperando", ["integrada", "rodando"]).podeLevar && !lote("esperando", ["conflito"]).podeLevar)
        #expect(try !lote("encerrado", ["integrada"]).naColuna && !lote("rodando", ["rodando"], ativo: false).naColuna)
    }

    @Test func aLinhaDoCartaoDizOQueOAgenteFaz() throws {
        var t = Tarefa(id: "a", projeto: "Loja", text: "A")
        #expect(Kanban.aoVivo(t, item: nil, noLote: nil) == nil)
        #expect(Kanban.aoVivo(t, item: try item("i", "a", "rodando"), noLote: nil)?.texto == "rodando sozinha numa worktree")
        #expect(Kanban.aoVivo(t, item: try item("i", "a", "erro", erro: "sem git"), noLote: nil)?.texto == "não rodou: sem git")
        #expect(Kanban.aoVivo(t, item: try item("i", "a", "feito", lote: "l1"), noLote: .conflito)?.texto == "lote · com conflito")
        #expect(Kanban.aoVivo(t, item: try item("i", "a", "cancelado"), noLote: nil) == nil)
        t.state = .emTeste
        #expect(Kanban.aoVivo(t, item: try item("i", "a", "feito"), noLote: nil) == nil)
    }

    @Test func oJeitoSegueOAgente() {
        var a = Agente(id: "aurora", name: "Aurora")
        a.cli = "codex"
        a.model = "gpt-5.5"
        let jeito = JeitoDeRodar(cli: "claude", agente: "aurora", esforco: "high").valido([a])
        #expect(jeito.cli == "codex" && jeito.resumo([a]) == "Aurora · gpt-5.5 · worktree" && jeito.modeloPorExtenso([a]) == "Codex · gpt-5.5 · alto")
        let morto = JeitoDeRodar(cli: "claude", agente: "sumiu", modelo: "opus", onde: "pasta").valido([a])
        #expect(morto.agente.isEmpty && morto.modelo.isEmpty && morto.resumo([a]) == "Claude Code · pasta do projeto")
    }

    @Test func aAtividadeViraFrase() throws {
        func frase(_ tipo: String, _ dados: String) throws -> String {
            let json = #"{"id":1,"ts":1,"projeto":"P","tarefa":"t","quem":"Pedro","tipo":"\#(tipo)","texto":"","dados":\#(dados)}"#
            return try JSONDecoder().decode(EventoDaTarefa.self, from: Data(json.utf8)).frase()
        }
        #expect(try frase("moveu", #"{"de":"pendente","para":"em-teste"}"#) == "moveu de **Pendente** para **Em teste**")
        #expect(try frase("rotulos", #"{"antes":["bug"],"depois":["bug","front","api"]}"#) == "pôs as etiquetas **#front #api**")
        #expect(try frase("rotulos", #"{"antes":["bug"],"depois":[]}"#) == "tirou a etiqueta **#bug**")
        #expect(try frase("subtarefa", #"{"acao":"marcou","texto":"Ler","indice":2}"#) == "concluiu **Ler**")
        #expect(try frase("prioridade", #"{"de":"","para":"urgente"}"#) == "alterou a prioridade de **Normal** para **Urgente**")
        #expect(try frase("data", #"{"campo":"entrega","de":"","para":"2025-12-24"}"#) == "definiu a data de entrega para **24/12**")
        #expect(try frase("descricao", #"{"antes":true,"depois":true}"#) == "editou a descrição" && frase("descricao", #"{"antes":"","depois":"x"}"#) == "escreveu a descrição")
        #expect(try frase("auto", #"{"status":"fila","cli":"claude","agente":"","modelo":"opus","esforco":"","onde":"worktree"}"#) == "pôs na fila (Claude Code · Opus · worktree)")
    }

    @Test func aAtividadeCompridaEncolhe() throws {
        let eventos = (0..<12).map { #"{"id":\#($0),"ts":1,"quem":"Pedro","tipo":"\#($0 == 2 ? "comentario" : "moveu")","texto":"","dados":{}}"# }.joined(separator: ",")
        let a = try JSONDecoder().decode(AtividadeDaTarefa.self, from: Data(#"{"eventos":[\#(eventos)],"anexos":[]}"#.utf8))
        #expect(a.aVista(tudo: false).eventos.map(\.id) == [0, 2, 6, 7, 8, 9, 10, 11] && a.aVista(tudo: false).escondidas == 4)
        #expect(a.aVista(tudo: true).escondidas == 0)
    }

    @Test func asSetasAndamPelosCartoes() {
        let c = [["a", "b", "c"], [], ["d"], ["e", "f"]]
        #expect(Kanban.andar(c, de: nil, x: 1, y: 0) == "a" && Kanban.andar(c, de: "sumiu", x: 0, y: 1) == "a")
        #expect(Kanban.andar(c, de: "a", x: 0, y: 1) == "b" && Kanban.andar(c, de: "c", x: 0, y: 1) == "c")
        // Pula a coluna vazia e para na última linha da coluna mais curta.
        #expect(Kanban.andar(c, de: "c", x: 1, y: 0) == "d" && Kanban.andar(c, de: "d", x: 1, y: 0) == "e" && Kanban.andar(c, de: "f", x: 1, y: 0) == "f")
        #expect(Kanban.andar([[], []], de: nil, x: 1, y: 0) == nil)
    }

    @Test func nomesCoresEDatas() {
        #expect(Kanban.nomeDaWorktree("tarefa", "Trocar o Checkout: já, com ação!") == "tarefa-trocar-o-checkout-ja-com-acao")
        #expect(Kanban.nomeDaWorktree("tarefa", String(repeating: "ab ", count: 30)).count <= 43)
        #expect(Kanban.rotulosDe("#Bug, front  bug") == ["bug", "front"])
        #expect(Kanban.matiz("ab") == (97 * 31 + 98) % 360)
        #expect(Kanban.diaMes("2025-12-23") == "23/12")
        let agora = Date(timeIntervalSince1970: 1_766_500_000)
        #expect(Kanban.diaCurto(Kanban.dia(agora), agora: agora) == "hoje" && Kanban.diaCurto(Kanban.dia(agora.addingTimeInterval(-86_400)), agora: agora) == "ontem")
        #expect(Kanban.desde(1_766_500_000 - 7800, agora: agora) == "2 h 10" && Kanban.desde(1_766_500_000, agora: agora) == "1 min")
    }

    @Test func excluirDizOQueVaiJunto() {
        var t = Tarefa(id: "a", projeto: "Loja", text: "A")
        #expect(Kanban.aoExcluir(t) == "Ela sai das Próximas ações da nota Loja no Brain. A atividade some da MÊTIS. Não dá para desfazer.")
        t.descricao = "x"
        t.subtasks_total = 2
        t.anexos = 1
        #expect(Kanban.aoExcluir(t) == "Ela sai das Próximas ações da nota Loja no Brain, junto com a descrição e o checklist (2 itens). A atividade e o anexo somem da MÊTIS (os arquivos guardados por ela também). Não dá para desfazer.")
    }

    @Test func osEventosDaColunaAutoChegam() throws {
        guard case .auto(let fila)? = Evento.ler(Data(#"{"type":"kanban.auto","limite":2,"rodando":0,"na_fila":0,"itens":[]}"#.utf8)) else { Issue.record("não leu a fila"); return }
        #expect(fila.limite == 2)
        #expect(Evento.ler(Data(#"{"type":"kanban.lotes","lotes":[]}"#.utf8)) == .lotes([]))
        let lote = PedidoDeLote(projeto: "Loja", tarefas: ["a", "b"], jeito: .init())
        #expect(lote.paralelo == 2 && lote.corpo["onde"] == nil && (lote.corpo["orquestrador"] as? [String: String])?["cli"] == "claude")
    }
}
