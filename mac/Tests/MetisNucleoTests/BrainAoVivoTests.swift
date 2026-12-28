import Foundation
@testable import MetisNucleo
import Testing

/// O Brain contra o núcleo isolado (`mac/scripts/ao-vivo.sh Brain`), no vault de mentira da bancada.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct BrainAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    @Test func aSituacaoABuscaEOGrafo() async throws {
        let s = try await nucleo.situacaoDoBrain()
        #expect(s.available && s.total > 10 && (s.types?["projeto"] ?? 0) > 3)
        let achados = try await nucleo.buscarNoBrain("fila")
        #expect(!achados.isEmpty && Nota.trecho(achados[0].snippet ?? "").contains { $0.achou })
        let so = try await nucleo.buscarNoBrain("", tipos: ["decisao"], projeto: "Loja")
        #expect(so.allSatisfy { $0.tipo == "decisao" && $0.projeto == "Loja" })
        let g = GrafoInteiro(try await nucleo.grafoDoBrain())
        var sim = g.simulacao(.init())
        for _ in 0..<40 { sim.passo() }
        #expect(g.dados.nodes.count == s.total && !g.dados.edges.isEmpty && (sim.x + sim.y).allSatisfy(\.isFinite))
        let sem = try await nucleo.semanticaDoBrain()
        #expect(!sem.rotulo.isEmpty && sem.index.notes >= 0)
    }

    @Test func aNotaOsPrecedentesEATrilha() async throws {
        let n = try await nucleo.nota(titulo: "Loja")
        #expect(n.tipo == "projeto" && !n.backlinks.isEmpty && !Nota.pedacos(n.body).isEmpty)
        #expect(try await nucleo.precedentes(daNota: n.path).isEmpty)
        for s in try await nucleo.sessoes().prefix(1) { _ = try await nucleo.trilha(s.id) }
    }
}
