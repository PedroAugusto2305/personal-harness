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
        // a física exige convexo e anti-horário
        let p = c.casca
        #expect(p.count >= 6 && p.count <= 12)
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count], d = p[(i + 2) % p.count]
            #expect((b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x) > -1e-6, "\(forma)")
        }
    }
}
