import AppKit
import MetisNucleo
import SwiftUI

/// Os menus nativos (F1): o que a MÊTIS atual tinha em botões e atalhos da tela vira menu do macOS. As telas ficam em
/// ⌘1 a ⌘0; os outros atalhos são os de Ajustes → Atalhos (`Acoes.swift`).
struct Menus: Commands {
    let estado: EstadoApp

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Sobre a MÊTIS nativa") { estado.tela = .ajustes(.sobre) }
        }
        CommandGroup(replacing: .appSettings) { item("ajustes", "Ajustes…") }
        CommandGroup(replacing: .newItem) {
            item("workspace.novo", "Novo workspace…")
            Button("Adicionar projeto…") { estado.terminais.dialogo = .projeto(voltar: false) }.disabled(estado.nucleo == nil)
            Divider()
            item("tarefa.nova", "Nova tarefa")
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
            item("paleta", "Salto rápido: abas, tarefas e ações")
            item("pular", "Pular para: recentes, worktrees e telas")
            item("comandos", "Comandos salvos…")
            item("avisos", "Avisos")
            Divider()
            item("barra.lateral", estado.barraRecolhida ? "Abrir a barra lateral" : "Recolher a barra lateral")
            item("zoom.mais", "Letra maior")
            item("zoom.menos", "Letra menor")
            item("zoom.normal", "Letra do tamanho padrão")
        }
        CommandMenu("Terminais") {
            let t = estado.terminais!
            let aqui = estado.tela == .terminais && estado.nucleo != nil
            item("terminais", "Terminais")
            // ⌘T abre um terminal na worktree em foco, venha de onde vier (a tela vai junto).
            item("terminal.novo", "Novo terminal")
            Button("Novo Claude aqui") { t.criar("claude") }.disabled(!aqui)
            Button("Novo Codex aqui") { t.criar("codex") }.disabled(!aqui)
            Button("Retomar uma conversa…") { estado.tela = .terminais; t.historicoAberto = true }.disabled(estado.nucleo == nil)
            item("flutuante", t.flutuanteAberto ? "Esconder o terminal flutuante" : "Terminal flutuante")
            Divider()
            item("barra", "Ir para a barra de entrada")
            item("ditar", "Ditar")
            item("buscar", "Buscar")
            item("conversa.alternar", "Alternar conversa e terminal")
            Divider()
            item("dividir.direita", "Dividir à direita")
            item("dividir.baixo", "Dividir para baixo")
            item("dividir.fechar", "Tirar o painel da divisão")
            item("dividir.juntar", "Juntar tudo num painel")
            Divider()
            ForEach([("foco.esquerda", "Painel à esquerda"), ("foco.direita", "Painel à direita"), ("foco.cima", "Painel de cima"), ("foco.baixo", "Painel de baixo")], id: \.0) { item($0.0, $0.1) }
            Divider()
            item("painel", estado.painel.aberto ? "Esconder o painel da worktree" : "Painel da worktree")
            item("arquivo", "Abrir um arquivo…")
        }
        NavegadorMenu(estado: estado)
        CommandMenu("Núcleo") {
            Text(estado.conexao == .noAr ? "Núcleo v\(estado.versaoNucleo ?? "?") no ar" : estado.conexao.rotulo)
            item("nucleo.reiniciar", "Reiniciar o núcleo")
            Button("Religar ao núcleo") { estado.religar() }.disabled(estado.desligado)
            Divider()
            Menu("Perfil") {
                ForEach(estado.perfis?.perfis ?? []) { perfil in
                    // Trocar fecha os terminais deste perfil: a confirmação fica em Ajustes → Perfis e backup.
                    Button((estado.perfis?.atual == perfil.id ? "✓ " : "    ") + perfil.nome) {
                        if estado.perfis?.atual != perfil.id { estado.perfilPedido = perfil.id }
                        estado.tela = .ajustes(.perfis)
                    }
                }
                Divider()
                Button("Perfis e backup…") { estado.tela = .ajustes(.perfis) }
            }
            .disabled(estado.perfis == nil)
            Divider()
            // Sem atalho: ⌥⌘T é a aba nova do navegador.
            Button("Trocar o tema") { estado.proximoTema() }
            Button("Atualização…") { estado.tela = .ajustes(.sobre) }
        }
        CommandGroup(replacing: .help) {
            Button("Atalhos de teclado") { estado.tela = .ajustes(.atalhos) }
            Button("Abrir a MÊTIS atual") { Janelas.abrirMetisAtual() }
            Button("Pasta de dados do núcleo") { NSWorkspace.shared.open(estado.perfil.pasta) }
        }
    }

    /// Um item que faz uma ação dos atalhos, com a tecla em vigor.
    private func item(_ id: String, _ rotulo: String) -> some View { Button(rotulo) { estado.fazer(id) }.atalho(estado, id) }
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
