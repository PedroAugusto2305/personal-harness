import Foundation
import Testing
@testable import MetisNucleo

@Suite struct RuntimeTests {
    @Test func lePastaDoAmbiente() {
        let pasta = Runtime.pasta(ambiente: ["HARNESS_HOME": "/tmp/metis-x"])
        #expect(pasta.path == "/tmp/metis-x")
        #expect(Runtime.pasta(ambiente: [:]).path.hasSuffix("/.harness"))
    }

    @Test func leRuntimeJsonComCamposAMais() throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        let json = #"{"url": "http://127.0.0.1:47830", "token": "abc", "pid": 12, "version": "1.16.0", "started": 1.5}"#
        try Data(json.utf8).write(to: pasta.appendingPathComponent("runtime.json"))
        let runtime = try Runtime.ler(de: pasta)
        #expect(runtime == Runtime(url: "http://127.0.0.1:47830", token: "abc", pid: 12, version: "1.16.0"))
    }

    @Test func enderecoDoPTYLevaOTokenNaQuery() {
        let runtime = Runtime(url: "http://127.0.0.1:47830", token: "t0k")
        #expect(runtime.enderecoPTY(sessao: "ab12cd34")?.absoluteString == "ws://127.0.0.1:47830/sessions/ab12cd34/pty?token=t0k")
    }
}

@Suite struct ModelosTests {
    @Test func recursosIgnoraCamposNovosDaAPI() throws {
        // A API do núcleo só cresce: campo novo não pode quebrar o app.
        let json = #"""
        {"nucleo": {"mb": 1852, "cpu": 21.8, "com_sessoes_mb": 7213, "novo": 1},
         "sessoes": [{"id": "a", "title": "T", "kind": "claude", "status": "working", "cwd": "/x", "mb": 956,
                      "cpu": 0.0, "processos": 6, "comandos": ["claude"], "extra": true}],
         "janelas": 1, "modelo": {"model": "m", "state": "pronto", "disk_mb": 275, "error": ""},
         "acordado": {"modo": "agente", "ativo": true}, "outra_coisa": []}
        """#
        let recursos = try JSONDecoder().decode(Recursos.self, from: Data(json.utf8))
        #expect(recursos.sessoes.first?.processos == 6)
        #expect(recursos.modelo.error == "")
    }
}

@Suite struct TemaTests {
    @Test func temaDoNucleoEntraPorCimaDoDeBase() throws {
        let json = ##"{"id": "noite", "nome": "Noite", "base": "escuro", "cores": {"bg": "#1a1d22", "acc": "#c9a24b", "ok": null}, "terminal": null}"##
        let tema = try Tema.doNucleo(Data(json.utf8))
        #expect(tema["bg"] == "#1a1d22")
        #expect(tema["acc"] == "#c9a24b")
        #expect(tema["bar"] == Tema.dracula["bar"])  // o que o tema não define vem do de base
        #expect(!tema.claro)
        #expect(tema.ansi.count == 16)
    }

    @Test func escolherDesconhecidoCaiNoDracula() {
        #expect(Tema.escolher("nao-existe", pasta: URL(fileURLWithPath: "/tmp/nada")).id == "dracula")
        #expect(Tema.escolher("claro").claro)
    }

    @Test func hexInvalidoNaoVira() {
        #expect(Tema.rgb("#zzzzzz") == nil)
        #expect(Tema.rgb("#ffffff")! == (1, 1, 1))
    }
}

@Suite struct FormatoTests {
    @Test func mesmosNumerosDaTelaReact() {
        #expect(Formato.megabytes(956) == "956 MB")
        #expect(Formato.megabytes(1852) == "1,8 GB")
        #expect(Formato.megabytes(2048) == "2 GB")
        #expect(Formato.cpu(21.8) == "22%")
        #expect(Formato.cpu(0.4) == "0%")
    }
}
