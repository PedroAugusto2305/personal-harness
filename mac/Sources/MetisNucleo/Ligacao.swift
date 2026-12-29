import Foundation

/// Achar, subir, reiniciar e trocar o núcleo (F1).
///
/// - **Achar:** o `runtime.json` do perfil ativo, com o processo vivo e `/sessions` respondendo.
/// - **Subir:** `uv run --project <núcleo> harness-core`, num grupo de processos próprio (fechar o
///   app não leva o núcleo junto) e saída em `<dados>/nucleo.log`, com porta e token novos.
/// - **Reiniciar:** guarda as sessões (A2), desliga mantendo os terminais no guardião (A5) e sobe
///   outro **no mesmo endereço e com o mesmo token**: assim o `metis` e os hooks dos agentes
///   abertos seguem falando com ele. Só se a porta não soltar sai outra.
/// - **Trocar de perfil:** o núcleo grava o perfil novo como ativo; aqui o atual é desligado
///   fechando os terminais e sobe (ou se acha) o do outro perfil.
///
/// Tudo aqui bloqueia (espera processo, lê arquivo, faz pedido curto): chame fora da fila principal.
public enum Ligacao {
    public enum Erro: Error, LocalizedError {
        case semNucleo(String)
        case naoSubiu(String)
        case travado

        public var errorDescription: String? {
            switch self {
            case .semNucleo(let motivo): "Não achei a pasta do núcleo: \(motivo)"
            case .naoSubiu(let motivo): "O núcleo não subiu: \(motivo)"
            case .travado: "Perfis só trocam na MÊTIS instalada (aqui a pasta veio do ambiente)."
            }
        }
    }

    // MARK: - Onde está o núcleo

    /// A pasta `core/` de onde subir o núcleo, nesta ordem: `HARNESS_CORE_DIR`; a cópia da versão
    /// instalada da MÊTIS (`~/.harness/versoes/<versao-instalada>/core`), para os dois apps subirem o
    /// mesmo núcleo; a gravada no build (`MetisNucleoPasta` no Info.plist); a do repositório, ao rodar
    /// pelo `swift run`. Com `HARNESS_HOME` no ambiente (desenvolvimento), a instalada não entra.
    public static func pastaDoNucleo(ambiente: [String: String] = ProcessInfo.processInfo.environment,
                                     principal: URL = Perfil.pastaPrincipal(),
                                     gravada: String? = Bundle.main.object(forInfoDictionaryKey: "MetisNucleoPasta") as? String,
                                     repositorio: URL? = Ligacao.repositorioDoFonte()) -> URL? {
        let fm = FileManager.default
        func valida(_ url: URL?) -> URL? {
            guard let url, fm.fileExists(atPath: url.appendingPathComponent("pyproject.toml").path) else { return nil }
            return url
        }
        if let dir = ambiente["HARNESS_CORE_DIR"], let url = valida(URL(fileURLWithPath: dir, isDirectory: true)) { return url }
        if ambiente["HARNESS_HOME"] == nil,
           let tag = try? String(contentsOf: principal.appendingPathComponent("versao-instalada"), encoding: .utf8)
               .trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty,
           let url = valida(principal.appendingPathComponent("versoes/\(tag)/core", isDirectory: true)) {
            return url
        }
        if let gravada, let url = valida(URL(fileURLWithPath: gravada, isDirectory: true)) { return url }
        return valida(repositorio)
    }

    /// `mac/Sources/MetisNucleo/Ligacao.swift` → `core/` do mesmo repositório (só serve rodando do fonte).
    public static func repositorioDoFonte(_ arquivo: String = #filePath) -> URL? {
        URL(fileURLWithPath: arquivo).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("core", isDirectory: true)
    }

    // MARK: - Achar

    /// O núcleo do perfil que já está no ar (outra janela, ou a anterior desta), se responder.
    public static func noAr(_ perfil: Perfil = .ativo()) -> Runtime? {
        guard let runtime = try? Runtime.ler(de: perfil.pasta), vivo(runtime.pid ?? 0) else { return nil }
        return pedir(runtime, "GET", "/sessions", limite: 3)?.codigo == 200 ? runtime : nil
    }

    /// Quanto um núcleo vivo que ainda não responde tem antes de ser trocado. É longo porque, na primeira abertura de uma
    /// versão, o macOS segura o núcleo até você responder se a MÊTIS pode ler a pasta Documentos (é onde mora o Brain).
    public static let esperaDoVivo: TimeInterval = 180

    /// Liga ao núcleo: o do ambiente (`HARNESS_CORE_URL` e `HARNESS_TOKEN`), o que está no ar, ou um
    /// novo. `subiu` diz se foi este app que subiu.
    public static func ligar(_ perfil: Perfil = .ativo(),
                             ambiente: [String: String] = ProcessInfo.processInfo.environment,
                             espera: TimeInterval = esperaDoVivo) throws -> (runtime: Runtime, subiu: Bool) {
        // Só se esse núcleo está no ar e aceita o token (F1): senão, o de sempre (achar ou subir).
        if let url = ambiente["HARNESS_CORE_URL"], let token = ambiente["HARNESS_TOKEN"],
           pedir(Runtime(url: url, token: token), "GET", "/sessions", limite: 3)?.codigo == 200 {
            return (Runtime(url: url, token: token), false)
        }
        if let runtime = noAr(perfil) { return (runtime, false) }
        // O do runtime.json está vivo mas não respondeu (subindo, ou ocupado): espera por ele em vez
        // de subir um segundo núcleo no mesmo perfil. Travado de vez, sai antes de o outro subir.
        // Depois de reiniciar o Mac o número pode ser de outro programa: aí não há o que esperar.
        if let gravado = try? Runtime.ler(de: perfil.pasta), let pid = gravado.pid, vivo(pid), ehNucleo(pid) {
            let prazo = Date().addingTimeInterval(espera)
            while vivo(pid) && Date() < prazo {
                if let runtime = noAr(perfil) { return (runtime, false) }
                usleep(300_000)
            }
            if vivo(pid), ehNucleo(pid) { encerrar(pid) }
        }
        return (try subirPronto(perfil), true)
    }

    /// Espera o núcleo que outro subiu (o ajudante que aplica a versão nova, o outro app que
    /// reiniciou) e se liga a ele; se nenhum responder no prazo, sobe um.
    public static func religar(_ perfil: Perfil = .ativo(), limite: TimeInterval = 30) throws -> Runtime {
        let prazo = Date().addingTimeInterval(limite)
        repeat {
            if let runtime = noAr(perfil) { return runtime }
            usleep(300_000)
        } while Date() < prazo
        return try subirPronto(perfil)
    }

    // MARK: - Subir

    /// Sobe um núcleo e espera ele gravar o endereço (com o nosso token) no `runtime.json`. Se ele
    /// sair antes (a porta ainda presa pelo que acabou de fechar), espera um pouco e tenta de novo.
    public static func subirPronto(_ perfil: Perfil = .ativo(), porta: Int? = nil, token: String? = nil,
                                   tentativas: Int = 4) throws -> Runtime {
        var ultimo = "sem resposta"
        for tentativa in 1...max(1, tentativas) {
            let escolhida = portaLivre(porta ?? perfil.porta)
            let chave = token ?? tokenNovo()
            // Reiniciando com o mesmo token: o runtime.json do núcleo que saiu tem a mesma chave e
            // seria tomado pelo novo. Ele sai antes.
            if let velho = try? Runtime.ler(de: perfil.pasta), velho.token == chave {
                try? FileManager.default.removeItem(at: perfil.pasta.appendingPathComponent("runtime.json"))
            }
            let pid = try subir(perfil, porta: escolhida, token: chave)
            if let runtime = esperarRuntime(perfil, token: chave, pid: pid, limite: 30) {
                soltar(pid)
                return runtime
            }
            if vivo(Int(pid)) {
                ultimo = "não respondeu em 30 s"
                soltar(pid)
                encerrar(Int(pid))  // senão a próxima tentativa deixaria dois núcleos no mesmo perfil
            } else {
                ultimo = "saiu antes de responder (veja \(perfil.pasta.path)/nucleo.log)"
            }
            if tentativa < tentativas { sleep(2) }
        }
        throw Erro.naoSubiu(ultimo)
    }

    /// Solta o núcleo como processo independente. Devolve o pid.
    public static func subir(_ perfil: Perfil, porta: Int, token: String) throws -> pid_t {
        try? FileManager.default.createDirectory(at: perfil.pasta, withIntermediateDirectories: true)
        let argumentos: [String]
        if let teste = ProcessInfo.processInfo.environment["METIS_NUCLEO_COMANDO"] {
            argumentos = ["/bin/sh", "-c", teste]  // testes: um núcleo de mentira
        } else {
            guard let nucleo = pastaDoNucleo() else {
                throw Erro.semNucleo("nem a versão instalada, nem a do build, nem HARNESS_CORE_DIR")
            }
            guard let uv = Ambiente.achar("uv") else { throw Erro.naoSubiu("falta o uv no PATH") }
            argumentos = [uv, "run", "--quiet", "--project", nucleo.path, "harness-core"]
        }
        var ambiente = ProcessInfo.processInfo.environment
        ambiente["HARNESS_PORT"] = String(porta)
        ambiente["HARNESS_TOKEN"] = token
        ambiente["HARNESS_HOME"] = perfil.pasta.path
        ambiente["HARNESS_PROFILE"] = perfil.id
        ambiente["HARNESS_PARENT_PID"] = nil
        // O núcleo não leva a sessão nem o MCP de um terminal da MÊTIS de onde o app tenha sido aberto.
        for nome in Ambiente.variaveisDaSessao where nome != "HARNESS_TOKEN" { ambiente[nome] = nil }
        if let vault = perfil.vault { ambiente["BRAIN_VAULT"] = vault }
        return try lancar(argumentos, ambiente: ambiente, registro: perfil.pasta.appendingPathComponent("nucleo.log").path)
    }

    /// `posix_spawn` com grupo de processos próprio (o `process_group(0)` do Rust): o fim do app e o
    /// ⌃C de quem o rodou não chegam ao núcleo. Entrada vazia, saída e erros no registro.
    static func lancar(_ argumentos: [String], ambiente: [String: String], registro: String) throws -> pid_t {
        var atributos: posix_spawnattr_t?
        posix_spawnattr_init(&atributos)
        defer { posix_spawnattr_destroy(&atributos) }
        // Como o `Command` do Rust: máscara de sinais vazia e os sinais de volta ao padrão. Sem isso o
        // filho herda a máscara da thread do Swift; com o SIGCHLD bloqueado, o `uv run` não fica sabendo
        // que o núcleo saiu e o deixa zumbi (o Reiniciar e a troca de perfil esperariam à toa).
        posix_spawnattr_setflags(&atributos, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        posix_spawnattr_setpgroup(&atributos, 0)
        var vazia = sigset_t()
        sigemptyset(&vazia)
        posix_spawnattr_setsigmask(&atributos, &vazia)
        var padrao = sigset_t()
        sigemptyset(&padrao)
        for sinal in [SIGPIPE, SIGCHLD, SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGUSR1, SIGUSR2] { sigaddset(&padrao, sinal) }
        posix_spawnattr_setsigdefault(&atributos, &padrao)
        var acoes: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&acoes)
        defer { posix_spawn_file_actions_destroy(&acoes) }
        posix_spawn_file_actions_addopen(&acoes, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&acoes, 1, registro, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        posix_spawn_file_actions_adddup2(&acoes, 1, 2)
        let argv = argumentos.map { strdup($0) } + [nil]
        let envp = ambiente.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let codigo = posix_spawn(&pid, argumentos[0], &acoes, &atributos, argv, envp)
        guard codigo == 0 else { throw Erro.naoSubiu(String(cString: strerror(codigo))) }
        return pid
    }

    /// O núcleo novo (o nosso token) gravou o endereço dele? Desiste se o processo sair.
    static func esperarRuntime(_ perfil: Perfil, token: String, pid: pid_t, limite: TimeInterval) -> Runtime? {
        let prazo = Date().addingTimeInterval(limite)
        while Date() < prazo {
            if let runtime = try? Runtime.ler(de: perfil.pasta), runtime.token == token { return runtime }
            var estado: Int32 = 0
            if waitpid(pid, &estado, WNOHANG) == pid { return nil }  // saiu (e foi recolhido)
            usleep(100_000)
        }
        return nil
    }

    /// Recolhe o núcleo quando ele sair, para não ficar zumbi enquanto o app vive.
    static func soltar(_ pid: pid_t) {
        Thread.detachNewThread {
            var estado: Int32 = 0
            _ = waitpid(pid, &estado, 0)
        }
    }

    // MARK: - Desligar, reiniciar, trocar de perfil

    /// Desliga o núcleo e espera ele sair (10 s; depois SIGTERM). `terminais`: `manter` (reiniciar,
    /// os agentes seguem no guardião) ou `fechar` (desligar de vez, trocar de perfil).
    public static func parar(_ runtime: Runtime, terminais: String) {
        let pid = runtime.pid ?? (try? Runtime.ler(de: Runtime.pasta()))?.pid ?? 0
        _ = pedir(runtime, "POST", "/desligar?terminais=\(terminais)", limite: 5)
        let prazo = Date().addingTimeInterval(10)
        while vivo(pid) && Date() < prazo { usleep(100_000) }
        if vivo(pid) {
            kill(pid_t(pid), SIGTERM)
            usleep(800_000)
        }
    }

    /// O processo é mesmo um núcleo da MÊTIS? (a linha de comando dele, pelo `ps`)
    static func ehNucleo(_ pid: Int) -> Bool {
        let ps = Process(), saida = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-o", "command=", "-p", String(pid)]
        ps.standardOutput = saida
        ps.standardError = FileHandle.nullDevice
        guard (try? ps.run()) != nil else { return false }
        let linha = String(decoding: saida.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ps.waitUntilExit()
        return linha.contains("harness-core") || linha.contains("harness_core")
    }

    /// SIGTERM e, se não sair em 3 s, SIGKILL.
    static func encerrar(_ pid: Int) {
        kill(pid_t(pid), SIGTERM)
        let prazo = Date().addingTimeInterval(3)
        while vivo(pid) && Date() < prazo { usleep(100_000) }
        if vivo(pid) { kill(pid_t(pid), SIGKILL) }
    }

    /// Reinicia o núcleo (versão nova do código): as sessões ficam guardadas (A2), os terminais vivos
    /// no guardião (A5), e o novo sobe no mesmo endereço e com o mesmo token.
    public static func reiniciar(_ runtime: Runtime, perfil: Perfil = .ativo()) throws -> Runtime {
        _ = pedir(runtime, "POST", "/sistema/reabrir/guardar", limite: 10)
        parar(runtime, terminais: "manter")
        let porta = URLComponents(string: runtime.url)?.port
        return try subirPronto(perfil, porta: porta, token: runtime.token)
    }

    /// Troca de perfil: o núcleo de agora grava o outro como ativo e é desligado fechando os terminais
    /// dele; depois o app se liga ao núcleo do outro perfil (ou sobe um).
    public static func trocarPerfil(_ runtime: Runtime, para id: String) throws -> Runtime {
        guard !Perfil.ativo().travado else { throw Erro.travado }
        let antes = Perfil.ativo()
        let resposta = pedir(runtime, "POST", "/perfis/\(id)/ativar", limite: 10)
        guard let resposta, (200..<300).contains(resposta.codigo) else {
            let corpo = resposta.map { String(decoding: $0.dados.prefix(300), as: UTF8.self) } ?? "sem resposta"
            throw ErroNucleo.http(resposta?.codigo ?? 0, corpo)
        }
        parar(runtime, terminais: "fechar")
        let novo = Perfil.ativo()
        do {
            return try noAr(novo) ?? subirPronto(novo)
        } catch {
            // O outro não subiu: o registro volta ao perfil de antes, e o núcleo dele também.
            if let volta = try? subirPronto(antes) { _ = pedir(volta, "POST", "/perfis/\(antes.id)/ativar", limite: 10) }
            throw error
        }
    }

    // MARK: - Pequenos

    /// O processo existe e não é zumbi (um núcleo filho fica zumbi até quem o subiu o
    /// recolher; para quem espera ele sair, zumbi já saiu).
    public static func vivo(_ pid: Int) -> Bool {
        guard pid > 0, kill(pid_t(pid), 0) == 0 else { return false }
        var info = kinfo_proc()
        var tamanho = MemoryLayout<kinfo_proc>.stride
        var nome: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, Int32(pid)]
        guard sysctl(&nome, 4, &info, &tamanho, nil, 0) == 0, tamanho > 0 else { return true }
        return info.kp_proc.p_stat != SZOMB
    }

    /// Pedido curto e síncrono ao núcleo (só 127.0.0.1).
    public static func pedir(_ runtime: Runtime, _ metodo: String, _ caminho: String,
                             limite: TimeInterval = 3) -> (codigo: Int, dados: Data)? {
        guard let url = URL(string: runtime.url + caminho) else { return nil }
        var pedido = URLRequest(url: url, timeoutInterval: limite)
        pedido.httpMethod = metodo
        pedido.setValue(runtime.token, forHTTPHeaderField: "X-Harness-Token")
        if metodo == "POST" { pedido.httpBody = Data() }
        let caixa = Caixa<(Int, Data)?>(nil)
        let sinal = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: pedido) { dados, resposta, _ in
            if let http = resposta as? HTTPURLResponse { caixa.valor = (http.statusCode, dados ?? Data()) }
            sinal.signal()
        }.resume()
        _ = sinal.wait(timeout: .now() + limite + 1)
        return caixa.valor.map { (codigo: $0.0, dados: $0.1) }
    }

    /// Token novo a cada núcleo subido.
    public static func tokenNovo() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        arc4random_buf(&bytes, bytes.count)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// A porta pedida, se estiver livre; senão uma qualquer que o sistema der.
    public static func portaLivre(_ preferida: Int) -> Int {
        reservar(preferida) ?? reservar(0) ?? preferida
    }

    /// Tenta prender a porta em 127.0.0.1 e solta em seguida; devolve a porta presa (0 = o sistema escolhe).
    private static func reservar(_ porta: Int) -> Int? {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        defer { close(s) }
        // Como o `TcpListener` do Rust e o uvicorn: a porta com ligações em TIME_WAIT (o núcleo que
        // acabou de sair) conta como livre.
        var um: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &um, socklen_t(MemoryLayout<Int32>.size))
        var endereco = sockaddr_in()
        endereco.sin_family = sa_family_t(AF_INET)
        endereco.sin_port = in_port_t(UInt16(porta).bigEndian)
        endereco.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafePointer(to: &endereco) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
        guard ok else { return nil }
        var presa = sockaddr_in()
        var tamanho = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &presa) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(s, $0, &tamanho) }
        }
        return Int(UInt16(bigEndian: presa.sin_port))
    }
}

/// Caixa para o resultado de um callback esperado por semáforo.
final class Caixa<T>: @unchecked Sendable {
    var valor: T
    init(_ valor: T) { self.valor = valor }
}
