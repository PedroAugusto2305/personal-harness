import Foundation
@testable import MetisNucleo
import Testing

/// O Estudo contra o núcleo isolado (`METIS_BANCADA_ESTUDO=1 mac/scripts/ao-vivo.sh Estudo`): o plano semeado pela
/// bancada e um feito aqui. Nada sai do Mac.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil && ProcessInfo.processInfo.environment["METIS_BANCADA_ESTUDO"] == "1"))
struct EstudoAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    @Test func oPlacarOMapaEAProposta() async throws {
        let r = try await nucleo.estudo()
        #expect(r.foco == "IA aplicada" && r.agente == "socrates" && r.today == 37 && r.semana_atual?.numero == 3 && r.week.count == 7 && r.vencidos == 2)
        let m = try await nucleo.mapaDoEstudo()
        #expect(m.resumo.total == 8 && m.destaques(semana: 3).first?.vencido == true && m.porDominio.first?.nivel == 4)
        let s = try await nucleo.proposta("IA aplicada"), p = try #require(s.pronta)
        #expect(p.autor == "Sócrates" && p.semanas.count == 3 && p.semanas[0].do_pedro && !p.semanas[0].marcada && p.semanas[1].marcada && !p.sobram.isEmpty)
        // Só o marcado entra; a semana escrita à mão fica.
        try await nucleo.aplicar(RevisaoDaProposta(p), plano: "IA aplicada")
        let plano = try await nucleo.planoDeEstudo("IA aplicada"), focos = plano.cronograma?.map(\.foco) ?? []
        #expect(focos.contains("Avaliação com perguntas reais") && focos.contains("RAG com pgvector") && plano.metaDaSemana == 300)
        #expect(try await nucleo.proposta("IA aplicada").pronta == nil)
    }

    @Test func umPlanoDoComecoAoFim() async throws {
        var r = RascunhoDePlano()
        (r.nome, r.tema, r.horas) = ("Prova \(UUID().uuidString.prefix(4))", "tema", "2,5")
        let criado = try await nucleo.criar(r)
        #expect(criado.ativo && criado.semanas == 8 && criado.semana_atual?.numero == 1)
        r.objetivo = "Fechar"
        #expect(try await nucleo.gravar(r).objetivo?.contains("Fechar") == true)
        var semanas = try #require(try await nucleo.planoDeEstudo(r.nome).cronograma).map(SemanaEmEdicao.init)
        semanas[0].foco = "Começo"
        semanas.append(.seguinte(semanas, inicioDoPlano: criado.inicio))
        #expect(try await nucleo.gravarCronograma(r.nome, semanas).cronograma?.count == 9)
        try await nucleo.focarPlano(r.nome)
        let c = try await nucleo.criarConceito("Conceito \(UUID().uuidString.prefix(4))")
        #expect(try await nucleo.mapaDoEstudo().conceitos.map(\.titulo) == [c.titulo])
        #expect(try await nucleo.contar(.init(minutos: 10.04, assunto: "prova", plano: r.nome)).plano == r.nome)
        #expect(try await !nucleo.ativarPlano(r.nome, false).ativo)
        try await nucleo.ativarPlano(r.nome, true)
        let zerado = try await nucleo.reiniciarPlano(r.nome, datas: false)
        #expect(zerado.conceitos == 1 && zerado.recado.contains("recomeçou do zero"))
        try await nucleo.excluirPlano(r.nome)
        let lista = try await nucleo.planosDeEstudo()
        #expect(!lista.planos.contains { $0.nome == r.nome } && lista.foco != r.nome)
        try await nucleo.focarPlano("IA aplicada")
    }

    @Test func aRespostaFicaNaNotaEOObsidianNaoEPisado() async throws {
        let caminho = "01-PROJETOS/IA aplicada/conceitos/Índice HNSW.md", nota = try await nucleo.nota(caminho: caminho)
        let pedacos = Nota.pedacos(nota.body)
        let pergunta = try #require(pedacos.compactMap { if case .pergunta(let p) = $0 { p } else { nil } }.first)
        #expect(pergunta.opcoes.count == 3 && pergunta.respondida == nil && nota.meta["dominio"] == "1")
        let texto = try await nucleo.textoDaNota(caminho)
        let novo = Nota.marcar(texto.texto, pergunta: pergunta.ordem, opcao: pergunta.opcoes[1].texto, resumo: "B · confiança 70%")
        try await nucleo.gravarNota(caminho, texto: novo, hash: texto.hash)
        let depois = Nota.pedacos(try await nucleo.nota(titulo: "Índice HNSW").body).compactMap { if case .pergunta(let p) = $0 { p } else { nil } }.first
        #expect(depois?.respondida == 1 && depois?.resposta == "B · confiança 70%")
        // Com o hash velho, o núcleo recusa: alguém gravou depois.
        await #expect(throws: (any Error).self) { try await nucleo.gravarNota(caminho, texto: novo + "x", hash: texto.hash) }
        let arvore = try await nucleo.arvoreDoVault()
        #expect(NoDoVault.filtrar(arvore, "indice hnsw").first?.filhos?.isEmpty == false)
    }

    @Test func aSessaoDeEstudo() async throws {
        let s = try await nucleo.estudar(.aprender, conceito: "Chunking")
        #expect(s.tag == "estudo" && s.agent == "socrates" && s.title.contains("Chunking"))
        try await nucleo.fecharSessao(s.id)
        try await nucleo.conectarAoEstudo("")
        #expect(try await nucleo.estudo().agente == "")
        try await nucleo.conectarAoEstudo("socrates")
        let n = try await nucleo.notebook()
        #expect(n.logado || n.recado != nil)
    }
}
