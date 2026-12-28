import Foundation
import Testing
@testable import MetisNucleo

@Suite struct QuadrosTests {
    static let arquivo = ###"{"nodes":[{"id":"g","type":"group","x":0,"y":0,"width":600,"height":400,"label":"Go-live","background":"fundo.png"},{"id":"n","type":"file","file":"01-PROJETOS/Loja/X.md","x":20,"y":30,"width":200,"height":100,"color":"4","styleAttributes":{"border":"dashed"}},{"id":"s","type":"text","text":"✻ **Aurora** · `~/loja`\n\nSessão da MÊTIS.\n\n%%metis {\"tipo\":\"sessao\",\"sessao\":\"abc\",\"titulo\":\"Aurora\",\"kind\":\"claude\",\"cwd\":\"/loja\",\"agente\":\"aurora\"}%%","x":900,"y":30,"width":420,"height":330},{"id":"t","type":"text","text":"## Ideia\n- uma","x":0,"y":900,"width":100,"height":50.5}],"edges":[{"id":"e","fromNode":"n","toNode":"s","label":"contexto","toEnd":"none","peso":2}],"metadata":{"version":"1.0"}}"###

    private func ler(_ t: String = arquivo) throws -> Quadro { try JSONDecoder().decode(Quadro.self, from: Data(t.utf8)) }

    @Test func oQueAMetisNaoConheceVoltaIgual() throws {
        let q = try ler()
        let volta = try JSONDecoder().decode(JSONValor.self, from: JSONEncoder().encode(q)), antes = try #require(JSONValor.ler(Self.arquivo))
        #expect(volta == antes)
    }

    @Test func osTiposEOsResumos() throws {
        let q = try ler()
        #expect(q.cartoes.map(\.tipo) == [.grupo, .nota, .sessao, .solta] && q.cartoes.map(\.resumo) == ["Go-live", "X", "Aurora", "Ideia"])
        #expect(q.cartao("s")?.sessao?.agente == "aurora" && q.cartao("t")?.marca == nil && q.contextos == ["e"])
        #expect(!q.ligacoes[0].setaNoFim && !q.ligacoes[0].setaNoComeco && q.ligacoes[0].rotulo == "contexto")
        #expect(MarcaDoCartao.ler("a %%metis {torto%%").marca == nil && MarcaDoCartao.ler("%% comentário %%").corpo == "%% comentário %%")
    }

    @Test func aMarcaVaiEVolta() {
        let m = MarcaDoCartao.tarefa(projeto: "Loja \"A\"", id: "x/1"), t = m.escrever("**Tarefa**\n\n- [ ] Trocar\n\n")
        #expect(MarcaDoCartao.ler(t).marca == m && MarcaDoCartao.ler(t).corpo == "**Tarefa**\n\n- [ ] Trocar")
        #expect(CartaoDoQuadro("text", em: .init(x: 0, y: 0, largura: 1, altura: 1), texto: t).resumo == "Trocar")
    }

    @Test func oCartaoNovoNaoCaiEmCimaDeOutro() throws {
        let q = try ler(), r = q.lugarLivre(perto: PontoDaCena(1000, 100), CartaoDoQuadro.Tipo.nota.tamanho)
        #expect(!q.cartoes.filter { $0.tipo != .grupo }.contains { $0.lugar.cruza(r, folga: 23) })
        #expect(Quadro().lugarLivre(perto: PontoDaCena(0, 0), (200, 100)) == Retangulo(x: -100, y: -50, largura: 200, altura: 100))
        // Dentro de um grupo pode: a moldura não é obstáculo.
        #expect(q.lugarLivre(perto: PontoDaCena(450, 250), (100, 60)).x == 400)
    }

    @Test func oGrupoLevaOQueTemDentroETirarSoltaAsLigacoes() throws {
        var q = try ler()
        #expect(Set(q.juntoCom("g")) == ["g", "n"] && q.juntoCom("n") == ["n"] && q.juntoCom("x").isEmpty)
        q.mudar("n") { $0.lugar.x = 333.4; $0.cor = nil }
        #expect(q.cartao("n")?.lugar.x == 333 && q.cartao("n")?.cor == nil)
        q.tirar("n")
        #expect(q.ligacoes.isEmpty && q.cartoes.count == 3)
        q.por(CartaoDoQuadro("group", em: .init(x: 0, y: 0, largura: 9, altura: 9), nome: "novo"))
        #expect(q.cartoes.first?.nome == "novo" && q.cartoes.first?.id.count == 16)
    }

    @Test func aCurvaSaiDoLadoCerto() {
        let a = Retangulo(x: 0, y: 0, largura: 100, altura: 50), b = Retangulo(x: 400, y: 10, largura: 100, altura: 50)
        #expect(Quadro.ladosQueSeOlham(a, b) == (.right, .left) && Quadro.ladosQueSeOlham(a, Retangulo(x: 0, y: -300, largura: 100, altura: 50)) == (.top, .bottom))
        let c = CurvaDaLigacao(LigacaoDoQuadro(de: "a", nil, para: "b", nil), a, b)
        #expect(c.a == PontoDaCena(100, 25) && c.b == PontoDaCena(400, 35) && c.c1.x > 100 && c.c2.x < 400 && c.ponto(0) == c.a && c.ponto(1) == c.b)
        #expect(c.distancia(c.meio) < 1 && c.distancia(PontoDaCena(250, 300)) > 200 && Quadro.ladoPerto(b, PontoDaCena(405, 40)) == .left)
    }

    @Test func osEnderecos() {
        let e = EnderecoDoCartao("http://localhost:3000/loja?x=1#a")
        #expect(e.casa == "localhost:3000" && e.caminho == "/loja?x=1#a" && e.local && EnderecoDoCartao("https://a.com/").rotulo == "a.com")
        #expect(EnderecoDoCartao.parece("https://a.com/x") && EnderecoDoCartao.parece("localhost:3000") && !EnderecoDoCartao.parece("veja https://a.com"))
    }
}
