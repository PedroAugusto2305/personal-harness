import CoreGraphics
import Testing

@testable import MetisNucleo

struct DotTests {
    @Test func osDezTemFormaECorProprias() {
        let dez = Array(Dot.conhecidos.values)
        #expect(dez.count == 10 && Set(dez.map(\.forma)).count == 10 && Set(dez.map { $0.cor ?? "tinta" }).count == 10)
    }

    @Test func agenteNovoTemSempreOMesmoDotEGuardaACorDele() {
        #expect(Dot.de(id: "atena", cor: "#123456") == Dot.de(id: "atena", cor: "#123456"))
        #expect(Dot.de(id: "atena", cor: "#123456").cor == "#123456")
        #expect(Dot.de(id: "atena", cor: "#82a0ff").cor != "#82a0ff")
    }

    /// O editor mostra o dot antes de criar: o nome tem de dar o id que o núcleo daria (`slugify`).
    @Test func oNomeNoEditorDaODotDoIdFinal() {
        for (nome, id) in [("Dédalo", "dedalo"), ("Gerente de Projetos", "gerente-de-projetos"), ("  Platão ", "platao")] {
            #expect(Dot.de(id: NovoWorkspace.pasta(nome), cor: nil) == Dot.conhecidos[id])
        }
    }

    @Test(arguments: Dot.Forma.allCases) func aFormaCabeNoQuadroEARostoFicaDentro(_ forma: Dot.Forma) {
        let c = forma.contorno
        #expect(abs(c.caixa.midX) < 0.01 && abs(c.caixa.midY) < 0.01 && max(c.caixa.width, c.caixa.height) <= 2.09)
        for estado in ["idle", "working", "waiting", "done", "error", "sleeping"] {
            let olhar = Dot.olhar(estado, semente: 2), d = Dot(forma: forma, porque: "").desvio(olhar)
            for o in Dot.olhos(estado, olhar: olhar) {
                let b = o.caminho.boundingBoxOfPath.offsetBy(dx: c.rosto.x + d.x + o.centro.x, dy: c.rosto.y + d.y + o.centro.y)
                for canto in [CGPoint(x: b.minX, y: b.midY), CGPoint(x: b.maxX, y: b.midY), CGPoint(x: b.midX, y: b.minY), CGPoint(x: b.midX, y: b.maxY)] {
                    #expect(c.caminho.contains(canto), "\(forma) \(estado) \(canto)")
                }
            }
        }
        for lado in [-1.0, 1.0] {  // seguindo o mouse até o canto
            let d = Dot(forma: forma, porque: "").desvio(CGPoint(x: lado, y: 0))
            for o in Dot.olhos("waiting", olhar: .zero) {
                let b = o.caminho.boundingBoxOfPath
                #expect(c.caminho.contains(CGPoint(x: c.rosto.x + d.x + o.centro.x + (lado > 0 ? b.maxX : b.minX), y: c.rosto.y)), "\(forma) \(lado)")
            }
        }
        aFisicaAceita(c.casca, "\(forma)")
    }

    /// Convexo, no sentido anti-horário e com 12 pontos no máximo.
    private func aFisicaAceita(_ p: [CGPoint], _ nome: String) {
        #expect(p.count >= 6 && p.count <= 12)
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count], d = p[(i + 2) % p.count]
            #expect((b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x) > -1e-6, "\(nome)")
        }
    }

    /// Um corpo baixo e largo, apoiado no chão da imagem, como sai do GPT.
    @Test func aPeluciaTemOTamanhoDosDesenhados() throws {
        let n = 96
        var alfa = [UInt8](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n where pow((Double(x) - 47.5) / 40, 2) + pow((Double(y) - 65) / 30, 2) <= 1 { alfa[y * n + x] = 255 } }
        let m = try #require(MoldeDaPelucia(alfa: alfa, lado: n))
        #expect(abs(m.caixa.midX) < 0.01 && abs(m.caixa.midY) < 0.01 && m.caixa.width > m.caixa.height)
        // A mesma área de um círculo de raio 0,88 (ou o maior lado no limite de 2,08), como os desenhados.
        let area = Double.pi / 4 * m.caixa.width * m.caixa.height
        #expect(abs(area - .pi * 0.88 * 0.88) < 0.12 || abs(m.caixa.width - 2.08) < 0.01)
        // O corpo encosta no fundo do quadro da imagem, e a folga fica em cima.
        #expect(m.caixa.minY - m.quadro.minY < 0.06 && m.quadro.maxY - m.caixa.maxY > 0.5)
        aFisicaAceita(m.casca, "pelúcia")
        #expect(MoldeDaPelucia(alfa: [UInt8](repeating: 0, count: n * n), lado: n) == nil && MoldeDaPelucia(alfa: [1], lado: 3) == nil)
    }

    @Test func cadaVisualTemAPropriaImagem() throws {
        let nucleo = Nucleo(runtime: Runtime(url: "http://127.0.0.1:1", token: "t"))
        var a = Agente(id: "hermes", name: "Hermes", sprite: true)
        #expect(a.tem(.arte) && !a.tem(.dots) && nucleo.sprite(agente: a, estado: "done", visual: .dots) == nil)
        (a.dot, a.dot_poses, a.poses) = (true, ["done"], [])
        #expect(nucleo.sprite(agente: a, estado: "done", visual: .dots)?.absoluteString.contains("/pose/done?") == true)
        let parado = try #require(nucleo.sprite(agente: a, estado: "error", visual: .dots))
        #expect(parado.path.hasSuffix("/sprite") && parado.query?.contains("look=dots") == true)
        #expect(nucleo.sprite(agente: a, estado: "done")?.query?.contains("look") == false)
    }
}
