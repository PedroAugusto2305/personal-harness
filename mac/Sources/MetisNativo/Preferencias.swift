import Foundation
import MetisNucleo

/// Onde o app guarda as escolhas da janela (divisões, larguras, último lugar). A bancada passa um arquivo próprio em
/// `METIS_PREFERENCIAS`: sem isso, uma foto de teste escreveria nas preferências da MÊTIS instalada.
enum Preferencias {
    private static let daBancada = ProcessInfo.processInfo.environment["METIS_PREFERENCIAS"]

    /// A MÊTIS de uso, a que o `scripts/instalar.sh` põe em Aplicativos (nem a de desenvolvimento, nem a bancada).
    static let instalada = daBancada == nil && ProcessInfo.processInfo.environment["METIS_DEV"] == nil && Bundle.main.bundleIdentifier == Heranca.novo

    nonisolated(unsafe) static let casa: UserDefaults = {
        if let casa = daBancada.flatMap({ UserDefaults(suiteName: $0) }) { return casa }
        if instalada { herdar() }
        return .standard
    }()

    /// Na primeira abertura da 2.0.0, as escolhas feitas na `MÊTIS nativa.app`, que usava outro identificador.
    private static func herdar() {
        let casa = UserDefaults.standard
        guard !casa.bool(forKey: Heranca.marca) else { return }
        casa.set(true, forKey: Heranca.marca)
        let atuais = Set((casa.persistentDomain(forName: Heranca.novo) ?? [:]).keys)
        for (chave, valor) in Heranca.escolhas(casa.persistentDomain(forName: Heranca.antigo) ?? [:], atuais: atuais) { casa.set(valor, forKey: chave) }
    }
}
