import Foundation

// Etapa 7d: o que as seções dos Ajustes leem e gravam no núcleo.

/// Como as sessões novas de uma CLI pedem licença.
public enum ModoDePermissao: String, CaseIterable, Sendable {
    case padrao, manual, auto, yolo

    public var rotulo: String {
        switch self {
        case .padrao: "Padrão"
        case .manual: "Manual"
        case .auto: "Automático"
        case .yolo: "Sem perguntar"
        }
    }

    public func dica(_ cli: String) -> String {
        let codex = cli == "codex"
        return switch self {
        case .padrao: "Usa o que está configurado na própria CLI; a MÊTIS não passa nada."
        case .manual: codex ? "Pede aprovação para todo comando fora da lista dos seguros." : "Pede sua aprovação antes de editar arquivo ou rodar comando."
        case .auto: codex ? "Aprova por você o que é seguro e pergunta o resto." : "Segue sozinho no que é seguro e pergunta só o que tem risco."
        case .yolo: codex ? "Sem aprovação e sem sandbox. Só em pasta em que você confia." : "Não pede permissão para nada. Só em pasta em que você confia."
        }
    }
}

/// Uma skill que o Claude ou o Codex enxerga (`GET /skills`).
public struct Skill: Codable, Sendable, Equatable, Identifiable {
    public struct Fonte: Codable, Sendable, Equatable {
        public var tipo: String?
        public var origem: String?
    }
    public var nome: String
    public var descricao: String?
    /// `usuário` ou `projeto`.
    public var origem: String
    public var pasta: String
    public var arquivo: String
    /// Onde a MÊTIS mexe: `claude`, `codex` ou `projeto`; nil quando é de outra pasta (só mostra).
    public var destino: DestinoDaSkill?
    public var fonte: Fonte?

    public var id: String { arquivo }
    /// O nome na rota é o da pasta: o do SKILL.md pode ser outro ("Brain Registrar").
    var naRota: String { Nucleo.codificar(URL(fileURLWithPath: pasta).lastPathComponent) }
    public var doGit: Bool { fonte?.tipo == "git" }

    /// As do projeto primeiro (mudam de uma worktree para outra), depois por nome.
    public static func filtrar(_ lista: [Skill], _ busca: String) -> [Skill] {
        let palavras = Kanban.dobrar(busca).split(separator: " ")
        return lista.filter { s in
            let alvo = Kanban.dobrar("\(s.nome) \(s.descricao ?? "") \(s.origem)")
            return palavras.allSatisfy { alvo.contains($0) }
        }
        .sorted { a, b in (a.origem == "projeto") != (b.origem == "projeto") ? a.origem == "projeto" : a.nome.localizedStandardCompare(b.nome) == .orderedAscending }
    }
}

public enum DestinoDaSkill: String, Codable, Sendable, CaseIterable {
    case claude, codex, projeto

    public var rotulo: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .projeto: "este projeto"
        }
    }
    /// "no Claude", "neste projeto".
    public var onde: String { self == .projeto ? "neste projeto" : "no \(rotulo)" }
    /// Para onde o Copiar leva.
    public var outro: DestinoDaSkill { self == .claude ? .codex : .claude }
}

/// A skill que ensina o agente a usar a MÊTIS (`GET /skills/metis`).
public struct SkillDaMetis: Codable, Sendable, Equatable {
    public struct Instalada: Codable, Sendable, Equatable {
        public var claude: Bool
        public var codex: Bool
    }
    public var texto: String
    public var instalada: Instalada

    public var onde: String {
        switch (instalada.claude, instalada.codex) {
        case (true, true): "Instalada no Claude e no Codex."
        case (true, false): "Instalada só no Claude."
        case (false, true): "Instalada só no Codex."
        case (false, false): "Ainda não instalada."
        }
    }
}

public struct ConfigDoGit: Codable, Sendable, Equatable {
    public var assinar: Bool
    public var formato: String?
    public var tem_chave: Bool?
    public var nome: String?
    public var email: String?
}

public struct EditorExterno: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var nome: String
}

/// O Whisper do ditado (`GET /voice`).
public struct SituacaoDaVoz: Codable, Sendable, Equatable {
    public var model: String
    public var state: String
    public var error: String?

    public var rotulo: String { ["idle": "carrega no primeiro ditado", "loading": "carregando…", "ready": "pronto", "error": "com erro"][state] ?? state }
}

/// Um tema de terminal achado no Mac: do Ghostty, do Kitty ou do Warp (`GET /temas`).
public struct TemaAchado: Codable, Sendable, Equatable, Identifiable {
    public var nome: String
    public var origem: String?
    public var formato: String?

    public var id: String { "\(formato ?? "ghostty")::\(nome)" }
    public var de: String {
        switch formato {
        case "kitty": "do Kitty"
        case "warp": "do Warp"
        default: ["metis": "vem com a MÊTIS", "usuario": "seu", "ghostty": "do Ghostty"][origem ?? ""] ?? "do Ghostty"
        }
    }
}

/// Um tema do VS Code, do Cursor ou do Obsidian que dá para trazer (`GET /temas-app/importar`).
public struct FonteDeTema: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var origem: String
    public var nome: String
    public var base: String
    public var onde: String?
    public var em_uso: Bool?
}

/// Um comando do shell ou um prompt que o Pedro repete (`~/.harness/comandos.json`).
public struct ComandoSalvo: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var nome: String
    public var texto: String
    /// `comando` roda no shell; `prompt` vai para a barra do agente.
    public var tipo: String
    /// O caminho do projeto em que vale; nil: em todos.
    public var projeto: String?

    public init(id: String = "", nome: String = "", texto: String = "", tipo: String = "comando", projeto: String? = nil) {
        self.id = id
        self.nome = nome
        self.texto = texto
        self.tipo = tipo
        self.projeto = projeto
    }

    public var prompt: Bool { tipo == "prompt" }
    public var pronto: Bool { !nome.vazio && !texto.vazio }

    /// Os que valem num projeto: os dele e os de todos.
    public static func daqui(_ lista: [ComandoSalvo], projeto: String?) -> [ComandoSalvo] { lista.filter { $0.projeto == nil || $0.projeto == projeto } }
}

/// O que um backup vai mexer, antes de importar (`POST /backup/conferir`).
public struct ConferenciaDoBackup: Codable, Sendable, Equatable {
    public var versao: String
    public var data: String
    public var perfil: String
    public var novos: [String]
    public var substituidos: [String]
    /// Ficam como estão: os do zip apagariam um segredo daqui.
    public var mantidos: [String]
    public var contas_para_reconectar: [String]

    public var resumo: String {
        "Backup de \(perfil), \(data) (MÊTIS \(versao)): \(Texto.plural(novos.count, "arquivo novo", "arquivos novos")), \(Texto.plural(substituidos.count, "substituído", "substituídos"))."
            + (contas_para_reconectar.isEmpty ? "" : " Para conectar de novo depois: \(contas_para_reconectar.joined(separator: ", ")).")
            + (mantidos.isEmpty ? "" : " Ficam como estão, porque o do zip apagaria um segredo daqui: \(mantidos.joined(separator: ", ")).")
            + " Antes de importar, a MÊTIS guarda um backup automático de agora."
    }
}

public struct BackupImportado: Codable, Sendable, Equatable {
    public var restaurados: [String]
    public var mantidos: [String]
    public var backup_anterior: String
}

extension InfoVersao {
    /// O que a linha Atualização diz, pelo estado da preparação da versão nova.
    public var textoDaAtualizacao: String {
        guard let nova else { return "Esta é a mais nova\(ultima.map { " (\($0))" } ?? ""). A MÊTIS procura sozinha a cada 2 horas e logo depois de lançar." }
        switch preparo?.estado {
        case "pronta":
            let quando = (ocioso_min ?? 0) > 0 ? "depois de \(ocioso_min!) min sem ninguém trabalhando ou " : ""
            return "A \(nova) está pronta: montada e testada em segundo plano. Ela entra sozinha \(quando)ao abrir a MÊTIS, com os terminais vivos; Atualizar agora não espera."
        case "erro":
            return "A \(nova) ficou com erro na preparação e não é oferecida: \(preparo?.erro?.nadaSeVazio ?? "a montagem parou"). A versão em uso segue igual."
        case _ where preparo?.estado == "preparando" || preparando == true:
            return "A \(nova) está sendo preparada em segundo plano (\(preparo?.passo?.nadaSeVazio ?? "montando")). Ela aparece aqui pronta para atualizar, sem esperar build."
        default:
            return "A \(nova) está no repositório e ainda não foi preparada. Atualizar abre um terminal que monta a versão nova (a primeira compilação demora alguns minutos); depois é fechar e abrir a MÊTIS."
        }
    }

    /// Passar por cima só faz sentido quando o que segura é trabalho andando.
    public static func daParaForcar(_ motivos: [String]) -> Bool {
        let semSaida = ["não há", "já é a versão", "não está pronta", "não tem o app", "desenvolvimento", "andamento", "com erro", "de antes", "fora do ar"]
        return !motivos.isEmpty && !motivos.contains { m in semSaida.contains { m.contains($0) } }
    }
}

// MARK: - Rotas

extension Nucleo {
    private func demorado(_ metodo: String, _ caminho: String, _ json: [String: Any], segundos: TimeInterval = 180) async throws -> Data {
        var p = pedido(metodo, caminho, corpo: try JSONSerialization.data(withJSONObject: json))
        p.timeoutInterval = segundos
        return try await enviar(p)
    }

    private func ler<T: Decodable>(_ dados: Data, como: T.Type = T.self) throws -> T { try JSONDecoder().decode(T.self, from: dados) }

    /// Grava só o que veio: `avisos` parcial se mistura ao que já estava.
    public func gravarAjustes(_ mudancas: [String: Any]) async throws -> Ajustes { try await enviar("PUT", "/ajustes", json: mudancas) }
    public func gravarAjustes(corpo: Data) async throws -> Ajustes { try ler(try await enviar(pedido("PUT", "/ajustes", corpo: corpo))) }

    // Contas

    public func contas() async throws -> Contas { try await get("/accounts") }
    public func novaConta(_ cli: String, nome: String) async throws -> ContaDaCLI { try await enviar("POST", "/accounts/\(cli)", json: ["name": nome]) }
    public func usarConta(_ cli: String, _ id: String) async throws { try await enviar("POST", "/accounts/\(cli)/\(Nucleo.codificar(id))/activate") }
    /// Pergunta ao Codex os limites de agora.
    public func atualizarUso() async throws -> Uso { try ler(try await demorado("POST", "/usage/refresh", [:], segundos: 60)) }

    // Git

    public func configDoGit() async throws -> ConfigDoGit { try await get("/git/config") }
    public func assinarCommits(_ sim: Bool) async throws -> ConfigDoGit { try await enviar("PUT", "/git/config", json: ["assinar": sim]) }
    public func editores() async throws -> [EditorExterno] { try await get("/sistema/editores") }

    // Skills

    public func skills(_ pasta: String) async throws -> [Skill] { try await get("/skills?cwd=\(Nucleo.codificar(pasta))") }
    public func skillDaMetis() async throws -> SkillDaMetis { try await get("/skills/metis") }
    public func instalarSkillDaMetis() async throws -> SkillDaMetis { try await enviar("POST", "/skills/metis", json: ["destino": "ambos"]) }

    /// De um repositório, uma pasta ou um .zip. Devolve a frase com o que entrou e o que ficou de fora.
    public func instalarSkill(_ origem: String, em destino: DestinoDaSkill, raiz: String, substituir: Bool) async throws -> String {
        struct R: Decodable {
            struct Fora: Decodable { var nome: String; var motivo: String }
            var instaladas: [String]
            var ignoradas: [Fora]
        }
        let r: R = try ler(try await demorado("POST", "/skills/instalar", ["origem": origem, "destino": destino.rawValue, "root": raiz.nadaSeVazio ?? NSNull(), "substituir": substituir]))
        let fora = r.ignoradas.isEmpty ? "" : " Ficaram de fora: \(r.ignoradas.map { "\($0.nome) (\($0.motivo))" }.joined(separator: "; "))."
        return (r.instaladas.isEmpty ? "Nenhuma skill instalada." : "\(r.instaladas.count > 1 ? "Instaladas" : "Instalada") \(destino.onde): \(r.instaladas.joined(separator: ", ")).") + fora
    }

    private func onde(_ s: Skill, _ raiz: String) -> [String: Any] { ["destino": (s.destino ?? .claude).rawValue, "root": raiz.nadaSeVazio ?? NSNull()] }

    /// Verdadeiro quando havia coisa nova no repositório dela.
    public func atualizarSkill(_ s: Skill, raiz: String) async throws -> Bool {
        struct R: Decodable { var commit: String; var antes: String? }
        let r: R = try ler(try await demorado("POST", "/skills/\(s.naRota)/atualizar", onde(s, raiz)))
        return r.antes != r.commit
    }

    /// O caminho do .zip em Downloads.
    public func exportarSkill(_ s: Skill, raiz: String) async throws -> String {
        struct R: Decodable { var arquivo: String }
        return try await enviar("POST", "/skills/\(s.naRota)/exportar", json: onde(s, raiz), como: R.self).arquivo
    }

    public func copiarSkill(_ s: Skill, para: DestinoDaSkill, raiz: String) async throws {
        try await enviar("POST", "/skills/\(s.naRota)/copiar", json: ["de": (s.destino ?? .claude).rawValue, "para": para.rawValue, "root": raiz.nadaSeVazio ?? NSNull()])
    }

    /// Vai para a Lixeira.
    public func apagarSkill(_ s: Skill, raiz: String) async throws {
        try await enviar("DELETE", "/skills/\(s.naRota)?destino=\((s.destino ?? .claude).rawValue)&root=\(Nucleo.codificar(raiz))")
    }

    // Comandos salvos

    public func comandosSalvos() async throws -> [ComandoSalvo] {
        struct R: Decodable { var comandos: [ComandoSalvo] }
        return try await get("/comandos", como: R.self).comandos
    }

    public func gravarComando(_ c: ComandoSalvo) async throws -> ComandoSalvo {
        let corpo: [String: Any] = ["nome": c.nome, "texto": c.texto, "tipo": c.tipo, "projeto": c.projeto ?? NSNull()]
        return c.id.isEmpty ? try await enviar("POST", "/comandos", json: corpo) : try await enviar("PUT", "/comandos/\(Nucleo.codificar(c.id))", json: corpo)
    }

    public func apagarComando(_ id: String) async throws { try await enviar("DELETE", "/comandos/\(Nucleo.codificar(id))") }

    // Voz

    public func voz() async throws -> SituacaoDaVoz { try await get("/voice") }

    // Temas

    public func temasDeTerminal() async throws -> [TemaAchado] {
        struct R: Decodable { var temas: [TemaAchado] }
        return try await get("/temas", como: R.self).temas
    }

    public func temaDeTerminal(_ t: TemaAchado) async throws -> TemaDoTerminal {
        try await get("/temas/tema?nome=\(Nucleo.codificar(t.nome))&formato=\(t.formato ?? "ghostty")")
    }

    /// Um tema colado: do Ghostty, do Kitty ou do Warp (o formato é reconhecido lá).
    public func lerTemaDeTerminal(_ texto: String, nome: String) async throws -> TemaDoTerminal {
        try await enviar("POST", "/temas/ler", json: nome.vazio ? ["texto": texto] : ["texto": texto, "nome": nome])
    }

    /// O Claude escolhe as cores a partir de uma frase e a MÊTIS confere o contraste: leva perto de um minuto.
    public func criarTema(_ descricao: String) async throws -> TemaDoNucleo { try ler(try await demorado("POST", "/temas-app/prompt", ["descricao": descricao], segundos: 300)) }

    public func fontesDeTema() async throws -> [FonteDeTema] {
        struct R: Decodable { var fontes: [FonteDeTema] }
        return try await get("/temas-app/importar", como: R.self).fontes
    }

    public func importarTema(_ id: String) async throws -> TemaDoNucleo { try ler(try await demorado("POST", "/temas-app/importar", ["id": id], segundos: 60)) }
    public func apagarTema(_ id: String) async throws { try await enviar("DELETE", "/temas-app/\(Nucleo.codificar(id))") }

    // Perfis e backup

    public func criarPerfil(_ nome: String, vault: String, copiar: Bool) async throws -> PerfilDoNucleo {
        try ler(try await demorado("POST", "/perfis", ["nome": nome, "copiar": copiar, "vault": vault.nadaSeVazio ?? NSNull()], segundos: 60))
    }

    public func renomearPerfil(_ id: String, _ nome: String) async throws { try await enviar("PATCH", "/perfis/\(Nucleo.codificar(id))", json: ["nome": nome]) }
    /// A pasta do perfil vai para a Lixeira.
    public func apagarPerfil(_ id: String) async throws { try await enviar("DELETE", "/perfis/\(Nucleo.codificar(id))") }

    /// O caminho do .zip em Downloads. Senhas e tokens nunca vão.
    public func exportarBackup() async throws -> String {
        struct R: Decodable { var arquivo: String }
        return try ler(try await demorado("POST", "/backup/exportar", [:]), como: R.self).arquivo
    }

    public func conferirBackup(_ arquivo: String) async throws -> ConferenciaDoBackup { try ler(try await demorado("POST", "/backup/conferir", ["arquivo": arquivo])) }
    public func importarBackup(_ arquivo: String) async throws -> BackupImportado { try ler(try await demorado("POST", "/backup/importar", ["arquivo": arquivo])) }

    // Versão

    public func procurarVersao() async throws -> InfoVersao {
        var p = pedido("GET", "/sistema/versao?buscar=true")
        p.timeoutInterval = 60
        return try ler(try await enviar(p))
    }

    public func prepararVersao() async throws { try await enviar("POST", "/sistema/preparar") }

    /// Sem o app guardado, a troca de versão roda num terminal à vista: devolve a sessão dele.
    public func atualizarPeloTerminal(_ versao: String) async throws -> Sessao { try await enviar("POST", "/sistema/atualizar", json: ["versao": versao]) }
}
