import AppKit
import MetisNucleo
import SwiftUI

/// Os menus nativos (F1): o que a MÊTIS atual tinha em botões e atalhos da tela vira menu do macOS,
/// com os atalhos de sempre (⌘1 a ⌘0 para as telas, ⌘, para os Ajustes).
struct Menus: Commands {
    let estado: EstadoApp

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Sobre a MÊTIS nativa") { estado.tela = .ajustes(.sobre) }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Ajustes…") { estado.tela = .ajustes(.nucleo) }.keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {
            Button("Nova tarefa") { estado.kanban.comecarNova() }.keyboardShortcut("n", modifiers: .command).disabled(estado.nucleo == nil)
            Button("Captura rápida") { Captura.compartilhada.alternar() }
                .keyboardShortcut(.space, modifiers: .option)
                .disabled(estado.nucleo == nil)
        }
        CommandGroup(after: .saveItem) {
            let editor = estado.terminais.focada.flatMap { estado.terminais.documento($0) }.flatMap { $0.tipo == .arquivo ? $0 : nil }
            Button("Salvar o arquivo") { if let editor { Task { await estado.terminais.editor(editor).salvar() } } }.keyboardShortcut("s", modifiers: .command).disabled(editor == nil || estado.tela != .terminais)
        }
        CommandMenu("Ir") {
            ForEach(Tela.navegacao, id: \.rotulo) { item in
                Button(item.rotulo) { estado.tela = item.tela }
                    .keyboardShortcut(KeyEquivalent(item.atalho), modifiers: .command)
            }
            Divider()
            Button(estado.barraRecolhida ? "Abrir a barra lateral" : "Recolher a barra lateral") { estado.barraRecolhida.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
        }
        CommandMenu("Terminais") {
            let t = estado.terminais!
            let aqui = estado.tela == .terminais && estado.nucleo != nil
            Button("Terminais") { estado.tela = .terminais }.keyboardShortcut("t", modifiers: [.command, .control])
            // ⌘T abre um terminal na worktree em foco, venha de onde vier (a tela vai junto).
            Button("Novo terminal") { estado.tela = .terminais; t.criar("shell") }.keyboardShortcut("t", modifiers: .command).disabled(estado.nucleo == nil)
            Button(t.flutuanteAberto ? "Esconder o terminal flutuante" : "Terminal flutuante") { t.alternarFlutuante() }
                .keyboardShortcut("`", modifiers: .control)
                .disabled(estado.nucleo == nil)
            Divider()
            Button("Salto rápido: abas, tarefas e ações") { t.paleta = t.paleta == .tudo ? nil : .tudo }.keyboardShortcut("k", modifiers: .command).disabled(estado.nucleo == nil)
            Button("Pular para: recentes, worktrees e telas") {
                t.paleta = t.paleta == .pular ? nil : .pular
            }
            .keyboardShortcut("j", modifiers: .command).disabled(estado.nucleo == nil)
            Button("Retomar uma conversa…") { estado.tela = .terminais; t.historicoAberto = true }.disabled(estado.nucleo == nil)
            Divider()
            Button("Novo Claude aqui") { t.criar("claude") }.disabled(!aqui)
            Button("Novo Codex aqui") { t.criar("codex") }.disabled(!aqui)
            Divider()
            let agente = t.focada.flatMap { estado.sessoes[$0] }.map { $0.kind != "shell" } == true
            Button("Buscar") { if estado.tela == .kanban { estado.kanban.buscando = true } else { t.buscar() } }.keyboardShortcut("f", modifiers: .command).disabled(estado.tela != .kanban && (!aqui || t.focada == nil))
            Button("Alternar conversa e terminal") { t.alternarVista() }.keyboardShortcut("t", modifiers: [.command, .shift]).disabled(!aqui || !agente)
            Button("Ditar") { if let id = t.focada { t.barra(id).alternarDitado() } }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(!aqui || !agente)
            Divider()
            Button("Dividir à direita") { t.dividir(.direita) }.keyboardShortcut("d", modifiers: .command).disabled(!aqui)
            Button("Dividir para baixo") { t.dividir(.baixo) }.keyboardShortcut("d", modifiers: [.command, .shift]).disabled(!aqui)
            Button("Tirar o painel da divisão") { t.tirarPainel() }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(!aqui)
            Button("Juntar tudo num painel") { t.juntarTudo() }.disabled(!aqui)
            Divider()
            Button("Painel à esquerda") { t.moverFoco(.esquerda) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(!aqui)
            Button("Painel à direita") { t.moverFoco(.direita) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(!aqui)
            Button("Painel de cima") { t.moverFoco(.cima) }.keyboardShortcut(.upArrow, modifiers: [.command, .option]).disabled(!aqui)
            Button("Painel de baixo") { t.moverFoco(.baixo) }.keyboardShortcut(.downArrow, modifiers: [.command, .option]).disabled(!aqui)
            Divider()
            Button(estado.painel.aberto ? "Esconder o painel da worktree" : "Painel da worktree") { estado.tela = .terminais; estado.painel.aberto.toggle() }
                .keyboardShortcut("b", modifiers: [.command, .shift]).disabled(estado.nucleo == nil)
            Button("Abrir um arquivo…") { estado.tela = .terminais; estado.painel.buscarArquivo() }.keyboardShortcut("p", modifiers: .command).disabled(estado.nucleo == nil)
            Divider()
            Button("Letra maior") { t.mudarLetra(t.aparencia.tamanho + 1) }.keyboardShortcut("+", modifiers: .command)
            Button("Letra menor") { t.mudarLetra(t.aparencia.tamanho - 1) }.keyboardShortcut("-", modifiers: .command)
        }
        NavegadorMenu(estado: estado)
        CommandMenu("Núcleo") {
            Text(estado.conexao == .noAr ? "Núcleo v\(estado.versaoNucleo ?? "?") no ar" : estado.conexao.rotulo)
            Button("Reiniciar o núcleo") { estado.reiniciarNucleo() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(estado.nucleo == nil || estado.ocupado != nil)
            Button("Religar ao núcleo") { estado.religar() }
            Divider()
            Menu("Perfil") {
                ForEach(estado.perfis?.perfis ?? []) { perfil in
                    // Trocar fecha os terminais deste perfil: a confirmação fica em Ajustes → Núcleo e perfis.
                    Button((estado.perfis?.atual == perfil.id ? "✓ " : "    ") + perfil.nome) {
                        if estado.perfis?.atual != perfil.id { estado.perfilPedido = perfil.id }
                        estado.tela = .ajustes(.nucleo)
                    }
                }
                Divider()
                Button("Perfis e troca…") { estado.tela = .ajustes(.nucleo) }
            }
            .disabled(estado.perfis == nil)
            Divider()
            Button("Trocar o tema") { estado.proximoTema() }.keyboardShortcut("t", modifiers: [.command, .option])
            Button("Atualizar agora…") { estado.tela = .ajustes(.sobre) }
        }
        CommandGroup(replacing: .help) {
            Button("Abrir a MÊTIS atual") { Janelas.abrirMetisAtual() }
            Button("Pasta de dados do núcleo") { NSWorkspace.shared.open(estado.perfil.pasta) }
        }
    }
}

enum Janelas {
    /// A MÊTIS atual (Tauri), para as telas que ainda não estão aqui.
    static func abrirMetisAtual() {
        for pasta in ["/Applications", NSHomeDirectory() + "/Applications"] {
            let url = URL(fileURLWithPath: pasta).appendingPathComponent("MÊTIS.app")
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
                return
            }
        }
    }
}
