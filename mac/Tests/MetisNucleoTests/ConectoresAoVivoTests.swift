import Foundation
@testable import MetisNucleo
import Testing

/// As rotas de Conectores contra o núcleo isolado (`mac/scripts/ao-vivo.sh Conectores`), com o servidor MCP de
/// mentira da bancada. O cofre é um arquivo da pasta temporária: nada vai para o Keychain nem sai do Mac.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct ConectoresAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    @Test func umMcpPorComandoDoComecoAoFim() async throws {
        var novo = NovoMcp()
        novo.nome = "Tarefas de teste"
        novo.transporte = .stdio
        novo.comando = "python3 " + URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/isolado/mcp.py").standardizedFileURL.path
        novo.ambiente = "CHAVE=valor-secreto-da-bancada"
        guard case .pronta(let conta) = try await nucleo.conectar(novo) else { Issue.record("pediu login"); return }
        #expect(conta.kind == "mcp" && conta.dado("ferramentas") == "14" && conta.escritaPedeAprovacao)
        // O segredo não volta em lugar nenhum.
        #expect(!String(describing: conta).contains("valor-secreto"))
        #expect(try await nucleo.conectores().contains(conta))

        var lista = try await nucleo.ferramentas(conta.id)
        let criar = try #require(lista.first { $0.curto == "create_issue" }), ler = try #require(lista.first { $0.curto == "list_issues" })
        #expect(criar.escrita && criar.modo == .aprovacao && !criar.escolhido)
        #expect(!ler.escrita && ler.modo == .livre)

        try await nucleo.modo(conta.id, criar.nome, .desligada)
        lista = try await nucleo.ferramentas(conta.id)
        #expect(lista.first { $0.nome == criar.nome } == criar.com(.desligada, conta))
        // Tirar o modo escolhido volta ao padrão da conta, que agora escreve livre.
        let livre = try await nucleo.mudarConta(conta.id, escritaPede: false)
        try await nucleo.modo(conta.id, criar.nome, nil)
        lista = try await nucleo.ferramentas(conta.id)
        #expect(lista.first { $0.nome == criar.nome } == criar.com(nil, livre))

        let teste = try await nucleo.testar(conta.id)
        #expect(teste.ok && teste.ferramentas == 14)
        try await nucleo.desconectar(conta.id)
        #expect(try await nucleo.conectores().contains { $0.id == conta.id } == false)
        await #expect(throws: ErroNucleo.self) { try await nucleo.ferramentas(conta.id) }
    }

    @Test func trocarAsContasNaoMexeNoRestoDoAgente() async throws {
        func cru() async throws -> [String: Any] {
            let todos = try JSONSerialization.jsonObject(with: try await nucleo.enviar("GET", "/agents")) as? [[String: Any]]
            return try #require(todos?.first)
        }
        let antes = try await cru(), id = try #require(antes["id"] as? String), eram = antes["connectors"] as? String ?? ""
        try await nucleo.conectoresDoAgente(id, "nenhum")
        let depois = try await cru()
        #expect(depois["connectors"] as? String == "nenhum")
        for chave in Set(antes.keys).union(depois.keys) where !["connectors", "updated_at"].contains(chave) {
            #expect(String(describing: antes[chave]) == String(describing: depois[chave]), "mudou \(chave)")
        }
        try await nucleo.conectoresDoAgente(id, eram)
        await #expect(throws: ErroNucleo.self) { try await nucleo.conectoresDoAgente("nao-existe", "") }
    }

    @Test func asOutrasRotasRespondem() async throws {
        #expect(try await nucleo.manifestoDoSlack().contains("oauth_config"))
        #expect(try await nucleo.clienteDoGoogle().configurado == false)
        _ = try await nucleo.chamadasDaCentral()
        _ = try await nucleo.mcpsDasCLIs()
        #expect(try await !nucleo.agentesAbertos().isEmpty)
        await #expect(throws: ErroNucleo.self) { _ = try await nucleo.conectarSlack("x", token: "errado", email: "") }
        await #expect(throws: ErroNucleo.self) { _ = try await nucleo.lembrar("oi", "em 2 min") }
    }
}
