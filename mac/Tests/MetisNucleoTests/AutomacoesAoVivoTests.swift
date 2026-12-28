import Foundation
@testable import MetisNucleo
import Testing

/// As automações contra o núcleo isolado (`mac/scripts/ao-vivo.sh Automacoes`): nenhum agente nem conector de verdade roda.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] != nil))
struct AutomacoesAoVivoTests {
    private let nucleo = Nucleo(runtime: Runtime(url: ProcessInfo.processInfo.environment["METIS_TESTE_URL"] ?? "", token: ProcessInfo.processInfo.environment["TOKEN"] ?? ""))

    /// Espera a execução acabar.
    private func acabar(_ n: Int) async throws -> ExecucaoDaAutomacao {
        for _ in 0..<120 {
            let e = try await nucleo.execucao(n)
            if e.resumo.estado != .rodando { return e }
            try await Task.sleep(for: .milliseconds(150))
        }
        Issue.record("a execução \(n) não acabou")
        return try await nucleo.execucao(n)
    }

    /// Dois números, a soma e um desvio pela condição.
    private func montar(_ d: inout DesenhoDaAutomacao) -> (ler: String, somar: String, tem: String) {
        let ler = d.por(PassoDaAutomacao(.codigo, titulo: "Ler", ["codigo": .texto("saida = [{'v': 2}, {'v': 3}]\n")]), .depois(DesenhoDaAutomacao.gatilho, nil), centro: PontoDaCena(0, 0))
        let somar = d.por(PassoDaAutomacao(.codigo, titulo: "Somar", ["codigo": .texto("saida = {'total': sum(x['v'] for x in entrada)}\n")]), .depois(ler, nil), centro: PontoDaCena(0, 0))
        let tem = d.por(PassoDaAutomacao(.condicao, titulo: "Passou?", ["regra": .texto("{{Somar.total}} > 4")]), .depois(somar, nil), centro: PontoDaCena(0, 0))
        _ = d.por(PassoDaAutomacao(.esperar, titulo: "Nunca", ["minutos": .numero(1)]), .depois(tem, .nao), centro: PontoDaCena(0, 0))
        return (ler, somar, tem)
    }

    @Test func oRascunhoVaiEVoltaNaMesmaOrdem() async throws {
        let r = try await nucleo.criarAutomacao("Prova da ordem \(Quadro.idNovo().prefix(6))")
        #expect(r.situacao == .rascunho && r.gatilho?.tipo == .manual)
        var d = try await nucleo.automacao(r.id).rascunho
        let ids = montar(&d)
        // um campo que a tela não conhece, posto à mão no arquivo
        d.mudar(ids.somar) { $0["anotacao_minha"] = .objeto(["z": .numero(1), "a": .texto("dois")]) }
        d.notas.append(NotaDaAutomacao(em: PontoDaCena(10, 300)))
        let salvo = try await nucleo.salvarAutomacao(r.id, d)
        #expect(salvo.alterado > 0 && salvo.publicada == nil)
        let volta = try await nucleo.automacao(r.id)
        #expect(volta.rascunho.passo(ids.somar)?.campos == d.passo(ids.somar)?.campos)
        #expect(volta.rascunho.passo(ids.somar)?.campos.chaves == d.passo(ids.somar)?.campos.chaves)
        #expect(volta.rascunho.ligacoes.count == 4 && volta.rascunho.notas.count == 1)
        let yaml = try String(contentsOfFile: volta.arquivo, encoding: .utf8)
        let de = try #require(yaml.range(of: "anotacao_minha:"))
        #expect(yaml[de.upperBound...].firstRange(of: "z: 1")!.lowerBound < yaml[de.upperBound...].firstRange(of: "a: dois")!.lowerBound)
        try await nucleo.arquivarAutomacao(r.id)
        #expect(try await !nucleo.automacoes().contains { $0.id == r.id })
    }

    @Test func testaPublicaEVoltaAVersao() async throws {
        let r = try await nucleo.criarAutomacao("Prova do teste \(Quadro.idNovo().prefix(6))")
        var d = try await nucleo.automacao(r.id).rascunho
        let ids = montar(&d)
        _ = try await nucleo.salvarAutomacao(r.id, d)
        let e = try await acabar(try await nucleo.testarAutomacao(r.id))
        #expect(e.resumo.estado == .ok && e.resumo.teste && e.passos[ids.somar]?.saida?["total"]?.numero == 5)
        #expect(e.passos[ids.ler]?.itens == 2 && e.passo(.pulado) != nil)
        #expect(e.desenho.ligacoes.filter { e.desenho.acesa($0, e.passos) }.count == 3)
        // só um passo, com a entrada da execução de antes
        let um = try await acabar(try await nucleo.testarAutomacao(r.id, passo: ids.somar, execucao: e.resumo.id))
        #expect(um.passos[ids.somar]?.estado == .ok && um.passos[ids.somar]?.saida?["total"]?.numero == 5)

        let v1 = try await nucleo.publicarAutomacao(r.id)
        #expect(v1.publicada == 1 && !v1.mudou && !v1.ativa)
        d.mudar(ids.tem) { $0["regra"] = .texto("{{Somar.total}} > 40") }
        #expect(try await nucleo.salvarAutomacao(r.id, d).mudou)
        #expect(try await nucleo.automacao(r.id).diferenca.contains("+  regra: '{{Somar.total}} > 40'"))
        #expect(try await nucleo.publicarAutomacao(r.id).publicada == 2)
        let versoes = try await nucleo.automacao(r.id).versoes
        #expect(versoes.map(\.numero) == [2, 1])
        #expect(try await nucleo.publicarAutomacao(r.id, versao: versoes[1].id).publicada == 3)
        #expect(try await nucleo.automacao(r.id).publicada?.passo(ids.tem)?.texto("regra") == "{{Somar.total}} > 4")
        #expect(try await nucleo.ativarAutomacao(r.id, true).situacao == .ativa)
        let real = try await acabar(try await nucleo.rodarAutomacao(r.id))
        #expect(real.resumo.estado == .ok && !real.resumo.teste)
        #expect(try await nucleo.execucoes(r.id).count == 3)
        try await nucleo.arquivarAutomacao(r.id)
    }

    @Test func oErroDizACausaERepeteDaqui() async throws {
        let r = try await nucleo.criarAutomacao("Prova do erro \(Quadro.idNovo().prefix(6))")
        var d = try await nucleo.automacao(r.id).rascunho
        let ids = montar(&d)
        d.mudar(ids.somar) { $0["codigo"] = .texto("saida = entrada['nada']\n") }
        _ = try await nucleo.salvarAutomacao(r.id, d)
        let e = try await acabar(try await nucleo.testarAutomacao(r.id))
        #expect(e.resumo.estado == .erro && e.passo(.erro) == ids.somar)
        #expect(e.resumo.erroCurto?.hasPrefix("Somar: TypeError") == true, "\(e.resumo.erroCurto ?? "")")
        d.mudar(ids.somar) { $0["codigo"] = .texto("saida = {'total': 9}\n") }
        _ = try await nucleo.salvarAutomacao(r.id, d)
        let de = try await acabar(try await nucleo.reexecutar(e.resumo.id, desde: ids.somar))
        #expect(de.resumo.estado == .ok && de.passos[ids.somar]?.saida?["total"]?.numero == 9)
        try await nucleo.arquivarAutomacao(r.id)
    }

    @Test func oCatalogoAsEstrategiasEON8n() async throws {
        let c = try await nucleo.catalogoDasAutomacoes()
        #expect(c.ferramenta("brain_buscar")?.grupo.nome == "Brain" && c.agentes.contains { $0.nome == "Aurora" })
        let s = try await nucleo.estrategias()
        let uma = try #require(s.first { $0.id == "melhor-de-n" })
        #expect(s.count == 4 && uma.parametros.contains { $0.tipo == "numero" })
        var p = JSONEmOrdem.Campos()
        for x in uma.parametros { p[x.id] = x.tipo == "texto" ? .texto("Trocar o checkout") : x.tipo == "pasta" ? .texto("/tmp") : x.padrao }
        let id = try await nucleo.criarDaEstrategia(uma.id, p)
        #expect(try await nucleo.automacao(id).rascunho.passos.contains { $0.tipo == .agente })
        try await nucleo.arquivarAutomacao(id)
        let fluxo = #"{"name":"Do n8n","nodes":[{"name":"Webhook","type":"n8n-nodes-base.webhook","position":[0,0],"parameters":{}},{"name":"Espera","type":"n8n-nodes-base.wait","position":[200,0],"parameters":{"amount":5,"unit":"minutes"}}],"connections":{"Webhook":{"main":[[{"node":"Espera","type":"main","index":0}]]}}}"#
        let proposta = try await nucleo.importarDoN8n(try #require(JSONEmOrdem.ler(fluxo)))
        #expect(proposta.nome == "Do n8n" && proposta.desenho.passos.contains { $0.tipo == .esperar } && !proposta.revisar.isEmpty)
    }
}
