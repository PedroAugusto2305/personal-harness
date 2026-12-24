import Foundation
@testable import MetisNucleo
import Testing

/// Criar e apagar worktree, a barra e a lista de projetos contra o núcleo isolado (`mac/scripts/ao-vivo.sh Worktrees`),
/// num repositório feito aqui. Nada sai do Mac.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct WorktreesAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("metis-wt-\(UUID().uuidString.prefix(8))").resolvingSymlinksInPath()

    @discardableResult
    private func git(_ pasta: String, _ args: String...) throws -> String {
        let p = Process(), saida = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", pasta, "-c", "user.name=bancada", "-c", "user.email=bancada@exemplo", "-c", "commit.gpgsign=false"] + args
        p.standardOutput = saida
        p.standardError = Pipe()
        try p.run()
        let dados = saida.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0, "git \(args)")
        return String(decoding: dados, as: UTF8.self)
    }

    private func repositorio() async throws -> (Projeto, String) {
        let raiz = base.appendingPathComponent("loja-\(UUID().uuidString.prefix(4).lowercased())").path
        try FileManager.default.createDirectory(atPath: raiz, withIntermediateDirectories: true)
        try git(raiz, "init", "-q", "-b", "main")
        try Data("a\n".utf8).write(to: URL(fileURLWithPath: raiz + "/a.txt"))
        try Data("SEGREDO=de-mentira\n".utf8).write(to: URL(fileURLWithPath: raiz + "/.env"))
        try Data(".env\n".utf8).write(to: URL(fileURLWithPath: raiz + "/.gitignore"))
        try git(raiz, "add", "."); try git(raiz, "commit", "-qm", "inicial")
        try git(raiz, "branch", "feature/pronta")
        return (try await nucleo.cadastrarProjeto(raiz), raiz)
    }

    private func limpar(_ p: Projeto) async { try? await nucleo.tirarProjeto(p.id); try? FileManager.default.removeItem(at: base) }

    @Test func umWorkspaceDoComecoAoFim() async throws {
        let (projeto, _) = try await repositorio()
        var w = NovoWorkspace(projeto: projeto.id, abrir: "nada")
        w.nome = "Correção do login"
        let criada = try await nucleo.criar(w)
        #expect(criada.branch == NovoWorkspace.pasta(w.nome))
        #expect(criada.copied == [".env"])
        #expect(try await nucleo.worktrees(projeto: projeto.id).count == 2)

        // Mudança sem commit: a primeira tentativa recusa e explica; a segunda passa por cima.
        try Data("b\n".utf8).write(to: URL(fileURLWithPath: criada.path + "/a.txt"))
        do {
            _ = try await nucleo.apagarWorktree(projeto.id, pasta: criada.path, forcar: false)
            Issue.record("apagou com mudança sem commit")
        } catch ErroNucleo.http(409, let detalhe) {
            #expect(RecusaDeApagar(detalhe) == .mudancas(detalhe) && detalhe.contains("1 mudança"))
        }
        let apagada = try await nucleo.apagarWorktree(projeto.id, pasta: criada.path, forcar: true)
        #expect(apagada.branch_deleted == true && apagada.recado.contains("com o branch"))
        #expect(!FileManager.default.fileExists(atPath: criada.path))
        await limpar(projeto)
    }

    @Test func deUmBranchEDeUmCommit() async throws {
        let (projeto, _) = try await repositorio()
        let origens = try await nucleo.origens(projeto.id)
        #expect(Set(origens.branches.map(\.nome)) == ["main", "feature/pronta"])
        #expect(origens.branches.first { $0.nome == "main" }?.em_uso != nil)
        #expect(try await nucleo.origens(projeto.id, busca: "pronta").branches.map(\.nome) == ["feature/pronta"])

        var w = NovoWorkspace(projeto: projeto.id)
        w.origem = .branch
        w.base = "feature/pronta"
        let doBranch = try await nucleo.criar(w)
        #expect(doBranch.branch == "feature/pronta" && doBranch.path.hasSuffix("/feature-pronta"))
        // O mesmo branch de novo: o núcleo diz onde ele está.
        await #expect(throws: ErroNucleo.self) { try await nucleo.criar(w) }

        w.origem = .commit
        w.base = try #require(origens.commits.first?.sha)
        w.nome = "do-commit"
        let doCommit = try await nucleo.criar(w)
        try Data("c\n".utf8).write(to: URL(fileURLWithPath: doCommit.path + "/c.txt"))
        try git(doCommit.path, "add", "."); try git(doCommit.path, "commit", "-qm", "só daqui")
        // Commit que não foi para lugar nenhum: a pasta sai e o branch fica.
        let apagada = try await nucleo.apagarWorktree(projeto.id, pasta: doCommit.path, forcar: false)
        #expect(apagada.branch_kept != nil && apagada.recado.contains("ficou guardado"))
        _ = try await nucleo.apagarWorktree(projeto.id, pasta: doBranch.path, forcar: false)
        await limpar(projeto)
    }

    @Test func osScriptsRodamAoCriarEAoApagar() async throws {
        let (projeto, _) = try await repositorio()
        try await nucleo.gravar(ScriptsDaWorktree(setup: "touch pronto", arquivar: "echo não dá; exit 3"), projeto: projeto.id)
        #expect(try await nucleo.scripts(projeto.id).setup == "touch pronto")
        var w = NovoWorkspace(projeto: projeto.id)
        w.nome = "com-script"
        let criada = try await nucleo.criar(w)
        let setup = try #require(criada.setup)
        do {
            _ = try await nucleo.apagarWorktree(projeto.id, pasta: criada.path, forcar: false)
            Issue.record("apagou com terminal aberto")
        } catch ErroNucleo.http(409, let detalhe) { #expect(!RecusaDeApagar(detalhe).forca) }
        try await nucleo.fecharSessao(setup)
        do {
            _ = try await nucleo.apagarWorktree(projeto.id, pasta: criada.path, forcar: false)
            Issue.record("apagou com o script falhando")
        } catch ErroNucleo.http(409, let detalhe) { #expect(RecusaDeApagar(detalhe) == .arquivamento(detalhe)) }
        _ = try await nucleo.apagarWorktree(projeto.id, pasta: criada.path, forcar: true)
        await limpar(projeto)
    }

    @Test func fixarApelidarEColorir() async throws {
        #expect(try await nucleo.fixar("/w/a", true).fixados.contains("/w/a"))
        #expect(try await nucleo.fixar("/w/a", false).fixados.contains("/w/a") == false)
        #expect(try await nucleo.apelidar("/w/a", String(repeating: "x", count: 80)).nomes["/w/a"]?.count == 60)
        #expect(try await nucleo.apelidar("/w/a", " ").nomes["/w/a"] == nil)
        #expect(try await nucleo.colorir("p", "#50FA7B").cores["p"] == "#50fa7b")
        #expect(try await nucleo.colorir("p", "").cores["p"] == nil)
    }

    @Test func projetoNovoClonadoETirado() async throws {
        let (projeto, raiz) = try await repositorio()
        let destino = base.appendingPathComponent("destino").path
        try FileManager.default.createDirectory(atPath: destino, withIntermediateDirectories: true)
        let novo = try await nucleo.criarRepositorio("Vitrine Nova", em: destino)
        #expect(novo.name == "Vitrine Nova" && FileManager.default.fileExists(atPath: novo.path + "/.git"))
        await #expect(throws: ErroNucleo.self) { try await nucleo.clonar("não é endereço", em: destino) }
        #expect(try await !nucleo.repositoriosNoMac().pasta.isEmpty)
        #expect(try await nucleo.pastaDasWorktrees().contains("/"))
        try await nucleo.tirarProjeto(novo.id)
        #expect(try await !nucleo.projetos().contains { $0.id == novo.id })
        #expect(FileManager.default.fileExists(atPath: raiz) && FileManager.default.fileExists(atPath: novo.path))
        await limpar(projeto)
    }
}
