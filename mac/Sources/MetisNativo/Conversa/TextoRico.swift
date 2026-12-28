import AppKit
import MetisNucleo
import SwiftUI

/// Um pedaço da mensagem na tela. O texto corrido (parágrafos, títulos e listas seguidos) vira um
/// trecho só, para a seleção atravessar os parágrafos; código, diagrama e tabela são views próprias.
enum Segmento {
    case texto(NSAttributedString)
    case codigo(lingua: String, texto: String)
    case diagrama(String)
    case tabela(cabecalho: [AttributedString], linhas: [[AttributedString]])
    case citacao([SegmentoNoLugar])
    case regua
}

struct SegmentoNoLugar: Identifiable {
    let id: Int
    var recuo: CGFloat = 0
    let segmento: Segmento
}

/// Monta os segmentos de uma mensagem com as letras e as cores do tema, e guarda o resultado: a
/// mensagem só é lida de novo quando muda (o agente ainda escrevendo) ou quando o tema troca.
@MainActor
enum Compositor {
    private final class Guardado { let valor: [SegmentoNoLugar]; init(_ v: [SegmentoNoLugar]) { valor = v } }
    private static let cache: NSCache<NSString, Guardado> = {
        let c = NSCache<NSString, Guardado>()
        c.countLimit = 1200
        return c
    }()

    static func compor(_ markdown: String, chave: String, tema: Tema, tamanho: CGFloat = 14) -> [SegmentoNoLugar] {
        let k = "\(chave)|\(tema.id)|\(tema["tx"])|\(tamanho)" as NSString
        if let pronto = cache.object(forKey: k) { return pronto.valor }
        var montador = Montador(tema: tema, tamanho: tamanho)
        montador.por(Markdown.blocos(markdown), recuo: 0)
        montador.fechar(recuo: 0)
        cache.setObject(Guardado(montador.saida), forKey: k)
        return montador.saida
    }

    @MainActor
    struct Montador {
        let tema: Tema
        let tamanho: CGFloat
        var saida: [SegmentoNoLugar] = []
        private var texto = NSMutableAttributedString()
        /// Cor do texto corrido: a citação sai mais apagada.
        var cor = "tx"

        init(tema: Tema, tamanho: CGFloat, cor: String = "tx") {
            self.tema = tema
            self.tamanho = tamanho
            self.cor = cor
        }

        mutating func por(_ blocos: [BlocoMd], recuo: CGFloat) {
            for bloco in blocos { por(bloco, recuo: recuo) }
        }

        mutating func fechar(recuo: CGFloat) {
            guard texto.length > 0 else { return }
            // A quebra do último parágrafo não conta: deixaria uma linha vazia embaixo.
            if texto.string.hasSuffix("\n") { texto.deleteCharacters(in: NSRange(location: texto.length - 1, length: 1)) }
            saida.append(.init(id: saida.count, segmento: .texto(texto)))
            texto = NSMutableAttributedString()
        }

        private mutating func solto(_ s: Segmento, recuo: CGFloat) {
            fechar(recuo: recuo)
            saida.append(.init(id: saida.count, recuo: recuo, segmento: s))
        }

        private mutating func por(_ bloco: BlocoMd, recuo: CGFloat) {
            switch bloco {
            case .paragrafo(let t):
                paragrafo(Letras.ns(t, tema: tema, tamanho: tamanho, cor: cor), recuo: recuo, primeira: recuo, depois: 9)
            case .titulo(let nivel, let t):
                let maior: CGFloat = [1: 6, 2: 4, 3: 2][nivel] ?? 0.5
                let antes: CGFloat = texto.length == 0 ? 0 : 8
                paragrafo(Letras.ns(t, tema: tema, tamanho: tamanho + maior, cor: "tx", titulo: true), recuo: recuo, primeira: recuo, antes: antes, depois: 6)
            case .lista(let ordenada, let itens):
                for item in itens { por(item, ordenada: ordenada, recuo: recuo) }
            case .codigo(let lingua, let t): solto(.codigo(lingua: lingua, texto: t), recuo: recuo)
            case .diagrama(let t): solto(.diagrama(t), recuo: recuo)
            case .tabela(let c, let l): solto(.tabela(cabecalho: c, linhas: l), recuo: recuo)
            case .regua: solto(.regua, recuo: recuo)
            case .citacao(let dentro):
                var outro = Montador(tema: tema, tamanho: tamanho, cor: "mut")
                outro.por(dentro, recuo: 0)
                outro.fechar(recuo: 0)
                solto(.citacao(outro.saida), recuo: recuo)
            }
        }

        private mutating func por(_ item: BlocoMd.ItemDeLista, ordenada: Bool, recuo: CGFloat) {
            let passo: CGFloat = ordenada ? 24 : 18
            let marca = item.marcado.map { $0 ? "☑" : "☐" } ?? (ordenada ? "\(item.ordem)." : "•")
            let sinal = NSMutableAttributedString(string: "\t\(marca)\t", attributes: [
                .font: Letras.fonte(tamanho, .medium), .foregroundColor: tema.nsCor(item.marcado == true ? "ok" : "fnt"),
            ])
            var resto = item.blocos[...]
            if case .paragrafo(let t)? = resto.first {
                sinal.append(Letras.ns(t, tema: tema, tamanho: tamanho, cor: cor))
                resto = resto.dropFirst()
            }
            paragrafo(sinal, recuo: recuo + passo, primeira: recuo, depois: 4, marca: (recuo + (ordenada ? passo - 8 : 4), ordenada))
            por(Array(resto), recuo: recuo + passo)
        }

        private mutating func paragrafo(_ t: NSAttributedString, recuo: CGFloat, primeira: CGFloat, antes: CGFloat = 0, depois: CGFloat, marca: (CGFloat, Bool)? = nil) {
            let p = NSMutableParagraphStyle()
            p.headIndent = recuo
            p.firstLineHeadIndent = primeira
            p.paragraphSpacingBefore = antes
            p.paragraphSpacing = depois
            p.lineSpacing = 3.5
            if let (x, direita) = marca {
                p.tabStops = [NSTextTab(textAlignment: direita ? .right : .left, location: x), NSTextTab(textAlignment: .left, location: recuo)]
            }
            let linha = NSMutableAttributedString(attributedString: t)
            linha.append(NSAttributedString(string: "\n", attributes: [.font: Letras.fonte(tamanho)]))
            linha.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: linha.length))
            texto.append(linha)
        }
    }
}

/// Do texto com intenções (negrito, código, link) às letras da casa.
@MainActor
enum Letras {
    static func fonte(_ tamanho: CGFloat, _ peso: NSFont.Weight = .regular) -> NSFont { Fontes.ns(tamanho, peso) }
    static func mono(_ tamanho: CGFloat) -> NSFont { Fontes.nsMono(tamanho * CGFloat(Aparencia.emUso.escala)) }

    static func ns(_ t: AttributedString, tema: Tema, tamanho: CGFloat, cor: String, titulo: Bool = false) -> NSAttributedString {
        let saida = NSMutableAttributedString()
        for trecho in t.runs {
            let cru = String(t[trecho.range].characters)
            let i = trecho.inlinePresentationIntent ?? []
            var a: [NSAttributedString.Key: Any] = [.foregroundColor: tema.nsCor(cor)]
            if i.contains(.code) {
                a[.font] = mono(tamanho * 0.9)
                a[.backgroundColor] = tema.nsCor("elev")
                a[.foregroundColor] = tema.nsCor("acct")
                // Caminho de arquivo citado como código abre com um clique, sem mudar de cara.
                if trecho.link == nil, CaminhoCitado.parece(cru) { a[.link] = CaminhoCitado.url(cru) }
            } else if titulo {
                a[.font] = NSFont(name: "BricolageGrotesque96ptExtraBold-SemiBold", size: tamanho * CGFloat(Aparencia.emUso.escala)) ?? fonte(tamanho, .semibold)
            } else {
                a[.font] = fonte(tamanho, i.contains(.stronglyEmphasized) ? .semibold : .regular)
            }
            if i.contains(.emphasized) { a[.obliqueness] = 0.16 }
            if i.contains(.strikethrough) { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = trecho.link {
                a[.link] = link
                a[.foregroundColor] = tema.nsCor("acct")
                a[.underlineStyle] = NSUnderlineStyle.single.rawValue
                a[.underlineColor] = tema.nsCor("acct").withAlphaComponent(0.45)
            }
            saida.append(NSAttributedString(string: cru, attributes: a))
        }
        return saida
    }

    /// O mesmo para um `Text` do SwiftUI (as células da tabela).
    static func swiftUI(_ t: AttributedString, tema: Tema, tamanho: CGFloat, forte: Bool = false) -> AttributedString {
        var saida = t
        for trecho in t.runs {
            let i = trecho.inlinePresentationIntent ?? []
            let faixa = trecho.range
            if i.contains(.code) {
                saida[faixa].font = .metisMono(tamanho * 0.9)
                saida[faixa].foregroundColor = tema.cor("acct")
            } else {
                var f = Font.metis(tamanho, forte || i.contains(.stronglyEmphasized) ? .semibold : .regular)
                if i.contains(.emphasized) { f = f.italic() }
                saida[faixa].font = f
            }
            if trecho.link != nil {
                saida[faixa].foregroundColor = tema.cor("acct")
                saida[faixa].underlineStyle = .single
            }
        }
        return saida
    }
}

/// Um caminho escrito como código (`mac/Sources/App.swift:120`): clicar mostra o arquivo.
enum CaminhoCitado {
    static func parece(_ texto: String) -> Bool {
        guard texto.count < 260, texto.contains("/"), !texto.contains("://"), !texto.contains(where: \.isWhitespace) else { return false }
        return texto.range(of: #"^[~.@\w-]*(/[\w.@+-]+)+\.\w{1,8}(:\d+)?(-\d+)?$"#, options: .regularExpression) != nil
    }

    static func url(_ texto: String) -> URL? {
        let semLinha = texto.replacingOccurrences(of: #":\d+(-\d+)?$"#, with: "", options: .regularExpression)
        var c = URLComponents()
        c.scheme = "metis-arquivo"
        c.path = semLinha.hasPrefix("/") ? semLinha : "/./" + semLinha
        return c.url
    }

    /// O caminho de volta, como estava escrito.
    static func caminho(_ url: URL) -> String? {
        guard url.scheme == "metis-arquivo" else { return nil }
        let p = url.path(percentEncoded: false)
        return p.hasPrefix("/./") ? String(p.dropFirst(3)) : p
    }
}

/// O que se pode fazer a partir de um pedaço da conversa (quem sabe fazer é o painel).
@MainActor
final class AcoesDaConversa {
    var abrirLink: (URL, _ foraDaMetis: Bool) -> Void = { _, _ in }
    var abrirArquivo: (String) -> Void = { _ in }
    var focarBarra: () -> Void = {}
    /// Tecla digitada com a conversa em foco: vai para a barra.
    var digitar: (NSEvent) -> Void = { _ in }
    var buscar: () -> Void = {}
    var mostrarTerminal: () -> Void = {}
    var ver: (Visto) -> Void = { _ in }
    var pasta = ""

    func abrir(_ alvo: Any, fora: Bool = false) {
        guard let url = alvo as? URL ?? (alvo as? String).flatMap({ URL(string: $0) }) else { return }
        if let caminho = CaminhoCitado.caminho(url) { return abrirArquivo(CaminhoDaConversa.resolver(caminho, pasta: pasta)) }
        if ["http", "https", "metis-nota"].contains(url.scheme?.lowercased() ?? "") { return abrirLink(url, fora) }
        if CaminhoDaConversa.local(url.absoluteString) {
            let semMarca = url.absoluteString.split(separator: "#").first.map(String.init) ?? ""
            abrirArquivo(CaminhoDaConversa.resolver(semMarca, pasta: pasta))
        } else if url.scheme == "mailto" { NSWorkspace.shared.open(url) }
    }
}

extension EnvironmentValues {
    @Entry var acoesDaConversa: AcoesDaConversa? = nil
    /// O que a busca da conversa (⌘F) procura: cada texto pinta os achados dele.
    @Entry var buscaDaConversa: String = ""
}

/// Texto que se seleciona inteiro, atravessando parágrafos, com links clicáveis: um `NSTextView`
/// que não rola e que mede a própria altura.
struct TextoRico: NSViewRepresentable {
    let texto: NSAttributedString
    /// Ocupa só a largura do texto (o balão da sua mensagem) em vez da largura toda.
    var justo = false
    /// Não quebra linha (código, dentro de uma rolagem horizontal).
    var semQuebra = false
    /// O texto da mensagem inteira, para "Copiar a mensagem".
    var mensagem: String?
    @Environment(\.tema) private var tema
    @Environment(\.acoesDaConversa) private var acoes
    @Environment(\.buscaDaConversa) private var busca

    func makeNSView(context: Context) -> TextoDaConversa { TextoDaConversa.criar() }

    func updateNSView(_ v: TextoDaConversa, context: Context) {
        v.acoes = acoes
        v.mensagem = mensagem
        v.semQuebra = semQuebra
        v.corDoCodigo = tema.nsCor("elev")
        v.selectedTextAttributes = [.backgroundColor: tema.nsCor("acc").withAlphaComponent(0.32)]
        v.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        v.mostrar(texto)
        v.pintar(busca: busca, cor: tema.nsCor("warn").withAlphaComponent(0.38))
    }

    func sizeThatFits(_ proposta: ProposedViewSize, nsView v: TextoDaConversa, context: Context) -> CGSize? {
        let pedida = proposta.width ?? .greatestFiniteMagnitude
        let largura = semQuebra || !pedida.isFinite ? .greatestFiniteMagnitude : max(20, pedida)
        let medida = v.medir(largura)
        if semQuebra || justo || largura == .greatestFiniteMagnitude { return CGSize(width: min(medida.width, largura), height: medida.height) }
        return CGSize(width: largura, height: medida.height)
    }
}

final class TextoDaConversa: NSTextView, NSTextViewDelegate {
    weak var acoes: AcoesDaConversa?
    var mensagem: String?
    var semQuebra = false
    var corDoCodigo: NSColor = .clear {
        didSet { (layoutManager as? LayoutDaConversa)?.corDoCodigo = corDoCodigo }
    }
    private var mostrado: NSAttributedString?
    private var medidas: [CGFloat: CGSize] = [:]
    private var pintado = ""

    /// O TextKit 1, com um desenhista próprio para o fundo arredondado do código. Quem guarda o
    /// armazém é a view (o `NSTextView` só segura o contêiner).
    private var armazem: NSTextStorage?

    static func criar() -> TextoDaConversa {
        let armazem = NSTextStorage()
        let desenhista = LayoutDaConversa()
        armazem.addLayoutManager(desenhista)
        let caixa = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        caixa.lineFragmentPadding = 0
        caixa.widthTracksTextView = false
        desenhista.addTextContainer(caixa)
        let v = TextoDaConversa(frame: .zero, textContainer: caixa)
        v.armazem = armazem
        v.isEditable = false
        v.isSelectable = true
        v.drawsBackground = false
        v.textContainerInset = .zero
        v.isVerticallyResizable = false
        v.isHorizontallyResizable = false
        v.isAutomaticLinkDetectionEnabled = false
        v.delegate = v
        return v
    }

    func mostrar(_ novo: NSAttributedString) {
        if mostrado === novo || mostrado?.isEqual(to: novo) == true { return }
        mostrado = novo
        medidas = [:]
        pintado = ""
        textStorage?.setAttributedString(novo)
    }

    func medir(_ largura: CGFloat) -> CGSize {
        if let pronta = medidas[largura] { return pronta }
        guard let caixa = textContainer, let desenhista = layoutManager else { return .zero }
        // Mudar o contêiner faz o NSTextView se redimensionar, o que devolveria a largura antiga.
        medindo = true
        defer { medindo = false }
        caixa.size = NSSize(width: largura, height: .greatestFiniteMagnitude)
        desenhista.ensureLayout(for: caixa)
        let usada = desenhista.usedRect(for: caixa)
        let medida = CGSize(width: ceil(usada.width) + 1, height: ceil(usada.height))
        if medidas.count > 6 { medidas = [:] }
        medidas[largura] = medida
        return medida
    }

    private var medindo = false

    override func setFrameSize(_ novo: NSSize) {
        super.setFrameSize(novo)
        acertarLargura()
    }

    override func viewWillDraw() {
        acertarLargura()
        super.viewWillDraw()
    }

    /// O SwiftUI mede em várias larguras; a que vale na hora de desenhar é a da view, do jeito que foi medida: ela chega
    /// arredondada ao pixel, e essa fração já fez um parágrafo quebrar em outro lugar (uma linha a mais ou cortada).
    private func acertarLargura() {
        guard !medindo, bounds.width > 1 else { return }
        let medida = medidas.filter { abs($0.key - bounds.width) < 1 && abs($0.value.height - bounds.height) < 1 }.keys.min { abs($0 - bounds.width) < abs($1 - bounds.width) }
        let largura = semQuebra ? CGFloat.greatestFiniteMagnitude : medida ?? bounds.width
        if textContainer?.size.width != largura { textContainer?.size = NSSize(width: largura, height: .greatestFiniteMagnitude) }
    }

    /// Pinta o que a busca achou, sem mexer no texto.
    func pintar(busca: String, cor: NSColor) {
        guard busca != pintado, let desenhista = layoutManager else { return }
        pintado = busca
        let tudo = NSRange(location: 0, length: (string as NSString).length)
        desenhista.removeTemporaryAttribute(.backgroundColor, forCharacterRange: tudo)
        guard !busca.isEmpty else { return }
        for faixa in BuscaNoTexto.achar(busca, em: string) {
            desenhista.addTemporaryAttribute(.backgroundColor, value: cor, forCharacterRange: faixa)
        }
    }

    // Clique sem selecionar volta para a barra de baixo, que é a única entrada; letra digitada também.
    override func mouseDown(with evento: NSEvent) {
        super.mouseDown(with: evento)
        if selectedRange().length == 0, !clicouLink { acoes?.focarBarra() }
        clicouLink = false
    }
    private var clicouLink = false

    override func keyDown(with evento: NSEvent) {
        let mods = evento.modifierFlags.intersection([.command, .control])
        if mods.isEmpty, let c = evento.characters?.unicodeScalars.first, !CharacterSet.controlCharacters.contains(c), c.value < 0xF700 {
            acoes?.digitar(evento)
        } else { super.keyDown(with: evento) }
    }

    override func resignFirstResponder() -> Bool {
        let saiu = super.resignFirstResponder()
        if saiu { setSelectedRange(NSRange(location: 0, length: 0)) }
        return saiu
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        clicouLink = true
        acoes?.abrir(link, fora: NSEvent.modifierFlags.contains(.shift))
        return true
    }

    override func menu(for evento: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func item(_ titulo: String, _ tecla: String = "", ligado: Bool = true, _ acao: @escaping () -> Void) {
            let i = ItemDeMenu(titulo, tecla, acao)
            i.isEnabled = ligado
            menu.addItem(i)
        }
        menu.autoenablesItems = false
        let selecao = (string as NSString).substring(with: selectedRange())
        item("Copiar", "c", ligado: !selecao.isEmpty) { copiar(selecao) }
        if let mensagem, !mensagem.isEmpty { item("Copiar a mensagem") { copiar(mensagem) } }
        item("Selecionar tudo", "a") { [weak self] in
            self?.window?.makeFirstResponder(self)
            self?.selectAll(nil)
        }
        if !selecao.isEmpty {
            item("Buscar “\(selecao.prefix(24).replacingOccurrences(of: "\n", with: " "))\(selecao.count > 24 ? "…" : "")” na web") { [weak self] in
                var c = URLComponents(string: "https://www.google.com/search")!
                c.queryItems = [URLQueryItem(name: "q", value: selecao)]
                if let url = c.url { self?.acoes?.abrirLink(url, false) }
            }
        }
        if let link = linkSob(evento) {
            menu.addItem(.separator())
            let caminho = CaminhoCitado.caminho(link)
            let web = ["http", "https"].contains(link.scheme ?? "")
            item(web ? "Abrir o link" : "Abrir o arquivo") { [weak self] in self?.acoes?.abrir(link) }
            if web { item("Abrir no navegador do Mac") { NSWorkspace.shared.open(link) } }
            let pasta = acoes?.pasta ?? ""
            item(web ? "Copiar o link" : "Copiar o caminho") {
                copiar(web ? link.absoluteString : CaminhoDaConversa.resolver(caminho ?? link.absoluteString, pasta: pasta))
            }
        }
        menu.addItem(.separator())
        item("Buscar na conversa", "f") { [weak self] in self?.acoes?.buscar() }
        item("Mostrar o terminal") { [weak self] in self?.acoes?.mostrarTerminal() }
        return menu
    }

    private func linkSob(_ evento: NSEvent) -> URL? {
        let ponto = convert(evento.locationInWindow, from: nil)
        let i = characterIndexForInsertion(at: ponto)
        guard i < (textStorage?.length ?? 0) else { return nil }
        let valor = textStorage?.attribute(.link, at: i, effectiveRange: nil)
        return valor as? URL ?? (valor as? String).flatMap { URL(string: $0) }
    }
}

/// Desenha o fundo do código em linha como uma pílula, e não como um retângulo seco.
final class LayoutDaConversa: NSLayoutManager {
    var corDoCodigo: NSColor = .clear

    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange faixa: NSRange, color: NSColor) {
        guard color == corDoCodigo else { return super.fillBackgroundRectArray(rects, count: count, forCharacterRange: faixa, color: color) }
        for i in 0..<count {
            // O retângulo da linha inclui o espaço entre linhas, embaixo: a pílula fica só na letra.
            var r = rects[i]
            r.size.height -= min(3.5, r.height * 0.2)
            NSBezierPath(roundedRect: r.insetBy(dx: -1.5, dy: 0.5), xRadius: 4, yRadius: 4).fill()
        }
    }
}

final class ItemDeMenu: NSMenuItem {
    private let feito: () -> Void

    init(_ titulo: String, _ tecla: String = "", _ acao: @escaping () -> Void) {
        feito = acao
        super.init(title: titulo, action: #selector(fazer), keyEquivalent: tecla)
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fazer() { feito() }
}

/// Onde um texto aparece noutro, sem ligar para maiúscula nem acento.
enum BuscaNoTexto {
    static func achar(_ busca: String, em texto: String) -> [NSRange] {
        guard !busca.isEmpty else { return [] }
        let ns = texto as NSString
        var achados: [NSRange] = []
        var de = 0
        while de < ns.length {
            let r = ns.range(of: busca, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: de, length: ns.length - de))
            if r.location == NSNotFound { break }
            achados.append(r)
            de = r.location + max(1, r.length)
        }
        return achados
    }
}
