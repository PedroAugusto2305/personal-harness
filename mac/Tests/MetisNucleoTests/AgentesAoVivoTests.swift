import Foundation
@testable import MetisNucleo
import Testing

/// O editor e o estúdio da sprite contra o núcleo isolado (`mac/scripts/ao-vivo.sh Agentes`). Quem desenha é o
/// `codex` de mentira da bancada: nenhum desenho do plano é gasto.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct AgentesAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    private func esperar(_ t: TrabalhoDeSprite) async throws -> TrabalhoDeSprite {
        for _ in 0..<60 {
            let agora = try await nucleo.trabalhoDeSprite(t.id)
            if !agora.rodando { return agora }
            try await Task.sleep(for: .milliseconds(500))
        }
        return t
    }

    private func baixar(_ url: URL?) async throws -> (Int, Data) {
        let (d, r) = try await URLSession.shared.data(from: #require(url))
        return ((r as? HTTPURLResponse)?.statusCode ?? 0, d)
    }

    @Test func umAgenteDoComecoAoFim() async throws {
        var r = RascunhoDeAgente()
        (r.name, r.description, r.pain, r.prompt, r.tipo, r.env) = ("Prova \(UUID().uuidString.prefix(4))", "Prova", "nenhuma", "# Prova\n\nVocê prova.", "estudo", "A=1")
        let criado = try await nucleo.gravar(r)
        #expect(RascunhoDeAgente(criado) == r && criado.tipoDele == .estudo && criado.missao == "Você prova.")
        r.connectors = "nenhum"
        r.trocar(cli: "outra")
        r.command = "cat"
        let gravado = try await nucleo.gravar(r, id: criado.id)
        #expect(gravado.outraCLI && gravado.tipoDele == .trabalho && gravado.connectors == "nenhum")
        #expect(try await nucleo.agentes().contains { $0.id == criado.id })
        try await nucleo.apagarAgente(criado.id)
        #expect(try await !nucleo.agentes().contains { $0.id == criado.id })
    }

    @Test func daSpriteAsPosesEAosEfeitos() async throws {
        var r = RascunhoDeAgente()
        r.name = "Pintura \(UUID().uuidString.prefix(4))"
        let a = try await nucleo.gravar(r)
        let feito = try await esperar(nucleo.desenhar(PedidoDeSprite(texto: "raios em volta", partida: .atual, base: nil, temSprite: false), rascunho: r, agente: a.id))
        #expect(feito.pronto && feito.note?.isEmpty == false, "\(feito.problema)")
        #expect(try await baixar(nucleo.imagem(doTrabalho: feito.id)).0 == 200)
        #expect(try await nucleo.rascunhosDeSprite(a.id, nome: a.name).map(\.id) == [feito.id])
        try await nucleo.usarSprite(a.id, trabalho: feito.id)
        // Ajustar o rascunho parte dele.
        let ajuste = try await nucleo.desenhar(PedidoDeSprite(texto: "sem elmo", partida: .rascunho, base: feito.id, temSprite: true), rascunho: r, agente: a.id)
        #expect(ajuste.base == feito.id)
        _ = try await esperar(ajuste)
        let folha = try await esperar(nucleo.pintarPoses(a.id, pedido: ""))
        #expect(folha.dePoses && folha.pronto, "\(folha.problema)")
        try await nucleo.usarPoses(a.id, trabalho: folha.id)
        let com = try #require(try await nucleo.agentes().first { $0.id == a.id })
        #expect(Set(com.poses ?? []) == ["working", "waiting", "sleeping", "done", "error"])
        let (codigo, png) = try await baixar(nucleo.sprite(agente: com, estado: "done"))
        #expect(codigo == 200 && png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        let e = EfeitosVivos([.raios, .aura], cor: "#ffd166", forca: .forte)
        #expect(EfeitosVivos(try await nucleo.gravar(e, agente: a.id)) == e)
        try await nucleo.tirarPoses(a.id)
        try await nucleo.tirarSprite(a.id)
        #expect(try await nucleo.agentes().first { $0.id == a.id }?.sprite == false)
        try await nucleo.apagarAgente(a.id)
    }

    /// O dot de pelúcia passa pelo mesmo caminho e não mexe na arte pintada.
    @Test func doDotDesenhadoAoDePelucia() async throws {
        var r = RascunhoDeAgente()
        r.name = "Pelúcia \(UUID().uuidString.prefix(4))"
        let a = try await nucleo.gravar(r)
        let feito = try await esperar(nucleo.desenhar(PedidoDeSprite(texto: "com fone", partida: .zero, base: nil, temSprite: false), rascunho: r, agente: a.id, visual: .dots))
        #expect(feito.pronto && feito.look == "dots", "\(feito.problema)")
        #expect(try await nucleo.rascunhosDeSprite(a.id, nome: a.name).isEmpty)
        #expect(try await nucleo.rascunhosDeSprite(a.id, nome: a.name, visual: .dots).map(\.id) == [feito.id])
        try await nucleo.usarSprite(a.id, trabalho: feito.id)
        let folha = try await esperar(nucleo.pintarPoses(a.id, pedido: "", visual: .dots))
        #expect(folha.dePoses && folha.pronto, "\(folha.problema)")
        try await nucleo.usarPoses(a.id, trabalho: folha.id)
        let com = try #require(try await nucleo.agentes().first { $0.id == a.id })
        #expect(com.tem(.dots) && !com.tem(.arte) && com.poses(.dots).count == 5 && com.poses(.arte).isEmpty)
        #expect(try await baixar(nucleo.sprite(agente: com, estado: "sleeping", visual: .dots)).0 == 200)
        #expect(try await baixar(nucleo.modeloDaSprite(.dots)).0 == 200)
        try await nucleo.tirarSprite(a.id, visual: .dots)
        #expect(try await nucleo.agentes().first { $0.id == a.id }?.dot == false)
        try await nucleo.apagarAgente(a.id)
    }

    @Test func oDesenhoQueFalhaEOCanceladoDizemPorQue() async throws {
        let a = try await nucleo.gravar({ var r = RascunhoDeAgente(); r.name = "Falha \(UUID().uuidString.prefix(4))"; return r }())
        let falhou = try await esperar(nucleo.desenhar(PedidoDeSprite(texto: "falha", partida: .zero, base: nil, temSprite: false), rascunho: RascunhoDeAgente(a), agente: a.id))
        #expect(falhou.status == "error" && falhou.problema.contains("não entregou a imagem"))
        let parado = try await nucleo.desenhar(PedidoDeSprite(texto: "outro", partida: .zero, base: nil, temSprite: false), rascunho: RascunhoDeAgente(a), agente: a.id)
        try await nucleo.cancelarSprite(parado.id)
        #expect(try await esperar(parado).problema == "Cancelado.")
        try await nucleo.apagarAgente(a.id)
    }

    @Test func testarSemSalvarEConversarNoEstudo() async throws {
        var r = RascunhoDeAgente()
        (r.name, r.prompt) = ("Rascunho", "Você é um rascunho.")
        var nova = NovaSessao(kind: "claude", cwd: NSTemporaryDirectory(), title: "Rascunho (teste)")
        nova.draft = .init(r)
        let teste = try await nucleo.criarSessao(nova)
        #expect(teste.title == "Rascunho (teste)" && teste.viva)
        try await nucleo.fecharSessao(teste.id)
        r.tipo = "estudo"
        let a = try await nucleo.gravar(r)
        let aula = try await nucleo.estudar(.conversa, agente: a.id)
        #expect(aula.tag == "estudo" && aula.agent == a.id)
        try await nucleo.fecharSessao(aula.id)
        try await nucleo.apagarAgente(a.id)
    }
}
