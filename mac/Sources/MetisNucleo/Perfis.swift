import Foundation

/// Um perfil da MÊTIS (v0.9.8): cada um com a própria pasta de dados, porta e Brain. O registro
/// mora sempre na pasta principal (`~/.harness/perfis.json`), escrito pelo núcleo; o app só lê,
/// como o `read_profile` da MÊTIS em Tauri.
public struct Perfil: Sendable, Equatable {
    public static let portaPadrao = 47830

    public var id: String
    public var pasta: URL
    public var porta: Int
    public var vault: String?
    /// A pasta veio do ambiente (`HARNESS_HOME`: a MÊTIS de desenvolvimento, os testes): perfil não troca.
    public var travado: Bool

    public init(id: String, pasta: URL, porta: Int = Perfil.portaPadrao, vault: String? = nil, travado: Bool = false) {
        self.id = id
        self.pasta = pasta
        self.porta = porta
        self.vault = vault
        self.travado = travado
    }

    /// A pasta principal, onde ficam o registro e as cópias das versões instaladas.
    /// A pasta de casa como o núcleo a vê (`Path.home()`): o `HOME` do ambiente, se houver. O
    /// `homeDirectoryForCurrentUser` ignora o `HOME`; com ele, o `~/.harness` que o núcleo grava no
    /// registro apontaria para outra pasta que a dele (num teste isolado, para a MÊTIS de uso).
    public static func casa(_ ambiente: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let casa = ambiente["HOME"], casa.hasPrefix("/") { return URL(fileURLWithPath: casa, isDirectory: true) }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// Como o `main_home` do núcleo, `HARNESS_MAIN_HOME` a troca (os testes isolados usam).
    public static func pastaPrincipal(ambiente: [String: String] = ProcessInfo.processInfo.environment,
                                      casa: URL = Perfil.casa()) -> URL {
        if let outra = ambiente["HARNESS_MAIN_HOME"], !outra.isEmpty {
            return URL(fileURLWithPath: expandir(outra, casa: casa), isDirectory: true)
        }
        return casa.appendingPathComponent(".harness", isDirectory: true)
    }

    /// O registro dos perfis (`registry_path` do núcleo): `HARNESS_PROFILES` ou `perfis.json` da principal.
    public static func registro(ambiente: [String: String] = ProcessInfo.processInfo.environment,
                                casa: URL = Perfil.casa()) -> URL {
        if let outro = ambiente["HARNESS_PROFILES"], !outro.isEmpty {
            return URL(fileURLWithPath: expandir(outro, casa: casa))
        }
        return pastaPrincipal(ambiente: ambiente, casa: casa).appendingPathComponent("perfis.json")
    }

    /// O perfil ativo agora. Com `HARNESS_HOME` no ambiente, é aquela pasta, travada.
    public static func ativo(ambiente: [String: String] = ProcessInfo.processInfo.environment,
                             casa: URL = Perfil.casa()) -> Perfil {
        if let home = ambiente["HARNESS_HOME"], !home.isEmpty {
            let porta = ambiente["HARNESS_PORT"].flatMap(Int.init) ?? portaPadrao
            return Perfil(id: "principal", pasta: URL(fileURLWithPath: expandir(home, casa: casa), isDirectory: true), porta: porta, travado: true)
        }
        let principal = Perfil(id: "principal", pasta: pastaPrincipal(ambiente: ambiente, casa: casa))
        let arquivo = registro(ambiente: ambiente, casa: casa)
        guard let dados = try? Data(contentsOf: arquivo),
              let raiz = try? JSONSerialization.jsonObject(with: dados) as? [String: Any] else { return principal }
        let ativo = raiz["ativo"] as? String ?? "principal"
        guard let lista = raiz["perfis"] as? [[String: Any]],
              let entrada = lista.first(where: { $0["id"] as? String == ativo }) else { return principal }
        let pasta = (entrada["pasta"] as? String).map { URL(fileURLWithPath: expandir($0, casa: casa), isDirectory: true) } ?? principal.pasta
        let porta = (entrada["porta"] as? Int).flatMap { (1...65535).contains($0) ? $0 : nil } ?? portaPadrao
        let vault = (entrada["vault"] as? String).flatMap { $0.isEmpty ? nil : expandir($0, casa: casa) }
        return Perfil(id: ativo, pasta: pasta, porta: porta, vault: vault)
    }

    static func expandir(_ caminho: String, casa: URL) -> String {
        if caminho == "~" { return casa.path }
        if caminho.hasPrefix("~/") { return casa.appendingPathComponent(String(caminho.dropFirst(2))).path }
        return caminho
    }
}
