import CoreGraphics
import Foundation
import Testing
@testable import MetisNucleo

// F2: o navegador embutido do lado sem tela (o WebKit fica no app).

@Suite struct EnderecoTests {
    @Test func normalizaComoATelaReact() {
        #expect(Endereco.normalizar("") == "about:blank")
        #expect(Endereco.normalizar("localhost:3000") == "http://localhost:3000")
        #expect(Endereco.normalizar(":5173/app") == "http://localhost:5173/app")
        #expect(Endereco.normalizar("127.0.0.1:8000") == "http://127.0.0.1:8000")
        #expect(Endereco.normalizar("meu-mac.local") == "http://meu-mac.local")
        #expect(Endereco.normalizar("github.com/anthropics") == "https://github.com/anthropics")
        #expect(Endereco.normalizar("https://x.dev/a?b=1") == "https://x.dev/a?b=1")
        #expect(Endereco.normalizar("about:blank") == "about:blank")
        #expect(Endereco.normalizar("como fazer pão") == "https://www.google.com/search?q=como%20fazer%20p%C3%A3o")
    }

    @Test func soHttpHttpsEBranco() {
        #expect(Endereco.aceito("https://a.b") && Endereco.aceito("http://a") && Endereco.aceito("about:blank"))
        #expect(!Endereco.aceito("file:///etc/passwd") && !Endereco.aceito("javascript:alert(1)"))
    }
}

@Suite struct AparelhoTests {
    @Test func telaInteiraOcupaOPainel() {
        let r = Aparelho.com("").encaixe(em: CGSize(width: 700, height: 500))
        #expect(r.tamanho == CGSize(width: 700, height: 500) && r.zoom == 1)
    }

    @Test func aparelhoQueNaoCabeEncolheComOZoom() {
        // 393 × 852 num painel de 600 × 426: cabe pela metade da altura.
        let r = Aparelho.com("iphone").encaixe(em: CGSize(width: 600, height: 426))
        #expect(r.zoom == 0.5 && r.tamanho == CGSize(width: 197, height: 426))
        // A página acha que a tela tem a largura do aparelho: a largura dividida pelo zoom.
        #expect(abs(r.tamanho.width / r.zoom - 393) < 2)
    }

    @Test func aparelhoQueCabeFicaNoTamanhoDele() {
        let r = Aparelho.com("iphone-se").encaixe(em: CGSize(width: 1200, height: 900))
        #expect(r.zoom == 1 && r.tamanho == CGSize(width: 375, height: 667))
        #expect(Aparelho.com("android").userAgent?.contains("Android") == true)
        #expect(Aparelho.com("inexistente").id == "")
    }
}

@Suite struct DesignTests {
    @Test func descreveOElementoComoABarraDeEntrada() throws {
        let json = #"""
        {"url": "http://localhost:5173/kanban", "title": "MÊTIS", "selector": "div.card > button", "element": "button.btn",
         "text": "Salvar", "html": "<button class=\"btn\">Salvar</button>", "styles": ["color: red", "padding: 4px"],
         "size": "80 × 28", "position": "10, 20",
         "source": {"file": "/repo/app/src/Kanban.tsx", "line": 42, "components": ["Botao", "Cartao"]}}
        """#
        let escolha = try JSONDecoder().decode(EscolhaDeDesign.self, from: Data(json.utf8))
        let texto = escolha.descrever(raiz: "/repo")
        #expect(texto.hasPrefix("No navegador (localhost:5173/kanban), este elemento:"))
        #expect(texto.contains("- componente: Botao ‹ Cartao"))
        #expect(texto.contains("- arquivo: app/src/Kanban.tsx:42"))
        #expect(texto.contains("- seletor: div.card > button"))
        #expect(texto.contains("- texto: \"Salvar\""))
        #expect(texto.contains("- tamanho: 80 × 28 em (10, 20)"))
        #expect(texto.contains("- estilo: color: red; padding: 4px"))
        #expect(texto.contains("```html\n<button class=\"btn\">Salvar</button>\n```"))
        #expect(texto.hasSuffix("O que mudar: "))
    }

    @Test func linhaAproximadaESemArquivo() throws {
        let json = #"{"url": "https://a.b", "title": "", "selector": "p", "element": "p", "text": "", "html": "<p></p>", "styles": [], "size": "1 × 1", "position": "0, 0", "source": {"file": "/x/y.tsx", "line": "12", "components": [], "approx": true}}"#
        let escolha = try JSONDecoder().decode(EscolhaDeDesign.self, from: Data(json.utf8))
        #expect(escolha.descrever(raiz: nil).contains("- arquivo: /x/y.tsx (perto da linha 12)"))
        let semArquivo = #"{"url": "https://a.b", "title": "", "selector": "p", "element": "p", "text": "", "html": "", "styles": [], "size": "", "position": "", "source": {"file": null, "line": null, "components": []}}"#
        let outra = try JSONDecoder().decode(EscolhaDeDesign.self, from: Data(semArquivo.utf8))
        #expect(!outra.descrever(raiz: nil).contains("arquivo"))
    }
}

@Suite struct DownloadECofreTests {
    @Test func naoSobrescreveOQueJaEstaNaPasta() {
        let pasta = URL(fileURLWithPath: "/Users/p/Downloads")
        let existentes: Set<String> = ["/Users/p/Downloads/relatorio.pdf", "/Users/p/Downloads/relatorio (1).pdf"]
        let destino = Downloads.destino(sugerido: "relatorio.pdf", url: nil, pasta: pasta) { existentes.contains($0.path) }
        #expect(destino.path == "/Users/p/Downloads/relatorio (2).pdf")
        #expect(Downloads.destino(sugerido: "", url: URL(string: "https://x.com/a/planilha.csv"), pasta: pasta) { _ in false }.lastPathComponent == "planilha.csv")
        #expect(Downloads.destino(sugerido: nil, url: URL(string: "https://x.com/"), pasta: pasta) { _ in false }.lastPathComponent == "download")
        #expect(Downloads.destino(sugerido: "../../etc/x", url: nil, pasta: pasta) { _ in false }.deletingLastPathComponent().path == pasta.path)
    }

    @Test func identificadorDoPerfilViraOUUIDDoCofre() {
        let uuid = Cofre.uuid("0123456789abcdef0123456789ABCDEF")
        #expect(uuid?.uuidString == "01234567-89AB-CDEF-0123-456789ABCDEF")
        #expect(Cofre.uuid(nil) == nil && Cofre.uuid("curto") == nil && Cofre.uuid(String(repeating: "z", count: 32)) == nil)
    }

    @Test func raizDaWorktreeEhAPastaComGit() {
        let existe: (String) -> Bool = { $0 == "/w/projeto/.git" }
        #expect(Worktree.raiz(de: "/w/projeto/app/src", existe: existe) == "/w/projeto")
        #expect(Worktree.raiz(de: "/w/projeto/", existe: existe) == "/w/projeto")
        #expect(Worktree.raiz(de: "/fora/pasta", existe: existe) == "/fora/pasta")
        #expect(Worktree.raiz(de: nil, existe: existe) == "")
    }
}

@Suite struct ComandoTests {
    @Test func leOComandoDoAgenteDoEvento() throws {
        let json = #"{"type": "browser.command", "id": "ab12", "session": "s1", "who": "Claude", "cwd": "/w/p", "action": "clicar", "args": {"ref": "e3", "duplo": false, "n": 2}}"#
        guard case .navegadorComando(let c) = Evento.ler(Data(json.utf8)) else {
            Issue.record("não leu o browser.command")
            return
        }
        #expect(c.id == "ab12" && c.action == "clicar" && c.cwd == "/w/p")
        #expect(c.args["ref"]?.texto == "e3" && c.args["duplo"]?.verdadeiro == false && c.args["n"]?.numero == 2)
        #expect(JSONValor.objeto(c.args).json == #"{"duplo":false,"n":2,"ref":"e3"}"#)
    }

    @Test func outrosEventosDoNavegador() {
        #expect(Evento.ler(Data(#"{"type": "open-web", "url": "https://a.b", "cwd": "/w"}"#.utf8)) == .abrirWeb(url: "https://a.b", cwd: "/w"))
        #expect(Evento.ler(Data(#"{"type": "navegador.perfis"}"#.utf8)) == .navegadorPerfis)
    }

    @Test func aRespostaDaPaginaVoltaComoJSON() {
        let lida = JSONValor.ler(#"{"ok": true, "v": {"achou": true, "itens": [1, "a", null]}}"#)
        #expect(lida?["ok"]?.verdadeiro == true && lida?["v"]?["achou"]?.verdadeiro == true)
        #expect(JSONValor.ler(#"{"pendente": "p7"}"#)?["pendente"]?.texto == "p7")
        #expect(JSONValor.numero(3).comoTexto == "3" && JSONValor.texto("feito").comoTexto == "feito")
        #expect(JSONValor.ler("não é json") == nil)
    }

    @Test func regraDeQuemAtende() {
        #expect(RegraDoNavegador.nativaAtende(DonoDoNavegador(dono: "nativa", ajuste: "nativa", nativa_aberta: true)))
        #expect(!RegraDoNavegador.nativaAtende(DonoDoNavegador(dono: "atual", ajuste: "nativa", nativa_aberta: false)))
        #expect(!RegraDoNavegador.nativaAtende(nil))
    }
}
