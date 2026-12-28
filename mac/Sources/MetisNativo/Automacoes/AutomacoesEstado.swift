import AppKit
import MetisNucleo
import SwiftUI

/// As automações (etapa 9e): a lista, a aberta com o rascunho, as execuções e o que está por cima do canvas. O canvas
/// edita o rascunho, que grava sozinho 600 ms depois; Testar roda o rascunho salvo em ensaio; só a publicada roda de verdade.
@MainActor @Observable
final class AutomacoesEstado {
    enum Gravacao: Equatable { case salvo, esperando, salvando, erro(String) }
    enum Modo { case editor, execucoes }
    enum Lado { case passo, entrada, saida }
    enum JeitoDeCriar: Hashable { case nome, frase, n8n, estrategia }

    @ObservationIgnored unowned let app: EstadoApp
    // O que o núcleo tem.
    private(set) var lista: [ResumoDaAutomacao]?
    private(set) var erroDaLista: String?
    private(set) var catalogo: CatalogoDasAutomacoes?
    private(set) var erroDoCatalogo: String?
    private(set) var estrategias: [EstrategiaDeAgentes] = []
    // A aberta.
    private(set) var aberta: String?
    private(set) var detalhe: DetalheDaAutomacao?
    private(set) var erroDaAberta: String?
    private(set) var rascunho: DesenhoDaAutomacao?
    private(set) var gravacao = Gravacao.salvo
    private(set) var execucoes: [ResumoDaExecucao] = []
    private(set) var guardadas: [Int: ExecucaoDaAutomacao] = [:]
    /// A execução escolhida em Execuções, o teste de agora no Editor e, sem ele, a última com dados (para o painel).
    private(set) var vista: Int?
    private(set) var teste: Int?
    private(set) var ultima: Int?
    // A tela.
    private(set) var modo = Modo.editor
    var escolhido: String?
    /// O passo aberto no painel da direita.
    var painel: String?
    var lado = Lado.passo
    var largo = false
    var emJson = false
    /// A gaveta de passos, com o lugar onde o novo entra.
    var gaveta: OndeEntra?
    var detalhes = false
    var criando: JeitoDeCriar?
    var estrategia: String?
    var editandoNota: String?
    private(set) var proposta: PropostaDeAutomacao?
    var ajustando = false
    /// O que está sendo feito agora ("testar", "publicar"…): o botão espera.
    private(set) var ocupado: String?
    var camera = Camera()
    var tela = CGSize.zero
    /// Puxando uma ligação: de onde, por que ramo e até onde (no mundo).
    var ligando: (de: String, ramo: Ramo?, ate: PontoDaCena, alvo: String?)?

    @ObservationIgnored private var conhecida = 0.0
    @ObservationIgnored private var versao = 0
    @ObservationIgnored private var gravada = 0
    @ObservationIgnored private var espera: Task<Void, Never>?
    @ObservationIgnored private var gravando: Task<Void, Never>?
    @ObservationIgnored private var adiados: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var ultimaMudanca: (grupo: String, em: Date)?
    private var antes: [DesenhoDaAutomacao] = []
    private var depois: [DesenhoDaAutomacao] = []
    var podeDesfazer: Bool { !antes.isEmpty }
    var podeRefazer: Bool { !depois.isEmpty }

    init(app: EstadoApp) { self.app = app }

    // MARK: O que aparece

    var editando: Bool { modo == .editor }
    /// Na proposta e em Execuções o desenho é só para ver.
    var mexe: Bool { editando && proposta == nil }
    var doTeste: ExecucaoDaAutomacao? { teste.flatMap { guardadas[$0] } }
    var daVista: ExecucaoDaAutomacao? { vista.flatMap { guardadas[$0] } }
    /// O que o canvas mostra.
    var desenho: DesenhoDaAutomacao? { editando ? proposta?.desenho ?? rascunho : daVista?.desenho ?? rascunho }
    var acesos: [String: PassoExecutado] { (editando ? doTeste : daVista)?.passos ?? [:] }
    /// De onde o painel tira a entrada e a saída.
    var doPainel: ExecucaoDaAutomacao? { editando ? doTeste ?? ultima.flatMap { guardadas[$0] } : daVista }
    var testando: Bool { doTeste?.resumo.estado == .rodando }
    var publicada: Int? { detalhe?.resumo.publicada }
    /// Há o que publicar.
    var mudou: Bool { publicada == nil || detalhe?.resumo.mudou == true || gravacao != .salvo }

    // MARK: Ler

    /// A cada 5 s com a tela aberta: a lista e o rascunho que mudou por fora (Pedir conserto, edição no arquivo).
    func ler() async {
        guard let nucleo = app.nucleo else { return }
        do {
            let r = try await nucleo.automacoes()
            if r != lista { lista = r }
            erroDaLista = nil
            if aberta == nil, let a = r.first(where: { $0.id == app.pedido.documento }) ?? r.first(where: { $0.id == Preferencias.casa.string(forKey: "automacoes.ultima") }) ?? r.first(where: { $0.erro == nil }) ?? r.first { await abrir(a.id) }
            if let a = r.first(where: { $0.id == aberta }), conhecida > 0, a.alterado > conhecida + 0.001, gravacao == .salvo {
                await reler(a.id)
                app.avisarAqui("O rascunho mudou fora da tela: recarreguei.")
            }
        } catch { if !Task.isCancelled { erroDaLista = error.localizedDescription } }
    }

    func lerCatalogo() async {
        guard let nucleo = app.nucleo else { return }
        do { (catalogo, erroDoCatalogo) = (try await nucleo.catalogoDasAutomacoes(), nil) } catch { if !Task.isCancelled { erroDoCatalogo = error.localizedDescription } }
        if estrategias.isEmpty { estrategias = (try? await nucleo.estrategias()) ?? [] }
    }

    func abrir(_ id: String) async {
        if id == aberta { if await salvarJa() { await reler(id) }; return }
        if !(await salvarJa()), case .erro(let e) = gravacao, let nome = rascunho?.nome { app.avisarAqui("As últimas mudanças em «\(nome)» não foram salvas: \(e)") }
        zerar()
        aberta = id
        Preferencias.casa.set(id, forKey: "automacoes.ultima")
        await reler(id)
        enquadrar()
        await lerExecucoes()
    }

    /// O clique no aviso de erro: a automação aberta nas execuções, com a última à vista.
    func mostrarErro(de id: String) { Task { await abrir(id); trocar(para: .execucoes) } }

    private func zerar() {
        espera?.cancel()
        (aberta, detalhe, erroDaAberta, rascunho, gravacao, conhecida, versao, gravada) = (nil, nil, nil, nil, .salvo, 0, 0, 0)
        (execucoes, guardadas, vista, teste, ultima, modo) = ([], [:], nil, nil, nil, .editor)
        (escolhido, painel, gaveta, detalhes, editandoNota, proposta, ajustando) = (nil, nil, nil, false, nil, nil, false)
        (antes, depois) = ([], [])
    }

    private func reler(_ id: String) async {
        guard let nucleo = app.nucleo else { return }
        do {
            let d = try await nucleo.automacao(id)
            guard aberta == id else { return }
            (detalhe, rascunho, conhecida, versao, gravada, gravacao, erroDaAberta) = (d, d.rascunho, d.resumo.alterado, 0, 0, .salvo, nil)
            if let e = escolhido, !existe(e) { escolhido = nil }
            if let p = painel, !existe(p) { painel = nil }
        } catch { if aberta == id { (detalhe, rascunho, erroDaAberta) = (nil, nil, error.localizedDescription) } }
    }

    /// Só as versões e a diferença, sem mexer no rascunho da tela.
    private func lerDetalhe() async {
        guard let nucleo = app.nucleo, let id = aberta, let d = try? await nucleo.automacao(id), aberta == id else { return }
        detalhe = d
    }

    private func existe(_ id: String) -> Bool {
        guard let d = desenho else { return false }
        return id == DesenhoDaAutomacao.gatilho || d.passo(id) != nil || d.notas.contains { $0.id == id } || d.ligacoes.contains { $0.id == id }
    }

    func lerExecucoes() async {
        guard let nucleo = app.nucleo, let id = aberta, let r = try? await nucleo.execucoes(id), aberta == id else { return }
        execucoes = r
        if !editando, vista == nil, let n = r.first?.id { await ver(n) }
        if painel != nil { await lerUltima() }
    }

    private func lerExecucao(_ n: Int) async {
        guard let nucleo = app.nucleo else { return }
        do { let e = try await nucleo.execucao(n); if e.resumo.automacao == aberta { guardadas[n] = e } } catch { if !Task.isCancelled { app.avisarAqui(error.localizedDescription) } }
    }

    /// Sem teste de agora, o painel usa a última execução terminada.
    private func lerUltima() async {
        guard editando, teste == nil, let n = (execucoes.first { $0.estado != .rodando } ?? execucoes.first)?.id else { return }
        ultima = n
        if guardadas[n] == nil { await lerExecucao(n) }
    }

    /// O núcleo avisa a cada passo: relê só o que está na tela, uma vez a cada tanto.
    func chegou(_ e: Evento) {
        guard lista != nil else { return }
        switch e {
        case .passoDaExecucao(let n): if [teste, vista, ultima].contains(n) { adiar("execucao\(n)", 120) { await self.lerExecucao(n) } }
        case .execucao(let n, let automacao, _, _):
            if [teste, vista, ultima].contains(n) { adiar("execucao\(n)", 120) { await self.lerExecucao(n) } }
            adiar("lista", 300) { await self.ler() }
            if automacao == aberta { adiar("execucoes", 300) { await self.lerExecucoes() } }
        case .automacaoPublicada(let id): adiar("lista", 300) { await self.ler() }; if id == aberta { adiar("detalhe", 200) { await self.lerDetalhe() } }
        default: break
        }
    }

    private func adiar(_ chave: String, _ ms: Int, _ f: @escaping @MainActor () async -> Void) {
        guard adiados[chave] == nil else { return }
        adiados[chave] = Task { try? await Task.sleep(for: .milliseconds(ms)); adiados[chave] = nil; await f() }
    }

    // MARK: Mudar e gravar

    /// Toda mudança no canvas e no painel passa por aqui. `grupo`: mudanças seguidas no mesmo campo (ou no mesmo arrasto)
    /// são um passo só no desfazer.
    func mudar(_ grupo: String? = nil, _ f: (inout DesenhoDaAutomacao) -> Void) {
        guard mexe, let atual = rascunho else { return }
        var novo = atual
        f(&novo)
        guard novo != atual else { return }
        let continua = grupo != nil && ultimaMudanca?.grupo == grupo && Date().timeIntervalSince(ultimaMudanca!.em) < 1.5
        if !continua { antes = antes.suffix(79) + [atual]; depois = [] }
        ultimaMudanca = grupo.map { ($0, Date()) }
        por(novo)
    }

    func mudar(passo id: String, _ campo: String, _ f: (inout PassoDaAutomacao) -> Void) { mudar("\(id).\(campo)") { $0.mudar(id, f) } }

    func desfazer() { guard let d = antes.popLast(), let r = rascunho else { return }; depois.append(r); ultimaMudanca = nil; por(d) }
    func refazer() { guard let d = depois.popLast(), let r = rascunho else { return }; antes.append(r); ultimaMudanca = nil; por(d) }

    private func por(_ d: DesenhoDaAutomacao) {
        rascunho = d
        if let e = escolhido, !existe(e) { escolhido = nil }
        if let p = painel, !existe(p) { painel = nil }
        versao += 1
        if gravacao != .salvando { gravacao = .esperando }
        espera?.cancel()
        espera = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { await gravar() } }
    }

    /// Falso: o núcleo recusou o desenho (o motivo está na gravação).
    @discardableResult
    func salvarJa() async -> Bool {
        espera?.cancel()
        await gravar()
        if case .erro = gravacao { return false }
        return true
    }

    private func gravar() async {
        await gravando?.value
        guard let nucleo = app.nucleo, let id = aberta, let d = rascunho, gravada < versao else { return }
        let v = versao
        gravacao = .salvando
        let tarefa = Task {
            do {
                let r = try await nucleo.salvarAutomacao(id, d)
                guard aberta == id else { return }
                (conhecida, gravada) = (r.alterado, v)
                gravacao = gravada == versao ? .salvo : .esperando
                aplicar(r)
                if detalhes { await lerDetalhe() }
            } catch { if aberta == id { gravacao = .erro(error.localizedDescription) } }
        }
        gravando = tarefa
        await tarefa.value
    }

    private func aplicar(_ r: ResumoDaAutomacao) {
        if let i = lista?.firstIndex(where: { $0.id == r.id }) { lista?[i] = r }
        if detalhe?.resumo.id == r.id { detalhe?.resumo = r }
    }

    // MARK: Ações

    private func agir(_ nome: String, _ f: @escaping @MainActor (Nucleo, String) async throws -> Void) {
        guard let nucleo = app.nucleo, let id = aberta, ocupado == nil else { return }
        ocupado = nome
        Task { defer { ocupado = nil }; do { try await f(nucleo, id) } catch { app.avisarAqui(error.localizedDescription) } }
    }

    /// Antes de testar ou publicar: o núcleo usa o rascunho salvo.
    private func pronto() async -> Bool {
        if await salvarJa() { return true }
        if case .erro(let e) = gravacao { app.avisarAqui("O rascunho não salvou: \(e)") }
        return false
    }

    func testar(passo: String? = nil) {
        let base = editando ? teste ?? ultima : vista
        agir("testar") { [self] nucleo, id in
            guard await pronto() else { return }
            let n = try await nucleo.testarAutomacao(id, passo: passo, execucao: passo == nil ? nil : base)
            modo = .editor
            if passo == nil { painel = nil }
            teste = n
            await lerExecucao(n)
        }
    }

    func reexecutar(_ n: Int, desde passo: String) {
        agir("reexecutar") { [self] nucleo, _ in
            if guardadas[n]?.resumo.teste == true { guard await pronto() else { return } }
            let novo = try await nucleo.reexecutar(n, desde: passo)
            if editando { teste = novo; await lerExecucao(novo) } else { await ver(novo); await lerExecucoes() }
        }
    }

    func parar(_ n: Int) { agir("parar") { [self] nucleo, _ in try await nucleo.pararExecucao(n); await lerExecucao(n) } }
    func limparTeste() { teste = nil; if painel != nil { Task { await lerUltima() } } }

    func rodarPublicada() {
        agir("rodar") { [self] nucleo, id in
            let n = try await nucleo.rodarAutomacao(id)
            trocar(para: .execucoes)
            await ver(n)
            await lerExecucoes()
        }
    }

    func publicar(versao v: DetalheDaAutomacao.Versao? = nil) {
        agir("publicar") { [self] nucleo, id in
            guard await pronto() else { return }
            let r = try await nucleo.publicarAutomacao(id, versao: v?.id ?? "")
            aplicar(r)
            await lerDetalhe()
            let n = r.publicada ?? 1
            app.avisarAqui(v.map { "A v\($0.numero) voltou ao ar como v\(n)." } ?? "v\(n) no ar. O rascunho só vale quando você publicar de novo.")
        }
    }

    func ativar(_ sim: Bool) {
        agir("ativar") { [self] nucleo, id in
            let r = try await nucleo.ativarAutomacao(id, sim)
            aplicar(r)
            if r.ativa { app.avisarAqui("Ativa: roda \(r.gatilho?.tipo == .manual ? "quando você mandar" : "sozinha (\(r.gatilho?.quando ?? ""))"), sempre a v\(r.publicada ?? 1).") }
        }
    }

    func arquivar() {
        agir("arquivar") { [self] nucleo, id in
            let nome = rascunho?.nome ?? id
            try await nucleo.arquivarAutomacao(id)
            lista?.removeAll { $0.id == id }
            zerar()
            if let outra = lista?.first?.id { await abrir(outra) }
            app.avisarAqui("«\(nome)» saiu da lista. Os arquivos ficam em arquivadas/.")
        }
    }

    func pedirConserto(_ n: Int) {
        agir("conserto") { [self] nucleo, _ in
            let s = try await nucleo.pedirConserto(n)
            app.tela = .terminal(s)
            app.avisarAqui("O Claude abriu com o arquivo e o erro. A correção vai só para o rascunho.")
        }
    }

    /// O desenho de uma execução vira o rascunho (dá para desfazer).
    func copiar(_ e: ExecucaoDaAutomacao) {
        trocar(para: .editor)
        teste = nil
        mudar { $0 = e.desenho }
        enquadrar()
        app.avisarAqui("O desenho da execução #\(e.resumo.id) virou o rascunho.")
    }

    func trocar(para m: Modo) {
        guard m != modo else { return }
        (modo, painel, gaveta, escolhido, editandoNota) = (m, nil, nil, nil, nil)
        if m == .execucoes { proposta = nil; Task { await lerExecucoes(); enquadrar() } } else { enquadrar() }
    }

    func ver(_ n: Int) async {
        if editando { trocar(para: .execucoes) }
        (vista, painel) = (n, nil)
        if guardadas[n] == nil { await lerExecucao(n) }
        enquadrar()
    }

    // MARK: Criar e propor

    /// Do zero, ou com uma proposta por cima (a frase ou o n8n).
    func criar(_ nome: String, com p: PropostaDeAutomacao? = nil) async throws {
        guard let nucleo = app.nucleo else { return }
        let r = try await nucleo.criarAutomacao(nome)
        lista = (lista ?? []) + [r]
        await abrir(r.id)
        proposta = p
        enquadrar()
    }

    func criarDaEstrategia(_ id: String, _ p: JSONEmOrdem.Campos) async throws {
        guard let nucleo = app.nucleo else { return }
        let nova = try await nucleo.criarDaEstrategia(id, p)
        await ler()
        await abrir(nova)
    }

    func ajustar(_ frase: String) {
        agir("ajustar") { [self] nucleo, id in
            let p = try await nucleo.proporAutomacao(frase, atual: rascunho)
            guard aberta == id else { return }
            (proposta, ajustando, painel, gaveta, detalhes) = (p, false, nil, nil, false)
            enquadrar()
        }
    }

    func aplicarProposta() {
        guard let p = proposta else { return }
        proposta = nil
        mudar { d in let nome = d.nome; d = p.desenho; d.nome = nome }
        app.avisarAqui("Proposta no rascunho. Teste antes de publicar; ⌘Z volta.")
    }
    func descartarProposta() { proposta = nil; enquadrar() }

    // MARK: O desenho

    var centro: PontoDaCena { let c = camera.noMundo(CGPoint(x: tela.width / 2, y: tela.height / 2)); return PontoDaCena(c.x, c.y) }

    func abrirPasso(_ id: String) {
        (escolhido, painel, gaveta, detalhes) = (id, id, nil, false)
        Task { await lerUltima(); mostrar(id) }
    }

    func abrirGaveta(_ onde: OndeEntra) {
        (gaveta, detalhes, painel) = (onde, false, nil)
        if catalogo == nil { Task { await lerCatalogo() } }
    }

    func adicionar(_ p: PassoDaAutomacao) {
        let onde = gaveta ?? .solto, c = centro
        var id = ""
        mudar { id = $0.por(p, onde, centro: c) }
        gaveta = nil
        if !id.isEmpty { abrirPasso(id) }
    }

    func trocarGatilho(_ t: GatilhoDaAutomacao.Tipo) {
        mudar { $0.gatilho.trocar(para: t) }
        abrirPasso(DesenhoDaAutomacao.gatilho)
    }

    func porNota(em p: PontoDaCena? = nil) {
        let c = p ?? centro, n = NotaDaAutomacao(em: PontoDaCena(c.x - 130, c.y - 40))
        mudar { $0.notas.append(n) }
        (escolhido, editandoNota) = (n.id, n.id)
    }

    func ligar(_ de: String, _ para: String, _ ramo: Ramo?) {
        var motivo: String?
        mudar { motivo = $0.ligar(de, para, ramo) }
        if let motivo { app.avisarAqui(motivo) }
    }

    func alternarLigado(_ id: String) { mudar { $0.mudar(id) { $0.por("desligado", ligado: !$0.desligado) } } }

    func tirar(_ id: String) {
        guard id != DesenhoDaAutomacao.gatilho else { return }
        mudar { $0.tirar(id) }
        (escolhido, editandoNota) = (nil, nil)
        if painel == id { painel = nil }
    }

    /// Devolve o motivo, se o nome não servir.
    func renomear(_ id: String, _ titulo: String) -> String? { var e: String?; mudar { e = $0.renomear(id, titulo) }; return e }

    func escolherFerramenta(_ id: String, _ nome: String) {
        let nova = catalogo?.ferramenta(nome)
        mudar { d in
            guard let p = d.passo(id) else { return }
            let velha = p.texto("ferramenta")
            d.mudar(id) { p in
                p["ferramenta"] = .texto(nome)
                // Fica só o argumento que a nova conhece.
                if let nova, !nova.argumentos.isEmpty { p["argumentos"] = .objeto(.init(p["argumentos"]?.campos?.pares.filter { a in nova.argumentos.contains { $0.id == a.chave } } ?? [])) }
            }
            if velha.isEmpty || p.titulo == FerramentaDoCatalogo.titulo(velha) { _ = d.renomear(id, d.tituloLivre(FerramentaDoCatalogo.titulo(nome), menos: id)) }
        }
    }

    // MARK: Câmera

    static let limites = 0.35...1.6

    /// Deixa espaço embaixo para a faixa das execuções.
    func enquadrar() {
        guard let r = desenho?.moldura, tela.width > 0 else { return }
        camera = .enquadrar(CGRect(x: r.x, y: r.y, width: r.largura, height: r.altura), em: CGSize(width: tela.width, height: max(120, tela.height - 60)), folga: 36, ate: 1.1)
        if camera.escala < Self.limites.lowerBound { camera.aproximar(Self.limites.lowerBound / camera.escala, em: CGPoint(x: 0, y: tela.height / 2), limites: Self.limites); camera.x = 40 - r.x * camera.escala }
    }

    func aproximar(_ f: Double, em p: CGPoint? = nil) { camera.aproximar(f, em: p ?? CGPoint(x: tela.width / 2, y: tela.height / 2), limites: Self.limites) }

    /// Com o painel aberto o canvas encolhe: traz o bloco de volta para a vista.
    private func mostrar(_ id: String) {
        guard let b = desenho?.blocos.first(where: { $0.id == id }), !largo else { return }
        let a = camera.naTela(b.ocupa.x, b.ocupa.y), z = camera.naTela(b.ocupa.x + b.ocupa.largura, b.ocupa.y + b.ocupa.altura)
        var d = CGSize.zero
        if a.x < 12 { d.width = 12 - a.x } else if z.x > tela.width - 12 { d.width = tela.width - 12 - z.x }
        if a.y < 12 { d.height = 12 - a.y } else if z.y > tela.height - 70 { d.height = tela.height - 70 - z.y }
        if d != .zero { withAnimation(.smooth(duration: 0.25)) { camera.andar(d) } }
    }

    func bloco(em p: PontoDaCena, menos: String? = nil) -> BlocoDaAutomacao? { desenho?.blocos.last { $0.id != menos && $0.lugar.tem(p) } }

    // MARK: Bancada

    /// `--doc <id>`, `--modo execucoes|detalhes|gaveta|gatilho`, `--cartao <passo>` (com `--vista entrada|saida`), `--mandar testar`.
    func atender(_ p: Pedido) async {
        guard !atendeu, rascunho != nil, catalogo != nil else { return }
        atendeu = true
        if p.mandar.contains("testar") {
            testar()
            for _ in 0..<60 { try? await Task.sleep(for: .milliseconds(250)); if let t = doTeste, t.resumo.estado != .rodando || t.passo(.esperando) != nil { break } }
        }
        switch p.modo {
        case "execucoes":
            trocar(para: .execucoes)
            for _ in 0..<40 where daVista == nil { try? await Task.sleep(for: .milliseconds(100)) }
        case "detalhes": detalhes = true
        case "gaveta": abrirGaveta(.solto)
        case "gatilho": abrirGaveta(.gatilho)
        default: break
        }
        if let c = p.cartao, let b = desenho?.blocos.first(where: { Kanban.dobrar($0.titulo).contains(Kanban.dobrar(c)) || $0.id == c }) { abrirPasso(b.id) }
        if let l = p.painel { largo = l == "largo"; lado = l == "entrada" ? .entrada : l == "saida" ? .saida : .passo }
        // `--dialogo n8n --anexar fluxo.json`: a proposta já traduzida por cima do canvas.
        if p.dialogo == "n8n", let f = p.anexar.first, let j = (try? Data(contentsOf: URL(filePath: f))).flatMap({ JSONEmOrdem.ler($0) }), let r = try? await app.nucleo?.importarDoN8n(j) { try? await criar(r.nome, com: r); return }
        criando = ["nome": .nome, "frase": .frase, "n8n": .n8n, "estrategia": .estrategia][p.dialogo ?? ""]
    }
    @ObservationIgnored private var atendeu = false
}

/// ⌘Z num campo de texto é do texto; fora dele, é da tela.
@MainActor
func desfazerNoTexto(refazer: Bool = false) -> Bool {
    guard let t = NSApp.keyWindow?.firstResponder as? NSTextView, let u = t.undoManager, refazer ? u.canRedo : u.canUndo else { return false }
    if refazer { u.redo() } else { u.undo() }
    return true
}
