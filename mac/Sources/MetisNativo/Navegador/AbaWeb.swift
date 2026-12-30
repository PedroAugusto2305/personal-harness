import AppKit
import MetisNucleo
import WebKit

/// Uma aba do navegador embutido (F2): um `WKWebView` de verdade, view normal do layout (na MÊTIS
/// atual era um WebKit filho da janela posto por cima da tela, e os menus abriam por baixo dele).
///
/// A página fala com a MÊTIS como na MÊTIS em Tauri: o `browser.js` (o mesmo arquivo, injetado em toda
/// página) navega para `metis://pick|key|design-off?d=…`, e a aba cancela a navegação e lê o pedido.
/// Nenhuma página ganha acesso ao app nem ao token do núcleo; o pior que ela faz é mandar uma
/// escolha falsa do modo de design, que só vale com o modo ligado e cai na caixa para revisar.
@MainActor @Observable
final class AbaWeb: NSObject, Identifiable {
    /// `browser-n…`: o `aba` que o agente vê no `navegador_abas` e pode pedir de volta.
    let id: String
    /// A worktree da aba (a raiz do `cwd` do agente que a abriu, ou a do terminal em que você estava).
    let raiz: String
    let anonima: Bool
    /// O perfil (o cofre de cookies) em que a página nasceu. Trocar de perfil recria a página.
    private(set) var perfil: PerfilNavegador

    var url = "about:blank"
    var titulo: String?
    var carregando = false
    var progresso = 0.0
    var podeVoltar = false
    var podeAvancar = false
    var design = false
    /// O aparelho emulado ("" = tela inteira).
    var aparelho = "" {
        didSet {
            guard aparelho != oldValue else { return }
            web.customUserAgent = Aparelho.com(aparelho).userAgent
            web.reload()
            aoMudarGeometria?()
        }
    }
    /// O zoom escolhido para a página (o do aparelho encolhido multiplica por cima).
    var zoom = 1.0 {
        didSet { aplicarZoom() }
    }
    /// Zoom do encaixe do aparelho (1 em tela inteira); quem põe é a moldura.
    var zoomDoAparelho = 1.0 {
        didSet { aplicarZoom() }
    }
    /// Última ação de um agente (o chip "agente" fica aceso uns segundos).
    var agenteEm: Date?

    private(set) var web: WKWebView
    @ObservationIgnored private var observacoes: [NSKeyValueObservation] = []
    @ObservationIgnored weak var navegador: Navegador?
    @ObservationIgnored var aoMudarGeometria: (() -> Void)?

    init(id: String, raiz: String, url: String, perfil: PerfilNavegador, anonima: Bool, navegador: Navegador) {
        self.id = id
        self.raiz = raiz
        self.anonima = anonima
        self.perfil = perfil
        self.navegador = navegador
        self.url = url
        web = AbaWeb.criarWeb(perfil: perfil, anonima: anonima, script: navegador.script)
        super.init()
        ligar()
        carregar(url)
    }

    // MARK: - O WebKit

    private static func criarWeb(perfil: PerfilNavegador, anonima: Bool, script: String) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Perfil: cada um tem o próprio cofre de cookies e de armazenamento; o Padrão é o de sempre.
        if anonima {
            config.websiteDataStore = .nonPersistent()
        } else if let id = Cofre.uuid(perfil.identificador) {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
        } else {
            config.websiteDataStore = .default()
        }
        if !script.isEmpty {
            config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        // O inspetor (o botão </> e o "Inspecionar elemento" do menu da página).
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        web.isInspectable = true
        web.allowsBackForwardNavigationGestures = true
        web.allowsMagnification = true
        web.underPageBackgroundColor = .clear
        return web
    }

    private func ligar() {
        web.navigationDelegate = self
        web.uiDelegate = self
        web.customUserAgent = Aparelho.com(aparelho).userAgent
        // O WebKit avisa na thread principal; as observações só copiam para o estado da aba.
        observacoes = [
            web.observe(\.title, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.titulo = (web.title ?? "").isEmpty ? nil : web.title }
            },
            web.observe(\.url, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    guard let self, let novo = web.url?.absoluteString else { return }
                    // Trocar só o # (o claude.ai faz isso ao abrir um artefato) não é outra página: o título fica.
                    if novo.split(separator: "#").first != self.url.split(separator: "#").first { self.titulo = web.title }
                    self.url = novo
                }
            },
            web.observe(\.isLoading, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.carregando = web.isLoading }
            },
            web.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.progresso = web.estimatedProgress }
            },
            web.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.podeVoltar = web.canGoBack }
            },
            web.observe(\.canGoForward, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.podeAvancar = web.canGoForward }
            },
        ]
    }

    /// Outro perfil: a página renasce no cofre dele, no mesmo endereço.
    func trocarPerfil(_ novo: PerfilNavegador) {
        guard novo.id != perfil.id || novo.identificador != perfil.identificador, !anonima else { return }
        let onde = web.superview
        let quadro = web.frame
        let endereco = url
        web.removeFromSuperview()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        observacoes.removeAll()
        perfil = novo
        web = AbaWeb.criarWeb(perfil: novo, anonima: anonima, script: navegador?.script ?? "")
        ligar()
        aplicarZoom()
        if let onde {
            web.frame = quadro
            onde.addSubview(web)
        }
        carregar(endereco)
    }

    func fechar() {
        design = false
        web.stopLoading()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        observacoes.removeAll()
        web.removeFromSuperview()
    }

    private func aplicarZoom() {
        web.pageZoom = max(0.25, min(3, zoom * zoomDoAparelho))
    }

    // MARK: - Ações da barra

    func carregar(_ endereco: String) {
        let alvo = Endereco.normalizar(endereco)
        url = alvo
        if alvo == "about:blank" {
            web.loadHTMLString("", baseURL: nil)
        } else if let u = URL(string: alvo) {
            web.load(URLRequest(url: u))
        }
    }

    func voltar() { if web.canGoBack { web.goBack() } }
    func avancar() { if web.canGoForward { web.goForward() } }
    func recarregar() {
        if web.url == nil { carregar(url) } else { web.reload() }
    }
    func parar() { web.stopLoading() }

    func ligarDesign(_ ligado: Bool) {
        design = ligado
        web.evaluateJavaScript("window.__metis && window.__metis.design(\(ligado))", completionHandler: nil)
        if ligado { web.window?.makeFirstResponder(web) }
    }

    /// O inspetor do WebKit (o mesmo do Safari), pela classe privada que o "Inspecionar elemento" usa.
    func abrirInspetor() {
        guard web.responds(to: NSSelectorFromString("_inspector")),
              let inspetor = web.value(forKey: "_inspector") as? NSObject,
              inspetor.responds(to: NSSelectorFromString("show")) else {
            navegador?.avisar("Inspetor: clique com o botão direito na página → Inspecionar elemento.")
            return
        }
        inspetor.perform(NSSelectorFromString("show"))
    }

    func abrirFora() {
        guard let u = URL(string: url), ["http", "https"].contains(u.scheme ?? "") else { return }
        NSWorkspace.shared.open(u)
    }

    // MARK: - Para os agentes

    /// Roda um script e devolve o valor como o WebKit entrega (o `browser_eval` da MÊTIS em Tauri). Valor
    /// que o WebKit não traduz (undefined, um elemento) volta nil.
    func rodar(_ script: String, segundos: Double = 15) async throws -> Any? {
        try await comPrazo(segundos, "a página não respondeu (ainda carregando?)") { pronto in
            self.web.evaluateJavaScript(script) { valor, erro in
                if let erro = erro as NSError?, !(erro.domain == WKError.errorDomain && erro.code == WKError.javaScriptResultTypeIsUnsupported.rawValue) {
                    let detalhe = (erro.userInfo["WKJavaScriptExceptionMessage"] as? String) ?? erro.localizedDescription
                    pronto(.failure(ErroDaPagina(detalhe)))
                } else {
                    pronto(.success(AnyBox(valor: valor)))
                }
            }
        }.valor
    }

    /// A parte visível da página em JPEG (base64), com 1 pixel por pixel da página.
    func foto() async throws -> String {
        let config = WKSnapshotConfiguration()
        let escala = web.window?.backingScaleFactor ?? 1
        if escala > 1, web.bounds.width > 1 { config.snapshotWidth = NSNumber(value: Double(web.bounds.width / escala)) }
        let caixa = try await comPrazo(20, "a foto não ficou pronta em 20 s") { pronto in
            self.web.takeSnapshot(with: config) { imagem, erro in
                if let imagem { pronto(.success(AnyBox(valor: imagem))) } else { pronto(.failure(erro ?? ErroDaPagina("o WebKit não devolveu a imagem"))) }
            }
        }
        guard let imagem = caixa.valor as? NSImage, let tiff = imagem.tiffRepresentation, let mapa = NSBitmapImageRep(data: tiff),
              let jpeg = mapa.representation(using: .jpeg, properties: [.compressionFactor: 0.72]) else {
            throw ErroDaPagina("não deu para gerar o JPEG")
        }
        return jpeg.base64EncodedString()
    }

    /// Espera a resposta de um pedido ao WebKit com prazo (ele pode nunca chamar de volta).
    private func comPrazo(_ segundos: Double, _ atrasou: String, _ pedir: @escaping (@escaping (Result<AnyBox, Error>) -> Void) -> Void) async throws -> AnyBox {
        let vez = UmaVez()
        return try await withCheckedThrowingContinuation { (fim: CheckedContinuation<AnyBox, Error>) in
            pedir { resultado in vez.uma { fim.resume(with: resultado) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + segundos) {
                vez.uma { fim.resume(throwing: ErroDaPagina(atrasou)) }
            }
        }
    }

    // MARK: - Mensagens da página (metis://)

    fileprivate func mensagem(_ pedido: URL) {
        let dados = URLComponents(url: pedido, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "d" }?.value ?? ""
        switch pedido.host ?? "" {
        case "pick" where design:
            if let escolha = try? JSONDecoder().decode(EscolhaDeDesign.self, from: Data(dados.utf8)) {
                navegador?.escolheu(escolha, em: self)
            }
        case "key":
            Teclas.repassar(dados)
        case "design-off":
            design = false
        default:
            break
        }
    }
}

/// O valor do WebKit atravessando a espera.
struct AnyBox: @unchecked Sendable { let valor: Any? }

/// Responde uma vez só: a resposta do WebKit ou o prazo, o que vier primeiro (tudo na thread principal).
final class UmaVez: @unchecked Sendable {
    private var feito = false
    func uma(_ acao: () -> Void) {
        guard !feito else { return }
        feito = true
        acao()
    }
}

struct ErroDaPagina: LocalizedError {
    let texto: String
    init(_ texto: String) { self.texto = texto }
    var errorDescription: String? { texto }
}

// MARK: - Navegação, janelas novas e downloads

extension AbaWeb: WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor acao: WKNavigationAction, preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        guard let alvo = acao.request.url else { return (.allow, preferences) }
        if alvo.scheme == "metis" {
            mensagem(alvo)
            return (.cancel, preferences)
        }
        if acao.shouldPerformDownload { return (.download, preferences) }
        // mailto:, tel:, o App Store…: com o app do Mac que abre cada um.
        if let esquema = alvo.scheme?.lowercased(), !["http", "https", "about", "data", "blob", "file", "javascript"].contains(esquema) {
            NSWorkspace.shared.open(alvo)
            return (.cancel, preferences)
        }
        return (.allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor resposta: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if !resposta.canShowMIMEType { return .download }
        if let http = resposta.response as? HTTPURLResponse,
           let disposicao = http.value(forHTTPHeaderField: "Content-Disposition"), disposicao.lowercased().hasPrefix("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    /// O WebKit grava primeiro numa pasta temporária do app: dar ~/Downloads direto a ele faz o macOS
    /// pedir licença da pasta (a primeira vez) com a thread principal parada, e a janela congela até a
    /// resposta. No fim, o arquivo passa para ~/Downloads fora da thread principal.
    func download(_ download: WKDownload, decideDestinationUsing resposta: URLResponse, suggestedFilename: String) async -> URL? {
        let temporaria = FileManager.default.temporaryDirectory.appendingPathComponent("metis-downloads/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temporaria, withIntermediateDirectories: true)
        let nome = Downloads.destino(sugerido: suggestedFilename, url: resposta.url, pasta: temporaria) { _ in false }
        navegador?.baixando(download, em: nome)
        return nome
    }

    func downloadDidFinish(_ download: WKDownload) {
        navegador?.baixou(download, ok: true)
    }

    func download(_ download: WKDownload, didFailWithError erro: Error, resumeData: Data?) {
        navegador?.baixou(download, ok: false)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if design { webView.evaluateJavaScript("window.__metis && window.__metis.design(true)", completionHandler: nil) }
        guard !anonima, let endereco = webView.url?.absoluteString, Endereco.aceito(endereco) else { return }
        navegador?.visitou(endereco, aba: self)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError erro: Error) { falhou(erro) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError erro: Error) { falhou(erro) }

    private func falhou(_ erro: Error) {
        let ns = erro as NSError
        // Cancelada (outra navegação por cima, ou a mensagem metis://) e "virou download" não são erro.
        if ns.code == NSURLErrorCancelled || (ns.domain == "WebKitErrorDomain" && [102, 204].contains(ns.code)) { return }
        navegador?.avisar("A página não abriu: \(ns.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // A página caiu (memória, travou): abre de novo onde estava.
        webView.reload()
    }

    /// target=_blank e window.open viram uma aba nova da MÊTIS, não uma janela solta.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for acao: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let alvo = acao.request.url?.absoluteString, !alvo.isEmpty, alvo != "about:blank" {
            navegador?.abrir(alvo, raiz: raiz, perfil: perfil, anonima: anonima, fundo: false)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parametros: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let painel = NSOpenPanel()
        painel.allowsMultipleSelection = parametros.allowsMultipleSelection
        painel.canChooseDirectories = parametros.allowsDirectories
        painel.canChooseFiles = true
        return painel.runModal() == .OK ? painel.urls : nil
    }

    // Os diálogos da página (alert, confirm, prompt) saem como folha da janela, sem travar o app.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage mensagem: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await dialogo(mensagem, botoes: ["OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage mensagem: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await dialogo(mensagem, botoes: ["OK", "Cancelar"]) == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt pergunta: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let campo = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        campo.stringValue = defaultText ?? ""
        return await dialogo(pergunta, botoes: ["OK", "Cancelar"], acessorio: campo) == .alertFirstButtonReturn ? campo.stringValue : nil
    }

    private func dialogo(_ texto: String, botoes: [String], acessorio: NSView? = nil) async -> NSApplication.ModalResponse {
        let alerta = NSAlert()
        alerta.messageText = URL(string: url)?.host ?? "Página"
        alerta.informativeText = texto
        botoes.forEach { alerta.addButton(withTitle: $0) }
        alerta.accessoryView = acessorio
        // Página no estacionamento: a folha sairia numa janela que ninguém vê.
        guard let janela = web.window, NSApp.janelasAVista.contains(janela), janela.frame.intersects(NSScreen.main?.frame ?? .zero) else {
            return alerta.runModal()
        }
        return await withCheckedContinuation { fim in
            alerta.beginSheetModal(for: janela) { fim.resume(returning: $0) }
        }
    }
}

/// Os atalhos apertados dentro da página (⌘K, ⌘L, ⌘1…) voltam para o app: o `browser.js` os
/// segura e manda `metis://key`, e aqui eles viram a tecla de novo, para o menu do app.
enum Teclas {
    @MainActor static func repassar(_ dados: String) {
        struct Tecla: Decodable { var key: String; var code: String?; var meta: Bool; var shift: Bool; var ctrl: Bool; var alt: Bool }
        guard let t = try? JSONDecoder().decode(Tecla.self, from: Data(dados.utf8)), let janela = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        var mods: NSEvent.ModifierFlags = []
        if t.meta { mods.insert(.command) }
        if t.shift { mods.insert(.shift) }
        if t.ctrl { mods.insert(.control) }
        if t.alt { mods.insert(.option) }
        let caractere = t.code == "Backquote" ? "`" : t.key.lowercased()
        guard let evento = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: janela.windowNumber, context: nil, characters: caractere,
                                            charactersIgnoringModifiers: caractere, isARepeat: false, keyCode: 0) else { return }
        _ = NSApp.mainMenu?.performKeyEquivalent(with: evento)
    }
}
