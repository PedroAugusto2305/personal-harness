import AppKit
import MetisNucleo
import SwiftUI

extension Tema {
    func cor(_ chave: String) -> Color { Color(nsColor: nsCor(chave)) }

    func nsCor(_ chave: String) -> NSColor { Tema.ns(self[chave]) }

    static func ns(_ hex: String) -> NSColor {
        let (r, g, b) = Tema.rgb(hex) ?? (1, 0, 1)
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// O fundo do que está escolhido e dos botões comuns: o `elev` some no tema claro, em que é quase a cor do fundo.
    var realce: Color { claro ? cor("line").opacity(0.75) : cor("elev") }

    /// `--hair`: a linha a 55% entre `--line` e `--bar` (o `color-mix` do CSS).
    var hair: Color {
        let a = Tema.rgb(self["line"]) ?? (0, 0, 0), b = Tema.rgb(self["bar"]) ?? (0, 0, 0)
        return Color(.sRGB, red: a.0 * 0.55 + b.0 * 0.45, green: a.1 * 0.55 + b.1 * 0.45, blue: a.2 * 0.55 + b.2 * 0.45)
    }
}

/// O tema da janela, para qualquer view ler (`@Environment(\.tema)`).
extension EnvironmentValues {
    @Entry var tema: Tema = .dracula
}

/// As cores de cada estado de sessão (`STATUS_COLOR` e `STATUS_LABEL` do format.ts).
enum EstadoSessao {
    static func rotulo(_ estado: String) -> String {
        ["starting": "iniciando", "running": "rodando", "working": "trabalhando",
         "waiting": "esperando você", "exited": "encerrada"][estado] ?? estado
    }

    static func token(_ estado: String) -> String {
        ["starting": "fnt", "running": "acc", "working": "run", "waiting": "wait", "exited": "fnt"][estado] ?? "fnt"
    }
}
