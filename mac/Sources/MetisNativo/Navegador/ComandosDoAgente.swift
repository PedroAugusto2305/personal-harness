import AppKit
import MetisNucleo

/// Os comandos `navegador_*` dos agentes na MÊTIS nativa (o `handleBrowserCommand` do App.tsx). O
/// núcleo (browser_bridge) manda o pedido a todas as janelas; esta pergunta ao núcleo quem é o dono
/// e, se não for ela, recusa na hora (a recusa só vale se todas recusarem).
extension Navegador {
    func receber(_ comando: ComandoNavegador) {
        guard let nucleo else { return }
        Task {
            let resposta: (ok: Bool, valor: JSONValor?, erro: String?)
            let dono = try? await nucleo.donoDoNavegador()
            if let dono { self.dono = dono }
            if dono == nil {
                resposta = (false, nil, RegraDoNavegador.semResposta)
            } else if !RegraDoNavegador.nativaAtende(dono) {
                resposta = (false, nil, RegraDoNavegador.recusaDaNativa)
            } else {
                do {
                    resposta = (true, try await executar(comando), nil)
                } catch {
                    resposta = (false, nil, error.localizedDescription)
                }
            }
            try? await nucleo.responderNavegador(comando.id, ok: resposta.ok, resultado: resposta.valor, erro: resposta.erro)
        }
    }

    private func sobre(_ aba: AbaWeb) -> [String: JSONValor] {
        ["aba": .texto(aba.id), "url": .texto(aba.url == "about:blank" ? "about:blank" : aba.url), "titulo": .texto(aba.titulo ?? "")]
    }

    /// Um comando, como a tela React faz: a aba pedida (ou a escolhida da worktree do agente), a página
    /// pronta, a ação pelo `window.__metis` do browser.js e a resposta com a aba, o endereço e o título.
    func executar(_ comando: ComandoNavegador) async throws -> JSONValor {
        let raiz = Worktree.raiz(de: comando.cwd)
        let args = comando.args
        let pedida = args["aba"]?.texto

        func escolhida() throws -> AbaWeb? {
            if let pedida {
                guard let achada = aba(pedida) else { throw ErroDaPagina("a aba \(pedida) não existe (veja navegador_abas)") }
                return achada
            }
            return ativa(em: raiz)
        }
        func tocar(_ aba: AbaWeb) {
            ativa[aba.raiz] = aba.id
            aba.agenteEm = Date()
        }

        if comando.action == "abas" {
            let ativaAgora = try escolhida()?.id
            return .lista(abas(em: raiz).map { aba in
                var item = sobre(aba)
                item["ativa"] = .bool(aba.id == ativaAgora)
                item["perfil"] = .texto(aba.perfil.nome)
                return .objeto(item)
            })
        }
        if comando.action == "abrir" {
            let url = Endereco.normalizar(args["url"]?.texto ?? "")
            let atual = args["nova_aba"]?.verdadeiro == true ? nil : try escolhida()
            let aba: AbaWeb
            if let atual {
                aba = atual
                tocar(aba)
                try await pronta(aba)
                aba.carregar(url)
            } else {
                aba = abrir(url, raiz: raiz, fundo: true)
                tocar(aba)
                try await pronta(aba)
            }
            // O agente abriu uma página: o painel aparece ao lado (sem tirar o foco de onde você está).
            if !aberto { aberto = true }
            await assentar(aba)
            return .objeto(sobre(aba))
        }
        guard let aba = try escolhida() else {
            throw ErroDaPagina("Nenhuma aba do navegador nesta worktree: abra uma com navegador_abrir.")
        }
        tocar(aba)
        try await pronta(aba)
        switch comando.action {
        case "ler":
            var r = sobre(aba)
            r["texto"] = .texto(try await acao(aba, "ler", [:]).comoTexto)
            return .objeto(r)
        case "clicar", "digitar", "tecla", "escolher", "passar", "rolar":
            let feito = try await acao(aba, comando.action, args)
            await assentar(aba)
            var r = sobre(aba)
            r["feito"] = .texto(feito.comoTexto)
            return .objeto(r)
        case "ir":
            let qual = args["acao"]?.texto ?? ""
            switch qual {
            case "voltar": aba.voltar()
            case "avancar": aba.avancar()
            case "recarregar": aba.recarregar()
            default: throw ErroDaPagina("acao: voltar, avancar ou recarregar")
            }
            await assentar(aba)
            var r = sobre(aba)
            r["feito"] = .texto(qual)
            return .objeto(r)
        case "esperar":
            let segundos = min(30, max(1, args["segundos"]?.numero ?? 5))
            let inicio = Date()
            var busca: [String: JSONValor] = [:]
            busca["texto"] = args["texto"] ?? .nulo
            busca["seletor"] = args["seletor"] ?? .nulo
            while Date().timeIntervalSince(inicio) < segundos {
                if let achou = try? await acao(aba, "achar", busca), achou["achou"]?.verdadeiro == true {
                    var r = sobre(aba)
                    r["achou"] = .bool(true)
                    return .objeto(r)
                }
                try await Task.sleep(for: .milliseconds(250))
            }
            var r = sobre(aba)
            r["achou"] = .bool(false)
            return .objeto(r)
        case "foto":
            var r = sobre(aba)
            r["mime"] = .texto("image/jpeg")
            r["base64"] = .texto(try await aba.foto())
            return .objeto(r)
        case "console", "rede":
            var r: [String: JSONValor] = ["aba": .texto(aba.id)]
            if case .objeto(let o) = try await acao(aba, comando.action, args) { r.merge(o) { _, novo in novo } }
            return .objeto(r)
        case "js":
            return .objeto(["aba": .texto(aba.id), "valor": try await js(aba, args["codigo"]?.texto ?? "")])
        case "fechar":
            fechar(aba)
            return .objeto(["aba": .texto(aba.id)])
        default:
            throw ErroDaPagina("ação desconhecida: \(comando.action)")
        }
    }

    // MARK: - A página

    /// A página nasceu e responde a um script (até 12 s).
    private func pronta(_ aba: AbaWeb) async throws {
        let inicio = Date()
        while true {
            if (try? await aba.rodar("1", segundos: 3)) != nil { return }
            if Date().timeIntervalSince(inicio) > 12 { throw ErroDaPagina("a aba não ficou pronta em 12 s") }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    /// Depois de uma ação: um respiro e a espera da carga que ela possa ter disparado (até 15 s).
    private func assentar(_ aba: AbaWeb) async {
        try? await Task.sleep(for: .milliseconds(350))
        let inicio = Date()
        while aba.carregando && Date().timeIntervalSince(inicio) < 15 {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// A resposta de `window.__metis.agent / result`: o script devolve um texto JSON.
    private func resposta(_ aba: AbaWeb, _ script: String) async throws -> JSONValor? {
        let valor = try await aba.rodar(script)
        if let texto = valor as? String { return JSONValor.ler(texto) }
        return nil
    }

    /// Uma ação do agente dentro da página (ler, clicar, digitar…). O cursor anda antes das ações de
    /// mouse, então a resposta pode vir pendente e é buscada em seguida (o `agentAction` do browser.ts).
    private func acao(_ aba: AbaWeb, _ nome: String, _ args: [String: JSONValor], prazo: Double = 15) async throws -> JSONValor {
        let chamada = "window.__metis && window.__metis.agent ? window.__metis.agent(\(JSONValor.texto(nome).json), \(JSONValor.objeto(args).json)) : null"
        guard let primeira = try await resposta(aba, chamada) else {
            throw ErroDaPagina("a página ainda não está pronta (carregando ou em branco)")
        }
        return try await seguir(aba, primeira, prazo: prazo)
    }

    /// navegador_js: o código vai dentro de uma função no próprio script do evaluateJavaScript, que o
    /// CSP da página não bloqueia. Se não for uma expressão, cai no eval da página (o `agentJs`).
    private func js(_ aba: AbaWeb, _ codigo: String) async throws -> JSONValor {
        var expressao = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        while let ultimo = expressao.last, ultimo == ";" || ultimo.isWhitespace { expressao.removeLast() }
        let script = "window.__metis && window.__metis.value ? window.__metis.value(function () { return (\(expressao)\n); }) : null"
        if let primeira = try? await resposta(aba, script) {
            return try await seguir(aba, primeira, prazo: 15)
        }
        return try await acao(aba, "js", ["codigo": .texto(codigo)])
    }

    /// Segue a resposta até o fim. Se a página trocou no meio (um clique que navegou), conta como feita.
    private func seguir(_ aba: AbaWeb, _ primeira: JSONValor, prazo: Double) async throws -> JSONValor {
        var atual = primeira
        let inicio = Date()
        while let pendente = atual["pendente"]?.texto {
            if Date().timeIntervalSince(inicio) > prazo { throw ErroDaPagina("a página não terminou a ação a tempo") }
            try await Task.sleep(for: .milliseconds(120))
            let script = "window.__metis && window.__metis.result ? window.__metis.result(\(JSONValor.texto(pendente).json)) : null"
            guard let proxima = try? await resposta(aba, script) else { return .texto("feito; a página mudou") }
            atual = proxima
        }
        if atual["ok"]?.verdadeiro != true {
            if atual["perdido"]?.verdadeiro == true { return .texto("feito; a página mudou") }
            throw ErroDaPagina(atual["e"]?.texto ?? "a página recusou a ação")
        }
        return atual["v"] ?? .nulo
    }
}
