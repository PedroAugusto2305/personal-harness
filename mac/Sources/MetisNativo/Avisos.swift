import AppKit
import UserNotifications

/// Avisos do Mac pela Central de Notificações, com o nome e o ícone deste app (o `notify.rs` da
/// MÊTIS atual, aqui no caminho natural do Swift). Atrás de um ajuste deste app (Ajustes → Este
/// app): até a troca (F5), quem avisa é a MÊTIS atual, e as duas juntas avisariam em dobro.
///
/// O identificador do aviso leva o alvo do clique, como no Rust: `metis|<alvo>|<instante>`, com
/// `sessao:<id>`, `aprovacao:<id>`, `versao:` ou vazio (só traz a janela).
enum Avisos {
    struct Aviso: Codable {
        var titulo: String
        var texto: String = ""
        var subtitulo: String = ""
        var som: Bool = true
        var alvo: String = ""
        var grupo: String = ""
    }

    /// Só funciona com o app num `.app`: o UserNotifications exige o pacote com identificador.
    static var noPacote: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    @MainActor static var aoClicar: ((String) -> Void)?
    private static let delegado = Delegado()

    static func pedirPermissao() {
        guard noPacote else { return }
        let centro = UNUserNotificationCenter.current()
        centro.delegate = delegado
        centro.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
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
        let id = "metis|\(aviso.alvo)|\(Date().timeIntervalSince1970)"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: conteudo, trigger: nil)) { erro in
            aoTerminar?(erro)
        }
    }

    /// `MetisNativo --aviso '<json>'`: mostra um aviso e sai, sem janela nem núcleo (o `--aviso` da
    /// MÊTIS atual, para o núcleo poder avisar por este app com a janela fechada depois da troca).
    static func ajudante(_ json: String) -> Int32 {
        guard let aviso = try? JSONDecoder().decode(Aviso.self, from: Data(json.utf8)) else { return 1 }
        guard noPacote else { return 2 }
        let sinal = DispatchSemaphore(value: 0)
        let erro = Caixa<Error?>(nil)
        mostrar(aviso) { falha in
            erro.valor = falha
            sinal.signal()
        }
        return sinal.wait(timeout: .now() + 5) == .success && erro.valor == nil ? 0 : 1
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
            Task { @MainActor in Avisos.aoClicar?(alvo) }
            completionHandler()
        }
    }
}
