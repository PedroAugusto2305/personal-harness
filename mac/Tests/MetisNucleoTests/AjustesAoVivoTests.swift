import Foundation
@testable import MetisNucleo
import Testing

/// As rotas dos Ajustes contra o núcleo isolado (`mac/scripts/ao-vivo.sh Ajustes`). A pasta pessoal da bancada é
/// temporária: skills, Lixeira, Downloads e o git daqui não são os do Mac.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct AjustesAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    private func pasta() throws -> URL {
        let p = FileManager.default.temporaryDirectory.appendingPathComponent("metis-bancada-ajustes-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        return p
    }

    @Test func gravaSoOQueMudou() async throws {
        let antes = try await nucleo.ajustes(), avisos = try #require(antes.avisos)
        var depois = try await nucleo.gravarAjustes(["avisos": ["terminou": !avisos.terminou]])
        #expect(depois.avisos?.terminou == !avisos.terminou)
        #expect(depois.avisos?.espera == avisos.espera && depois.avisos?.volume == avisos.volume && depois.tema == antes.tema)
        for m in ModoDePermissao.allCases {
            depois = try await nucleo.gravarAjustes(["permissao_claude": m.rawValue, "permissao_codex": m.rawValue])
            #expect(depois.permissao_claude == m.rawValue && depois.permissao_codex == m.rawValue)
        }
        for v in ["nunca", "agente", "sempre"] { #expect(try await nucleo.gravarAjustes(["manter_acordado": v]).manter_acordado == v) }
        for v in [15, 30, 60, 0] { #expect(try await nucleo.gravarAjustes(["hibernar_min": v]).hibernar_min == v) }
        for v in [5, 10, 15, 30, 0] { #expect(try await nucleo.gravarAjustes(["atualizar_ocioso_min": v]).atualizar_ocioso_min == v) }
        for v in ["terminal", "conversa"] { #expect(try await nucleo.gravarAjustes(["vista_agente": v]).vista_agente == v) }
        // A receita vazia volta ao texto que vem com a MÊTIS.
        let daCasa = try #require(antes.receita_commit)
        #expect(try await nucleo.gravarAjustes(["receita_commit": "Faça o commit."]).receita_commit == "Faça o commit.")
        #expect(try await nucleo.gravarAjustes(["receita_commit": ""]).receita_commit == daCasa)
    }

    @Test func osAtalhosVaoEVoltam() async throws {
        let (mudados, de) = Atalhos.mudar("paleta", para: "Meta+KeyJ", em: [:])
        #expect(de?.id == "pular")
        #expect(try await nucleo.gravarAtalhos(mudados).atalhos == mudados)
        #expect(try await nucleo.atalhos().atalhos == mudados)
        // Os que nasceram no app em Swift também ficam no arquivo.
        #expect(try await nucleo.gravarAtalhos(["tarefa.nova": "Meta+Alt+KeyN"]).atalhos == ["tarefa.nova": "Meta+Alt+KeyN"])
        #expect(try await nucleo.gravarAtalhos([:]).atalhos.isEmpty)
    }

    @Test func umComandoDoComecoAoFim() async throws {
        var c = try await nucleo.gravarComando(ComandoSalvo(nome: "Testes ao vivo", texto: "swift test"))
        #expect(!c.id.isEmpty && c.projeto == nil && !c.prompt)
        c.tipo = "prompt"
        c.projeto = try #require(try await nucleo.projetos().first).path
        #expect(try await nucleo.gravarComando(c) == c)
        #expect(try await nucleo.comandosSalvos().contains(c))
        try await nucleo.apagarComando(c.id)
        #expect(try await !nucleo.comandosSalvos().contains { $0.id == c.id })
    }

    @Test func umaSkillEntraVaiAoOutroESaiParaALixeira() async throws {
        let raiz = try pasta(), dela = raiz.appendingPathComponent("revisar-texto")
        defer { try? FileManager.default.removeItem(at: raiz) }
        try FileManager.default.createDirectory(at: dela, withIntermediateDirectories: true)
        try "---\nname: Revisar texto\ndescription: Lê e corrige um texto.\n---\n# Revisar\n".write(to: dela.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        #expect(try await nucleo.instalarSkill(dela.path, em: .claude, raiz: "", substituir: false).contains("no Claude: revisar-texto"))
        await #expect(throws: ErroNucleo.self) { _ = try await nucleo.instalarSkill(dela.path, em: .claude, raiz: "", substituir: false) }
        #expect(try await nucleo.instalarSkill(dela.path, em: .claude, raiz: "", substituir: true).contains("revisar-texto"))
        let s = try #require(try await nucleo.skills("").first { $0.pasta.hasSuffix("/.claude/skills/revisar-texto") })
        #expect(s.destino == .claude && !s.doGit && s.descricao == "Lê e corrige um texto.")
        try await nucleo.copiarSkill(s, para: .codex, raiz: "")
        let outra = try #require(try await nucleo.skills("").first { $0.pasta.hasSuffix("/.codex/skills/revisar-texto") })
        #expect(outra.destino == .codex)
        #expect(FileManager.default.fileExists(atPath: try await nucleo.exportarSkill(s, raiz: "")))
        for x in [s, outra] { try await nucleo.apagarSkill(x, raiz: "") }
        #expect(try await !nucleo.skills("").contains { $0.pasta.hasSuffix("/revisar-texto") })
        let daMetis = try await nucleo.instalarSkillDaMetis()
        #expect(daMetis.instalada.claude && daMetis.instalada.codex && !daMetis.texto.isEmpty)
    }

    @Test func oTemaDoTerminalColadoNosTresFormatos() async throws {
        let ghostty = "background = #101418\nforeground = #e0e0e0\n" + (0..<16).map { "palette = \($0)=#0000\(String(format: "%02x", $0 * 10))" }.joined(separator: "\n")
        let kitty = "background #101418\nforeground #e0e0e0\n" + (0..<16).map { "color\($0) #0000\(String(format: "%02x", $0 * 10))" }.joined(separator: "\n")
        for texto in [ghostty, kitty] {
            let t = try await nucleo.lerTemaDeTerminal(texto, nome: "Egeu")
            #expect(t.nome == "Egeu" && t.cores["background"] == "#101418" && t.ansi(base: Tema.dracula.ansi)[1] == "#00000a")
        }
        let t = try await nucleo.lerTemaDeTerminal(ghostty, nome: "Egeu")
        try await nucleo.gravarTemaDoTerminal(t)
        #expect(try await nucleo.ajustes().tema_terminal?.nome == "Egeu")
        try await nucleo.gravarTemaDoTerminal(nil)
        #expect(try await nucleo.ajustes().tema_terminal == nil)
        let achado = try #require(try await nucleo.temasDeTerminal().first)
        #expect(try await !nucleo.temaDeTerminal(achado).cores.isEmpty)
        await #expect(throws: ErroNucleo.self) { _ = try await nucleo.lerTemaDeTerminal("isto não é um tema", nome: "") }
    }

    @Test func perfilNovoEBackup() async throws {
        let p = try await nucleo.criarPerfil("Ao vivo", vault: "", copiar: true)
        try await nucleo.renomearPerfil(p.id, "Ao vivo 2")
        #expect(try await nucleo.perfis().perfis.first { $0.id == p.id }?.nome == "Ao vivo 2")
        try await nucleo.apagarPerfil(p.id)
        #expect(try await !nucleo.perfis().perfis.contains { $0.id == p.id })

        let zip = try await nucleo.exportarBackup(), c = try await nucleo.conferirBackup(zip)
        #expect(c.versao.isEmpty == false && c.resumo.contains("Antes de importar"))
        let r = try await nucleo.importarBackup(zip)
        #expect(FileManager.default.fileExists(atPath: r.backup_anterior))
        await #expect(throws: ErroNucleo.self) { _ = try await nucleo.conferirBackup("/tmp/nao-existe-metis.zip") }
    }

    @Test func contasEUso() async throws {
        let nova = try await nucleo.novaConta("claude", nome: "Conta ao vivo")
        try await nucleo.usarConta("claude", nova.id)
        #expect(try await nucleo.contas()["claude"]?.active == nova.id)
        try await nucleo.usarConta("claude", "padrao")
        let uso = try await nucleo.usoDosModelos(dias: 7)
        #expect(uso.dias == 7 && uso.total != nil && uso.por_dia != nil)
    }

    @Test func asOutrasRotasRespondem() async throws {
        #expect(try await nucleo.assinarCommits(true).assinar)
        #expect(try await !nucleo.assinarCommits(false).assinar)
        _ = try await nucleo.editores()
        #expect(try await !nucleo.voz().model.isEmpty)
        #expect(try await nucleo.fontesDeTema().allSatisfy { ["vscode", "obsidian"].contains($0.origem) })
        let v = try await nucleo.versao()
        #expect(!v.versao.isEmpty && !v.instalada && !v.textoDaAtualizacao.isEmpty)
    }
}
