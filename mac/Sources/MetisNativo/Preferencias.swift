import Foundation

/// Onde o app guarda as escolhas da janela (divisões, larguras, último lugar). A bancada passa um arquivo próprio em
/// `METIS_PREFERENCIAS`: sem isso, uma foto de teste escreveria nas preferências da MÊTIS nativa instalada.
enum Preferencias {
    nonisolated(unsafe) static let casa: UserDefaults = ProcessInfo.processInfo.environment["METIS_PREFERENCIAS"].flatMap { UserDefaults(suiteName: $0) } ?? .standard
}
