import Foundation
@testable import MetisNucleo
import Testing

private func projeto(_ nome: String, _ estagio: String, objetivo: String? = nil) -> ProjetoDoQuadro {
    ProjetoDoQuadro(name: nome, path: "", stage: estagio, area: "", updated: "", directory: "", tasks: [:], next: [], objetivo: objetivo)
}

@Suite struct ProjetosTests {
    private let todos = [projeto("Funis", "pausado"), projeto("Loja", "construindo", objetivo: "Vender pelo site próprio"), projeto("Ação", "inventado"), projeto("Portal", "construindo"), projeto("SDR", "planejando")]

    @Test func porEstagioComOQueEstaEmObraPrimeiro() {
        let g = Projetos.grupos(todos, busca: "")
        #expect(g.map(\.rotulo) == ["Construindo", "Planejando", "Pausado", "Sem estágio"])
        #expect(g[0].projetos.map(\.name) == ["Loja", "Portal"] && g[3].projetos.map(\.name) == ["Ação"])
    }

    @Test func aBuscaOlhaNomeEObjetivoSemAcento() {
        #expect(Projetos.grupos(todos, busca: " acao ").flatMap(\.projetos).map(\.name) == ["Ação"])
        #expect(Projetos.grupos(todos, busca: "PROPRIO").flatMap(\.projetos).map(\.name) == ["Loja"])
        #expect(Projetos.grupos(todos, busca: "nada disso").isEmpty)
    }

    @Test func abreOUltimoOuOPrimeiroEmConstrucao() {
        #expect(Projetos.aAbrir(todos, ultimo: "SDR") == "SDR")
        #expect(Projetos.aAbrir(todos, ultimo: "apagado") == "Loja")
        #expect(Projetos.aAbrir([projeto("Só", "ideia")], ultimo: nil) == "Só")
        #expect(Projetos.aAbrir([], ultimo: "SDR") == nil)
    }

    @Test func projetoNovoSoComOQuePrecisa() {
        var n = NovoProjeto()
        #expect(!n.pronto && n.nomeDaPasta == "nome-do-projeto")
        n.nome = "  Portal do Aluno: Edição 2 "
        #expect(n.pronto && n.nomeDaPasta == "portal-do-aluno-edicao-2")
        n.codigo = .pasta
        #expect(!n.pronto)
        n.pasta = "~/x"
        #expect(n.pronto && n.corpo["codigo"] as? String == "pasta" && n.corpo["nome"] as? String == "Portal do Aluno: Edição 2")
    }

    @Test func oRoadmapDaNota() throws {
        let json = #"{"projeto": "Loja", "titulo": "Roadmap de Loja", "caminho": "01-PROJETOS/Loja/Roadmap de Loja.md", "existe": true, "atualizado": "2026-12-20", "nota": "Loja", "secoes": [{"chave": "anotacoes", "titulo": "📝 Anotações", "dica": "o que você viu", "texto": "- a"}, {"chave": "ideias", "titulo": "Ideias", "dica": "o que pode vir", "texto": ""}]}"#
        let r = try JSONDecoder().decode(Roadmap.self, from: Data(json.utf8))
        #expect(r.preenchidas == 1 && r.secoes[0].nome == "Anotações" && r.secoes[1].nome == "Ideias")
        #expect(r.secoes[1].convite == "O que pode vir." && r.secoes[0].simbolo != r.secoes[1].simbolo)
    }
}

@Suite struct CopiaDeArtefatoTests {
    private func copia(_ id: String = "abc123def", slug: String = "", faltando: [String] = [], desatualizado: Bool = false, quando: String = "2026-12-23T10:42:00") -> CopiaDeArtefato {
        CopiaDeArtefato(id: id, slug: slug, url: "https://claude.ai/artifact/\(id)", titulo: " Painel de conversão ", chave: "k", faltando: faltando, desatualizado: desatualizado,
                        cwd: "/Users/p/projetos/loja", versao: "3", atualizado: quando, entrada: "index.html", pronto: true)
    }

    @Test func oAvisoDizOQueFalta() {
        #expect(copia().aviso == nil && !copia().incompleto)
        #expect(copia(faltando: ["a.css"]).aviso == "Faltou um arquivo que o agente publicou do disco (a.css).")
        #expect(copia(faltando: ["a.css", "b.js"]).aviso?.hasPrefix("Faltaram 2 arquivos") == true)
        #expect(copia(desatualizado: true).aviso?.contains("atrás da versão") == true)
    }

    @Test func quandoEmPalavras() throws {
        let agora = try #require(CopiaDeArtefato.data("2026-12-23T20:00:00"))
        #expect(copia().quando(agora: agora) == "hoje, 10:42")
        #expect(copia(quando: "2026-12-22T18:05:00").quando(agora: agora) == "ontem, 18:05")
        #expect(copia(quando: "").quando(agora: agora) == "")
        // Com fração de segundo e fuso, como o servidor de artefatos devolve.
        #expect(CopiaDeArtefato.data("2026-12-23T13:42:00.123456+00:00") != nil && CopiaDeArtefato.data("2026-12-23T13:42:00Z") != nil)
    }

    @Test func achaPeloLinkOuPeloSlugEBusca() {
        let copias = [copia(), copia("zzz999zzz", slug: "mapa")]
        #expect(CopiaDeArtefato.achar(copias, "https://claude.ai/artifact/zzz999zzz")?.id == "zzz999zzz")
        #expect(CopiaDeArtefato.achar(copias, "mapa")?.id == "zzz999zzz" && CopiaDeArtefato.achar(copias, "") == nil)
        #expect(CopiaDeArtefato.filtrar(copias, busca: "CONVERSAO").count == 2 && CopiaDeArtefato.filtrar(copias, busca: "outra").isEmpty)
        #expect(copias[0].nome == "Painel de conversão" && copias[0].lugar == "loja")
    }

    @Test func aPaginaVaiPelaChaveSemToken() {
        var c = copia()
        c.chave = "a/b"
        c.entrada = "site/página 1.html"
        let url = Nucleo(runtime: Runtime(url: "http://127.0.0.1:1", token: "segredo")).pagina(do: c)?.absoluteString
        #expect(url == "http://127.0.0.1:1/artefatos/ver/a%2Fb/site/p%C3%A1gina%201.html")
    }

    @Test func oEventoAvisaATela() {
        #expect(Evento.ler(Data(#"{"type": "artefatos"}"#.utf8)) == .mudou(.artefatos))
    }
}
