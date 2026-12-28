import Foundation
@testable import MetisNucleo
import Testing

/// Os quadros contra o núcleo isolado (`mac/scripts/ao-vivo.sh Quadros`), no vault de mentira da bancada.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct QuadrosAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    @Test func criaSalvaERecusaQuemChegouAtrasado() async throws {
        let r = try await nucleo.novoQuadro("Loja", "Prova \(Quadro.idNovo())")
        #expect(r.path.hasSuffix(".canvas") && r.projeto == "Loja" && r.itens == 0)
        #expect(try await nucleo.quadros().contains { $0.path == r.path })
        let vazio = try await nucleo.quadro(r.path)
        var q = vazio.canvas
        // um campo que a MÊTIS não conhece (do Obsidian ou de um plugin) tem que sobreviver à gravação
        var texto = CartaoDoQuadro("text", em: Retangulo(x: 10, y: -20.4, largura: 300, altura: 160), texto: "Prazo **antes** do CEP")
        texto.campos["styleAttributes"] = .objeto(["border": .texto("dashed")])
        let nota = CartaoDoQuadro("file", em: Retangulo(x: 400, y: 0, largura: 300, altura: 140), arquivo: "01-PROJETOS/Loja/Loja.md")
        q.por(texto); q.por(nota)
        q.ligacoes.append(LigacaoDoQuadro(de: texto.id, .right, para: nota.id, .left, rotulo: "vale para"))
        let salvo = try await nucleo.salvar(q, em: r.path, base: vazio.alterado)
        #expect(salvo.notas["01-PROJETOS/Loja/Loja.md"]??.tipo == "projeto")
        let volta = try await nucleo.quadro(r.path)
        #expect(volta.canvas.cartao(texto.id)?.campos["styleAttributes"] == texto.campos["styleAttributes"])
        #expect(volta.canvas.cartao(texto.id)?.texto == texto.texto && volta.canvas.ligacoes.first?.rotulo == "vale para")
        #expect(volta.canvas.cartoes.map(\.id) == [texto.id, nota.id])
        // quem ainda está com a leitura velha não passa por cima
        do {
            _ = try await nucleo.salvar(Quadro(), em: r.path, base: vazio.alterado - 60)
            Issue.record("o núcleo aceitou uma gravação atrasada")
        } catch ErroNucleo.http(let codigo, _) { #expect(codigo == 409) }
        #expect(try await nucleo.quadro(r.path).canvas.cartoes.count == 2)
    }

    @Test func aNotaViraContextoSoDeConversaAberta() async throws {
        do {
            try await nucleo.ligarNota("01-PROJETOS/Loja/Loja.md", a: "nao-existe")
            Issue.record("ligou a nota a uma conversa que não existe")
        } catch ErroNucleo.http(let codigo, _) { #expect(codigo == 404) }
    }
}
