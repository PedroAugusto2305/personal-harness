import AppKit
import UserNotifications

/// Avisos do Mac pela Central de Notificações, com o nome e o ícone da MÊTIS. Com a janela aberta, quem avisa é
/// ela (`mostrar`); fechada, é o núcleo, que chama este executável com `--aviso` (`ajudante`).
///
/// O identificador do aviso leva o alvo do clique: `metis|<alvo>|<instante>`, com `sessao:<id>`,
/// `aprovacao:<id>`, `automacao:<id>`, `kanban:`, `versao:` ou vazio (só traz a janela).
enum Avisos {
    struct Aviso: Codable {
        var titulo: String
        var texto: String = ""
        var subtitulo: String = ""
        var som: Bool = true
        var alvo: String = ""
        var grupo: String = ""

        init(titulo: String, texto: String = "", subtitulo: String = "", som: Bool = true, alvo: String = "", grupo: String = "") {
            (self.titulo, self.texto, self.subtitulo) = (titulo, texto, subtitulo)
            (self.som, self.alvo, self.grupo) = (som, alvo, grupo)
        }

        /// O núcleo pode mandar só o título: o que falta fica no padrão.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(titulo: try c.decode(String.self, forKey: .titulo), texto: try c.decodeIfPresent(String.self, forKey: .texto) ?? "",
                      subtitulo: try c.decodeIfPresent(String.self, forKey: .subtitulo) ?? "", som: try c.decodeIfPresent(Bool.self, forKey: .som) ?? true,
                      alvo: try c.decodeIfPresent(String.self, forKey: .alvo) ?? "", grupo: try c.decodeIfPresent(String.self, forKey: .grupo) ?? "")
        }
    }

    /// Só funciona com o app num `.app`: o UserNotifications exige o pacote com identificador.
    static var noPacote: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    @MainActor private static var aoClicar: ((String) -> Void)?
    /// O clique que abriu o app chega antes de a janela ouvir: fica aqui até ela pedir.
    @MainActor private static var pendente: String?
    private static let delegado = Delegado()

    /// Antes de o app terminar de abrir: só assim o macOS entrega o clique que o abriu.
    static func prepararCliques() {
        if noPacote { UNUserNotificationCenter.current().delegate = delegado }
    }

    @MainActor static func ouvirCliques(_ ouvir: @escaping (String) -> Void) {
        aoClicar = ouvir
        if let alvo = pendente { ouvir(alvo) }
        pendente = nil
    }

    @MainActor private static func clicou(_ alvo: String) {
        if let aoClicar { aoClicar(alvo) } else { pendente = alvo }
    }

    static func pedirPermissao() {
        guard noPacote else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Ajustes do Sistema → Notificações, já na MÊTIS.
    static func abrirAjustesDoMac() {
        let id = Bundle.main.bundleIdentifier.map { "?id=\($0)" } ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension\(id)") { NSWorkspace.shared.open(url) }
    }

    /// "ativo", "negado", "pendente" ou "fora do app".
    static func situacao() async -> String {
        guard noPacote else { return "fora do app" }
        return switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: "ativo"
        case .denied: "negado"
        default: "pendente"
        }
    }

    static func mostrar(_ aviso: Aviso, aoTerminar: (@Sendable (Error?) -> Void)? = nil) {
        guard noPacote else {
            aoTerminar?(NSError(domain: "metis", code: 2, userInfo: [NSLocalizedDescriptionKey: "fora do app"]))
            return
        }
        let conteudo = UNMutableNotificationContent()
        conteudo.title = aviso.titulo
        conteudo.body = aviso.texto
        conteudo.subtitle = aviso.subtitulo
        if aviso.som { conteudo.sound = .default }
        if !aviso.grupo.isEmpty { conteudo.threadIdentifier = aviso.grupo }
        let id = "metis|\(aviso.alvo.replacingOccurrences(of: "|", with: ""))|\(Date().timeIntervalSince1970)"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: conteudo, trigger: nil)) { erro in
            aoTerminar?(erro)
        }
    }

    /// `Metis --aviso '<json>'`: mostra um aviso e sai, sem janela nem núcleo. O código de saída diz ao núcleo o que
    /// houve (`system.APP_NOTIFY_EXIT`): 0 o macOS aceitou, 2 fora de um .app, 3 permissão ainda não dada, 4 recusado,
    /// 5 avisos desligados nos Ajustes do Sistema. Quem pede a permissão é a janela, nunca este.
    static func ajudante(_ json: String) -> Int32 {
        guard noPacote else { return 2 }
        guard let aviso = try? JSONDecoder().decode(Aviso.self, from: Data(json.utf8)) else { return 4 }
        let sinal = DispatchSemaphore(value: 0)
        let permissao = Caixa(UNAuthorizationStatus.notDetermined)
        UNUserNotificationCenter.current().getNotificationSettings { ajustes in
            permissao.valor = ajustes.authorizationStatus
            sinal.signal()
        }
        guard sinal.wait(timeout: .now() + 3) == .success else { return 3 }
        switch permissao.valor {
        case .authorized, .provisional, .ephemeral: break
        case .denied: return 5
        default: return 3
        }
        let erro = Caixa<Error?>(nil)
        mostrar(aviso) { falha in
            erro.valor = falha
            sinal.signal()
        }
        return sinal.wait(timeout: .now() + 5) == .success && erro.valor == nil ? 0 : 4
    }

    final class Caixa<T>: @unchecked Sendable {
        var valor: T
        init(_ valor: T) { self.valor = valor }
    }

    final class Delegado: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
        /// Com o app na frente o macOS esconderia o aviso; este app só avisa sem foco.
        func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
            completionHandler([.banner, .list, .sound])
        }

        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                    withCompletionHandler completionHandler: @escaping () -> Void) {
            let partes = response.notification.request.identifier.split(separator: "|", omittingEmptySubsequences: false)
            let alvo = partes.count > 1 ? String(partes[1]) : ""
            Task { @MainActor in Avisos.clicou(alvo) }
            completionHandler()
        }
    }
}
