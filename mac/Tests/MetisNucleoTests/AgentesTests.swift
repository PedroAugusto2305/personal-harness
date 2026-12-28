import Foundation
import Testing
@testable import MetisNucleo

@Suite struct AgentesTests {
    private func agente(_ json: String) throws -> Agente { try JSONDecoder().decode(Agente.self, from: Data(json.utf8)) }

    @Test func oRascunhoVaiEVoltaDoAgente() throws {
        let a = try agente(##"{"id":"dedalo","name":"Dédalo","description":"Arquiteto","pain":"obra parada","cli":"codex","model":"gpt-6","account":"b","folder":"","color":"#ffffff","connectors":"nenhum","prompt":"P","args":"--x","env":"A=1","command":"","tipo":"estudo","sprite":true,"updated_at":3.5,"poses":["done"],"effects":["aura","raios","nao-existe"],"effect_color":"","effect_strength":"forte"}"##)
        let r = RascunhoDeAgente(a)
        #expect(r.name == "Dédalo" && r.pain == "obra parada" && r.tipo == "estudo" && r.args == "--x")
        let chaves = Set(try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any]).keys)
        #expect(chaves == ["name", "description", "pain", "cli", "model", "account", "folder", "color", "connectors", "prompt", "args", "env", "command", "tipo"])
        #expect(EfeitosVivos(a) == EfeitosVivos([.raios, .aura], forca: .forte))
        #expect(EfeitosVivos(a).emOrdem == [.raios, .aura])
    }

    @Test func aOutraCLINaoTemContaNemEstudo() {
        var r = RascunhoDeAgente()
        r.name = "Aider"
        r.account = "b"
        r.tipo = "estudo"
        r.trocar(cli: "outra")
        #expect(r.account.isEmpty && r.tipo == "trabalho" && !r.pronto && !r.testavel)
        r.command = "aider"
        #expect(r.pronto && r.testavel)
        r.trocar(cli: "claude")
        #expect(r.pronto && !r.testavel) // sem papel não há o que testar
    }

    @Test func asContasDoAgente() throws {
        var r = RascunhoDeAgente()
        #expect(r.connectors.isEmpty)
        r.alternar(conta: "slack-1")
        r.alternar(conta: "google-2")
        #expect(r.connectors == "slack-1,google-2")
        r.alternar(conta: "slack-1")
        r.alternar(conta: "google-2")
        #expect(r.connectors == "nenhum") // tirar a última não libera todas
        var a = Agente(id: "a", name: "A")
        let contas = [(id: "slack-1", nome: "Slack")]
        #expect(a.conectoresPorExtenso(contas) == "todas as contas (1)")
        a.connectors = "slack-1,sumiu"
        #expect(a.conectoresPorExtenso(contas) == "Slack · sumiu")
        a.cli = "outra"
        #expect(a.conectoresPorExtenso(contas) == "nenhum (outra CLI)")
    }

    @Test func aMissaoEOPrimeiroParagrafo() {
        var a = Agente(id: "a", name: "A")
        #expect(a.missao == "Sem papel escrito.")
        a.prompt = "# Dédalo\n\nVocê é o arquiteto.\nCuida da obra.\n\nOutro parágrafo."
        #expect(a.missao == "Você é o arquiteto. Cuida da obra.")
    }

    // MARK: Templo

    @Test func cadaUmNoSeuPosto() {
        let l = Templo.lugares(["aurora", "moneta", "dedalo", "novo"], guardados: [:])
        #expect(l["aurora"] == .posto(1) && l["dedalo"] == .posto(2))
        #expect(l["moneta"] == .posto(9) && l["novo"] == .posto(10)) // os de fora ficam no arquivo e adiante
        #expect(Templo.nome(l["moneta"]) == "arquivo" && Templo.nome(.ponto(x: 1, y: 2)) == "lugar livre" && Templo.nome(.posto(40)) == "piso da frente")
    }

    @Test func oGuardadoValeEDoisNaoDividemPosto() {
        let l = Templo.lugares(["aurora", "dedalo"], guardados: ["aurora": .posto(2), "dedalo": .posto(2)])
        #expect(l["aurora"] == .posto(2) && l["dedalo"] == .posto(9)) // o posto dele foi tomado: vai para o arquivo
        #expect(Templo.lugares(["x"], guardados: ["x": .ponto(x: 40, y: 50)])["x"] == .ponto(x: 40, y: 50))
    }

    @Test func soltarPertoEncaixaETroca() {
        let antes = Templo.lugares(["aurora", "dedalo"], guardados: [:])
        let troca = Templo.soltar("aurora", em: PontoDaCena(75, 30), lugares: antes)
        #expect(troca["aurora"] == .posto(2) && troca["dedalo"] == .posto(1))
        #expect(Templo.soltar("aurora", em: PontoDaCena(50.123, 45.678), lugares: antes)["aurora"] == .ponto(x: 50.12, y: 45.68))
    }

    @Test func osLugaresSaoOMesmoJsonDaTelaReact() throws {
        let lidos = try JSONDecoder().decode([String: LugarNoTemplo].self, from: Data(#"{"a":3,"b":{"x":10.5,"y":20}}"#.utf8))
        #expect(lidos == ["a": .posto(3), "b": .ponto(x: 10.5, y: 20)])
        #expect(try JSONDecoder().decode([String: LugarNoTemplo].self, from: JSONEncoder().encode(lidos)) == lidos)
    }

    @Test func aCameraPoeOEscolhidoNoEspacoLivreSemSairDoDesenho() {
        let longe = Templo.quadro(largura: 1200, altura: 800)
        #expect(longe.zoom == 1 && abs(longe.w - 1200) < 0.01 && longe.h >= 800)
        let p = PontoDaCena(50, 50)
        let perto = Templo.quadro(largura: 1200, altura: 800, escolhido: p, reservaDireita: 352)
        #expect(perto.zoom == 1.5 && abs(perto.naTela(p).x - 424) < 0.5)
        for canto in [PontoDaCena(2, 5), PontoDaCena(98, 97)] {
            let q = Templo.quadro(largura: 1200, altura: 800, escolhido: canto, reservaDireita: 352)
            #expect(q.x <= 0.01 && q.y <= 0.01 && q.x + q.w >= 1199.9 && q.y + q.h >= 799.9)
        }
        let volta = perto.naCena(perto.naTela(PontoDaCena(33, 66)))
        #expect(abs(volta.x - 33) < 1e-9 && abs(volta.y - 66) < 1e-9)
        #expect(Templo.quadro(largura: 0, altura: 0).w == 0)
    }

    @Test func emJanelaLargaODesenhoParaDeCrescer() {
        let q = Templo.quadro(largura: 2600, altura: 800)
        #expect(abs(q.h - 896) < 0.01 && q.x > 0)
        #expect(Templo.aVista(PontoDaCena(-20, 0), sprite: 120, quadro: q, largura: 2600, altura: 800).y > 0)
    }

    // MARK: Efeitos

    @Test func osEfeitosSaemDoPedido() {
        #expect(EfeitosVivos.doPedido("Zeus com RAIOS na mão") == [.raios, .brilho])
        #expect(EfeitosVivos.doPedido("espada em chamas") == [.faiscas, .brilho])
        #expect(EfeitosVivos.doPedido("auréola divina e cajado") == [.aura, .brilho, .faiscas])
        #expect(EfeitosVivos.doPedido("toga branca").isEmpty)
    }

    /// Um boneco: corpo marrom (tom de pele), uma lança azul acesa e um manto branco longe dela.
    private func boneco() -> [UInt8] {
        let n = LeituraDaSprite.lado
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let pintar = { (xs: Range<Int>, ys: Range<Int>, cor: (UInt8, UInt8, UInt8), px: inout [UInt8]) in
            for y in ys { for x in xs { let i = (y * n + x) * 4; (px[i], px[i + 1], px[i + 2], px[i + 3]) = (cor.0, cor.1, cor.2, 255) } }
        }
        pintar(100..<160, 60..<240, (150, 100, 60), &px)
        pintar(100..<120, 150..<200, (250, 250, 250), &px)
        pintar(170..<176, 40..<200, (60, 160, 255), &px)
        return px
    }

    @Test func aLeituraAchaAMagiaENaoAPele() throws {
        let l = try #require(LeituraDaSprite(rgba: boneco()))
        #expect(abs(l.pes - 240.0 / 256) < 1e-9 && l.centro.x > 0.45 && l.centro.x < 0.6 && !l.contorno.isEmpty)
        #expect(abs(try #require(l.matiz) - 210) < 8)
        let aceso = l.aceso(matiz: l.matiz)
        #expect(aceso.pixels != nil && aceso.pontos.allSatisfy { $0.x > 0.65 }) // só a lança: o manto branco fica de fora
        #expect(l.cor(escolhida: "#ff0000", doAgente: nil) == CorRGB(1, 0, 0))
        #expect(LeituraDaSprite(rgba: [UInt8](repeating: 0, count: 256 * 256 * 4)) == nil && LeituraDaSprite(rgba: []) == nil)
    }

    @Test func oRaioLigaAsPontasEFicaPertoDoCorpo() throws {
        let l = try #require(LeituraDaSprite(rgba: boneco()))
        let acesos = l.aceso(matiz: l.matiz).pontos
        var g = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let (pontas, _) = Raio.pontas(l, acesos: acesos, &g)
            let tracos = Raio.tracos(pontas, &g)
            #expect(pontas.count == 3 && tracos[0].first == pontas[0] && tracos[0].last == pontas[2] && tracos.count <= 2)
            #expect(tracos.joined().allSatisfy { $0.x > -0.3 && $0.x < 1.3 && $0.y > -0.3 && $0.y < 1.3 })
        }
    }

    // MARK: Estúdio

    @Test func oPedidoSoParteDoQueExiste() {
        #expect(PedidoDeSprite(texto: " asas ", partida: .atual, base: nil, temSprite: false).partida == .zero)
        #expect(PedidoDeSprite(texto: "x", partida: .rascunho, base: nil, temSprite: true).partida == .zero)
        let p = PedidoDeSprite(texto: "x", partida: .rascunho, base: "j1", referencias: ["1", "2", "3", "4"], temSprite: true)
        #expect(p.partida == .rascunho && p.base == "j1" && p.referencias.count == 3)
        #expect(PedidoDeSprite(texto: "x", partida: .atual, base: "j1", temSprite: true).base == nil)
    }

    @Test func aIdeiaEntraNoFimDoPedido() {
        #expect(EstudioDaSprite.juntar("sem asas", a: "", cor: "#fff") == "sem asas")
        #expect(EstudioDaSprite.juntar("sem asas", a: "elmo,  ", cor: "#fff") == "elmo, sem asas")
        #expect(EstudioDaSprite.juntar("na cor do agente", a: "elmo", cor: "#82a0ff") == "elmo, cores na cor do agente (#82a0ff)")
    }

    @Test func aGaleriaNaoRepeteNemMostraPoses() {
        let feito = { (id: String, tipo: String) in TrabalhoDeSprite(id: id, status: "done", kind: tipo) }
        let g = EstudioDaSprite.rascunhos(daConversa: [feito("a", "sprite"), feito("b", "sprite"), TrabalhoDeSprite(id: "c")], guardados: [feito("a", "sprite"), feito("p", "poses"), feito("z", "sprite")])
        #expect(g.map(\.id) == ["b", "a", "z"])
        let agora = Date(timeIntervalSince1970: 1000)
        #expect(TrabalhoDeSprite(id: "x").andamento(agora: agora).hasPrefix("na fila"))
        #expect(TrabalhoDeSprite(id: "x", started_at: 925, base: "j").andamento(agora: agora) == "o GPT está ajustando… 1:15")
    }

    @Test func oBustoEDeterministico() {
        let a = BustoGrego.celulas(semente: "auroraAurora", cor: "#82a0ff")
        #expect(a.count == 16 && a.allSatisfy { $0.count == 16 } && a == BustoGrego.celulas(semente: "auroraAurora", cor: "#82a0ff"))
        #expect(a != BustoGrego.celulas(semente: "dedaloDédalo", cor: "#82a0ff"))
        #expect(a[0][0] == nil && a[15][0] != nil)
    }
}
