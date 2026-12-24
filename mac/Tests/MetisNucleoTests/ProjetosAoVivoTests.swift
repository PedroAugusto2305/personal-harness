import Foundation
@testable import MetisNucleo
import Testing

/// As rotas de Projetos e de Artefatos contra o núcleo isolado da bancada (`mac/scripts/ao-vivo.sh Projetos`).
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct ProjetosAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    @Test func aListaTemObjetivoPrazoERoadmap() async throws {
        let lidos = try await nucleo.projetosComRoadmap()
        let loja = try #require(lidos.first { $0.name == "Loja" })
        #expect(loja.objetivo?.contains("site próprio") == true && loja.deadline?.isEmpty == false)
        #expect(loja.roadmap?.existe == true && loja.roadmap?.preenchidas == 3)
    }

    @Test func projetoNovoComRoadmapEditado() async throws {
        var novo = NovoProjeto()
        novo.nome = "Prova Nativa"
        novo.objetivo = "Provar a tela."
        novo.codigo = .criar
        #expect(try await nucleo.criarProjeto(novo) == "Prova Nativa")
        let lidos = try await nucleo.projetosComRoadmap()
        let p = try #require(lidos.first { $0.name == "Prova Nativa" })
        #expect(p.stage == "ideia" && p.objetivo == "Provar a tela." && p.directory.hasSuffix("prova-nativa"))
        let gravado = try await nucleo.gravarSecao("Prova Nativa", "ideias", "- uma ideia")
        #expect(gravado.secoes.first { $0.chave == "ideias" }?.texto == "- uma ideia" && gravado.preenchidas == 1)
        #expect(try await nucleo.roadmap("Prova Nativa") == gravado)
        // O roadmap que ainda não existe nasce pelo "criar agora".
        #expect(try await nucleo.roadmap("Newsletter").existe == false)
        #expect(try await nucleo.criarRoadmap("Newsletter").existe)
    }

    @Test func osPapeisEOPedido() async throws {
        let papeis = try await nucleo.papeisDosProjetos()
        #expect(papeis.map(\.papel) == ["gerente", "arquiteto"])
        try await nucleo.escolherPapel("gerente", agente: "aurora")
        #expect(try await nucleo.papeisDosProjetos().first?.agente == "aurora")
        // O outro papel não muda junto.
        #expect(try await nucleo.papeisDosProjetos().last?.agente == papeis.last?.agente)
        let pedido = try await nucleo.pedidoDoPapel("Loja", "arquiteto")
        #expect(pedido.texto.contains("Loja") && !pedido.pasta.isEmpty)
        #expect(try await !nucleo.pastaDeProjetos().isEmpty)
    }

    @Test func osArtefatosSaemDasConversas() async throws {
        let copias = try await nucleo.artefatos(procurar: true)
        #expect(copias.count == 3)
        let painel = try #require(copias.first { $0.nome.hasPrefix("Painel") })
        #expect(painel.pronto && painel.aviso == nil && painel.lugar == "loja")
        let semPagina = try #require(copias.first { $0.nome.hasPrefix("Mapa") })
        #expect(!semPagina.pronto && semPagina.incompleto)
        // A página abre sem token e vem fechada no próprio sandbox.
        let (dados, resposta) = try await URLSession.shared.data(from: try #require(nucleo.pagina(do: painel)))
        #expect(String(decoding: dados, as: UTF8.self).contains("Conversão da Loja"))
        #expect((resposta as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Security-Policy")?.hasPrefix("sandbox") == true)
        try await nucleo.esquecerArtefato(semPagina.id)
        #expect(try await nucleo.artefatos().count == 2)
    }
}
