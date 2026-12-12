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
            Button("Captura rápida") { Captura.compartilhada.alternar() }
                .keyboardShortcut(.space, modifiers: .option)
                .disabled(estado.nucleo == nil)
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
