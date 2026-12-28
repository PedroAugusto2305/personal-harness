import Foundation

/// Os atalhos de teclado: cada ação tem um padrão, e só o que o Pedro muda vai para `~/.harness/atalhos.json`, o mesmo
/// arquivo e os mesmos nomes da MÊTIS atual (`keymap.ts`). A combinação é guardada pela tecla física, com os
/// modificadores na ordem Meta, Ctrl, Alt, Shift: `Meta+Shift+KeyD`; vazio desliga. As ações que só existem aqui
/// (marcadas em `soDaqui`) vão no mesmo arquivo: a tela React as ignora e, se ela gravar, saem dele.
public struct AcaoDeAtalho: Sendable, Equatable, Identifiable {
    public var id: String
    public var grupo: String
    public var rotulo: String
    public var padrao: String
    public var soDaqui = false
}

public enum Atalhos {
    public static let acoes: [AcaoDeAtalho] = {
        func a(_ id: String, _ grupo: String, _ rotulo: String, _ padrao: String, soDaqui: Bool = false) -> AcaoDeAtalho {
            AcaoDeAtalho(id: id, grupo: grupo, rotulo: rotulo, padrao: padrao, soDaqui: soDaqui)
        }
        return [
            a("paleta", "Geral", "Salto rápido: abas, tarefas e ações", "Meta+KeyK"),
            a("pular", "Geral", "Pular para: recentes, worktrees e telas", "Meta+KeyJ"),
            a("workspace.novo", "Geral", "Novo workspace: uma worktree com o agente já aberto", "Meta+KeyN"),
            a("tarefa.nova", "Geral", "Nova tarefa", "Meta+Shift+KeyN", soDaqui: true),
            a("comandos", "Geral", "Comandos salvos", "Meta+Shift+KeyK"),
            a("arquivo", "Geral", "Abrir arquivo da worktree", "Meta+KeyP"),
            a("ajustes", "Geral", "Ajustes", "Meta+Comma"),
            a("avisos", "Geral", "Avisos (o sino)", "Meta+Shift+KeyA", soDaqui: true),
            a("painel", "Geral", "Painel da worktree", "Meta+Shift+KeyB"),
            a("barra.lateral", "Geral", "Recolher ou abrir a barra lateral", "Meta+Ctrl+KeyS", soDaqui: true),
            a("zoom.mais", "Geral", "Letra maior (a do terminal, com ele em foco)", "Meta+Equal"),
            a("zoom.menos", "Geral", "Letra menor (a do terminal, com ele em foco)", "Meta+Minus"),
            a("zoom.normal", "Geral", "Letra do tamanho padrão", ""),
            a("nucleo.reiniciar", "Geral", "Reiniciar o núcleo", "Meta+Alt+KeyR", soDaqui: true),
            a("terminais", "Terminal", "Terminais", "Meta+Ctrl+KeyT", soDaqui: true),
            a("terminal.novo", "Terminal", "Terminal novo na worktree", "Meta+KeyT", soDaqui: true),
            a("flutuante", "Terminal", "Terminal flutuante", "Ctrl+Backquote"),
            a("barra", "Terminal", "Ir para a barra de entrada (no navegador, o endereço)", "Meta+KeyL"),
            a("ditar", "Terminal", "Ditar / parar", "Meta+Shift+KeyM"),
            a("buscar", "Terminal", "Buscar no terminal, na conversa ou no quadro", "Meta+KeyF"),
            a("conversa.alternar", "Terminal", "Alternar conversa e terminal do agente", "Meta+Shift+KeyT"),
            a("dividir.direita", "Divisão", "Dividir à direita", "Meta+KeyD"),
            a("dividir.baixo", "Divisão", "Dividir para baixo", "Meta+Shift+KeyD"),
            a("dividir.fechar", "Divisão", "Tirar o painel da divisão", "Meta+Shift+KeyW"),
            a("dividir.juntar", "Divisão", "Juntar tudo num painel", ""),
            a("foco.esquerda", "Divisão", "Painel à esquerda", "Meta+Alt+ArrowLeft"),
            a("foco.direita", "Divisão", "Painel à direita", "Meta+Alt+ArrowRight"),
            a("foco.cima", "Divisão", "Painel de cima", "Meta+Alt+ArrowUp"),
            a("foco.baixo", "Divisão", "Painel de baixo", "Meta+Alt+ArrowDown"),
            a("artefato.reabrir", "Navegador", "Reabrir o último artefato", "Ctrl+BracketRight"),
            a("web.mostrar", "Navegador", "Mostrar ou esconder o navegador", "Meta+Alt+KeyB", soDaqui: true),
            a("web.aba", "Navegador", "Aba nova", "Meta+Alt+KeyT", soDaqui: true),
            a("web.recarregar", "Navegador", "Recarregar a página", "Meta+KeyR"),
            a("web.voltar", "Navegador", "Voltar", "Meta+BracketLeft"),
            a("web.avancar", "Navegador", "Avançar", "Meta+BracketRight"),
            a("web.design", "Navegador", "Modo de design", "Meta+Alt+KeyE", soDaqui: true),
        ]
    }()

    public static let grupos = acoes.reduce(into: [String]()) { if !$0.contains($1.grupo) { $0.append($1.grupo) } }

    /// Não mudam: ficam na tela, fora do arquivo.
    public static let fixos: [(teclas: String, rotulo: String)] = [
        ("⌘1 … ⌘0", "Ir para uma tela"), ("⌘S", "Salvar o arquivo aberto"), ("Esc", "Fechar a busca, a paleta ou a gravação"),
        ("⌥Espaço", "Captura rápida, de qualquer app"),
    ]

    public static func acao(_ id: String) -> AcaoDeAtalho? { acoes.first { $0.id == id } }

    // MARK: - A combinação

    /// Do sistema ou do menu Editar: o macOS pega antes.
    static let reservados: Set<String> = [
        "Meta+KeyQ", "Meta+KeyH", "Meta+KeyM", "Meta+KeyC", "Meta+KeyV", "Meta+KeyX", "Meta+KeyA", "Meta+KeyZ", "Meta+Shift+KeyZ", "Meta+KeyW",
        "Meta+KeyS", "Meta+Tab", "Meta+Space", "Meta+Ctrl+KeyF", "Meta+Alt+KeyH", "Meta+Alt+KeyD", "Alt+Space",
    ]

    public struct Modificadores: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let command = Modificadores(rawValue: 1), control = Modificadores(rawValue: 2)
        public static let option = Modificadores(rawValue: 4), shift = Modificadores(rawValue: 8)
    }

    private static let nomes: [(Modificadores, String)] = [(.command, "Meta"), (.control, "Ctrl"), (.option, "Alt"), (.shift, "Shift")]

    /// A combinação de uma tecla apertada; nil para uma tecla que não entra em atalho.
    public static func combo(tecla: UInt16, _ mods: Modificadores) -> String? {
        guard let codigo = codigos[tecla] else { return nil }
        return (nomes.filter { mods.contains($0.0) }.map(\.1) + [codigo]).joined(separator: "+")
    }

    public static func partes(_ combo: String) -> (mods: Modificadores, codigo: String)? {
        var pedacos = combo.split(separator: "+").map(String.init)
        guard let codigo = pedacos.popLast() else { return nil }
        return (pedacos.reduce(into: Modificadores()) { m, nome in if let achado = nomes.first(where: { $0.1 == nome }) { m.insert(achado.0) } }, codigo)
    }

    /// `Meta+Shift+KeyD` → `⇧⌘D`, na ordem em que o macOS escreve.
    public static func rotulo(_ combo: String) -> String {
        guard let (mods, codigo) = partes(combo) else { return "" }
        let tecla: String = switch codigo {
        case _ where codigo.hasPrefix("Key"): String(codigo.dropFirst(3))
        case _ where codigo.hasPrefix("Digit"): String(codigo.dropFirst(5))
        case _ where codigo.hasPrefix("Numpad") && codigo.count == 7: String(codigo.dropFirst(6))
        default: escritas[codigo] ?? codigo
        }
        return (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "") + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + tecla
    }

    /// Por que a combinação não serve; nil quando serve.
    public static func problema(_ combo: String) -> String? {
        guard let (mods, codigo) = partes(combo) else { return "Aperte uma tecla." }
        let teclaF = codigo.first == "F" && Int(codigo.dropFirst()) != nil
        if mods.isEmpty, !teclaF { return "Use pelo menos um modificador (⌘, ⌃ ou ⌥), ou uma tecla F." }
        if mods == .shift, !teclaF { return "Só ⇧ escreve letra maiúscula: junte ⌘, ⌃ ou ⌥." }
        if reservados.contains(combo) { return "\(rotulo(combo)) é do macOS ou do menu do app." }
        if mods == .command, codigo.hasPrefix("Digit") { return "⌘1 a ⌘0 são das telas." }
        return nil
    }

    // MARK: - O que vale

    /// O atalho de cada ação: o escolhido por cima do padrão. Um padrão que o Pedro deu a outra ação fica sem uso, e
    /// entre dois iguais vale o primeiro da lista: nunca há duas ações na mesma tecla.
    public static func emVigor(_ mudados: [String: String]) -> [String: String] {
        var tomados = Set<String>(), vale: [String: String] = [:]
        for escolhidos in [true, false] {
            for a in acoes where (mudados[a.id] != nil) == escolhidos {
                let combo = mudados[a.id] ?? a.padrao
                vale[a.id] = combo.isEmpty || !tomados.insert(combo).inserted ? "" : combo
            }
        }
        return vale
    }

    /// Dá a combinação a uma ação. Se era de outra, a outra fica sem atalho (e volta em `de`, para avisar).
    public static func mudar(_ id: String, para combo: String, em mudados: [String: String]) -> (mudados: [String: String], de: AcaoDeAtalho?) {
        var novos = mudados
        let dona = combo.isEmpty ? nil : emVigor(mudados).first { $0.key != id && $0.value == combo }.flatMap { acao($0.key) }
        novos[id] = combo
        if let dona { novos[dona.id] = "" }
        return (enxutos(novos), dona)
    }

    /// Só o que muda alguma coisa. O que não é daqui (uma ação que só a MÊTIS atual tem) segue no arquivo.
    public static func enxutos(_ mudados: [String: String]) -> [String: String] {
        mudados.filter { id, combo in acao(id).map { $0.padrao != combo } ?? true }
    }

    // MARK: - Teclas

    static let escritas = [
        "Comma": ",", "Period": ".", "Slash": "/", "Backslash": "\\", "Semicolon": ";", "Quote": "'", "Backquote": "`", "BracketLeft": "[", "BracketRight": "]",
        "Minus": "-", "Equal": "+", "IntlBackslash": "§", "ArrowLeft": "←", "ArrowRight": "→", "ArrowUp": "↑", "ArrowDown": "↓", "Space": "Espaço",
        "Enter": "↵", "NumpadEnter": "⌤", "Escape": "Esc", "Tab": "⇥", "Backspace": "⌫", "Delete": "⌦", "PageUp": "PgUp", "PageDown": "PgDn",
    ]

    /// O número da tecla no Mac → o nome dela (`KeyboardEvent.code`). Pela posição, e não pela letra: o ⌥ troca o
    /// caractere (⌥D vira ∂) e a crase do teclado brasileiro é tecla morta.
    static let codigos: [UInt16: String] = {
        var m: [UInt16: String] = [
            10: "IntlBackslash", 24: "Equal", 27: "Minus", 30: "BracketRight", 33: "BracketLeft", 36: "Enter", 39: "Quote", 41: "Semicolon", 42: "Backslash",
            43: "Comma", 44: "Slash", 47: "Period", 48: "Tab", 49: "Space", 50: "Backquote", 51: "Backspace", 53: "Escape", 76: "NumpadEnter",
            115: "Home", 116: "PageUp", 117: "Delete", 119: "End", 121: "PageDown", 123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp",
        ]
        let letras: [(UInt16, Character)] = Array(zip([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 31, 32, 34, 35, 37, 38, 40, 45, 46], "ASDFHGZXCVBQWERYTOUIPLJKNM"))
        for (n, letra) in letras { m[n] = "Key\(letra)" }
        for (n, digito) in zip([18, 19, 20, 21, 23, 22, 26, 28, 25, 29] as [UInt16], "1234567890") { m[n] = "Digit\(digito)" }
        for (n, digito) in zip([82, 83, 84, 85, 86, 87, 88, 89, 91, 92] as [UInt16], "0123456789") { m[n] = "Numpad\(digito)" }
        for (i, n) in ([122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90] as [UInt16]).enumerated() { m[n] = "F\(i + 1)" }
        return m
    }()
}

/// `GET /atalhos`: só o que mudou, e o arquivo onde fica.
public struct AtalhosGuardados: Codable, Sendable, Equatable {
    public var atalhos: [String: String]
    public var arquivo: String?
}

extension Nucleo {
    public func atalhos() async throws -> AtalhosGuardados { try await get("/atalhos") }
    public func gravarAtalhos(_ mudados: [String: String]) async throws -> AtalhosGuardados { try await enviar("PUT", "/atalhos", json: ["atalhos": mudados]) }
}
