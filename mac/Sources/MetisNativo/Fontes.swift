import AppKit
import CoreText
import SwiftUI

/// As fontes da casa (F1): Geist na interface, Geist Mono nos números e caminhos, Bricolage
/// Grotesque nos títulos e na marca, as mesmas da tela React (`@fontsource` em `main.tsx`). Vão no
/// pacote em `Contents/Resources/Fontes` (WOFF2, que o CoreText lê) e são registradas ao abrir;
/// rodando pelo `swift run`, saem de `mac/Recursos/Fontes`. Sem elas, cai na fonte do sistema.
enum Fontes {
    @MainActor static var registradas = false

    @MainActor static func registrar() {
        guard !registradas else { return }
        registradas = true
        let candidatas = [Bundle.main.resourceURL?.appendingPathComponent("Fontes"),
                          URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                              .appendingPathComponent("../../Recursos/Fontes").standardizedFileURL]
        guard let pasta = candidatas.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let arquivos = try? FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil) else { return }
        let fontes = arquivos.filter { ["woff2", "woff", "ttf", "otf"].contains($0.pathExtension) } as CFArray
        CTFontManagerRegisterFontURLs(fontes, .process, true, nil)
    }

    static func nome(_ peso: Font.Weight) -> String {
        switch peso {
        case .bold, .heavy, .black: "Geist-Bold"
        case .semibold: "Geist-SemiBold"
        case .medium: "Geist-Medium"
        default: "Geist-Regular"
        }
    }
}

extension Font {
    /// Geist, a letra da interface.
    static func metis(_ tamanho: CGFloat, _ peso: Font.Weight = .regular) -> Font {
        .custom(Fontes.nome(peso), size: tamanho)
    }

    /// Geist Mono: números, caminhos, versões.
    static func metisMono(_ tamanho: CGFloat, _ peso: Font.Weight = .regular) -> Font {
        .custom(peso == .medium || peso == .semibold || peso == .bold ? "GeistMono-Medium" : "GeistMono-Regular", size: tamanho)
    }

    /// Bricolage Grotesque: títulos e a marca.
    static func metisTitulo(_ tamanho: CGFloat, _ peso: Font.Weight = .semibold) -> Font {
        let nome = switch peso {
        case .bold, .heavy, .black: "BricolageGrotesque96ptExtraBold-Bold"
        case .medium: "BricolageGrotesque96ptExtraBold-Medium"
        default: "BricolageGrotesque96ptExtraBold-SemiBold"
        }
        return .custom(nome, size: tamanho)
    }
}
