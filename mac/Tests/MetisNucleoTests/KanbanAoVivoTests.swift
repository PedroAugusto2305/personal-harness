import Foundation
@testable import MetisNucleo
import Testing

/// As rotas do Kanban contra um núcleo de verdade, o da bancada isolada (`mac/scripts/ao-vivo.sh`). Sem
/// `METIS_TESTE_URL` não roda: a suíte comum não precisa de núcleo e nunca toca no que está em uso.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct KanbanAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    private func ache(_ trecho: String) async throws -> Tarefa {
        let todas = try await nucleo.tarefas()
        return try #require(todas.first { $0.text.contains(trecho) })
    }

    @Test func umaTarefaDoNascimentoAoFim() async throws {
        try await nucleo.novaTarefa("Loja", "Provar o Kanban nativo #teste")
        var t = try await ache("Provar o Kanban")
        #expect(t.state == .pendente && t.etiquetas == ["teste"] && t.projeto == "Loja")

        try await nucleo.mover(t, para: .emAndamento)
        let id = try await nucleo.editar(t, ["titulo": "Provar tudo ao vivo", "descricao": "Uma linha.\n\n- um item", "prioridade": "alta", "inicio": "2026-12-20", "entrega": "2026-12-24"])
        t = try await ache("Provar tudo ao vivo")
        #expect(t.id == id && t.state == .emAndamento && t.prioridade == .alta && t.entrega == "2026-12-24" && t.descricao?.contains("- um item") == true)

        try await nucleo.rotular(t, ["teste", "front"])
        t = try await ache("Provar tudo ao vivo")
        #expect(Set(t.etiquetas) == ["teste", "front"])

        try await nucleo.novaSubtarefa(t, "Primeira")
        try await nucleo.novaSubtarefa(t, "Segunda")
        t = try await ache("Provar tudo ao vivo")
        #expect(t.subtarefas?.map(\.texto) == ["Primeira", "Segunda"])
        let duas = try #require(t.subtarefas)
        try await nucleo.marcar(t, duas[0].indice, true)
        try await nucleo.renomearSubtarefa(t, duas[1].indice, "Segunda, com nome novo")
        t = try await ache("Provar tudo ao vivo")
        #expect(t.subtasks_done == 1 && t.subtarefas?.last?.texto == "Segunda, com nome novo")
        try await nucleo.tirarSubtarefa(t, duas[0].indice)
        t = try await ache("Provar tudo ao vivo")
        #expect(t.subtasks_total == 1)

        try await nucleo.comentar(t, "Um **comentário**.")
        let arquivo = FileManager.default.temporaryDirectory.appendingPathComponent("prova-\(UUID().uuidString).txt")
        try "oi".write(to: arquivo, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: arquivo) }
        try await nucleo.anexar(t, caminho: arquivo.path)
        var a = try await nucleo.atividade(de: t)
        #expect(a.anexos.count == 1 && a.anexos.first?.tamanho == 2)
        let comentario = try #require(a.eventos.first { $0.ehComentario })
        #expect(comentario.texto == "Um **comentário**." && comentario.quem == "Pedro")
        // Toda mudança acima virou uma linha legível da atividade.
        #expect(a.eventos.allSatisfy { !$0.frase([]).isEmpty } && a.eventos.contains { $0.tipo == "criou" })
        #expect(try await nucleo.detalhes(de: t).contains("um item"))
        try await nucleo.tirarAnexo(t, try #require(a.anexos.first).id)
        try await nucleo.apagarComentario(t, comentario.id)
        a = try await nucleo.atividade(de: t)
        #expect(a.anexos.isEmpty && !a.eventos.contains { $0.ehComentario })

        try await nucleo.mover(t, para: .concluida)
        t = try await ache("Provar tudo ao vivo")
        #expect(t.state == .concluida)
        try await nucleo.excluir(t)
        #expect(try await !nucleo.tarefas().contains { $0.text.contains("Provar tudo") })
    }

    @Test func aColunaAutoRodaNumaWorktree() async throws {
        #expect(try await nucleo.limiteDoAuto(1).limite == 1)
        let primeira = try await ache("Busca por foto"), segunda = try await ache("Aviso de estoque")
        try await nucleo.porNaFila(primeira, JeitoDeRodar(agente: "aurora", onde: "worktree"))
        try await nucleo.porNaFila(segunda, JeitoDeRodar())
        var fila = try await nucleo.filaDoAuto()
        // "rodando" vale desde a criação da worktree; a sessão só aparece depois dela.
        for _ in 0..<60 where fila.itens.first(where: { $0.tarefa == primeira.id })?.sessao.isEmpty == true {
            try await Task.sleep(for: .milliseconds(250))
            fila = try await nucleo.filaDoAuto()
        }
        let rodando = try #require(fila.itens.first { $0.tarefa == primeira.id }), esperando = try #require(fila.itens.first { $0.tarefa == segunda.id })
        #expect(rodando.status == .rodando && rodando.agente == "aurora" && !rodando.sessao.isEmpty && FileManager.default.fileExists(atPath: rodando.pasta), "\(rodando)")
        #expect(esperando.status == .fila && fila.na_fila == 1)
        #expect(try await ache("Busca por foto").state == .emAndamento)
        #expect(try await nucleo.painelDeAgentes().contains { $0.id == rodando.sessao })
        try await nucleo.tirarDaFila(esperando.id)
        #expect(try await nucleo.filaDoAuto().na_fila == 0)
    }

    @Test func umLoteComecaEEncerra() async throws {
        let ids = [try await ache("Cupom de primeira").id, try await ache("Medir a abertura").id]
        try await nucleo.comecar(PedidoDeLote(projeto: "Loja", tarefas: ids, jeito: JeitoDeRodar()))
        let lotes = try await nucleo.lotes(), lote = try #require(lotes.first)
        #expect(lote.projeto == "Loja" && lote.naColuna && lote.tarefas.map(\.tarefa) == ids, "\(lote)")
        try await nucleo.lote(lote.id, "encerrar")
        #expect(try await nucleo.lotes().allSatisfy { !$0.naColuna })
    }

    @Test func oQueVemDeForaNaoQuebra() async throws {
        // Sem GitHub no repositório da bancada: a resposta vazia também tem de ser lida.
        let projetos = try await nucleo.quadroDeProjetos()
        let pasta = try #require(projetos.first { $0.name == "Loja" }).directory
        _ = try? await nucleo.itensDoGitHub(pasta)
        #expect(try await nucleo.clickup("Loja").ligacao == nil)
    }
}
