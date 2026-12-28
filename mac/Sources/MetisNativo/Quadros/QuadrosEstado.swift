import AppKit
import MetisNucleo
import SwiftUI

/// Os quadros: a lista, o aberto, o que está escolhido e a gravação. Cada mudança grava sozinha 800 ms depois; se o
/// Obsidian salvou no meio, o núcleo recusa e a tela relê.
@MainActor @Observable
final class QuadrosEstado {
    enum Gravacao: Equatable { case salvo, esperando, salvando, erro(String) }

    @ObservationIgnored unowned let app: EstadoApp
    private(set) var lista: [ResumoDoQuadro]?
    private(set) var erro: String?
    private(set) var aberto: String?
    private(set) var info: QuadroAberto?
    private(set) var quadro = Quadro()
    private(set) var gravacao = Gravacao.salvo
    var escolhido: String?
    var editando: String?
    var adicionando = false
    var criando = false
    var camera = Camera()
    var tela = CGSize.zero
    /// O cartão que está sendo ligado e onde o mouse está (no mundo).
    var ligando: (de: String, lado: LadoDoCartao, ate: PontoDaCena, alvo: String?)?
    /// A conversa que recebe a nota arrastada, se soltar agora.
    var alvoDaNota: String?

    @ObservationIgnored private var cameras: [String: Camera] = [:]
    @ObservationIgnored private var base = 0.0
    @ObservationIgnored private var versao = 0
    @ObservationIgnored private var gravada = 0
    @ObservationIgnored private var espera: Task<Void, Never>?
    @ObservationIgnored private var gravando: Task<Void, Never>?
    // Desfazer.
    private var antes: [Quadro] = []
    private var depois: [Quadro] = []
    var podeDesfazer: Bool { !antes.isEmpty }
    var podeRefazer: Bool { !depois.isEmpty }

    init(app: EstadoApp) { self.app = app }

    // MARK: Ler

    func ler() async {
        guard let nucleo = app.nucleo else { return }
        do {
            let r = try await nucleo.quadros()
            if r != lista { lista = r }
            erro = nil
            guard let aberto else {
                let ultimo = Preferencias.casa.string(forKey: "quadros.ultimo")
                if let q = r.first(where: { $0.nome == app.pedido.documento }) ?? r.first(where: { $0.path == ultimo }) ?? r.first { await abrir(q.path) }
                return
            }
            // O Obsidian salvou o quadro aberto e não há mudança nossa por gravar: relê.
            if gravacao == .salvo, let q = r.first(where: { $0.path == aberto }), q.alterado > base + 0.001 { await reler(aberto) }
        } catch { if !Task.isCancelled { erro = error.localizedDescription } }
    }

    func abrir(_ caminho: String) async {
        if caminho == aberto, info != nil { return }
        await gravarAgora()
        if let aberto { cameras[aberto] = camera }
        (aberto, info, escolhido, editando, adicionando) = (caminho, nil, nil, nil, false)
        (antes, depois) = ([], [])
        Preferencias.casa.set(caminho, forKey: "quadros.ultimo")
        await reler(caminho)
        if let c = cameras[caminho] { camera = c } else { enquadrar() }
    }

    private func reler(_ caminho: String) async {
        guard let nucleo = app.nucleo else { return }
        do {
            let q = try await nucleo.quadro(caminho)
            guard aberto == caminho else { return }
            (info, quadro, base, versao, gravada, gravacao, erro) = (q, q.canvas, q.alterado, 0, 0, .salvo, nil)
        } catch { if aberto == caminho { erro = error.localizedDescription } }
    }

    func criar(_ projeto: String, _ nome: String) async throws {
        guard let nucleo = app.nucleo else { return }
        let q = try await nucleo.novoQuadro(projeto, nome)
        lista = try? await nucleo.quadros()
        await abrir(q.path)
    }

    // MARK: Mudar e gravar

    /// Toda mudança passa por aqui. `continua`: faz parte do mesmo gesto (um arrasto é um passo só no desfazer).
    func mudar(continua: Bool = false, _ f: (inout Quadro) -> Void) {
        var novo = quadro
        f(&novo)
        guard novo != quadro else { return }
        if !continua { antes = antes.suffix(79) + [quadro]; depois = [] }
        por(novo)
    }

    /// Guarda o ponto de volta antes de um gesto com várias mudanças.
    func marcar() { if antes.last != quadro { antes = antes.suffix(79) + [quadro]; depois = [] } }

    func desfazer() { guard let q = antes.popLast() else { return }; depois.append(quadro); por(q) }
    func refazer() { guard let q = depois.popLast() else { return }; antes.append(quadro); por(q) }

    private func por(_ q: Quadro) {
        quadro = q
        if let e = escolhido, q.cartao(e) == nil, !q.ligacoes.contains(where: { $0.id == e }) { escolhido = nil }
        versao += 1
        if gravacao != .salvando { gravacao = .esperando }
        espera?.cancel()
        espera = Task {
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { await gravar() }
        }
    }

    func gravarAgora() async { espera?.cancel(); await gravar() }

    private func gravar() async {
        await gravando?.value
        guard let nucleo = app.nucleo, let caminho = aberto, info != nil, gravada < versao else { return }
        let (v, q) = (versao, quadro)
        gravacao = .salvando
        let tarefa = Task {
            do {
                let r = try await nucleo.salvar(q, em: caminho, base: base)
                guard aberto == caminho else { return }
                (base, gravada) = (r.alterado, v)
                info?.notas.merge(r.notas) { $1 }
                gravacao = gravada == versao ? .salvo : .esperando
                if let i = lista?.firstIndex(where: { $0.path == caminho }) { lista?[i].itens = q.cartoes.count; lista?[i].alterado = r.alterado }
            } catch ErroNucleo.http(409, _) {
                app.avisarAqui("O quadro mudou no Obsidian: recarreguei.")
                if aberto == caminho { (antes, depois) = ([], []); await reler(caminho) }
            } catch { gravacao = .erro(error.localizedDescription) }
        }
        gravando = tarefa
        await tarefa.value
    }

    func tentarDeNovo() { Task { await gravar() } }

    // MARK: Cartões

    var centro: PontoDaCena { let c = camera.noMundo(CGPoint(x: tela.width / 2, y: tela.height / 2)); return PontoDaCena(c.x, c.y) }

    @discardableResult
    func por(_ formato: String, _ tipo: CartaoDoQuadro.Tipo, em p: PontoDaCena? = nil, texto: String? = nil, arquivo: String? = nil, url: String? = nil, nome: String? = nil) -> String {
        let c = CartaoDoQuadro(formato, em: quadro.lugarLivre(perto: p ?? centro, tipo.tamanho, grupo: tipo == .grupo), texto: texto, arquivo: arquivo, url: url, nome: nome)
        mudar { $0.por(c) }
        (escolhido, adicionando) = (c.id, false)
        return c.id
    }

    func porSessao(_ s: Sessao, em p: PontoDaCena? = nil) { por("text", .sessao, em: p, texto: textoDaSessao(s)) }

    private func textoDaSessao(_ s: Sessao, titulo: String? = nil) -> String {
        let nome = s.agent.flatMap { id in app.agentes.first { $0.id == id }?.name } ?? titulo ?? s.title
        let sinal = ["claude": "✻", "codex": "◇"][s.kind] ?? ">_"
        return MarcaDoCartao.sessao(id: s.id, titulo: nome, tipo: s.kind, pasta: s.cwd, agente: s.agent).escrever("\(sinal) **\(nome)** · `\(Formato.caminhoCurto(s.cwd))`\n\nSessão da MÊTIS: abre no app.")
    }

    func porTarefa(_ t: Tarefa) {
        por("text", .tarefa, texto: MarcaDoCartao.tarefa(projeto: t.projeto, id: t.id).escrever("**Tarefa** · \(t.projeto)\n\n- [\(t.state == .concluida ? "x" : " ")] \(t.text)\n\nTarefa do kanban da MÊTIS."))
    }

    func porNota(_ a: AchadoDoBrain) { info?.notas[a.path] = a; por("file", .nota, arquivo: a.path) }

    /// Texto ou endereço solto (ou colado) no quadro.
    func porTexto(_ t: String, em p: PontoDaCena? = nil) {
        let limpo = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return }
        if EnderecoDoCartao.parece(limpo) { por("link", .link, em: p, url: Endereco.normalizar(limpo)) } else { por("text", .solta, em: p, texto: limpo) }
    }

    func porSolta(em p: PontoDaCena? = nil) { editando = por("text", .solta, em: p, texto: "") }

    /// Uma conversa nova na pasta do projeto, já num cartão.
    func novaConversa(_ tipo: String = "claude", agente: Agente? = nil) {
        let p = centro, pasta = app.inicio.projetos.first { $0.name == info?.projeto }?.directory.nadaSeVazio ?? "~"
        app.pedir { [self] nucleo in
            let s = try await nucleo.criarSessao(NovaSessao(kind: agente?.cli ?? tipo, cwd: pasta, agent: agente?.id))
            app.sessoes[s.id] = s
            porSessao(s, em: p)
        }
    }

    /// A sessão do cartão acabou: outra na mesma pasta, com o mesmo agente, e o cartão aponta para ela.
    func reabrir(_ id: String) {
        guard let m = quadro.cartao(id)?.sessao else { return }
        app.pedir { [self] nucleo in
            let s = try await nucleo.criarSessao(NovaSessao(kind: m.tipo, cwd: m.pasta, agent: m.agente))
            app.sessoes[s.id] = s
            mudar { $0.mudar(id) { $0.texto = textoDaSessao(s, titulo: m.titulo) } }
        }
    }

    func tirarEscolhido() {
        guard let e = escolhido else { return }
        mudar { $0.tirar(e) }
        (escolhido, editando) = (nil, nil)
    }

    // MARK: Ligar

    func ligar(_ de: String, _ ladoDe: LadoDoCartao, _ para: String, _ ladoPara: LadoDoCartao) {
        guard let a = quadro.cartao(de), let b = quadro.cartao(para) else { return }
        if a.tipo == .nota, b.tipo == .sessao { return darContexto(nota: de, sessao: para, lados: (ladoDe, ladoPara)) }
        if b.tipo == .nota, a.tipo == .sessao { return darContexto(nota: para, sessao: de, lados: (ladoPara, ladoDe)) }
        if let igual = quadro.ligacoes.first(where: { $0.de == de && $0.para == para }) { escolhido = igual.id; return }
        let l = LigacaoDoQuadro(de: de, ladoDe, para: para, ladoPara)
        mudar { $0.ligacoes.append(l) }
        escolhido = l.id
    }

    /// Nota ligada a uma conversa: a conversa recebe a nota para ler.
    func darContexto(nota: String, sessao: String, lados: (LadoDoCartao, LadoDoCartao)? = nil) {
        guard let n = quadro.cartao(nota), let s = quadro.cartao(sessao)?.sessao else { return }
        let agente = s.tipo != "shell"
        if let igual = quadro.ligacoes.first(where: { [$0.de, $0.para] == [nota, sessao] || [$0.para, $0.de] == [nota, sessao] }) {
            if agente, igual.rotulo == nil { mudar { $0.mudar(ligacao: igual.id) { $0.rotulo = "contexto" } } }
        } else { mudar { $0.ligacoes.append(LigacaoDoQuadro(de: nota, lados?.0, para: sessao, lados?.1, rotulo: agente ? "contexto" : nil)) } }
        guard agente else { return app.avisarAqui("Ligada no quadro. Uma nota só vira contexto numa conversa do Claude ou do Codex.") }
        guard app.sessoes[s.id]?.viva == true else { return app.avisarAqui("Essa conversa terminou: abra de novo pelo cartão e ligue a nota outra vez.") }
        app.pedir { [app] nucleo in
            try await nucleo.ligarNota(n.arquivo, a: s.id)
            app.avisarAqui("\(s.titulo) recebeu a nota como contexto.")
        }
    }

    // MARK: Câmera

    static let limites = 0.2...2.0

    func enquadrar() {
        guard let r = Retangulo.juntar(quadro.cartoes.map(\.lugar)) else { camera = Camera(escala: 1, x: tela.width / 2, y: tela.height / 2); return }
        camera = .enquadrar(CGRect(x: r.x, y: r.y, width: r.largura, height: r.altura), em: tela, folga: 60, ate: 1)
    }

    func ir(a id: String) {
        guard let r = quadro.cartao(id)?.lugar else { return }
        let k = min(max(camera.escala, 0.6), (tela.width - 80) / r.largura, (tela.height - 80) / r.altura, 2)
        withAnimation(.smooth(duration: 0.35)) { camera = Camera(escala: k, x: tela.width / 2 - r.meio.x * k, y: tela.height / 2 - r.meio.y * k) }
        escolhido = id
    }

    func aproximar(_ f: Double, em p: CGPoint? = nil) { camera.aproximar(f, em: p ?? CGPoint(x: tela.width / 2, y: tela.height / 2), limites: Self.limites) }

    /// O cartão embaixo do ponto do mundo (o de cima primeiro; o grupo por último).
    func cartao(em p: PontoDaCena, menos: String? = nil) -> CartaoDoQuadro? {
        let achados = quadro.cartoes.filter { $0.id != menos && $0.lugar.tem(p) }
        return achados.last { $0.tipo != .grupo } ?? achados.last
    }

    func atender(_ p: Pedido) {
        guard !atendeu, info != nil else { return }
        atendeu = true
        if p.modo == "adicionar" { adicionando = true }
        if let c = p.cartao, let achado = quadro.cartoes.first(where: { Kanban.dobrar($0.resumo).contains(Kanban.dobrar(c)) }) { ir(a: achado.id) }
        for t in p.mandar { porTexto(t) }
    }
    @ObservationIgnored private var atendeu = false
}
