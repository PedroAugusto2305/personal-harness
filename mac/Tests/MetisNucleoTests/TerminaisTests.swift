import Foundation
import Testing
@testable import MetisNucleo

/// F2: a divisão da tela em árvore (porta do `layout.ts`), o lugar de uma pasta, o endereço do PTY
/// com o app e o controle que o núcleo manda no WebSocket.
@Suite struct DivisaoTests {
    private func abas(_ d: Divisao) -> [String?] { Divisao.folhas(d.raiz).map(\.aba) }

    @Test func dividirPoeANovaFolhaNoLadoPedido() {
        let d = Divisao.uma("a")
        let (raiz, criada) = Divisao.dividir(d.raiz, folha: d.foco, lado: .direita, aba: "b")
        guard case .divisao(_, let sentido, let razao, let a, let b) = raiz else { Issue.record("não dividiu"); return }
        #expect(sentido == .row && razao == 0.5)
        #expect(a.id == d.foco && b.id == criada)
        let (cima, _) = Divisao.dividir(d.raiz, folha: d.foco, lado: .cima, aba: "b")
        guard case .divisao(_, .col, _, let primeira, _) = cima else { Issue.record("não dividiu em coluna"); return }
        #expect(Divisao.aba(primeira, folha: primeira.id) == "b")
    }

    @Test func umaAbaApareceNumLugarSo() {
        var d = Divisao.uma("a")
        let (raiz, criada) = Divisao.dividir(d.raiz, folha: d.foco, lado: .direita, aba: "b")
        d = Divisao(raiz: raiz, foco: criada)
        // Pôr "a" na folha de "b": as duas trocam.
        let trocada = Divisao.porAba(d.raiz, folha: criada, "a")
        #expect(Divisao.folhas(trocada).map(\.aba) == ["b", "a"])
        // Dividir com uma aba que já está à vista: a folha antiga fica vazia.
        let (outra, _) = Divisao.dividir(d.raiz, folha: criada, lado: .baixo, aba: "a")
        #expect(Divisao.folhas(outra).map(\.aba) == [nil, "b", "a"])
    }

    @Test func tirarAFolhaDeixaAIrmaNoLugar() {
        let d = Divisao.uma("a")
        let (raiz, criada) = Divisao.dividir(d.raiz, folha: d.foco, lado: .direita, aba: "b")
        let sem = Divisao.tirar(raiz, folha: criada)
        #expect(sem == .folha(id: d.foco, aba: "a"))
        #expect(Divisao.tirar(d.raiz, folha: d.foco) == nil)
    }

    @Test func podarTiraAbaFechadaEUsaAReserva() {
        let d = Divisao.uma("a")
        let (raiz, criada) = Divisao.dividir(d.raiz, folha: d.foco, lado: .direita, aba: "b")
        let dividida = Divisao(raiz: raiz, foco: criada)
        let semB = Divisao.podar(dividida, existe: { $0 != "b" }, reserva: { _ in nil })
        #expect(semB.raiz == .folha(id: d.foco, aba: "a"))
        #expect(semB.foco == d.foco)  // o foco estava na folha que saiu
        let semNada = Divisao.podar(Divisao.uma("x"), existe: { _ in false }, reserva: { _ in "c" })
        #expect(abas(semNada) == ["c"])
        let igual = Divisao.podar(dividida, existe: { _ in true }, reserva: { _ in nil })
        #expect(igual == dividida)
    }

    @Test func razaoFicaEntreOsLimites() {
        let d = Divisao.uma("a")
        let (raiz, _) = Divisao.dividir(d.raiz, folha: d.foco, lado: .direita, aba: "b")
        let pequena = Divisao.mudarRazao(raiz, divisao: raiz.id, para: 0.01)
        guard case .divisao(_, _, let r, _, _) = pequena else { return }
        #expect(r == Divisao.razaoMinima)
    }

    @Test func medirEVizinho() {
        // [a | (b / c)]
        let d = Divisao.uma("a")
        let (r1, fb) = Divisao.dividir(d.raiz, folha: d.foco, lado: .direita, aba: "b")
        let (r2, fc) = Divisao.dividir(r1, folha: fb, lado: .baixo, aba: "c")
        let (caixas, divisorias) = Divisao.medir(r2)
        #expect(caixas[d.foco] == CaixaDoPainel(x: 0, y: 0, w: 0.5, h: 1))
        #expect(caixas[fc] == CaixaDoPainel(x: 0.5, y: 0.5, w: 0.5, h: 0.5))
        #expect(divisorias.count == 2)
        #expect(Divisao.vizinho(r2, de: d.foco, lado: .direita) == fb)
        #expect(Divisao.vizinho(r2, de: fc, lado: .cima) == fb)
        #expect(Divisao.vizinho(r2, de: fc, lado: .esquerda) == d.foco)
        #expect(Divisao.vizinho(r2, de: d.foco, lado: .esquerda) == nil)
    }

    @Test("não divide um painel que ficaria pequeno demais para usar")
    func cabeMaisUmPainel() {
        let d = Divisao.uma("a", id: "f0")
        let cabe = { (r: NoDePainel, f: String, l: Lado, w: Double, h: Double) in Divisao.cabe(r, folha: f, lado: l, largura: w, altura: h) }
        #expect(cabe(d.raiz, "f0", .direita, 460, 300))
        #expect(!cabe(d.raiz, "f0", .direita, 459, 300))
        #expect(!cabe(d.raiz, "f0", .baixo, 520, 399))
        #expect(cabe(d.raiz, "f0", .cima, 100, 400))
        // Metade da tela: só cabe mais um ao lado se a tela tiver o dobro.
        let (raiz, criada) = Divisao.dividir(d.raiz, folha: "f0", lado: .direita, aba: "b")
        #expect(!cabe(raiz, criada, .direita, 919, 800))
        #expect(cabe(raiz, criada, .direita, 920, 800))
        #expect(cabe(raiz, criada, .baixo, 1000, 800))
        // Antes de a tela dizer o tamanho, e numa folha que não existe, não atrapalha.
        #expect(cabe(d.raiz, "f0", .direita, 0, 0))
        #expect(cabe(d.raiz, "nada", .direita, 100, 100))
    }

    @Test func zonaDeSoltar() {
        #expect(Divisao.zonaDeSoltar(largura: 100, altura: 100, x: 5, y: 50) == .esquerda)
        #expect(Divisao.zonaDeSoltar(largura: 100, altura: 100, x: 50, y: 95) == .baixo)
        #expect(Divisao.zonaDeSoltar(largura: 100, altura: 100, x: 50, y: 50) == nil)
    }

    /// O JSON é o da tela React (`harness.layouts`): uma divisão guardada lá serve aqui.
    @Test func lerOJsonDaTelaReact() throws {
        let json = #"{"root":{"t":"split","id":"s1","dir":"row","ratio":0.95,"a":{"t":"leaf","id":"l1","tab":"abc"},"b":{"t":"leaf","id":"l2","tab":null}},"focus":"sumiu"}"#
        let d = try JSONDecoder().decode(Divisao.self, from: Data(json.utf8))
        guard case .divisao(let id, .row, let razao, _, _) = d.raiz else { Issue.record("não leu"); return }
        #expect(id == "s1" && razao == Divisao.razaoMaxima)
        #expect(d.foco == "l1")  // foco que não existe volta à primeira folha
        let de = try JSONDecoder().decode(Divisao.self, from: try JSONEncoder().encode(d))
        #expect(de == d)
    }
}

@Suite struct TerminaisTests {
    @Test func lugarEhAWorktreeMaisFunda() {
        let projeto = Projeto(id: "p", name: "MÊTIS", path: "/r/metis")
        let principal = Worktree(path: "/r/metis", branch: "main", main: true)
        let dentro = Worktree(path: "/r/metis/worktrees/x", branch: "x")
        let mapa = ["p": [principal, dentro]]
        #expect(Lugar.de("/r/metis/core", projetos: [projeto], worktrees: mapa)?.worktree.path == "/r/metis")
        #expect(Lugar.de("/r/metis/worktrees/x/mac", projetos: [projeto], worktrees: mapa)?.worktree.path == "/r/metis/worktrees/x")
        #expect(Lugar.de("/r/metis-outro", projetos: [projeto], worktrees: mapa) == nil)
    }

    @Test func recentesSemRepetir() {
        #expect(Recentes.tocar(["a", "b", "c"], "c") == ["c", "a", "b"])
        #expect(Recentes.tocar(["a"], "a") == ["a"])
        #expect(Recentes.tocar(Array(repeating: "x", count: 1) + (0..<50).map(String.init), "novo").count == 40)
    }

    @Test func enderecoDoPTYDizOAppEOTomar() {
        let r = Runtime(url: "http://127.0.0.1:47830", token: "t0k")
        #expect(r.enderecoPTY(sessao: "abc")?.absoluteString == "ws://127.0.0.1:47830/sessions/abc/pty?token=t0k")
        #expect(r.enderecoPTY(sessao: "abc", cliente: "nativa", tomar: true)?.absoluteString
            == "ws://127.0.0.1:47830/sessions/abc/pty?token=t0k&cliente=nativa&tomar=1")
    }

    @Test func controleDoNucleo() {
        #expect(ConexaoPTY.controle(#"{"type":"exit","code":0}"#)?.codigo == 0)
        #expect(ConexaoPTY.controle(#"{"type":"ocupada","dono":"janela"}"#)?.dono == "janela")
        #expect(ConexaoPTY.controle(#"{"type":"levada","para":"janela"}"#)?.dono == "janela")
        #expect(ConexaoPTY.controle("isto não") == nil)
    }

    @Test func eventoDoDono() {
        #expect(Evento.ler(Data(#"{"type":"session.dono","id":"s1","dono":"nativa"}"#.utf8)) == .sessaoDono(id: "s1", dono: "nativa"))
        #expect(Evento.ler(Data(#"{"type":"session.dono","id":"s1","dono":null}"#.utf8)) == .sessaoDono(id: "s1", dono: nil))
    }

    @Test func temaDoTerminalCompletaOANSI() {
        let tema = TemaDoTerminal(nome: "X", cores: ["red": "#ff0000", "brightWhite": "#eeeeee"])
        let base = (0..<16).map { String(format: "#%06x", $0) }
        let ansi = tema.ansi(base: base)
        #expect(ansi[1] == "#ff0000" && ansi[15] == "#eeeeee" && ansi[0] == base[0])
    }

    @Test func haQuantoTempo() {
        let agora = Date(timeIntervalSince1970: 1_000_000)
        #expect(Formato.ha(1_000_000 - 30, agora: agora) == "agora")
        #expect(Formato.ha(1_000_000 - 5 * 60, agora: agora) == "há 5 min")
        #expect(Formato.ha(1_000_000 - 3 * 3600, agora: agora) == "há 3 h")
        #expect(Formato.ha(1_000_000 - 30 * 3600, agora: agora) == "ontem")
    }
}
