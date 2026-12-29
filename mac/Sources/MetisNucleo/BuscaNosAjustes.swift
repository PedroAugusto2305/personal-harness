import Foundation

/// As seções dos Ajustes, na ordem da coluna, em três grupos.
public enum SecaoAjustes: String, CaseIterable, Hashable, Sendable {
    case contas, agentes, git, skills, comandos
    case aparencia, atalhos, voz, navegador
    case perfis, nucleo, recursos, app, sobre

    public var rotulo: String {
        switch self {
        case .contas: "Contas e uso"
        case .agentes: "Agentes e avisos"
        case .git: "Git"
        case .skills: "Skills"
        case .comandos: "Comandos salvos"
        case .aparencia: "Aparência"
        case .atalhos: "Atalhos"
        case .voz: "Voz"
        case .navegador: "Navegador"
        case .perfis: "Perfis e backup"
        case .nucleo: "Núcleo"
        case .recursos: "Recursos"
        case .app: "Este app"
        case .sobre: "Sobre"
        }
    }

    public var simbolo: String {
        switch self {
        case .contas: "person.crop.circle"
        case .agentes: "bell"
        case .git: "arrow.triangle.branch"
        case .skills: "puzzlepiece.extension"
        case .comandos: "terminal"
        case .aparencia: "paintpalette"
        case .atalhos: "keyboard"
        case .voz: "mic"
        case .navegador: "globe"
        case .perfis: "person.2"
        case .nucleo: "server.rack"
        case .recursos: "cpu"
        case .app: "macwindow"
        case .sobre: "info.circle"
        }
    }

    public static let grupos: [(nome: String, secoes: [SecaoAjustes])] = [
        ("Trabalho", [.contas, .agentes, .git, .skills, .comandos]),
        ("Janela", [.aparencia, .atalhos, .voz, .navegador]),
        ("MÊTIS", [.perfis, .nucleo, .recursos, .app, .sobre]),
    ]
}

/// Um ajuste que a busca acha: a seção dele e a linha que acende ao chegar lá.
public struct AjusteAchado: Sendable, Equatable, Identifiable {
    public var secao: SecaoAjustes
    public var rotulo: String
    /// O título da linha na tela (o próprio rótulo, quando vazio).
    public var linha: String
    /// Sinônimos e os nomes em inglês e espanhol.
    public var termos: String

    public var id: String { "\(secao.rawValue)|\(rotulo)" }

    public init(_ secao: SecaoAjustes, _ rotulo: String, _ termos: String, linha: String? = nil) {
        self.secao = secao
        self.rotulo = rotulo
        self.termos = termos
        self.linha = linha ?? rotulo
    }
}

public enum BuscaNosAjustes {
    public static let fixos: [AjusteAchado] = [
        .init(.contas, "Uso dos modelos", "account accounts usage limits plan plano cuenta uso limites gasto custo tokens cost"),
        .init(.contas, "Adicionar conta", "add account new login nova conta agregar cuenta", linha: "Contas"),
        .init(.contas, "Trocar a conta em uso", "switch account activate ativa trocar cambiar cuenta usar esta", linha: "Contas"),
        .init(.contas, "Atualizar uso do Codex", "refresh usage codex limites", linha: "Contas"),
        .init(.agentes, "Modo de permissão das sessões novas", "permission mode yolo auto manual permisos skip permissions aprovar"),
        .init(.agentes, "Confiar nas pastas da MÊTIS", "trust folder trusted confiar projetos worktrees carpeta confianza"),
        .init(.agentes, "Manter o Mac acordado", "awake sleep caffeinate dormir despierto energia"),
        .init(.agentes, "Hibernar agente parado", "hibernate sleep pause pausar idle memoria cpu"),
        .init(.agentes, "O Claude e o Codex abrem em", "conversa terminal chat vista view abrir"),
        .init(.agentes, "Quando o agente termina", "notifications alerts avisos notificações notificaciones sino bell terminou done"),
        .init(.agentes, "Quando ele espera você", "notifications avisos espera waiting pergunta question"),
        .init(.agentes, "Pedidos de aprovação", "approval avisos aprovar permissão"),
        .init(.agentes, "Erros de automação", "automation error avisos falha"),
        .init(.agentes, "Som", "sound sonido volume beep toque"),
        .init(.agentes, "Silenciar tudo", "mute silence do not disturb silenciar no molestar"),
        .init(.git, "Agente do git", "commit pr pull request agente codex claude"),
        .init(.git, "Commit (nada marcado)", "receitas recipes prompt commit mensagem message"),
        .init(.git, "Commit (só o marcado)", "receitas recipes prompt commit staged marcado"),
        .init(.git, "Pull request", "pr receita recipe github"),
        .init(.git, "Assinar os commits", "sign signing gpg ssh assinatura firma"),
        .init(.git, "Editor externo", "editor vscode visual studio code cursor zed sublime xcode abrir em open in"),
        .init(.skills, "Skills", "habilidades plugins claude codex", linha: "Skill da MÊTIS"),
        .init(.skills, "Instalar uma skill", "install add github zip"),
        .init(.comandos, "Comandos salvos", "saved commands snippets prompts scripts guardados"),
        .init(.aparencia, "Tema", "appearance theme colors dark light cores escuro claro dracula grafite apariencia"),
        .init(.aparencia, "Criar tema com prompt", "prompt theme generate gerar ia ai cores colors crear"),
        .init(.aparencia, "Importar do VS Code ou do Obsidian", "vscode cursor obsidian import theme importar tema"),
        .init(.aparencia, "Visual dos agentes", "dots sprites arte pintada templo monte chao avatar personagem agents look"),
        .init(.aparencia, "Fonte da interface", "font letra tipografia typography inter sf pro fuente"),
        .init(.aparencia, "Fonte do terminal e do código", "font mono monospace fira code jetbrains menlo editor"),
        .init(.aparencia, "Letra do terminal", "font size tamanho letra tamaño"),
        .init(.aparencia, "Letra da interface", "zoom scale escala aumentar diminuir maior menor tamanho janela"),
        .init(.aparencia, "Densidade", "density compact comfortable compacta confortavel espaçamento spacing"),
        .init(.aparencia, "Tema do terminal", "terminal theme colors palette paleta cores ghostty kitty warp importar"),
        .init(.aparencia, "Colar um tema", "paste theme pegar ghostty kitty warp", linha: "Tema do terminal"),
        .init(.atalhos, "Atalhos", "shortcuts keybindings hotkeys keyboard teclado atajos remapear"),
        .init(.voz, "Modelo do ditado", "voice dictation whisper voz microfone microphone dictado"),
        .init(.voz, "Idioma do ditado", "language lingua voz"),
        .init(.navegador, "Onde os links abrem", "links open in browser navegador do mac safari chrome padrão default"),
        .init(.navegador, "Perfis do navegador", "browser profiles cookies login contas partition", linha: "Perfis"),
        .init(.navegador, "Importar cookies do Chrome", "chrome cookies import brave edge arc login sessão", linha: "Entrar nos sites como no Chrome"),
        .init(.navegador, "Apagar o histórico do navegador", "history historico limpar clear"),
        .init(.perfis, "Perfis", "profiles perfil pessoal trabalho separar dados workspace"),
        .init(.perfis, "Exportar a configuração", "backup export copia de seguranca zip salvar"),
        .init(.perfis, "Importar um backup", "backup import restaurar restore zip"),
        .init(.nucleo, "Reiniciar o núcleo", "restart core"),
        .init(.nucleo, "Desligar a MÊTIS", "quit shutdown stop core desligar apagar parar"),
        .init(.recursos, "Recursos", "resources memory cpu memoria processos procesos sessões"),
        .init(.app, "Avisos do Mac", "notifications macos central notificações dock"),
        .init(.app, "Captura rápida (⌥Espaço)", "quick capture lembrete tarefa nota"),
        .init(.sobre, "Versão", "about version versao"),
        .init(.sobre, "Atualização", "update atualizar nova versão procurar"),
        .init(.sobre, "Entrar sozinha", "auto update ocioso atualizar sozinha"),
        .init(.sobre, "Voltar", "rollback downgrade versão anterior"),
    ]

    /// O que casa com todas as palavras, sem acento nem maiúscula: primeiro o que começa com o texto, depois o que o
    /// tem no nome, por fim o que casa pelos sinônimos. `extras`: os atalhos e os comandos salvos.
    public static func achar(_ texto: String, extras: [AjusteAchado] = [], maximo: Int = 12) -> [AjusteAchado] {
        let palavras = Kanban.dobrar(texto).split(separator: " ")
        guard !palavras.isEmpty else { return [] }
        let inteiro = palavras.joined(separator: " ")
        let casam = (fixos + extras).enumerated().compactMap { i, a -> (posto: Int, i: Int, a: AjusteAchado)? in
            let nome = Kanban.dobrar(a.rotulo), tudo = "\(nome) \(Kanban.dobrar(a.termos)) \(Kanban.dobrar(a.secao.rotulo))"
            guard palavras.allSatisfy({ tudo.contains($0) }) else { return nil }
            return (nome.hasPrefix(inteiro) ? 0 : palavras.allSatisfy { nome.contains($0) } ? 1 : 2, i, a)
        }
        return Array(casam.sorted { ($0.posto, $0.i) < ($1.posto, $1.i) }.map(\.a).prefix(maximo))
    }

    /// As ações do teclado e os comandos do Pedro também se acham.
    public static func extras(atalhos: [AcaoDeAtalho] = Atalhos.acoes, comandos: [ComandoSalvo]) -> [AjusteAchado] {
        atalhos.map { .init(.atalhos, $0.rotulo, "atalho shortcut \($0.grupo)") } + comandos.map { .init(.comandos, $0.nome, "comando prompt \($0.texto.prefix(200))") }
    }
}
