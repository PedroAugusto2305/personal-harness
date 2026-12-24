import Foundation
@testable import MetisNucleo
import Testing

/// As rotas do painel da worktree contra o núcleo isolado (`mac/scripts/ao-vivo.sh Git`), num repositório feito
/// aqui, com um remoto numa pasta ao lado. Nada sai do Mac.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct GitAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    private final class Repo {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("metis-git-\(UUID().uuidString.prefix(8))").resolvingSymlinksInPath()
        var raiz: String { base.appendingPathComponent("loja").path }

        init() throws {
            try FileManager.default.createDirectory(at: base.appendingPathComponent("loja"), withIntermediateDirectories: true)
            try git("init", "-q", "-b", "main")
            for (chave, valor) in ["user.name": "bancada", "user.email": "bancada@exemplo", "commit.gpgsign": "false", "core.hooksPath": ".hooks"] { try git("config", chave, valor) }
            try gravar("a.txt", (1...9).map { "linha \($0)" }.joined(separator: "\n") + "\n")
            try git("add", ".")
            try git("commit", "-qm", "inicial")
        }

        deinit { try? FileManager.default.removeItem(at: base) }

        func gravar(_ nome: String, _ texto: String) throws { try Data(texto.utf8).write(to: URL(fileURLWithPath: raiz).appendingPathComponent(nome)) }
        func ler(_ nome: String) throws -> String { String(decoding: try Data(contentsOf: URL(fileURLWithPath: raiz).appendingPathComponent(nome)), as: UTF8.self) }

        @discardableResult
        func git(_ args: String..., podeFalhar: Bool = false) throws -> String {
            let p = Process(), saida = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", raiz] + args
            p.standardOutput = saida
            p.standardError = Pipe()
            try p.run()
            let dados = saida.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            if !podeFalhar { #expect(p.terminationStatus == 0, "git \(args)") }
            return String(decoding: dados, as: UTF8.self)
        }
    }

    @Test func marcarPorLinhaCommitarESubir() async throws {
        let r = try Repo()
        try r.gravar("a.txt", try r.ler("a.txt").replacingOccurrences(of: "linha 2\n", with: "linha dois\n").replacingOccurrences(of: "linha 3\n", with: "linha três\n"))
        try r.gravar("novo.txt", "oi\n")
        var estado = try await nucleo.git(r.raiz)
        #expect(estado.branch == "main" && estado.soltos.count == 2 && estado.marcados.isEmpty && estado.ultimo_commit?.assunto == "inicial")
        #expect(estado.soltos.first { $0.path == "novo.txt" }?.marca(marcado: false).letra == "U")

        // Só a troca da linha 2 vai para o índice.
        let cru = try await nucleo.diff(r.raiz, "a.txt", modo: .worktree)
        let lido = Diff.ler(cru)
        #expect(lido.mais == 2 && lido.menos == 2)
        let dois = Set(lido.linhas.filter { $0.mudou && ($0.texto == "linha 2" || $0.texto == "linha dois") }.map(\.chave))
        #expect(dois.count == 2)
        try await nucleo.aplicar(r.raiz, patch: try #require(Patch(cru).montar(aoContrario: false) { dois.contains($0) }), noIndice: true, aoContrario: false)
        let marcado = Diff.ler(try await nucleo.diff(r.raiz, "a.txt", modo: .staged))
        #expect(marcado.linhas.filter(\.mudou).map(\.texto).sorted() == ["linha 2", "linha dois"])
        estado = try await nucleo.git(r.raiz)
        #expect(estado.marcados.map(\.path) == ["a.txt"] && estado.soltos.count == 2)

        // O hook recusa: a saída dele chega inteira.
        try FileManager.default.createDirectory(atPath: r.raiz + "/.hooks", withIntermediateDirectories: true)
        try r.gravar(".hooks/pre-commit", "#!/bin/sh\necho 'lint: faltou um ponto' >&2\nexit 1\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r.raiz + "/.hooks/pre-commit")
        do {
            try await nucleo.commit(r.raiz, "dois", corrigir: false)
            Issue.record("o commit passou")
        } catch { #expect(error.localizedDescription.contains("faltou um ponto")) }
        try FileManager.default.removeItem(atPath: r.raiz + "/.hooks")
        try await nucleo.commit(r.raiz, "dois", corrigir: false)
        #expect(try await nucleo.git(r.raiz).ultimo_commit?.assunto == "dois")

        // Publica no remoto ao lado e fica em dia.
        let remoto = r.base.appendingPathComponent("remoto.git").path
        try r.git("init", "-q", "--bare", remoto)
        try r.git("remote", "add", "origin", remoto)
        #expect(try await nucleo.git(r.raiz).sincronia.rotulo == "Publicar branch")
        _ = try await nucleo.sincronizar(r.raiz)
        estado = try await nucleo.git(r.raiz)
        #expect(estado.upstream == "origin/main" && estado.sincronia.parado && estado.ultimo_commit?.subiu == true)

        // Descartar: o solto vai para a Lixeira (some daqui), o do git volta ao que era.
        try r.git("checkout", "-q", "-b", "outro")
        #expect(try await nucleo.descartar(r.raiz, ["a.txt"]).isEmpty)
        #expect(try r.ler("a.txt").contains("linha 3\n"))
    }

    @Test func conflitoResolvidoBlocoABloco() async throws {
        let r = try Repo()
        let base = try r.ler("a.txt")
        try r.git("checkout", "-q", "-b", "tarefa")
        try r.gravar("a.txt", base.replacingOccurrences(of: "linha 5", with: "da tarefa"))
        try r.git("commit", "-qam", "tarefa")
        try r.git("checkout", "-q", "main")
        try r.gravar("a.txt", base.replacingOccurrences(of: "linha 5", with: "do main"))
        try r.git("commit", "-qam", "main")
        #expect(try await nucleo.comparar(r.raiz, com: "tarefa").files.map(\.path) == ["a.txt"])
        #expect(try await nucleo.refs(r.raiz).branches.sorted() == ["main", "tarefa"])
        try r.git("merge", "tarefa", podeFalhar: true)
        var estado = try await nucleo.git(r.raiz)
        #expect(estado.operacao == "merge" && estado.conflitos.map(\.path) == ["a.txt"] && estado.pedidoDosConflitos.contains("a.txt"))
        let blocos = try await nucleo.conflito(r.raiz, "a.txt")
        #expect(blocos.count == 1 && blocos[0].nosso.contains("do main") && blocos[0].deles.contains("da tarefa"))
        #expect(try await nucleo.resolver(r.raiz, "a.txt", [.ambos]))
        #expect(try r.ler("a.txt").contains("do main\nda tarefa\n"))
        try await nucleo.operacao(r.raiz, "continuar")
        estado = try await nucleo.git(r.raiz)
        #expect(estado.operacao == nil && estado.files.isEmpty)
    }

    @Test func oEditorSoGravaOQueAbriu() async throws {
        let r = try Repo()
        #expect(try await nucleo.arquivos(r.raiz) == ["a.txt"])
        let aberto = try await nucleo.texto(r.raiz, "a.txt")
        #expect(aberto.travado == nil && aberto.text.hasPrefix("linha 1\n"))
        let hash = try #require(aberto.hash)
        let novo = try await nucleo.gravar(r.raiz, "a.txt", "meu\n", hash: hash)
        #expect(novo != hash)
        #expect(try r.ler("a.txt") == "meu\n")
        // O agente mexeu depois: a gravação com o hash velho é recusada, e o arquivo dele fica.
        try r.gravar("a.txt", "do agente\n")
        do {
            _ = try await nucleo.gravar(r.raiz, "a.txt", "meu de novo\n", hash: novo)
            Issue.record("gravou por cima")
        } catch ErroNucleo.http(let codigo, let motivo) { #expect(codigo == 409 && !motivo.isEmpty && !motivo.contains("{")) }
        #expect(try r.ler("a.txt") == "do agente\n")
        #expect(try await nucleo.texto(r.raiz, "a.txt").text == "do agente\n")
    }

    @Test func oBrainDaPastaEAsQueNaoTemGit() async throws {
        let projetos = try await nucleo.projetosComRoadmap()
        let loja = try #require(projetos.first { $0.name == "Loja" })
        let pasta = (loja.directory as NSString).expandingTildeInPath
        let lugar = try await nucleo.lugarNoBrain(pasta)
        #expect(lugar.project?.name == "Loja" && !lugar.abertas.isEmpty)
        #expect(try await nucleo.lugarNoBrain("/tmp").project == nil)
        await #expect(throws: ErroNucleo.self) { try await nucleo.git(FileManager.default.temporaryDirectory.path) }
        #expect(try await nucleo.grafoDoCodigo(pasta).existe == false)
    }
}
