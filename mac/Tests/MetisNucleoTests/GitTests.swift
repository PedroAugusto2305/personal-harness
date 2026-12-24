import Foundation
@testable import MetisNucleo
import Testing

@Suite struct DiffTests {
    private let cru = """
    diff --git a/a.txt b/a.txt
    index 1..2 100644
    --- a/a.txt
    +++ b/a.txt
    @@ -1,3 +1,4 @@ func abrir()
     um
    -dois
    +DOIS
    +dois e meio
     tres
    @@ -10 +11 @@
    -dez
    +DEZ
    \\ No newline at end of file
    """

    @Test func linhasComNumeroETrecho() {
        let d = Diff.ler(cru)
        #expect(d.mais == 3 && d.menos == 2 && !d.binario)
        #expect(d.linhas.map(\.tipo) == [.trecho, .contexto, .menos, .mais, .mais, .contexto, .trecho, .menos, .mais, .aviso])
        #expect(d.linhas[0].texto == "func abrir()" && d.linhas[2].antes == 2 && d.linhas[2].depois == nil)
        #expect(d.linhas[4].depois == 3 && d.linhas[5].antes == 3 && d.linhas[5].depois == 4)
        #expect(d.linhas[8].chave == ChaveDaLinha(trecho: 1, posicao: 1) && d.linhas[8].depois == 11)
        #expect(Diff.ler("Binary files a/x.png and b/x.png differ").binario)
        #expect(Diff.ler("").linhas.isEmpty)
    }

    /// Para o Swift "\r\n" é uma letra só: cortar por caractere juntaria o arquivo inteiro numa linha.
    @Test func arquivoComCRLF() {
        let d = Diff.ler("--- a/a\n+++ b/a\n@@ -1,2 +1,2 @@\n um\r\n-dois\r\n+DOIS\r\n")
        #expect(d.linhas.count == 4 && d.linhas[3].texto == "DOIS\r" && d.mais == 1 && d.menos == 1)
        #expect(Patch("--- a/a\n+++ b/a\n@@ -1,2 +1,2 @@\n um\r\n-dois\r\n+DOIS\r\n").trechos[0].linhas == [" um\r", "-dois\r", "+DOIS\r"])
    }

    @Test func nadaEscolhidoNaoFazPatch() {
        #expect(Patch(cru).montar(aoContrario: false) { _ in false } == nil)
        #expect(Patch(cru).trechos.count == 2)
    }

    @Test func aNotaFicaNaLinhaDela() {
        let d = Diff.ler(cru)
        let nova = NotaDeRevisao(arquivo: "a.txt", linha: 2, antes: false, codigo: "  DOIS ", texto: "por quê?")
        let velha = NotaDeRevisao(arquivo: "a.txt", linha: 2, antes: true, codigo: "", texto: "volte")
        #expect(d.linhas.filter(nova.fica).map(\.texto) == ["DOIS"] && d.linhas.filter(velha.fica).map(\.texto) == ["dois"])
        #expect(NotaDeRevisao.pedido([nova, velha], branch: "main") == "Notas da revisão do diff (main):\n- a.txt:2: por quê?\n  linha: DOIS\n- a.txt:2: volte\nAjuste o código conforme cada nota e me diga o que mudou.")
    }
}

/// O patch montado aqui, aplicado pelo git de verdade como o núcleo faz (`git apply --recount`).
@Suite struct PatchNoGitTests {
    private final class Repo {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("metis-patch-\(UUID().uuidString)")
        init(_ texto: String?) throws {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            try git("init", "-q")
            try git("config", "core.autocrlf", "false")
            if let texto { try gravar(texto); try git("add", "a.txt") }
            try git("-c", "user.name=t", "-c", "user.email=t@exemplo", "commit", "-qm", "um", "--allow-empty")
        }
        deinit { try? FileManager.default.removeItem(at: pasta) }
        var arquivo: URL { pasta.appendingPathComponent("a.txt") }
        func gravar(_ t: String) throws { try Data(t.utf8).write(to: arquivo) }
        func ler() throws -> String { String(decoding: try Data(contentsOf: arquivo), as: UTF8.self) }
        @discardableResult func git(_ args: String..., entrada: String? = nil) throws -> String {
            let p = Process(), saida = Pipe(), dentro = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", pasta.path] + args
            p.standardOutput = saida
            p.standardInput = dentro
            try p.run()
            if let entrada { dentro.fileHandleForWriting.write(Data(entrada.utf8)) }
            try dentro.fileHandleForWriting.close()
            let dados = saida.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
            return String(decoding: dados, as: UTF8.self)
        }
        /// Marca, desmarca ou descarta as linhas que têm um destes textos.
        func aplicar(_ diff: String, linhas: [String], noIndice: Bool, aoContrario: Bool) throws {
            let escolhidas = Set(Diff.ler(diff).linhas.filter { $0.mudou && linhas.contains($0.texto.trimmingCharacters(in: .whitespacesAndNewlines)) }.map(\.chave))
            let patch = try #require(Patch(diff).montar(aoContrario: aoContrario) { escolhidas.contains($0) })
            try git(["apply", "--recount", "--whitespace=nowarn"] + (noIndice ? ["--cached"] : []) + (aoContrario ? ["--reverse"] : []) + ["-"], entrada: patch)
        }
        private func git(_ args: [String], entrada: String) throws {
            let p = Process(), dentro = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", pasta.path] + args
            p.standardInput = dentro
            try p.run()
            dentro.fileHandleForWriting.write(Data(entrada.utf8))
            try dentro.fileHandleForWriting.close()
            p.waitUntilExit()
            if p.terminationStatus != 0 { throw CocoaError(.executableLoad) }
        }
        var noIndice: String { get throws { try git("show", ":a.txt") } }
    }

    @Test(arguments: ["\n", "\r\n"]) func marcaDesmarcaEDescartaPorLinha(_ fim: String) throws {
        func t(_ l: String...) -> String { l.map { $0 + fim }.joined() }
        let r = try Repo(t("um", "dois", "tres", "quatro"))
        try r.gravar(t("um", "DOIS", "novo", "tres", "QUATRO"))
        // Marca só "novo": o resto da mudança fica de fora do índice.
        try r.aplicar(try r.git("diff"), linhas: ["novo"], noIndice: true, aoContrario: false)
        #expect(try r.noIndice == t("um", "dois", "novo", "tres", "quatro"))
        try r.git("add", "a.txt")
        // Desmarca a troca do quatro.
        try r.aplicar(try r.git("diff", "--cached"), linhas: ["quatro", "QUATRO"], noIndice: true, aoContrario: true)
        #expect(try r.noIndice == t("um", "DOIS", "novo", "tres", "quatro"))
        // Descarta da pasta o que ficou sem marcar.
        try r.aplicar(try r.git("diff"), linhas: ["quatro", "QUATRO"], noIndice: false, aoContrario: true)
        #expect(try r.ler() == t("um", "DOIS", "novo", "tres", "quatro"))
    }

    @Test func parteDeUmArquivoNovoContinuaNoIndice() throws {
        let r = try Repo(nil)
        try r.gravar("um\ndois\ntres\n")
        try r.git("add", "a.txt")
        try r.aplicar(try r.git("diff", "--cached"), linhas: ["dois"], noIndice: true, aoContrario: true)
        #expect(try r.noIndice == "um\ntres\n")
    }

    @Test func semLinhaNoFim() throws {
        let r = try Repo("um\ndois")
        try r.gravar("um\nDOIS")
        try r.aplicar(try r.git("diff"), linhas: ["dois", "DOIS"], noIndice: true, aoContrario: false)
        #expect(try r.noIndice == "um\nDOIS")
    }
}

@Suite struct GitTests {
    private func arquivo(_ path: String, _ x: String = ".", _ y: String = ".", solto: Bool = false, conflito: Bool = false) -> ArquivoDoGit {
        ArquivoDoGit(path: path, x: x, y: y, staged: x != "." && !solto, unstaged: y != "." || solto, untracked: solto, conflict: conflito)
    }
    private func estado(upstream: String? = "origin/a", _ frente: Int = 0, _ atras: Int = 0, _ files: [ArquivoDoGit] = [], op: String? = nil) -> EstadoDoGit {
        EstadoDoGit(branch: "a", upstream: upstream, ahead: frente, behind: atras, files: files, operacao: op)
    }

    @Test func oBotaoDoBranchMudaComOEstado() {
        #expect(estado(upstream: nil).sincronia.rotulo == "Publicar branch")
        #expect(estado(2, 1).sincronia.rotulo == "Sincronizar ↓1 ↑2" && estado(2).sincronia.rotulo == "Subir ↑2" && estado(0, 3).sincronia.rotulo == "Puxar ↓3")
        #expect(estado().sincronia.parado && !estado(1).sincronia.parado)
    }

    @Test func separaMarcadosSoltosEConflitos() {
        let e = estado(0, 0, [arquivo("src/a.swift", "M", "M"), arquivo("b", solto: true), arquivo("c", "U", "U", conflito: true)], op: "rebase")
        #expect(e.marcados.map(\.path) == ["src/a.swift"] && e.soltos.map(\.path) == ["src/a.swift", "b"] && e.conflitos.map(\.path) == ["c"])
        #expect(e.files[0].nome == "a.swift" && e.files[0].pasta == "src" && e.nomeDaOperacao == "Rebase")
        #expect(e.files[1].marca(marcado: false).letra == "U" && e.files[2].marca(marcado: true).letra == "!")
        #expect(e.pedidoDosConflitos.contains("git rebase --continue") && estado(op: "merge").pedidoDosConflitos.contains("git commit --no-edit"))
    }

    @Test func oErroDoNucleoVemPeloTexto() {
        #expect(ErroNucleo.motivo(Data(#"{"detail": "o pre-commit recusou"}"#.utf8)) == "o pre-commit recusou")
        #expect(ErroNucleo.motivo(Data(#"{"detail": {"mensagem": "mudou no disco", "hash": "x"}}"#.utf8)) == "mudou no disco")
        #expect(ErroNucleo.motivo(Data("fora do ar".utf8)) == "fora do ar")
        #expect(ErroNucleo.http(502, "").localizedDescription == "O núcleo respondeu 502.")
    }

    @Test func eventosDoPainel() {
        #expect(Evento.ler(Data(#"{"type": "ports", "ports": {"a": [3000, 5173], "b": []}}"#.utf8)) == .portas(["a": [3000, 5173], "b": []]))
        #expect(Evento.ler(Data(#"{"type": "codigo.grafo", "root": "/r", "status": "erro", "detalhe": "sem python"}"#.utf8)) == .grafoDoCodigo(raiz: "/r", erro: "sem python"))
        #expect(Evento.ler(Data(#"{"type": "codigo.grafo", "root": "/r", "status": "ok"}"#.utf8)) == .grafoDoCodigo(raiz: "/r", erro: nil))
    }
}

@Suite struct DocumentosTests {
    @Test func aAbaPeloQueElaMostra() throws {
        let a = Documento(.diff, raiz: "/r", caminho: "src/a.swift", modo: .staged)
        var b = a
        b.modo = .worktree
        #expect(a.id == b.id && a.titulo == "Δ a.swift" && a.completo == "/r/src/a.swift")
        b.modo = .ref
        b.ref = "main"
        #expect(a.id != b.id && b.titulo == "Δ a.swift · main")
        #expect(try JSONDecoder().decode(Documento.self, from: JSONEncoder().encode(b)) == b)
    }

    @Test func arquivoCitadoNaConversa() {
        #expect(Documento.arquivo("/r/w/src/a.md", worktree: "/r/w/").caminho == "src/a.md")
        let fora = Documento.arquivo("/tmp/x/print.png", worktree: "/r/w")
        #expect(fora.raiz == "/tmp/x" && fora.caminho == "print.png")
        #expect(Documento.arquivo("/r/w2/a", worktree: "/r/w").raiz == "/r/w2")
    }

    @Test func aArvoreTemPastasAntesENumerosNaOrdem() {
        let nos = NoDeArquivo.arvore(["b.txt", "src/z.swift", "src/a10.swift", "src/a2.swift", "docs/x/y.md"])
        #expect(nos.map(\.nome) == ["docs", "src", "b.txt"])
        #expect(nos[1].filhos?.map(\.nome) == ["a2.swift", "a10.swift", "z.swift"] && nos[1].filhos?[0].caminho == "src/a2.swift")
        #expect(NoDeArquivo.aVista(nos, abertas: ["docs"]).map(\.no.caminho) == ["docs", "docs/x", "src", "b.txt"])
        #expect(NoDeArquivo.aVista(nos, abertas: ["docs", "docs/x"]).map(\.nivel) == [0, 1, 2, 0, 0])
    }

    @Test func aBuscaPoeONomeAntesDoCaminho() {
        let caminhos = ["docs/kanban/leia.md", "src/Kanban.swift", "src/Ação.swift"]
        #expect(NoDeArquivo.filtrar(caminhos, "kan") == ["src/Kanban.swift", "docs/kanban/leia.md"])
        #expect(NoDeArquivo.filtrar(caminhos, "acao src") == ["src/Ação.swift"] && NoDeArquivo.filtrar(caminhos, " ").isEmpty)
    }

    @Test func tabelaComAspasEPontoEVirgula() {
        #expect(Tabela.ler("a;b\n\"x;1\";\"diz \"\"oi\"\"\"\r\n;2\n", tsv: false) == [["a", "b"], ["x;1", "diz \"oi\""], ["", "2"]])
        #expect(Tabela.ler("a\tb,c", tsv: true) == [["a", "b,c"]] && Tabela.ler("", tsv: false).isEmpty)
        #expect(TipoDeArquivo.de("a/B.PNG") == .imagem && TipoDeArquivo.de("x.csv").temPrevia && !TipoDeArquivo.de("Makefile").temPrevia)
    }
}

@Suite struct EditorTests {
    @Test func asDuasVersoesLadoALado() {
        let a = (1...12).map { "l\($0)" }.joined(separator: "\n")
        let b = a.replacingOccurrences(of: "l2\n", with: "dois\n").replacingOccurrences(of: "l12", with: "l12\nfim")
        let d = Diff.entre(a, b, contexto: 1)
        #expect(d.mais == 2 && d.menos == 1)
        #expect(d.linhas.map(\.tipo) == [.trecho, .contexto, .menos, .mais, .contexto, .trecho, .contexto, .mais])
        #expect(d.linhas[2].antes == 2 && d.linhas[3].depois == 2 && d.linhas.last?.depois == 13 && d.linhas.last?.trecho == 1)
        #expect(Diff.entre(a, a).linhas.isEmpty && Diff.entre("", "x").mais == 1)
    }

    @Test func oRecuoDoArquivo() {
        #expect(Recuo.de("a {\n  b\n    c\n}") == "  " && Recuo.de("def a():\n    b\n") == "    ")
        #expect(Recuo.de("a {\n\tb\n}") == "\t" && Recuo.de("nada\n") == "    ")
        // O asterisco do comentário não é recuo de um espaço.
        #expect(Recuo.de("/**\n * oi\n */\nfunc a() {\n    b\n}") == "    ")
        #expect(Recuo.novaLinha(depoisDe: "  if a {", passo: "  ") == "\n    " && Recuo.novaLinha(depoisDe: "\tb = 1", passo: "\t") == "\n\t")
        #expect(Recuo.mover("a\n\n  b", paraDentro: true, passo: "  ") == "  a\n\n    b")
        #expect(Recuo.mover("  a\n\tb\n c", paraDentro: false, passo: "  ") == "a\nb\nc")
    }

    @Test func asQuebrasDeLinhaVoltamComoEram() {
        let win = QuebraDeLinha(lendo: "a\r\nb\r\n")
        #expect(win.crlf && win.texto == "a\nb\n" && win.gravar("a\nx\nb\n") == "a\r\nx\r\nb\r\n")
        let misto = QuebraDeLinha(lendo: "a\r\nb\n")
        #expect(!misto.crlf && Array(misto.gravar(misto.texto).utf8) == Array("a\r\nb\n".utf8))
        #expect(!QuebraDeLinha(lendo: "a\nb").crlf)
    }

    @Test func oDocumentoNaoTiraOAgenteDaTela() {
        let doc = Documento(.diff, raiz: "/r", caminho: "a").id
        let so = Divisao.uma("agente", id: "f")
        #expect(Divisao.folhaParaDocumento(so) == "f")
        let (raiz, ao) = Divisao.dividir(so.raiz, folha: "f", lado: .direita, aba: doc)
        // Com o agente em foco, o documento novo entra onde já há um.
        #expect(Divisao.folhaParaDocumento(Divisao(raiz: raiz, foco: "f")) == ao)
        #expect(Divisao.folhaParaDocumento(Divisao(raiz: raiz, foco: ao)) == ao)
        let vazio = Divisao.dividir(raiz, folha: "f", lado: .baixo, aba: nil)
        #expect(Divisao.folhaParaDocumento(Divisao(raiz: vazio.raiz, foco: vazio.criada)) == vazio.criada)
    }
}
