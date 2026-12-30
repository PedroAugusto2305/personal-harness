import Foundation
@testable import MetisNucleo
import Testing

/// A troca de versão do modelo contra o núcleo da bancada isolada (`mac/scripts/ao-vivo.sh Modelos`), com o Claude de mentira.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct ModelosAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    /// A sessão depois de a CLI dizer com que versão está.
    private func pronta(_ id: String) async throws -> Sessao {
        for _ in 0..<60 {
            if let s = try await nucleo.sessoes().first(where: { $0.id == id }), s.statusline?.model_id != nil, s.status == "waiting" { return s }
            try await Task.sleep(for: .milliseconds(250))
        }
        return try #require(nil as Sessao?, "a sessão \(id) não ficou pronta")
    }

    @Test func aConversaTrocaDeVersaoEDeForca() async throws {
        let cwd = FileManager.default.temporaryDirectory.path
        var s = try await pronta(nucleo.criarSessao(NovaSessao(kind: "claude", cwd: cwd)).id)
        var m = try await nucleo.modelos(s.id)
        #expect(m.da_cli == true && m.familias.first?.map(\.nome) == ["Opus", "Opus 5.6", "Opus 5.5", "Opus 4.6"])

        s = try await pronta(nucleo.ajustar(s.id, modelo: "claude-opus-5-5", esforco: "xhigh").sessao.id)
        m = try await nucleo.modelos(s.id)
        #expect(RegrasDaBarra.escolha(s, m) == ("Opus 5.5", "Extra alta") && RegrasDaBarra.avisoDoModelo(s, m) == nil)

        // Uma que não existe mais: recusada com o motivo, e a conversa fica como está.
        await #expect(throws: (any Error).self) { try await nucleo.ajustar(s.id, modelo: "claude-opus-4-1", esforco: nil) }
        #expect(try await nucleo.sessoes().contains { $0.id == s.id && $0.modelo == "claude-opus-5-5" })

        // Uma conversa antiga com ela: a CLI abre com a mais nova, e a barra avisa.
        var nova = NovaSessao(kind: "claude", cwd: cwd)
        nova.model = "claude-opus-4-1"
        let velha = try await pronta(nucleo.criarSessao(nova).id)
        #expect(RegrasDaBarra.avisoDoModelo(velha, try await nucleo.modelos(velha.id)) == "Você escolheu o Opus 4.1, mas quem está respondendo é o Opus 5.6.")
        let geral = try await nucleo.modelos(cli: "claude")
        #expect(geral.atual == nil && geral.modelos == m.modelos)
    }
}
