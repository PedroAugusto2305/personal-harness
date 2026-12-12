import AppKit
import MetisNucleo
import SwiftUI
import WebKit

/// O navegador embutido da MÊTIS nativa (F2): as abas de todas as worktrees, os perfis do núcleo, o
/// painel ao lado dos terminais e os comandos `navegador_*` dos agentes (em `ComandosDoAgente.swift`).
///
/// Uma aba que não está no painel continua viva (o agente pode estar usando): a página fica numa
/// janela fora da tela, o "estacionamento", e volta ao painel quando a aba aparece.
@MainActor @Observable
final class Navegador {
    var abas: [AbaWeb] = []
    /// A aba escolhida em cada worktree (a que o agente usa quando não diz qual).
    var ativa: [String: String] = [:]
    var perfis: [PerfilNavegador] = [.padrao]
    /// O painel do navegador ao lado da tela.
    var aberto = UserDefaults.standard.bool(forKey: "navegador.aberto") {
        didSet { UserDefaults.standard.set(aberto, forKey: "navegador.aberto") }
    }
    /// Largura do painel (arrastando a divisória).
    var largura = UserDefaults.standard.object(forKey: "navegador.largura") as? Double ?? 560 {
        didSet { UserDefaults.standard.set(largura, forKey: "navegador.largura") }
    }
    /// O perfil em que as abas novas nascem.
    var perfilPadrao = UserDefaults.standard.string(forKey: "navegador.perfil") ?? "padrao" {
        didSet { UserDefaults.standard.set(perfilPadrao, forKey: "navegador.perfil") }
    }
    /// O aviso curto do painel (download, erro da página, elemento mandado).
    var aviso: String?
    /// O elemento escolhido no modo de design, esperando ir para um agente.
    var escolha: (aba: AbaWeb, texto: String)?
    /// Pedido de foco no endereço (⌘L).
    var focarEndereco = 0
    /// Quem atende os comandos dos agentes agora (o núcleo decide pelos dois apps).
    var dono: DonoDoNavegador?

    /// O `browser.js` da casca Tauri, o mesmo arquivo nos dois apps.
    @ObservationIgnored let script: String = Navegador.lerScript()
    @ObservationIgnored weak var estado: EstadoApp?
    @ObservationIgnored private var contador = 0
    @ObservationIgnored private var downloads: [ObjectIdentifier: URL] = [:]
    @ObservationIgnored private var avisoTarefa: Task<Void, Never>?
    @ObservationIgnored private lazy var estacionamento: NSWindow = {
        // Fora da tela, mas na frente: o WebKit segue desenhando, a foto sai e os timers não dormem.
        let janela = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 1280, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        janela.isReleasedWhenClosed = false
        janela.ignoresMouseEvents = true
        janela.collectionBehavior = [.transient, .ignoresCycle, .stationary]
        janela.hasShadow = false
        janela.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 900))
        janela.orderBack(nil)
        return janela
    }()

    static func lerScript() -> String {
        let candidatos = [
            Bundle.main.resourceURL?.appendingPathComponent("navegador.js"),
            // Rodando pelo `swift run`: o arquivo da casca Tauri, no repositório.
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../app/src-tauri/src/browser.js").standardizedFileURL,
        ]
        for candidato in candidatos.compactMap({ $0 }) {
            if let texto = try? String(contentsOf: candidato, encoding: .utf8) { return texto }
        }
        return ""
    }

    var nucleo: Nucleo? { estado?.nucleo }

    // MARK: - Abas

    func abas(em raiz: String) -> [AbaWeb] { abas.filter { $0.raiz == raiz } }

    func aba(_ id: String) -> AbaWeb? { abas.first { $0.id == id } }

    /// A aba escolhida de uma worktree (ou a última dela).
    func ativa(em raiz: String) -> AbaWeb? {
        let daqui = abas(em: raiz)
        return daqui.first { $0.id == ativa[raiz] } ?? daqui.last
    }

    func perfil(_ id: String) -> PerfilNavegador {
        perfis.first { $0.id == id } ?? .padrao
    }

    /// Abre uma aba nova. `fundo`: o agente abriu, o painel não troca para ela.
    @discardableResult
    func abrir(_ endereco: String, raiz: String, perfil: PerfilNavegador? = nil, anonima: Bool = false, fundo: Bool = false) -> AbaWeb {
        contador += 1
        let id = "browser-n\(Int(Date().timeIntervalSince1970) % 100_000)-\(contador)"
        let aba = AbaWeb(id: id, raiz: raiz, url: Endereco.normalizar(endereco), perfil: perfil ?? self.perfil(perfilPadrao), anonima: anonima, navegador: self)
        abas.append(aba)
        estacionar(aba)
        if !fundo || ativa[raiz] == nil { ativa[raiz] = id }
        return aba
    }

    func fechar(_ aba: AbaWeb) {
        aba.fechar()
        abas.removeAll { $0.id == aba.id }
        if ativa[aba.raiz] == aba.id { ativa[aba.raiz] = abas(em: aba.raiz).last?.id }
        if escolha?.aba.id == aba.id { escolha = nil }
    }

    func escolher(_ aba: AbaWeb) { ativa[aba.raiz] = aba.id }

    /// A página fora do painel fica viva no estacionamento.
    func estacionar(_ aba: AbaWeb) {
        guard let fundo = estacionamento.contentView, aba.web.superview !== fundo else { return }
        aba.web.removeFromSuperview()
        aba.web.frame = fundo.bounds
        fundo.addSubview(aba.web)
    }

    // MARK: - Perfis

    func carregarPerfis() async {
        guard let nucleo, let lista = try? await nucleo.perfisDoNavegador() else { return }
        perfis = lista.isEmpty ? [.padrao] : lista
        if !perfis.contains(where: { $0.id == perfilPadrao }) { perfilPadrao = "padrao" }
        // Uma aba cujo perfil ganhou o identificador agora (a lista chegou depois da aba) renasce no cofre certo.
        for aba in abas where !aba.anonima {
            if let atual = perfis.first(where: { $0.id == aba.perfil.id }), atual.identificador != aba.perfil.identificador {
                aba.trocarPerfil(atual)
            }
        }
    }

    /// Apaga o cofre (cookies, cache, armazenamento) de um perfil: as abas dele fecham antes, e o WebKit
    /// solta o cofre aos poucos, então tenta de novo por até 15 s.
    func apagarCofre(_ perfil: PerfilNavegador) async throws {
        for aba in abas where aba.perfil.id == perfil.id { fechar(aba) }
        guard let id = Cofre.uuid(perfil.identificador) else { return }
        let inicio = Date()
        var espera = 0.4
        while true {
            try? await Task.sleep(for: .seconds(espera))
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                return
            } catch {
                if Date().timeIntervalSince(inicio) > 15 { throw error }
                espera = min(espera * 2, 2)
            }
        }
    }

    /// Grava os cookies importados do Chrome no cofre de um perfil. Devolve quantos entraram.
    func importar(_ cookies: [CookieImportado], para perfil: PerfilNavegador) async -> Int {
        let cofre: WKWebsiteDataStore = Cofre.uuid(perfil.identificador).map { WKWebsiteDataStore(forIdentifier: $0) } ?? .default()
        let pote = cofre.httpCookieStore
        var total = 0
        for c in cookies {
            // O domínio como veio: ".google.com" vale para os subdomínios.
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: c.nome, .value: c.valor, .domain: c.dominio,
                .path: (c.caminho ?? "").isEmpty ? "/" : c.caminho!,
            ]
            if let expira = c.expira { props[.expires] = Date(timeIntervalSince1970: expira) }
            if c.seguro { props[.secure] = "TRUE" }
            if c.http_only { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let mesmo = c.same_site, ["lax", "strict"].contains(mesmo) { props[.sameSitePolicy] = mesmo }
            guard let cookie = HTTPCookie(properties: props) else { continue }
            await pote.setCookie(cookie)
            total += 1
        }
        return total
    }

    // MARK: - O que vem das páginas

    func visitou(_ url: String, aba: AbaWeb) {
        guard let nucleo else { return }
        // Espera o título chegar (a página acabou de carregar) e só guarda se ela ainda está lá.
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard aba.url == url else { return }
            try? await nucleo.visitou(url, titulo: aba.titulo)
        }
    }

    func escolheu(_ pick: EscolhaDeDesign, em aba: AbaWeb) {
        escolha = (aba, pick.descrever(raiz: aba.raiz.isEmpty ? nil : aba.raiz))
        if ProcessInfo.processInfo.environment["METIS_DEPURAR"] == "1" { print("design: \(pick.selector) em \(pick.url)") }
    }

    /// A pasta dos downloads: ~/Downloads (`METIS_DOWNLOADS` troca, para os testes).
    static var pastaDeDownloads: URL {
        if let outra = ProcessInfo.processInfo.environment["METIS_DOWNLOADS"], !outra.isEmpty { return URL(fileURLWithPath: outra) }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    func baixando(_ download: WKDownload, em temporario: URL) {
        downloads[ObjectIdentifier(download)] = temporario
        avisar("Baixando \(temporario.lastPathComponent)…")
    }

    /// Terminou: o arquivo sai da pasta temporária para ~/Downloads, sem sobrescrever nada.
    func baixou(_ download: WKDownload, ok: Bool) {
        guard let temporario = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        guard ok else {
            try? FileManager.default.removeItem(at: temporario.deletingLastPathComponent())
            avisar("O download falhou.")
            return
        }
        let pasta = Navegador.pastaDeDownloads
        Task {
            let resultado: Result<URL, Error> = await Task.detached {
                do {
                    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
                    let destino = Downloads.destino(sugerido: temporario.lastPathComponent, url: nil, pasta: pasta)
                    try FileManager.default.moveItem(at: temporario, to: destino)
                    try? FileManager.default.removeItem(at: temporario.deletingLastPathComponent())
                    return .success(destino)
                } catch {
                    return .failure(error)
                }
            }.value
            switch resultado {
            case .success(let destino): avisar("Baixado em \(Formato.caminhoCurto(destino.path)).")
            case .failure(let erro): avisar("Baixado, mas não deu para pôr em Downloads: \(erro.localizedDescription)")
            }
        }
    }

    func avisar(_ texto: String) {
        aviso = texto
        avisoTarefa?.cancel()
        avisoTarefa = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { aviso = nil }
        }
    }

    // MARK: - Quem atende os agentes

    func lerDono() async {
        dono = try? await nucleo?.donoDoNavegador()
    }

    /// Liga ou desliga o navegador dos agentes nesta MÊTIS (o ajuste `navegador_app` do núcleo).
    func atenderAgentes(_ sim: Bool) async {
        try? await nucleo?.gravarDonoDoNavegador(sim ? "nativa" : "atual")
        await lerDono()
    }

    /// O `metis web <endereço>` de um terminal: abre a aba aqui se esta MÊTIS for a dona do navegador.
    func abrirWeb(url: String, cwd: String?) async {
        guard let dono = try? await nucleo?.donoDoNavegador() else { return }
        self.dono = dono
        guard RegraDoNavegador.nativaAtende(dono) else { return }
        let raiz = Worktree.raiz(de: cwd)
        abrir(url.isEmpty ? "about:blank" : url, raiz: raiz)
        aberto = true
    }

    /// Manda o elemento do modo de design a um agente da worktree, como se viesse da barra de entrada.
    func mandar(_ texto: String, para sessao: String) async -> Bool {
        guard let nucleo else { return false }
        do {
            try await nucleo.enviar("POST", "/sessions/\(sessao)/mensagem", json: ["texto": texto])
            escolha = nil
            avisar("Elemento mandado para \(estado?.sessoes[sessao]?.title ?? "o agente").")
            return true
        } catch {
            avisar("Não deu para mandar: \(error.localizedDescription)")
            return false
        }
    }
}
