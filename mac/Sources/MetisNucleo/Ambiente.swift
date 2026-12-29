import Foundation

/// O ambiente com que o app sobe o núcleo. Aberto pelo Finder, pelo Dock ou pelo Launchpad, o app
/// recebe só `/usr/bin:/bin:/usr/sbin:/sbin` e não acharia o `uv` (que sobe o núcleo) nem, no
/// núcleo, o `claude` e o `codex`. É o `adopt_login_path` da MÊTIS em Tauri: o PATH do shell de login
/// do usuário, respondido entre marcas (o `-i` pode imprimir outras coisas), com 5 s de limite.
public enum Ambiente {
    static let marca = "__METIS_PATH__"

    /// O PATH do shell de login, ou nil se o shell travar ou não responder.
    public static func pathDoLogin(shell: String = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh",
                                   limite: TimeInterval = 5) -> String? {
        let processo = Process()
        processo.executableURL = URL(fileURLWithPath: shell)
        processo.arguments = ["-l", "-i", "-c", "printf '\(marca)%s\(marca)' \"$PATH\""]
        let saida = Pipe()
        processo.standardOutput = saida
        processo.standardError = FileHandle.nullDevice
        processo.standardInput = FileHandle.nullDevice
        do { try processo.run() } catch { return nil }
        let prazo = Date().addingTimeInterval(limite)
        while processo.isRunning && Date() < prazo { usleep(50_000) }
        if processo.isRunning {
            processo.terminate()
            return nil
        }
        let texto = String(decoding: saida.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return extrair(texto)
    }

    /// O PATH que veio entre as marcas.
    static func extrair(_ texto: String) -> String? {
        let partes = texto.components(separatedBy: marca)
        guard partes.count >= 3 else { return nil }
        let path = partes[1].trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    /// O PATH do login primeiro e o que já vinha no fim, sem repetir.
    public static func juntar(login: String, atual: String) -> String {
        var partes: [String] = []
        for item in (login.split(separator: ":") + atual.split(separator: ":")).map(String.init) where !item.isEmpty {
            if !partes.contains(item) { partes.append(item) }
        }
        return partes.joined(separator: ":")
    }

    /// Aberto fora de um terminal (sem TERM), o processo passa a usar o PATH do shell de login.
    /// Chamado no começo, antes de qualquer processo filho.
    /// O que um terminal da MÊTIS exporta para o agente dele (o núcleo daquela hora, a sessão, o MCP).
    public static let variaveisDaSessao = ["HARNESS_CORE_URL", "HARNESS_TOKEN", "HARNESS_SESSION_ID", "METIS_MCP_TOKEN"]

    /// F1: aberto de dentro de um terminal da MÊTIS (o `open` passa o ambiente), o app herdaria o
    /// núcleo daquela sessão, que pode já ter saído: ficava preso a ele sem subir outro, e o núcleo
    /// que subisse levaria a sessão e o token do MCP de outro terminal. O ambiente da sessão sai.
    public static func descartarSessao() {
        guard getenv("HARNESS_SESSION_ID") != nil else { return }
        for nome in variaveisDaSessao { unsetenv(nome) }
    }

    public static func adotarPathDoLogin() {
        let ambiente = ProcessInfo.processInfo.environment
        guard ambiente["TERM"] == nil, let login = pathDoLogin() else { return }
        setenv("PATH", juntar(login: login, atual: ambiente["PATH"] ?? ""), 1)
    }

    /// Onde está um executável no PATH dado.
    public static func achar(_ nome: String, path: String = ProcessInfo.processInfo.environment["PATH"] ?? "") -> String? {
        for pasta in path.split(separator: ":") {
            let caminho = "\(pasta)/\(nome)"
            if FileManager.default.isExecutableFile(atPath: caminho) { return caminho }
        }
        return nil
    }
}
