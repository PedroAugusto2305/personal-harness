import Foundation

/// F5: a MÊTIS nativa rodou ao lado da MÊTIS em Tauri com um identificador próprio. Na 2.0.0 ela é a MÊTIS, com o
/// identificador de sempre, e as escolhas da janela feitas nela vêm junto, uma vez.
public enum Heranca {
    public static let novo = "dev.pedroaquino.metis"
    public static let antigo = "dev.pedroaquino.metis.nativo"
    public static let marca = "herdou.nativa"

    /// Os avisos e o ⌥Espaço eram desligados só porque as duas rodavam juntas: não vêm. Nem o que já foi escolhido aqui.
    static let ficam: Set<String> = ["avisos.ligados", "captura.ligada"]

    public static func escolhas(_ antigas: [String: Any], atuais: Set<String>) -> [String: Any] {
        antigas.filter { !ficam.contains($0.key) && !atuais.contains($0.key) }
    }
}
