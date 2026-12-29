import AppKit
import ImageIO
import MetisNucleo
import SwiftUI
import UniformTypeIdentifiers

/// Um agente em edição (ou novo): o rascunho dos campos e o estúdio da imagem dele em cada visual.
@MainActor @Observable
final class EditorEstado {
    enum Aba { case papel, sprite }

    @ObservationIgnored unowned let app: EstadoApp
    /// Nil: agente novo.
    private(set) var id: String?
    var rascunho: RascunhoDeAgente
    private var salvo: RascunhoDeAgente
    var aba: Aba = .papel
    var descricao = ""
    private(set) var rascunhando = false
    private(set) var salvando = false
    var ideiaDeSprite = ""
    var resultado: Resultado?
    let estudios: [VisualDoAgente: EstudioEstado]
    /// O do visual ligado neste Mac.
    var estudio: EstudioEstado { estudios[Dots.ligados ? .dots : .arte]! }

    init(_ agente: Agente?, app: EstadoApp) {
        self.app = app
        id = agente?.id
        let r = agente.map(RascunhoDeAgente.init) ?? RascunhoDeAgente()
        rascunho = r
        salvo = r
        estudios = Dictionary(uniqueKeysWithValues: VisualDoAgente.allCases.map { ($0, EstudioEstado($0, app: app)) })
        for e in estudios.values { e.editor = self; e.abrir(agente) }
    }

    var agente: Agente? { id.flatMap { id in app.agentes.first { $0.id == id } } }
    var mudou: Bool { rascunho != salvo }

    /// A lista mudou no núcleo: sem edição no meio, os campos acompanham o arquivo.
    func sincronizar(_ lista: [Agente]) {
        guard let id, let novo = lista.first(where: { $0.id == id }) else { return }
        let r = RascunhoDeAgente(novo)
        if !mudou { rascunho = r }
        salvo = r
        for e in estudios.values { e.sincronizar(novo) }
    }

    func rascunhar() {
        guard !rascunhando, let nucleo = app.nucleo else { return }
        rascunhando = true
        resultado = nil
        Task {
            defer { rascunhando = false }
            do {
                let s = try await nucleo.rascunhar(descricao)
                rascunho.aplicar(s)
                ideiaDeSprite = s.sprite
                // A ideia fala de roupa e armadura: só serve à arte pintada.
                if let arte = estudios[.arte], arte.texto.isEmpty { arte.texto = s.sprite }
                resultado = Resultado(feito: "Rascunho pronto: revise os campos, teste e crie.")
            } catch { resultado = Resultado(erro: error.localizedDescription) }
        }
    }

    func salvar() {
        guard !salvando, rascunho.pronto, mudou || id == nil, let nucleo = app.nucleo else { return }
        salvando = true
        resultado = nil
        Task {
            defer { salvando = false }
            do {
                let criando = id == nil
                let a = try await nucleo.gravar(rascunho, id: id)
                salvo = RascunhoDeAgente(a)
                rascunho = salvo
                if criando {
                    // A imagem escolhida antes de criar entra agora, em cada visual.
                    for e in estudios.values { if let t = e.emUso { try await nucleo.usarSprite(a.id, trabalho: t) } }
                    id = a.id
                    app.casa.escolhido = a.id
                    if let lista = try? await nucleo.agentes() { app.agentes = lista }
                    for e in estudios.values { e.abrir(agente ?? a, novo: true) }
                }
                resultado = Resultado(feito: criando ? "Agente criado." : "Salvo.")
            } catch { resultado = Resultado(erro: error.localizedDescription) }
        }
    }

    /// Volta para a Casa; com mudança sem salvar, pergunta antes.
    func voltar() {
        if mudou {
            let alerta = NSAlert()
            alerta.messageText = id == nil ? "Descartar o agente novo?" : "Descartar as mudanças de \(rascunho.name)?"
            alerta.informativeText = "O que você escreveu aqui ainda não foi salvo."
            alerta.addButton(withTitle: "Continuar editando")
            alerta.addButton(withTitle: "Descartar").hasDestructiveAction = true
            guard alerta.runModal() == .alertSecondButtonReturn else { return }
        }
        app.casa.editor = nil
    }
}

/// O estúdio da imagem do agente num dos visuais (a sprite ou o dot de pelúcia): o palco, os rascunhos guardados, a conversa com o GPT, as poses e os efeitos vivos.
@MainActor @Observable
final class EstudioEstado {
    struct Mensagem: Identifiable {
        let id = UUID()
        /// Nil: a resposta da MÊTIS.
        var minha: String?
        var etiqueta = ""
        var referencias: [String] = []
        var pedido: PedidoDeSprite?
        var trabalhos: [String] = []
        var erro: String?
    }

    enum Fundo: String, CaseIterable { case escuro, dia, noite }

    let visual: VisualDoAgente
    @ObservationIgnored unowned let app: EstadoApp
    @ObservationIgnored weak var editor: EditorEstado?
    private(set) var agente: Agente?

    private(set) var mensagens: [Mensagem] = []
    private(set) var trabalhos: [String: TrabalhoDeSprite] = [:]
    private var guardados: [TrabalhoDeSprite] = []
    /// O rascunho no palco (nil: a sprite atual).
    var noPalco: String? { didSet { if noPalco != nil { pose = nil; tocando = false } else { comparando = false } } }
    /// O desenho que virou a sprite (no agente novo, entra ao criar).
    private(set) var emUso: String?
    var comparando = false
    /// O fundo que a pessoa escolheu; sem escolha, o do dot acompanha o tema (que pode chegar do núcleo depois do editor).
    private var fundoEscolhido: Fundo?
    var fundo: Fundo {
        get { fundoEscolhido ?? (visual == .dots && app.tema.claro ? .dia : .escuro) }
        set { fundoEscolhido = newValue; Preferencias.casa.set(newValue.rawValue, forKey: chaveDoFundo) }
    }
    private var chaveDoFundo: String { visual == .dots ? "estudio.fundo.dots" : "estudio.fundo" }

    // O pedido
    var texto = ""
    var partida: PartidaDaSprite = .zero
    var base: String?
    var versoes = 1
    var tema: String?
    var referencias: [String] = []
    var problema: String?

    // As poses
    private(set) var folha: TrabalhoDeSprite?
    var pose: String?
    var tocando = false { didSet { if tocando != oldValue { tocar() } } }
    var desejoDasPoses = ""

    // Os efeitos
    private(set) var efeitos = EfeitosVivos()
    var notaDosEfeitos: String?
    @ObservationIgnored private var gravar: Task<Void, Never>?
    @ObservationIgnored private var girar: Task<Void, Never>?

    init(_ visual: VisualDoAgente, app: EstadoApp) {
        self.visual = visual
        self.app = app
        fundoEscolhido = Preferencias.casa.string(forKey: chaveDoFundo).flatMap(Fundo.init(rawValue:))
    }

    /// O texto de cada visual: a sprite é "ela" e o dot é "ele".
    func fala(_ sprite: String, _ dot: String) -> String { visual == .dots ? dot : sprite }
    /// O dot desenhado dele, que aparece enquanto não há o de pelúcia (o agente novo ainda não tem id: vale o nome).
    var desenhado: Dot { Dot.de(id: agente?.id ?? NovoWorkspace.pasta(editor?.rascunho.name ?? ""), cor: editor?.rascunho.color ?? agente?.color) }
    var cor: String { visual == .dots ? desenhado.cor ?? "#1A1A1E" : editor?.rascunho.color ?? "#82a0ff" }

    /// Há imagem do GPT neste visual?
    var temSprite: Bool { agente?.tem(visual) == true }
    var rascunhos: [TrabalhoDeSprite] { EstudioDaSprite.rascunhos(daConversa: mensagens.flatMap(\.trabalhos).compactMap { trabalhos[$0] }, guardados: guardados) }
    var desenhando: Int { mensagens.flatMap(\.trabalhos).count { trabalhos[$0]?.rodando == true } }
    var mostrado: TrabalhoDeSprite? { noPalco.flatMap { id in trabalhos[id] ?? guardados.first { $0.id == id } } }

    func abrir(_ a: Agente?, novo: Bool = false) {
        agente = a
        efeitos = a.map(EfeitosVivos.init) ?? EfeitosVivos()
        if novo { noPalco = nil }
        partida = temSprite ? .atual : .zero
        guard let a, let nucleo = app.nucleo else { return }
        Task { if let lidos = try? await nucleo.rascunhosDeSprite(a.id, nome: a.name, visual: visual) { guardados = lidos } }
    }

    func sincronizar(_ a: Agente) {
        let antes = agente
        agente = a
        // A gravação dos efeitos volta pela lista: só troca o que está na tela se ninguém mexeu nisso.
        if gravar == nil { efeitos = EfeitosVivos(a) }
        if antes?.tem(visual) != true, a.tem(visual), partida == .zero { partida = .atual }
    }

    // MARK: Pedir

    var pedido: PedidoDeSprite { PedidoDeSprite(texto: texto, partida: partida, base: base, referencias: referencias, temSprite: temSprite) }

    func mandar() {
        let p = pedido
        guard !p.texto.isEmpty else { return }
        mensagens.append(Mensagem(minha: p.texto, etiqueta: p.partida.etiqueta(visual), referencias: p.referencias))
        (texto, tema, problema) = ("", nil, nil)
        referencias = []
        var resposta = Mensagem()
        resposta.pedido = p
        mensagens.append(resposta)
        desenhar(p, vezes: versoes, em: resposta.id)
    }

    /// O mesmo pedido, outra vez, na mesma resposta.
    func outraVersao(_ m: Mensagem) { if let p = m.pedido { desenhar(p, vezes: 1, em: m.id) } }

    private func desenhar(_ p: PedidoDeSprite, vezes: Int, em mensagem: UUID) {
        guard let nucleo = app.nucleo, let r = editor?.rascunho else { return }
        Task {
            for _ in 0..<vezes {
                do {
                    let t = try await nucleo.desenhar(p, rascunho: r, agente: agente?.id, visual: visual)
                    if trabalhos[t.id] == nil { trabalhos[t.id] = t }
                    if let i = mensagens.firstIndex(where: { $0.id == mensagem }) { mensagens[i].trabalhos.append(t.id) }
                    acompanhar(t.id)
                } catch {
                    if let i = mensagens.firstIndex(where: { $0.id == mensagem }) { mensagens[i].erro = error.localizedDescription }
                    return
                }
            }
        }
    }

    /// O núcleo avisa cada passo; de tempos em tempos a gente confere, para o caso de ele ter reiniciado.
    private func acompanhar(_ id: String) {
        Task { [weak self] in
            while let self, let t = self.trabalhos[id] ?? (self.folha?.id == id ? self.folha : nil), t.rodando {
                try? await Task.sleep(for: .seconds(4))
                guard let nucleo = self.app.nucleo else { continue }
                do { self.andou(try await nucleo.trabalhoDeSprite(id)) } catch let ErroNucleo.http(codigo, _) where codigo == 404 {
                    var perdido = t
                    perdido.status = "error"
                    perdido.error = "o núcleo reiniciou no meio do desenho"
                    self.andou(perdido)
                } catch {}
            }
        }
    }

    /// Um desenho andou no núcleo.
    func andou(_ t: TrabalhoDeSprite) {
        if t.dePoses {
            guard folha?.id == t.id else { return }
            let acabou = folha?.rodando == true && t.pronto
            folha = t
            // As poses novas vão para o palco, para conferir uma a uma.
            if acabou { noPalco = nil; pose = "working" }
            return
        }
        guard let antes = trabalhos[t.id], antes != t else { return }
        trabalhos[t.id] = t
        // O desenho pronto vai para o palco, e o próximo pedido o ajusta.
        if antes.rodando, t.pronto { ajustar(t.id) }
    }

    func ajustar(_ id: String) {
        noPalco = id
        base = id
        partida = .rascunho
    }

    func cancelar(_ id: String) { app.pedir { try await $0.cancelarSprite(id) } }

    /// Usa o desenho. Se o pedido falava em raio, fogo, aura ou magia e não há efeito ligado, liga os que combinam.
    func usar(_ t: TrabalhoDeSprite) {
        guard let a = agente else { emUso = t.id; return }
        app.pedir { [self] nucleo in
            try await nucleo.usarSprite(a.id, trabalho: t.id)
            emUso = t.id
            // Os efeitos vivos são da arte pintada.
            guard visual == .arte else { return }
            let achados = EfeitosVivos.doPedido("\(t.prompt) \(t.note ?? "")")
            guard efeitos.quais.isEmpty, !achados.isEmpty else { return }
            mudar { $0.quais = achados }
            notaDosEfeitos = "Liguei \(Texto.lista(efeitos.emOrdem.map(\.rotulo))) pelo que o pedido descreve. Mude quando quiser."
        }
    }

    // MARK: Imagens

    func anexar(_ dados: [Data]) {
        problema = nil
        let cabem = EstudioDaSprite.maxReferencias - referencias.count
        guard cabem > 0 else { problema = "No máximo \(EstudioDaSprite.maxReferencias) imagens de referência."; return }
        let urls = dados.prefix(cabem).compactMap { Self.reduzir($0, lado: 1536, png: false).map { "data:image/jpeg;base64,\($0.base64EncodedString())" } }
        referencias += urls
        if urls.count < min(cabem, dados.count) { problema = "Não deu para ler a imagem." } else if dados.count > cabem { problema = "Só cabem \(EstudioDaSprite.maxReferencias) imagens de referência; as outras ficaram de fora." }
    }

    func escolherArquivos(varios: Bool = true, _ feito: @escaping ([Data]) -> Void) {
        let painel = NSOpenPanel()
        painel.allowedContentTypes = [.image]
        painel.allowsMultipleSelection = varios
        guard painel.runModal() == .OK else { return }
        feito(painel.urls.compactMap { try? Data(contentsOf: $0) })
    }

    /// O dot de pelúcia com a forma e a cor que ele já tem desenhado, sem precisar escrever nada.
    func pelucia() {
        texto = "O dot dele em pelúcia, com a forma e a cor que ele já tem e um acessório que lembre o papel."
        partida = .zero
        mandar()
    }

    /// Uma imagem do Mac vira a do agente.
    func enviarImagem() {
        guard let a = agente else { return }
        escolherArquivos(varios: false) { [self] dados in
            guard let png = dados.first.flatMap({ Self.reduzir($0, lado: 640, png: true) }) else { problema = "Não deu para ler a imagem."; return }
            app.pedir { try await $0.porSprite(a.id, png: png, visual: self.visual) }
        }
    }

    func usarPadrao() { if let a = agente { emUso = nil; app.pedir { [visual] in try await $0.tirarSprite(a.id, visual: visual) } } }

    private static func reduzir(_ dados: Data, lado: Int, png: Bool) -> Data? {
        let opcoes = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: lado, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let fonte = CGImageSourceCreateWithData(dados as CFData, nil), let imagem = CGImageSourceCreateThumbnailAtIndex(fonte, 0, opcoes) else { return nil }
        let saida = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(saida, (png ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, imagem, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(d) ? saida as Data : nil
    }

    // MARK: Poses

    /// A folha pronta que espera você conferir.
    var proposta: TrabalhoDeSprite? { folha?.pronto == true ? folha : nil }
    var temPoses: Bool { agente?.poses(visual).isEmpty == false }

    func imagem(daPose estado: String) -> URL? {
        guard let nucleo = app.nucleo, let a = agente, temSprite else { return nil }
        if estado == "idle" { return nucleo.sprite(agente: a, visual: visual) }
        if let p = proposta { return nucleo.imagem(daPose: estado, doTrabalho: p.id) }
        return a.poses(visual).contains(estado) ? nucleo.sprite(agente: a, estado: estado, visual: visual) : nil
    }

    func pintarPoses() {
        guard let a = agente else { return }
        let desejo = desejoDasPoses.trimmingCharacters(in: .whitespacesAndNewlines)
        app.pedir { [self] nucleo in
            let t = try await nucleo.pintarPoses(a.id, pedido: desejo, visual: visual)
            folha = t
            desejoDasPoses = ""
            acompanhar(t.id)
        }
    }

    func usarPoses() {
        guard let a = agente, let p = proposta else { return }
        app.pedir { [self] nucleo in
            try await nucleo.usarPoses(a.id, trabalho: p.id)
            folha = nil
        }
    }

    func descartarPoses() { (folha, pose, tocando) = (nil, nil, false) }
    func tirarPoses() { if let a = agente { (pose, tocando) = (nil, false); app.pedir { [visual] in try await $0.tirarPoses(a.id, visual: visual) } } }

    /// Um estado de cada vez no palco, em volta.
    private func tocar() {
        girar?.cancel()
        guard tocando else { return }
        noPalco = nil
        girar = Task { [weak self] in
            while let self, !Task.isCancelled {
                let ordem = EstudioDaSprite.estados.map(\.id).filter { self.imagem(daPose: $0) != nil }
                guard ordem.count > 1 else { self.tocando = false; return }
                self.pose = self.pose.flatMap(ordem.firstIndex(of:)).map { ordem[($0 + 1) % ordem.count] } ?? ordem[0]
                try? await Task.sleep(for: .seconds(2.6))
            }
        }
    }

    // MARK: Efeitos

    /// Aparece na hora no palco e é gravado logo depois.
    func mudar(_ troca: (inout EfeitosVivos) -> Void) {
        notaDosEfeitos = nil
        troca(&efeitos)
        guard let a = agente else { return }
        gravar?.cancel()
        gravar = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let nucleo = app.nucleo else { return }
            do { try await nucleo.gravar(efeitos, agente: a.id) } catch { app.avisarAqui(error.localizedDescription) }
            if !Task.isCancelled { gravar = nil }
        }
    }
}
