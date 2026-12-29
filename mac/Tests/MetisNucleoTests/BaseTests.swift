import Foundation
import Testing
@testable import MetisNucleo

private func pastaTemporaria() -> URL {
    let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("metis-f1-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    return pasta
}

@Suite struct PerfisTests {
    @Test func semRegistroEhAPastaPrincipal() {
        let casa = pastaTemporaria()
        let perfil = Perfil.ativo(ambiente: [:], casa: casa)
        #expect(perfil.id == "principal" && perfil.porta == 47830 && !perfil.travado)
        #expect(perfil.pasta.path == casa.appendingPathComponent(".harness").path)
    }

    @Test func leOPerfilAtivoDoRegistro() throws {
        let casa = pastaTemporaria()
        let principal = casa.appendingPathComponent(".harness")
        try FileManager.default.createDirectory(at: principal, withIntermediateDirectories: true)
        let json = #"{"ativo": "seller", "perfis": [{"id": "principal", "pasta": "~/.harness", "porta": 47830},"# +
            #"{"id": "seller", "nome": "Seller Pro", "pasta": "~/.harness-seller", "porta": 47840, "vault": "~/Brain Seller"}]}"#
        try Data(json.utf8).write(to: principal.appendingPathComponent("perfis.json"))
        let perfil = Perfil.ativo(ambiente: [:], casa: casa)
        #expect(perfil.id == "seller" && perfil.porta == 47840)
        #expect(perfil.pasta.path == casa.appendingPathComponent(".harness-seller").path)
        #expect(perfil.vault == casa.appendingPathComponent("Brain Seller").path)
        #expect(Runtime.pasta(ambiente: [:], casa: casa).path == perfil.pasta.path)
    }

    @Test func pastaPrincipalEregistroDoAmbiente() throws {
        let outra = pastaTemporaria()
        try Data(#"{"ativo": "b", "perfis": [{"id": "b", "pasta": "/x/b", "porta": 47995}]}"#.utf8)
            .write(to: outra.appendingPathComponent("perfis.json"))
        let perfil = Perfil.ativo(ambiente: ["HARNESS_MAIN_HOME": outra.path], casa: pastaTemporaria())
        #expect(perfil.id == "b" && perfil.porta == 47995 && perfil.pasta.path == "/x/b")
        #expect(Perfil.registro(ambiente: ["HARNESS_PROFILES": "/y/p.json"]).path == "/y/p.json")
    }

    @Test func casaSegueOHomeComoONucleo() {
        #expect(Perfil.casa(["HOME": "/x/casa"]).path == "/x/casa")
        #expect(Perfil.casa([:]).path == FileManager.default.homeDirectoryForCurrentUser.path)
    }

    @Test func harnessHomeTravaOPerfil() {
        let perfil = Perfil.ativo(ambiente: ["HARNESS_HOME": "/tmp/metis-dev", "HARNESS_PORT": "47900"], casa: pastaTemporaria())
        #expect(perfil.travado && perfil.porta == 47900 && perfil.pasta.path == "/tmp/metis-dev")
    }
}

@Suite struct AmbienteTests {
    @Test func pathEntreMarcasEJuntado() {
        #expect(Ambiente.extrair("lixo do zshrc\n__METIS_PATH__/opt/homebrew/bin:/usr/bin__METIS_PATH__") == "/opt/homebrew/bin:/usr/bin")
        #expect(Ambiente.extrair("sem marca") == nil)
        #expect(Ambiente.juntar(login: "/a:/usr/bin", atual: "/usr/bin:/bin") == "/a:/usr/bin:/bin")
    }

    @Test func pastaDoNucleoPrefereAVersaoInstalada() throws {
        let principal = pastaTemporaria()
        let instalada = principal.appendingPathComponent("versoes/v1.20.0/core")
        let gravada = pastaTemporaria()
        for pasta in [instalada, gravada] {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            try Data("[project]\n".utf8).write(to: pasta.appendingPathComponent("pyproject.toml"))
        }
        try Data("v1.20.0\n".utf8).write(to: principal.appendingPathComponent("versao-instalada"))
        #expect(Ligacao.pastaDoNucleo(ambiente: [:], principal: principal, gravada: gravada.path, repositorio: nil)?.path == instalada.path)
        // a MÊTIS de desenvolvimento (HARNESS_HOME) não usa a instalada
        #expect(Ligacao.pastaDoNucleo(ambiente: ["HARNESS_HOME": "/x"], principal: principal, gravada: gravada.path, repositorio: nil)?.path == gravada.path)
        #expect(Ligacao.pastaDoNucleo(ambiente: ["HARNESS_CORE_DIR": gravada.path], principal: principal, gravada: nil, repositorio: nil)?.path == gravada.path)
        #expect(Ligacao.pastaDoNucleo(ambiente: [:], principal: pastaTemporaria(), gravada: "/nao/existe", repositorio: nil) == nil)
        // rodando do fonte: o core/ do repositório
        #expect(Ligacao.repositorioDoFonte("/r/mac/Sources/MetisNucleo/Ligacao.swift")?.path == "/r/core")
    }
}

@Suite struct EventosTests {
    @Test func helloComCamposAMaisENucleoVelho() {
        let json = #"""
        {"type": "hello", "version": "1.19.3", "sessions": [{"id": "a", "title": "Dédalo", "kind": "claude", "status": "working",
          "cwd": "/x", "agent": "dedalo", "created_at": 1, "account": null, "tag": null, "ports": [], "statusline": null,
          "exit_code": null, "pid": 3, "novo_campo": {"x": 1}}],
         "usage": {"claude": {"padrao": {"five_hour": {"used_pct": 23.5, "resets_at": 1794080000}}}, "codex": {}},
         "accounts": {"claude": {"active": "padrao", "accounts": []}, "codex": {"active": "padrao", "accounts": []}},
         "projects": [{"id": "p1", "name": "Personal Harness", "path": "/r"}],
         "agents": [{"id": "dedalo", "name": "Dédalo", "cli": "claude", "color": "#82a0ff", "sprite": true, "updated_at": 5}]}
        """#
        guard case .ola(let versao, let sessoes, let projetos, let agentes, let uso, let contas)? = Evento.ler(Data(json.utf8)) else {
            Issue.record("o hello não foi lido")
            return
        }
        #expect(versao == "1.19.3" && sessoes.first?.agent == "dedalo" && projetos.first?.name == "Personal Harness")
        #expect(agentes.first?.sprite == true && uso["claude"]?["padrao"]?.five_hour?.used_pct == 23.5 && contas["codex"]?.active == "padrao")
        // núcleo de antes da v0.9.2: sem versão, sem agentes
        let velho = #"{"type": "hello", "sessions": [], "usage": {}, "accounts": {}, "projects": []}"#
        #expect(Evento.ler(Data(velho.utf8)) == .ola(versao: nil, sessoes: [], projetos: [], agentes: [], uso: [:], contas: [:]))
    }

    @Test func eventosDaBaseEOsDesconhecidos() {
        func ler(_ texto: String) -> Evento? { Evento.ler(Data(texto.utf8)) }
        #expect(ler(#"{"type": "session.status", "id": "a", "status": "waiting", "atencao": "pergunta", "status_desde": 9}"#)
            == .sessaoEstado(id: "a", status: "waiting", desde: 9, atencao: "pergunta"))
        #expect(ler(#"{"type": "session.hook", "id": "a", "name": "Stop", "aviso": {"titulo": "Dédalo terminou", "subtitulo": "mac", "texto": "pronto"}}"#)
            == .gancho(id: "a", nome: "Stop", mensagem: nil, aviso: TextoDoAviso(titulo: "Dédalo terminou", subtitulo: "mac", texto: "pronto")))
        #expect(ler(#"{"type": "barra", "barra": {"fixados": [], "nomes": {}, "cores": {"p1": "3"}}}"#) == .barra(BarraLateral(cores: ["p1": "3"])))
        #expect(ler(#"{"type": "aplicar", "aplicar": {"estado": "aplicando", "passo": "trocando", "para": "v1.20.0"}}"#)
            == .aplicar(Aplicar(estado: "aplicando", passo: "trocando", para: "v1.20.0")))
        #expect(ler(#"{"type": "de.amanha", "rodando": 1}"#) == .outro("de.amanha"))
        #expect(ler(#"{"sem": "tipo"}"#) == nil)
    }
}

@Suite struct AtualizacaoTests {
    @Test func passosEModo() {
        #expect(Atualizacao.estados("religando") == [.feito, .feito, .agora, .falta])
        #expect(Atualizacao.estados("preparando") == [.falta, .falta, .falta, .falta])
        #expect(Atualizacao.estados("pronta") == [.feito, .feito, .feito, .feito])
        #expect(Atualizacao.modo(nil) == .nada && Atualizacao.modo(Aplicar()) == .nada)
        #expect(Atualizacao.modo(Aplicar(estado: "aplicando")) == .passos)
        #expect(Atualizacao.modo(Aplicar(estado: "aplicada", visto: false)) == .fim)
        #expect(Atualizacao.modo(Aplicar(estado: "aplicada", visto: true)) == .nada)
    }

    @Test func frasesDaTroca() {
        let indo = Aplicar(estado: "aplicando", passo: "trocando", gatilho: "ocioso", de: "v1.19.3", para: "v1.20.0")
        #expect(Atualizacao.titulo(indo) == "Atualizando para a v1.20.0")
        #expect(Atualizacao.origem(indo.gatilho) == "Ninguém estava trabalhando, então a versão pronta entrou sozinha.")
        let voltou = Aplicar(estado: "voltou", de: "v1.19.3", para: "v1.20.0", erro: "o núcleo da v1.20.0 não respondeu em 60 s")
        #expect(Atualizacao.titulo(voltou) == "A v1.20.0 não subiu: a MÊTIS voltou para a v1.19.3")
        #expect(Atualizacao.texto(voltou).hasSuffix("Ajustes → Sobre → Tentar de novo."))
    }

    @Test func aJanelaFechaSoQuandoOAjudanteEsperaPorEla() {
        var e = Aplicar(estado: "aplicando", passo: "abrindo", janela: 42)
        #expect(Atualizacao.deveFechar(e, pid: 42) && !Atualizacao.deveFechar(e, pid: 7))
        e.passo = "religando"
        #expect(!Atualizacao.deveFechar(e, pid: 42))
        // sem janela conhecida, a que estiver aberta fecha: o ajudante abre a nova de qualquer jeito
        #expect(Atualizacao.deveFechar(Aplicar(estado: "aplicando", passo: "abrindo"), pid: 42))
        #expect(!Atualizacao.deveReligar(e) && !Atualizacao.deveReligar(Aplicar()))
        #expect(["aplicada", "voltou", "parou"].allSatisfy { Atualizacao.deveReligar(Aplicar(estado: $0)) })
    }

    /// F5: na 2.0.0 o app em Swift passou a ser a MÊTIS, e as escolhas da janela dele vêm do identificador antigo.
    @Test func asEscolhasDaNativaVemUmaVez() {
        let antigas: [String: Any] = ["terminais.lugar": "/p/loja", "barra.recolhida": true, "avisos.ligados": false, "captura.ligada": false]
        let vem = Heranca.escolhas(antigas, atuais: ["barra.recolhida"])
        #expect(Set(vem.keys) == ["terminais.lugar"] && vem["terminais.lugar"] as? String == "/p/loja")
        #expect(Heranca.escolhas([:], atuais: []).isEmpty)
    }

    @Test func markdownDoChangelog() {
        let texto = """
        ### Aplicar sozinha (A4)

        - **Gatilhos:** ninguém trabalhando, abertura ou `Atualizar agora`.
          continua aqui
          1. um [link](docs/x.md) dentro
        Um parágrafo
        que segue.
        """
        let blocos = Atualizacao.blocos(texto)
        #expect(blocos.map(\.tipo) == [.titulo, .item, .item, .paragrafo])
        #expect(blocos[1].partes.first == Atualizacao.Trecho("Gatilhos:", negrito: true))
        #expect(blocos[1].partes.contains(Atualizacao.Trecho("Atualizar agora", codigo: true)))
        #expect(blocos[1].partes.last == Atualizacao.Trecho("continua aqui"))
        #expect(blocos[2].nivel == 1 && blocos[2].partes.map(\.texto).joined() == "um link dentro")
        #expect(blocos[3].partes == [Atualizacao.Trecho("Um parágrafo que segue.")])
    }

    @Test func freioDeAtividade() {
        let freio = Atualizacao.Freio(intervalo: 20)
        let agora = Date()
        #expect(freio.pode(agora: agora) && !freio.pode(agora: agora.addingTimeInterval(5)) && freio.pode(agora: agora.addingTimeInterval(21)))
    }
}

/// Um núcleo de mentira (Python): grava o runtime.json como o de verdade e responde /sessions e /desligar.
private let nucleoDeMentira = #"""
import json, os, threading, time
from http.server import BaseHTTPRequestHandler, HTTPServer
home, token = os.environ["HARNESS_HOME"], os.environ["HARNESS_TOKEN"]
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def reply(self, code):
        self.send_response(code); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"[]")
    def do_GET(self):
        self.reply(200 if self.headers.get("X-Harness-Token") == token else 401)
    def do_POST(self):
        with open(os.path.join(home, "chamadas.log"), "a") as f: f.write(self.path + "\n")
        self.reply(202)
        if self.path.startswith("/desligar"): threading.Timer(0.2, lambda: os._exit(0)).start()
srv = HTTPServer(("127.0.0.1", int(os.environ["HARNESS_PORT"])), H)
with open(os.path.join(home, "runtime.json"), "w") as f:
    json.dump({"url": f"http://127.0.0.1:{srv.server_port}", "token": token, "pid": os.getpid(), "version": "9.9.9"}, f)
srv.serve_forever()
"""#

@Suite(.serialized) struct LigacaoTests {
    @Test func sobeAchaEReiniciaNoMesmoEnderecoComOMesmoToken() throws {
        let pasta = pastaTemporaria()
        let script = pasta.appendingPathComponent("nucleo.py")
        try Data(nucleoDeMentira.utf8).write(to: script)
        setenv("METIS_NUCLEO_COMANDO", "exec python3 '\(script.path)'", 1)
        defer { unsetenv("METIS_NUCLEO_COMANDO") }
        let perfil = Perfil(id: "teste", pasta: pasta, porta: Ligacao.portaLivre(0))
        #expect(Ligacao.noAr(perfil) == nil)
        let (runtime, subiu) = try Ligacao.ligar(perfil, ambiente: [:])
        #expect(subiu && runtime.url.hasSuffix(":\(perfil.porta)"))
        #expect(Ligacao.noAr(perfil) == runtime)
        // a segunda janela se liga ao mesmo, sem subir outro
        #expect(try Ligacao.ligar(perfil, ambiente: [:]) == (runtime, false))
        // reiniciar: guarda as sessões, desliga mantendo os terminais e volta no mesmo endereço e token
        let novo = try Ligacao.reiniciar(runtime, perfil: perfil)
        #expect(novo.url == runtime.url && novo.token == runtime.token && novo.pid != runtime.pid)
        #expect(!Ligacao.vivo(runtime.pid ?? 0))
        let chamadas = try String(contentsOf: pasta.appendingPathComponent("chamadas.log"), encoding: .utf8)
        #expect(chamadas == "/sistema/reabrir/guardar\n/desligar?terminais=manter\n")
        Ligacao.parar(novo, terminais: "fechar")
        #expect(!Ligacao.vivo(novo.pid ?? 0) && Ligacao.noAr(perfil) == nil)
    }

    @Test func nucleoDoAmbienteSoValeSeAceitaOToken() throws {
        let pasta = pastaTemporaria()
        let script = pasta.appendingPathComponent("nucleo.py")
        try Data(nucleoDeMentira.utf8).write(to: script)
        setenv("METIS_NUCLEO_COMANDO", "exec python3 '\(script.path)'", 1)
        defer { unsetenv("METIS_NUCLEO_COMANDO") }
        let perfil = Perfil(id: "teste", pasta: pasta, porta: Ligacao.portaLivre(0))
        let (runtime, _) = try Ligacao.ligar(perfil, ambiente: [:])
        defer { Ligacao.parar(runtime, terminais: "fechar") }
        // o do ambiente que aceita o token vale como está
        let certo = ["HARNESS_CORE_URL": runtime.url, "HARNESS_TOKEN": runtime.token]
        #expect(try Ligacao.ligar(perfil, ambiente: certo) == (Runtime(url: runtime.url, token: runtime.token), false))
        // o de um terminal antigo (outro token, ou ninguém no endereço) dá lugar ao que está no ar
        for velho in [["HARNESS_CORE_URL": runtime.url, "HARNESS_TOKEN": "velho"],
                      ["HARNESS_CORE_URL": "http://127.0.0.1:\(Ligacao.portaLivre(0))", "HARNESS_TOKEN": runtime.token]] {
            #expect(try Ligacao.ligar(perfil, ambiente: velho) == (runtime, false))
        }
    }

    /// Na 2.0.0, o macOS segurou o núcleo na pergunta da pasta Documentos e o app subiu um segundo.
    @Test func nucleoVivoQueDemoraNaoGanhaUmSegundo() throws {
        let pasta = pastaTemporaria()
        let script = pasta.appendingPathComponent("harness-core.py")
        // grava o endereço, como o de verdade, e só atende quando o arquivo "respondeu" aparece
        let lento = nucleoDeMentira.replacingOccurrences(of: "srv.serve_forever()", with: """
            import time
            while not os.path.exists(os.path.join(home, "respondeu")): time.sleep(0.05)
            srv.serve_forever()
            """).replacingOccurrences(of: "srv = HTTPServer((\"127.0.0.1\", int(os.environ[\"HARNESS_PORT\"])), H)", with: """
            srv = HTTPServer(("127.0.0.1", int(os.environ["HARNESS_PORT"])), H)
            open(os.path.join(home, "subidas"), "a").write("x")
            """)
        try Data(lento.utf8).write(to: script)
        setenv("METIS_NUCLEO_COMANDO", "exec python3 '\(script.path)'", 1)
        defer { unsetenv("METIS_NUCLEO_COMANDO") }
        let perfil = Perfil(id: "teste", pasta: pasta, porta: Ligacao.portaLivre(0))
        func subidas() -> Int { ((try? Data(contentsOf: pasta.appendingPathComponent("subidas"))) ?? Data()).count }
        let primeiro = try Ligacao.subirPronto(perfil)
        #expect(Ligacao.noAr(perfil) == nil && subidas() == 1)
        // a resposta chega durante a espera: é o mesmo núcleo
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { FileManager.default.createFile(atPath: pasta.appendingPathComponent("respondeu").path, contents: nil) }
        #expect(try Ligacao.ligar(perfil, ambiente: [:]) == (primeiro, false))
        #expect(subidas() == 1)
        Ligacao.parar(primeiro, terminais: "fechar")

        // travado de vez: sai antes de o outro subir
        try FileManager.default.removeItem(at: pasta.appendingPathComponent("respondeu"))
        let travado = try Ligacao.subirPronto(perfil)
        let novo = try Ligacao.ligar(perfil, ambiente: [:], espera: 0.5).runtime
        #expect(novo.pid != travado.pid && !Ligacao.vivo(travado.pid ?? 0) && subidas() == 3)
        Ligacao.encerrar(novo.pid ?? 0)

        // o número do processo antigo agora é de outro programa: nem espera, nem encerra
        try Data(#"{"url": "http://127.0.0.1:9", "token": "x", "pid": \#(ProcessInfo.processInfo.processIdentifier)}"#.utf8).write(to: pasta.appendingPathComponent("runtime.json"))
        let antes = Date()
        Ligacao.encerrar(try Ligacao.ligar(perfil, ambiente: [:]).runtime.pid ?? 0)
        #expect(Date().timeIntervalSince(antes) < 20 && subidas() == 4)
    }

    @Test func nucleoQueNaoSobeDizOMotivo() {
        setenv("METIS_NUCLEO_COMANDO", "exit 3", 1)
        defer { unsetenv("METIS_NUCLEO_COMANDO") }
        let perfil = Perfil(id: "teste", pasta: pastaTemporaria(), porta: Ligacao.portaLivre(0))
        #expect(throws: Ligacao.Erro.self) { try Ligacao.subirPronto(perfil, tentativas: 1) }
    }
}
