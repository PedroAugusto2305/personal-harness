import Foundation
import Testing
@testable import MetisNucleo

@Suite struct ForcasTests {
    @Test func osLigadosSeAproximamEOsSoltosSeAfastam() {
        var s = SimulacaoDeForcas(posicoes: [(0, 0), (300, 0), (301, 0)], raios: [5, 5, 5], alvos: [(0, 0), (0, 0), (0, 0)], ligacoes: [.init(0, 1, distancia: 40, forca: 0.5)], repulsao: -80, centro: 0)
        for _ in 0..<290 { s.passo() }
        let d = { (a: Int, b: Int) in hypot(s.x[a] - s.x[b], s.y[a] - s.y[b]) }
        #expect(d(0, 1) > 35 && d(0, 1) < 90 && d(1, 2) > 20 && d(0, 2) > 20)
        #expect(!s.parou) // esfria sozinha, um passo depois
        for _ in 0..<20 { s.passo() }
        #expect(s.parou)
        s.aquecer(0.5)
        #expect(!s.parou)
    }

    @Test func oSeguradoNaoSaiDaMao() {
        var s = SimulacaoDeForcas(posicoes: [(0, 0), (10, 0)], raios: [5, 5], alvos: [(0, 0), (0, 0)], ligacoes: [], repulsao: -50, centro: 0.1)
        s.segurar(0, 200, 100)
        for _ in 0..<30 { s.passo() }
        #expect(s.x[0] == 200 && s.y[0] == 100 && !s.parou)
        s.largar()
        for _ in 0..<400 { s.passo() }
        #expect(s.parou && hypot(s.x[0], s.y[0]) < 60)
    }

    /// A aproximação de Barnes-Hut tem de dar quase o mesmo que somar todos contra todos.
    @Test func aRepulsaoBateComAContaInteira() {
        var g = SystemRandomNumberGenerator()
        let pontos = (0..<120).map { _ in (x: Double.random(in: -100...100, using: &g), y: Double.random(in: -100...100, using: &g)) }
        var s = SimulacaoDeForcas(posicoes: pontos, raios: pontos.map { _ in 0 }, alvos: pontos, ligacoes: [], repulsao: -30, centro: 0)
        s.passo()
        let calor = 1 - SimulacaoDeForcas.esfria
        var erro = 0.0, tamanho = 0.0
        for i in pontos.indices {
            var (fx, fy) = (0.0, 0.0)
            for j in pontos.indices where j != i {
                let dx = pontos[j].x - pontos[i].x, dy = pontos[j].y - pontos[i].y
                var d2 = dx * dx + dy * dy
                guard d2 < 260 * 260 else { continue }
                let forca = -30 * calor * (1 - d2 / (260 * 260))
                if d2 < 1 { d2 = d2.squareRoot() }
                fx += dx * forca / d2
                fy += dy * forca / d2
            }
            erro += hypot(s.x[i] - pontos[i].x - fx * 0.6, s.y[i] - pontos[i].y - fy * 0.6)
            tamanho += hypot(fx * 0.6, fy * 0.6)
        }
        #expect(erro / tamanho < 0.06)
    }

    @Test func empilhadosEVazioNaoQuebram() {
        var s = SimulacaoDeForcas(posicoes: [(1, 1), (1, 1), (1, 1)], raios: [4, 4, 4], alvos: [(0, 0), (0, 0), (0, 0)], ligacoes: [.init(0, 1, distancia: 10, forca: 1)], repulsao: -20, centro: 0.05)
        for _ in 0..<50 { s.passo() }
        #expect((s.x + s.y).allSatisfy(\.isFinite) && hypot(s.x[0] - s.x[1], s.y[0] - s.y[1]) > 4)
        var vazia = SimulacaoDeForcas(posicoes: [], raios: [], alvos: [], ligacoes: [], repulsao: -20, centro: 0)
        vazia.passo()
        #expect(vazia.x.isEmpty)
    }

    @Test func oGrafoDescartaLigacaoRuimESabeAVizinhanca() {
        let nos = [GrafoDoBrain.Nota(path: "a", title: "A", tipo: "projeto", projeto: "P", group: "trabalho", degree: 2), .init(path: "b", title: "B", tipo: "decisao", projeto: "P", group: "trabalho", degree: 9), .init(path: "c", title: "C", tipo: "conceito", projeto: "Q", group: "pessoal", degree: 1)]
        let g = GrafoInteiro(GrafoDoBrain(nodes: nos, edges: [[0, 1], [0, 2], [1, 1], [0, 9], [2]]))
        #expect(g.dados.edges == [[0, 1], [0, 2]] && g.entreProjetos([0, 2]) && !g.entreProjetos([0, 1]))
        #expect(g.emVolta("a").notas.map(\.path) == ["b", "c"] && g.emVolta("a", ate: 1).total == 2 && g.emVolta("x").total == 0)
        #expect(GrafoInteiro.categoria("moc") == "conhecimento" && GrafoInteiro.categoria("conceito") == "outras")
        let l = g.ligacoes(.init())
        #expect(l[1].distancia == l[0].distancia * 3 && l[1].forca < l[0].forca && g.alvos.count == 3)
        #expect(g.simulacao(.init()).x == g.simulacao(.init()).x) // o começo não muda entre aberturas
    }

    @Test func oMarkdownDasNotasTemCor() {
        let nota = "---\ntipo: decisao\n---\n# Título\n\n> [!tip] Veja [[RAG]] e `x`\n- [ ] **medir**\n```sql\nselect 1\n```\nfim"
        let p = RealceDeCodigo.pedacos(nota, lingua: "md")
        #expect(p.map(\.texto).joined() == nota) // nada some: o editor pinta por posição
        let de = { (t: RealceDeCodigo.Tipo) in p.filter { $0.tipo == t }.map(\.texto) }
        #expect(de(.palavra) == ["# Título"] && de(.tipo) == ["tipo"] && de(.funcao) == ["[[RAG]]"] && de(.numero) == ["**medir**"] && de(.texto) == ["`x`", "select 1"] && de(.marca) == ["> [!tip]", "- [ ] "])
        #expect(RealceDeCodigo.pedacos("a\n\n", lingua: "md").map(\.texto).joined() == "a\n\n")
    }

    @Test func aVarreduraDizOQueAchou() {
        #expect(VarreduraDoBrain(skipped: true).recado.hasPrefix("Já tem"))
        #expect(VarreduraDoBrain(new: 1, judged: 1, created: [3, 4]).recado == "1 registro novo, 2 sugestões novas.")
    }
}
