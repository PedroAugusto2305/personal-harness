import Foundation
import Testing
@testable import MetisNucleo

@Suite struct ConectoresTests {
    private func agente(_ contas: String?, cli: String = "claude") -> Agente {
        var a = Agente(id: "a", name: "A")
        (a.connectors, a.cli) = (contas, cli)
        return a
    }
    private let contas = ["um", "dois", "tres"].map { ContaDeConector(id: $0, kind: "mcp", name: $0) }

    @Test func quemPodeUsarAConta() {
        #expect(Conectores.permite(agente(nil), "um"))
        #expect(Conectores.permite(agente(""), "um"))
        #expect(!Conectores.permite(agente("nenhum"), "um"))
        #expect(Conectores.permite(agente("dois,um"), "um"))
        #expect(!Conectores.permite(agente("dois"), "um"))
        // Uma CLI de fora não recebe a central, nem com a conta marcada.
        #expect(!Conectores.permite(agente("um", cli: "outra"), "um"))
    }

    @Test func trocarUmaContaGuardaAsOutras() {
        #expect(Conectores.alternar(agente(""), "dois", contas: contas) == "um,tres")
        #expect(Conectores.alternar(agente("um,tres"), "dois", contas: contas) == "")
        #expect(Conectores.alternar(agente("um"), "um", contas: contas) == "nenhum")
        #expect(Conectores.alternar(agente("nenhum"), "tres", contas: contas) == "tres")
        // Uma conta que já saiu da MÊTIS não volta para a lista do agente.
        #expect(Conectores.alternar(agente("antiga,um"), "dois", contas: contas) == "um,dois")
    }

    @Test func oModoSegueAContaAteSerEscolhido() {
        let pede = ContaDeConector(id: "c", kind: "mcp", name: "C"), livre = ContaDeConector(id: "c", kind: "mcp", name: "C", approve_writes: false)
        let escreve = FerramentaDeConector(nome: "linear__create_issue", escrita: true, modo: .aprovacao)
        #expect(escreve.curto == "create_issue")
        #expect(escreve.com(nil, pede).modo == .aprovacao)
        #expect(escreve.com(nil, livre).modo == .livre)
        let desligada = escreve.com(.desligada, pede)
        #expect(desligada.modo == .desligada && desligada.escolhido)
        #expect(!desligada.com(nil, pede).escolhido)
        #expect(FerramentaDeConector(nome: "ler", escrita: false, modo: .livre).padrao(pede) == .livre)
    }

    @Test func aContaSeApresentaSemSegredo() throws {
        let json = #"{"id":"s","kind":"slack","service":"Slack","name":"Slack","created":1,"meta":{"team":"Loja","email":"a@b.c","user_name":"pedro"},"approve_writes":true,"reminders":true,"tool_modes":{}}"#
        let slack = try JSONDecoder().decode(ContaDeConector.self, from: Data(json.utf8))
        #expect(slack.etiquetas == ["Loja", "lembretes"])
        #expect(slack.resumo == "DM com pedro · escrita pede aprovação")
        let mcp = ContaDeConector(id: "m", kind: "mcp", name: "Tarefas", meta: ["transporte": .texto("http"), "url": .texto("https://mcp.linear.app/mcp"), "ferramentas": .numero(23)], approve_writes: false)
        #expect(mcp.resumo == "23 ferramentas · https://mcp.linear.app/mcp · escrita livre")
        #expect(mcp.marca == "linear")
    }

    @Test func aMarcaMaisEspecificaVence() throws {
        #expect(Marcas.de("mcp", pistas: ["Google Drive da loja"]) == "googledrive")
        #expect(Marcas.de("mcp", pistas: ["Agenda", nil, "https://calendar.google.com/mcp"]) == "googlecalendar")
        #expect(Marcas.de("mcp", pistas: ["x", "metis-brain"]) == "metis")
        #expect(Marcas.de("mcp", pistas: ["Brainstorm"]) == "modelcontextprotocol")
        #expect(Marcas.de("github") == "github")
        #expect(Marcas.escura("181717") && Marcas.escura("000000") && !Marcas.escura("FF4A00"))
        // Toda marca das regras tem desenho no arquivo.
        struct D: Decodable { var titulo: String; var cor: String; var desenho: String }
        let arquivo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Recursos/marcas.json").standardizedFileURL
        let desenhos = try JSONDecoder().decode([String: D].self, from: Data(contentsOf: arquivo))
        #expect(Marcas.regras.map(\.marca).filter { $0 != "slack" && desenhos[$0] == nil } == [])
    }

    @Test func oFormularioDoMcp() {
        var novo = NovoMcp()
        #expect(!novo.pronto)
        novo.usar(ServidorDoCatalogo(nome: "io.x/tarefas", titulo: "", remotos: [.init(tipo: "sse", url: "https://a/sse"), .init(tipo: "streamable-http", url: "https://a/mcp")]))
        #expect(novo.nome == "tarefas" && novo.url == "https://a/mcp" && novo.pronto)
        novo.entrada = .token
        #expect(!novo.pronto)
        novo.token = " t "
        #expect(novo.corpo["token"] as? String == "t")
        novo.usar(ServidorDoCatalogo(nome: "io.x/local", titulo: "Local", pacotes: [.init(comando: "npx -y local", env: [.init(nome: "CHAVE"), .init(nome: "URL")])]))
        #expect(novo.transporte == .stdio && novo.ambiente == "CHAVE=\nURL=")
        // O token do formulário de endereço não vai junto com o comando.
        #expect(novo.corpo["token"] == nil && novo.corpo["url"] == nil && novo.corpo["comando"] as? String == "npx -y local")
    }

    @Test func aChamadaEmUmaLinha() throws {
        let json = #"[{"id":1,"ts":1,"who":"Atena","tool":"t","account":"","args":{"b":2,"a":"x","c":{"d":true}},"status":"rodando","detail":"","ms":0},{"id":2,"ts":1,"tool":"t","args":"solto","status":"ok"}]"#
        let c = try JSONDecoder().decode([ChamadaDaCentral].self, from: Data(json.utf8))
        #expect(c[0].argumentos == #"a: x · b: 2 · c: {"d":true}"#)
        #expect(c[0].rotulo == "rodando…")
        #expect(c[1].argumentos == "solto")
    }
}
