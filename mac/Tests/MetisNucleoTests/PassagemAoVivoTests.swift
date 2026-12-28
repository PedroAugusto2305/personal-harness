import Foundation
@testable import MetisNucleo
import Testing

/// Passar o trabalho, copiar a conversa e o histórico do navegador contra o núcleo isolado (`mac/scripts/ao-vivo.sh Passagem`),
/// com as CLIs de mentira da bancada. Nada sai do Mac.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct PassagemAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    @Test func passaParaAOutraEADeOrigemContinua() async throws {
        let pasta = FileManager.default.temporaryDirectory.path
        let antes = try await nucleo.criarSessao(NovaSessao(kind: "claude", cwd: pasta, title: "Origem"))
        let nova = try await nucleo.passar(antes.id, para: "codex", recado: "termine os testes")
        #expect(nova.kind == "codex" && nova.id != antes.id)
        #expect(nova.cwd == antes.cwd)
        let vivas = try await nucleo.sessoes()
        #expect(vivas.contains { $0.id == antes.id && $0.viva } && vivas.contains { $0.id == nova.id })
        let c = try await nucleo.conversaParaCopiar(antes.id)
        #expect(c.parte(.mensagens) == nil || c.transcript != nil)
        for s in [antes, nova] { try await nucleo.fecharSessao(s.id) }
    }

    @Test func terminalNaoPassa() async throws {
        let s = try await nucleo.criarSessao(NovaSessao(kind: "shell", cwd: FileManager.default.temporaryDirectory.path, title: "Shell"))
        do {
            _ = try await nucleo.passar(s.id, para: "codex", recado: "")
            Issue.record("um terminal comum não passa o trabalho")
        } catch ErroNucleo.http(404, let motivo) { #expect(motivo.contains("Claude")) }
        try await nucleo.fecharSessao(s.id)
    }

    @Test func paginasVisitadas() async throws {
        let marca = "bancada-\(UUID().uuidString.prefix(8).lowercased())"
        try await nucleo.visitou("https://\(marca).exemplo/a b?c=&d", titulo: "Página \(marca)")
        #expect(try await nucleo.visitas(marca).map(\.titulo) == ["Página \(marca)"])
        #expect(try await nucleo.visitas("nada-disso-\(marca)").isEmpty)
    }

    /// Sem conta do ClickUp, o token não tem onde ficar.
    @Test func tokenDoClickupSemConta() async throws {
        do {
            try await nucleo.guardarTokenDoClickup("clickup-que-nao-existe", "pk_de_mentira_123456")
            Issue.record("guardou o token de uma conta que não existe")
        } catch ErroNucleo.http(let codigo, _) { #expect((400..<500).contains(codigo)) }
    }
}
