import AppKit
import CryptoKit
import MetisNucleo
import SwiftUI

/// O texto aberto de um arquivo da worktree (`CodeEditor.tsx`), com o editor do próprio Mac no lugar do Monaco. Só
/// grava se o arquivo ainda é o que ele abriu; se o agente mexer, recarrega sozinho, ou avisa se há edição sua. O
/// que não foi salvo fica guardado e volta na próxima abertura.
@MainActor @Observable
final class EditorDeArquivo: NSObject, NSTextViewDelegate {
    let doc: Documento
    @ObservationIgnored unowned let app: EstadoApp
    /// O que o núcleo disse do arquivo (sem o texto, que mora no campo).
    private(set) var arquivo: TextoDeArquivo?
    private(set) var erro: String?
    private(set) var sujo = false { didSet { if sujo != oldValue { if sujo { app.terminais.sujos.insert(doc.id) } else { app.terminais.sujos.remove(doc.id) } } } }
    private(set) var salvando = false
    /// O arquivo mudou no disco enquanto você editava: a versão de lá.
    private(set) var outro: TextoDeArquivo?
    /// A gravação falhou: "Salvar sozinho" espera a próxima tecla.
    private(set) var parado = false
    /// Sobe a cada mudança do texto (a prévia redesenha).
    private(set) var vez = 0
    var previa = false

    @ObservationIgnored let moldura: MolduraDoEditor
    @ObservationIgnored private var marca = ""
    @ObservationIgnored private var noDisco = ""
    @ObservationIgnored private var quebra = QuebraDeLinha(lendo: "")
    @ObservationIgnored private var visto: Carimbo?
    @ObservationIgnored private var depois: Task<Void, Never>?
    @ObservationIgnored private let desfazer = UndoManager()
    @ObservationIgnored private var fim: (any NSObjectProtocol)?

    private struct Carimbo: Equatable { let mudou: Date?, tamanho: Int? }
    private struct Copia: Codable { var caminho: String; var hash: String; var texto: String }

    private var campo: CampoDeCodigo { moldura.campo }
    var texto: String { campo.string }
    static var sozinho: Bool { Preferencias.casa.bool(forKey: "editor.sozinho") }

    init(_ doc: Documento, app: EstadoApp) {
        self.doc = doc
        self.app = app
        moldura = MolduraDoEditor(lingua: (doc.caminho as NSString).pathExtension.lowercased(), quebrar: ["md", "mdx", "markdown", "txt", ""].contains((doc.caminho as NSString).pathExtension.lowercased()))
        super.init()
        campo.delegate = self
        if doc.tipo == .nota { campo.titulos = { [weak app] in app?.brain.titulos ?? [] } }
        campo.aoFocar = { [weak self] in self.map { $0.app.terminais.focouTerminal($0.doc.id) } }
        fim = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.guardarCopia() }
        }
    }

    // MARK: - Ler

    private func carimbo() -> Carimbo {
        let a = try? FileManager.default.attributesOfItem(atPath: doc.completo)
        return Carimbo(mudou: a?[.modificationDate] as? Date, tamanho: a?[.size] as? Int)
    }

    private var daNota: Bool { doc.tipo == .nota }

    private func noNucleo(_ nucleo: Nucleo) async throws -> TextoDeArquivo {
        guard daNota else { return try await nucleo.texto(doc.raiz, doc.caminho) }
        let n = try await nucleo.textoDaNota(doc.caminho)
        return TextoDeArquivo(path: n.path, size: n.texto.utf8.count, binary: false, truncated: false, text: n.texto, hash: n.hash, utf8: n.utf8)
    }

    /// Relê só quando a data ou o tamanho no disco mudou.
    func ler() async {
        guard let nucleo = app.nucleo, !salvando else { return }
        let agora = carimbo()
        if arquivo != nil, agora == visto { return }
        do {
            let lido = try await noNucleo(nucleo)
            guard !Task.isCancelled, !salvando else { return }
            (visto, erro) = (agora, nil)
            if arquivo == nil { abrir(lido) } else if lido.hash != marca {
                if sujo { outro = lido } else { por(lido) }
            } else { outro = nil }
        } catch { if !Task.isCancelled { (visto, erro) = (agora, error.localizedDescription) } }
    }

    private func abrir(_ lido: TextoDeArquivo) {
        por(lido)
        guard lido.travado == nil, let copia = lerCopia() else { return }
        campo.trocar(copia.texto)
        sujo = campo.string != noDisco
        // Mudou no disco depois que você editou: as duas versões, para decidir.
        if copia.hash != lido.hash, sujo { (marca, outro) = (copia.hash, lido) }
        vez += 1
    }

    private func por(_ lido: TextoDeArquivo) {
        quebra = QuebraDeLinha(lendo: lido.text)
        noDisco = quebra.texto
        marca = lido.hash ?? ""
        var sem = lido
        sem.text = ""
        arquivo = sem
        campo.isEditable = lido.travado == nil
        campo.passo = Recuo.de(noDisco)
        campo.trocar(noDisco)
        desfazer.removeAllActions()
        (sujo, outro, parado) = (false, nil, false)
        vez += 1
    }

    // MARK: - Gravar

    @discardableResult
    func salvar(porCima: Bool = false) async -> Bool {
        guard let nucleo = app.nucleo, let arquivo, arquivo.travado == nil, !salvando else { return false }
        let meu = campo.string
        if meu == noDisco, !porCima { return true }
        salvando = true
        defer { salvando = false }
        do {
            let base = porCima ? outro?.hash ?? marca : marca, texto = quebra.gravar(meu)
            marca = daNota ? try await nucleo.gravarNota(doc.caminho, texto: texto, hash: base) : try await nucleo.gravar(doc.raiz, doc.caminho, texto, hash: base)
            (noDisco, visto, outro, parado, erro) = (meu, carimbo(), nil, false, nil)
            sujo = campo.string != meu
            if !sujo { esquecerCopia() }
            if !daNota {
                app.painel.vez += 1
                Task { await app.painel.ler(doc.raiz) }
            }
            return true
        } catch ErroNucleo.http(409, _) {
            outro = try? await noNucleo(nucleo)
            if outro == nil { app.avisarAqui("\(doc.nome) mudou no disco e não deu para ler a versão nova.") }
        } catch {
            parado = true
            app.avisarAqui("Não deu para salvar \(doc.nome): \(error.localizedDescription)")
        }
        return false
    }

    /// Fica a versão do disco; a sua se perde.
    func ficarComODisco() {
        guard let outro else { return }
        por(outro)
        esquecerCopia()
    }

    func diferencas() async -> Diff {
        guard let outro else { return Diff() }
        let deles = QuebraDeLinha(lendo: outro.text).texto, meu = campo.string
        return await Task.detached { Diff.entre(deles, meu) }.value
    }

    // MARK: - Edição

    func textDidChange(_ n: Notification) {
        sujo = campo.string != noDisco
        parado = false
        vez += 1
        moldura.mudou()
        depois?.cancel()
        depois = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            // Nota salva sozinha, como no Obsidian.
            if Self.sozinho || daNota, sujo, outro == nil { if await !salvar() { guardarCopia() } } else { guardarCopia() }
        }
    }

    func textViewDidChangeSelection(_ n: Notification) { moldura.cursorMudou() }

    func undoManager(for vista: NSTextView) -> UndoManager? { desfazer }

    func focar() { if !previa { campo.window?.makeFirstResponder(campo) } }

    func buscar() {
        previa = false
        focar()
        let pedido = NSMenuItem()
        pedido.tag = NSTextFinder.Action.showFindInterface.rawValue
        campo.performTextFinderAction(pedido)
    }

    // MARK: - O que não foi salvo

    private var ondeGuardar: URL {
        let nome = SHA256.hash(data: Data(doc.completo.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return app.perfil.pasta.appendingPathComponent("nativa/edicoes/\(nome).json")
    }

    private func guardarCopia() {
        guard sujo else { return esquecerCopia() }
        try? FileManager.default.createDirectory(at: ondeGuardar.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let dados = try? JSONEncoder().encode(Copia(caminho: doc.completo, hash: marca, texto: campo.string)) { try? dados.write(to: ondeGuardar, options: .atomic) }
    }

    private func lerCopia() -> Copia? {
        guard let dados = try? Data(contentsOf: ondeGuardar), let c = try? JSONDecoder().decode(Copia.self, from: dados), c.caminho == doc.completo else { return nil }
        return c
    }

    private func esquecerCopia() { try? FileManager.default.removeItem(at: ondeGuardar) }

    /// A aba fechou: nada mais a guardar.
    func encerrar() {
        depois?.cancel()
        esquecerCopia()
        if let fim { NotificationCenter.default.removeObserver(fim) }
        app.terminais.sujos.remove(doc.id)
    }
}

// MARK: - O campo

/// O `NSTextView` do código: Enter mantém o recuo, Tab e ⇧Tab movem as linhas escolhidas.
final class CampoDeCodigo: NSTextView {
    var aoFocar: () -> Void = {}
    var passo = "    "
    /// Numa nota do vault, `[[` completa com os títulos.
    var titulos: (() -> [String])?

    /// O que já foi escrito depois do `[[` aberto nesta linha.
    private var linkAberto: NSRange? {
        guard titulos != nil, selectedRange().length == 0 else { return nil }
        let texto = string as NSString, fim = selectedRange().location, linha = texto.lineRange(for: NSRange(location: fim, length: 0)), antes = texto.substring(with: NSRange(location: linha.location, length: fim - linha.location)) as NSString
        let abre = antes.range(of: "[[", options: .backwards)
        guard abre.location != NSNotFound, antes.range(of: "]]", range: NSRange(location: abre.location, length: antes.length - abre.location)).location == NSNotFound else { return nil }
        return NSRange(location: linha.location + abre.location + 2, length: antes.length - abre.location - 2)
    }

    override func insertText(_ texto: Any, replacementRange r: NSRange) {
        super.insertText(texto, replacementRange: r)
        if linkAberto != nil { complete(nil) }
    }
    override var rangeForUserCompletion: NSRange { linkAberto ?? super.rangeForUserCompletion }
    override func completions(forPartialWordRange r: NSRange, indexOfSelectedItem i: UnsafeMutablePointer<Int>) -> [String]? {
        guard linkAberto != nil, let todos = titulos?() else { return nil }
        let alvo = Kanban.dobrar((string as NSString).substring(with: r))
        i.pointee = -1
        return Array(todos.filter { alvo.isEmpty || Kanban.dobrar($0).contains(alvo) }.sorted { a, b in let (x, y) = (Kanban.dobrar(a).hasPrefix(alvo), Kanban.dobrar(b).hasPrefix(alvo)); return x != y ? x : a.count < b.count }.prefix(12))
    }
    override func insertCompletion(_ palavra: String, forPartialWordRange r: NSRange, movement: Int, isFinal: Bool) {
        // Só a escolha final entra (com o fecho); passar pela lista não mexe no texto.
        guard linkAberto != nil else { return super.insertCompletion(palavra, forPartialWordRange: r, movement: movement, isFinal: isFinal) }
        guard isFinal, [NSReturnTextMovement, NSTabTextMovement, NSOtherTextMovement].contains(movement) else { return }
        let texto = string as NSString, fim = r.location + r.length, fecha = fim + 2 <= texto.length && texto.substring(with: NSRange(location: fim, length: 2)) == "]]"
        super.insertText(palavra + (fecha ? "" : "]]"), replacementRange: r)
    }
    var corDaLinha = NSColor.clear
    private let armazem = NSTextStorage()

    init(quebrar: Bool) {
        let layout = NSLayoutManager(), caixa = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        layout.allowsNonContiguousLayout = true
        armazem.addLayoutManager(layout)
        layout.addTextContainer(caixa)
        super.init(frame: .zero, textContainer: caixa)
        caixa.lineFragmentPadding = 6
        caixa.widthTracksTextView = quebrar
        if !quebrar { caixa.size.width = CGFloat.greatestFiniteMagnitude }
        isHorizontallyResizable = !quebrar
        isVerticallyResizable = true
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        autoresizingMask = [.width]
        textContainerInset = NSSize(width: 4, height: 10)
        isRichText = false
        allowsUndo = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        usesFontPanel = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        drawsBackground = true
        font = Letras.mono(12.5)
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3.5
        p.defaultTabInterval = 28
        p.tabStops = []
        defaultParagraphStyle = p
        typingAttributes = [.font: Letras.mono(12.5), .paragraphStyle: p]
    }

    required init?(coder: NSCoder) { fatalError() }

    func trocar(_ novo: String) {
        let onde = selectedRange(), topo = enclosingScrollView?.contentView.bounds.origin
        armazem.setAttributedString(NSAttributedString(string: novo, attributes: typingAttributes.merging([.foregroundColor: textColor ?? .textColor]) { _, n in n }))
        let tamanho = armazem.length
        setSelectedRange(NSRange(location: min(onde.location, tamanho), length: 0))
        if let topo { enclosingScrollView?.contentView.scroll(to: topo) }
        (delegate as? EditorDeArquivo)?.moldura.mudou()
    }

    override func becomeFirstResponder() -> Bool {
        let foi = super.becomeFirstResponder()
        if foi { aoFocar() }
        return foi
    }

    override func insertNewline(_ quem: Any?) {
        let ns = string as NSString, onde = selectedRange()
        let linha = ns.lineRange(for: NSRange(location: onde.location, length: 0))
        insertText(Recuo.novaLinha(depoisDe: ns.substring(with: NSRange(location: linha.location, length: onde.location - linha.location)), passo: passo), replacementRange: onde)
    }

    override func insertTab(_ quem: Any?) {
        if (string as NSString).substring(with: selectedRange()).contains("\n") { mover(paraDentro: true) } else { insertText(passo, replacementRange: selectedRange()) }
    }

    override func insertBacktab(_ quem: Any?) { mover(paraDentro: false) }

    private func mover(paraDentro: Bool) {
        let ns = string as NSString, onde = selectedRange()
        // A linha em que a seleção só encosta (cursor no começo dela) não entra.
        let ate = onde.length > 0 && ns.substring(with: NSRange(location: NSMaxRange(onde) - 1, length: 1)) == "\n" ? onde.length - 1 : onde.length
        var linhas = ns.lineRange(for: NSRange(location: onde.location, length: ate))
        if linhas.length > 0, ns.character(at: NSMaxRange(linhas) - 1) == 10 { linhas.length -= 1 }
        let novo = Recuo.mover(ns.substring(with: linhas), paraDentro: paraDentro, passo: passo)
        insertText(novo, replacementRange: linhas)
        setSelectedRange(onde.length == 0 ? NSRange(location: max(linhas.location, onde.location + (novo as NSString).length - linhas.length), length: 0) : NSRange(location: linhas.location, length: (novo as NSString).length))
    }

    /// A linha do cursor com um fundo leve.
    override func drawBackground(in r: NSRect) {
        super.drawBackground(in: r)
        guard isEditable, selectedRange().length == 0, let layout = layoutManager, let faixa = faixaDaLinha(layout) else { return }
        corDaLinha.setFill()
        NSRect(x: 0, y: faixa.minY + textContainerOrigin.y, width: bounds.width, height: faixa.height).intersection(r).fill()
    }

    private func faixaDaLinha(_ layout: NSLayoutManager) -> NSRect? {
        let onde = selectedRange().location, ns = string as NSString
        if onde >= ns.length, ns.length == 0 || ns.character(at: ns.length - 1) == 10 { return layout.extraLineFragmentRect }
        let linha = ns.lineRange(for: NSRange(location: min(onde, ns.length - 1), length: 0))
        let glifos = layout.glyphRange(forCharacterRange: linha, actualCharacterRange: nil)
        guard glifos.length > 0 else { return nil }
        return layout.lineFragmentRect(forGlyphAt: glifos.location, effectiveRange: nil).union(layout.lineFragmentRect(forGlyphAt: NSMaxRange(glifos) - 1, effectiveRange: nil))
    }
}

/// O campo com a rolagem e a calha dos números, e as cores da linguagem.
final class MolduraDoEditor: NSView {
    let campo: CampoDeCodigo
    private let rolagem = NSScrollView()
    private let calha = CalhaDeNumeros()
    private let cores = CoresDaTela()
    private let lingua: String
    private var tema: Tema?
    private var versao = 0
    private var pintar: Task<Void, Never>?

    /// Até aqui o arquivo é colorido inteiro; acima, só a parte à vista.
    private static let inteiro = 30_000

    init(lingua: String, quebrar: Bool) {
        self.lingua = lingua
        campo = CampoDeCodigo(quebrar: quebrar)
        super.init(frame: .zero)
        rolagem.documentView = campo
        rolagem.hasVerticalScroller = true
        rolagem.hasHorizontalScroller = !quebrar
        rolagem.autohidesScrollers = true
        rolagem.drawsBackground = true
        rolagem.contentView.postsBoundsChangedNotifications = true
        campo.layoutManager?.delegate = cores
        calha.campo = campo
        calha.clipsToBounds = true
        clipsToBounds = true
        addSubview(rolagem)
        addSubview(calha)
        NotificationCenter.default.addObserver(self, selector: #selector(rolou), name: NSView.boundsDidChangeNotification, object: rolagem.contentView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = calha.largura
        calha.frame = NSRect(x: 0, y: 0, width: w, height: bounds.height)
        rolagem.frame = NSRect(x: w, y: 0, width: max(0, bounds.width - w), height: bounds.height)
        calha.needsDisplay = true
    }

    @objc private func rolou() {
        calha.needsDisplay = true
        if campo.string.utf16.count > Self.inteiro { colorir(em: .milliseconds(90)) }
    }

    func vestir(_ tema: Tema) {
        guard tema != self.tema else { return }
        self.tema = tema
        campo.backgroundColor = tema.nsCor("bg")
        rolagem.backgroundColor = tema.nsCor("bg")
        campo.textColor = tema.nsCor("tx")
        campo.insertionPointColor = tema.nsCor("acc")
        campo.selectedTextAttributes = [.backgroundColor: tema.nsCor("acc").withAlphaComponent(0.32)]
        campo.corDaLinha = tema.nsCor("line").withAlphaComponent(0.35)
        (calha.fundo, calha.apagada, calha.acesa) = (tema.nsCor("bg"), tema.nsCor("fnt"), tema.nsCor("tx"))
        calha.needsDisplay = true
        colorir(em: .zero)
    }

    func mudou() {
        if calha.contar() { needsLayout = true }
        calha.needsDisplay = true
        colorir(em: .milliseconds(60))
    }

    func cursorMudou() {
        calha.needsDisplay = true
        campo.needsDisplay = true
    }

    /// As cores são atributos da tela, não do texto: não entram no desfazer nem no que se copia.
    private func colorir(em espera: Duration) {
        guard let tema else { return }
        versao += 1
        let minha = versao
        pintar?.cancel()
        pintar = Task { [weak self] in
            if espera > .zero { try? await Task.sleep(for: espera) }
            guard let self, !Task.isCancelled, let layout = campo.layoutManager, let caixa = campo.textContainer else { return }
            let ns = campo.string as NSString
            var faixa = NSRange(location: 0, length: ns.length)
            if ns.length > Self.inteiro {
                let vista = layout.characterRange(forGlyphRange: layout.glyphRange(forBoundingRect: campo.visibleRect, in: caixa), actualGlyphRange: nil)
                let inicio = max(0, vista.location - 4000), fim = min(ns.length, min(NSMaxRange(vista) + 4000, inicio + Self.inteiro))
                faixa = ns.lineRange(for: NSRange(location: inicio, length: fim - inicio))
            }
            let trecho = ns.substring(with: faixa), lingua = lingua
            let pedacos = await Task.detached { RealceDeCodigo.pedacos(trecho, lingua: lingua) }.value
            guard minha == versao, NSMaxRange(faixa) <= (campo.string as NSString).length else { return }
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: faixa)
            var i = faixa.location
            for p in pedacos {
                let n = p.texto.utf16.count
                if p.tipo != .normal { layout.addTemporaryAttribute(.foregroundColor, value: CodigoPintado.cor(p.tipo, tema), forCharacterRange: NSRange(location: i, length: n)) }
                i += n
            }
        }
    }
}

/// O AppKit só usa as cores passageiras quando acha que desenha na tela, e dentro das camadas do SwiftUI ele acha que não.
private final class CoresDaTela: NSObject, NSLayoutManagerDelegate {
    func layoutManager(_ l: NSLayoutManager, shouldUseTemporaryAttributes cores: [NSAttributedString.Key: Any], forDrawingToScreen naTela: Bool, atCharacterIndex i: Int, effectiveRange: NSRangePointer?) -> [NSAttributedString.Key: Any]? { cores }
}

/// Os números das linhas, ao lado da rolagem: ficam no lugar quando o código corre para o lado.
private final class CalhaDeNumeros: NSView {
    weak var campo: CampoDeCodigo?
    var fundo = NSColor.clear, apagada = NSColor.gray, acesa = NSColor.white
    private(set) var largura: CGFloat = 44
    /// Onde começa cada linha, em UTF-16.
    private var inicios = [0]

    override var isFlipped: Bool { true }

    /// Refaz a conta das linhas; true se a calha mudou de largura.
    func contar() -> Bool {
        var novos = [0], i = 0
        for u in (campo?.string ?? "").utf16 {
            i += 1
            if u == 10 { novos.append(i) }
        }
        inicios = novos
        let nova = CGFloat(max(3, String(novos.count).count)) * 7.6 + 20
        defer { largura = nova }
        return nova != largura
    }

    override func draw(_ sujo: NSRect) {
        fundo.setFill()
        // Desde o macOS 14 a view não se corta sozinha: `sujo` pode passar da calha e pintar por cima do código e da cabeça.
        sujo.intersection(bounds).fill()
        guard let campo, let layout = campo.layoutManager, let caixa = campo.textContainer else { return }
        let vista = campo.visibleRect, origem = campo.textContainerOrigin, total = campo.string.utf16.count
        let letras = layout.characterRange(forGlyphRange: layout.glyphRange(forBoundingRect: vista.offsetBy(dx: -origem.x, dy: -origem.y), in: caixa), actualGlyphRange: nil)
        let cursor = campo.selectedRange().location
        var baixo = 0, alto = inicios.count - 1
        while baixo < alto { let meio = (baixo + alto + 1) / 2; if inicios[meio] <= letras.location { baixo = meio } else { alto = meio - 1 } }
        let fonte = Letras.mono(11)
        for i in baixo..<inicios.count where inicios[i] <= NSMaxRange(letras) {
            let r = inicios[i] < total ? layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: inicios[i]), effectiveRange: nil) : layout.extraLineFragmentRect
            guard r.height > 0 || total == 0 else { continue }
            let aqui = cursor >= inicios[i] && (i + 1 == inicios.count || cursor < inicios[i + 1])
            let numero = NSAttributedString(string: String(i + 1), attributes: [.font: fonte, .foregroundColor: aqui ? acesa : apagada])
            numero.draw(at: NSPoint(x: largura - 10 - numero.size().width, y: r.minY + origem.y - vista.minY + 1.5))
        }
    }
}
