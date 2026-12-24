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

    /// As que dá para escolher: as da casa e, das outras, só as instaladas neste Mac.
    static let daInterface = [("Geist (padrão)", "Geist"), ("SF Pro (a do macOS)", ""), ("Inter", "Inter"), ("Helvetica Neue", "Helvetica Neue"), ("Avenir Next", "Avenir Next"), ("IBM Plex Sans", "IBM Plex Sans")]
    static let doTerminal = [("Geist Mono (padrão)", "Geist Mono"), ("Fira Code", "Fira Code"), ("SF Mono", "SF Mono"), ("Menlo", "Menlo"), ("Monaco", "Monaco"), ("JetBrains Mono", "JetBrains Mono"),
                             ("Cascadia Code", "Cascadia Code"), ("Source Code Pro", "Source Code Pro"), ("IBM Plex Mono", "IBM Plex Mono"), ("Hack", "Hack")]

    @MainActor static func instaladas(_ lista: [(String, String)]) -> [(valor: String, rotulo: String)] {
        let familias = Set(NSFontManager.shared.availableFontFamilies)
        return lista.filter { ["", "Geist", "Geist Mono"].contains($0.1) || familias.contains($0.1) }.map { ($0.1, $0.0) }
    }

    /// A mesma letra, para as peças do AppKit (a conversa, o editor, o terminal).
    static func ns(_ tamanho: CGFloat, _ peso: NSFont.Weight = .regular) -> NSFont {
        let t = tamanho * CGFloat(Aparencia.emUso.escala)
        switch Aparencia.emUso.interface {
        case "": return .systemFont(ofSize: t, weight: peso)
        case "Geist": return NSFont(name: peso == .bold ? "Geist-Bold" : peso == .semibold ? "Geist-SemiBold" : peso == .medium ? "Geist-Medium" : "Geist-Regular", size: t) ?? .systemFont(ofSize: t, weight: peso)
        case let familia: return daFamilia(familia, t, peso) ?? .systemFont(ofSize: t, weight: peso)
        }
    }

    /// Sem a escala: o terminal tem o tamanho dele. Quem é da interface multiplica antes (`mono`).
    static func nsMono(_ tamanho: CGFloat, _ peso: NSFont.Weight = .regular) -> NSFont {
        let familia = Aparencia.emUso.mono, forte = peso.rawValue >= NSFont.Weight.medium.rawValue
        if familia == "Geist Mono", let f = NSFont(name: forte ? "GeistMono-Medium" : "GeistMono-Regular", size: tamanho) { return f }
        return daFamilia(familia, tamanho, peso) ?? .monospacedSystemFont(ofSize: tamanho, weight: peso)
    }

    private static func daFamilia(_ familia: String, _ tamanho: CGFloat, _ peso: NSFont.Weight) -> NSFont? {
        // Na escala do NSFontManager, 5 é a normal, 6 a média, 8 a seminegrito e 9 a negrito.
        let n = peso.rawValue >= NSFont.Weight.bold.rawValue ? 9 : peso.rawValue >= NSFont.Weight.semibold.rawValue ? 8 : peso.rawValue >= NSFont.Weight.medium.rawValue ? 6 : 5
        return NSFontManager.shared.font(withFamily: familia, traits: [], weight: n, size: tamanho)
    }
}

/// A letra, o tamanho e a densidade da interface: escolhas deste Mac, em Ajustes → Aparência. O zoom da janela da MÊTIS
/// atual escala a página inteira; aqui, quem cresce é a letra.
struct Aparencia: Codable, Equatable {
    enum Densidade: String, Codable, CaseIterable {
        case compacta, normal, confortavel
        var rotulo: String { self == .confortavel ? "Confortável" : rawValue.capitalized }
    }

    /// A família da interface; vazio: a do macOS.
    var interface = "Geist"
    var mono = "Geist Mono"
    var escala = 1.0
    var densidade = Densidade.normal

    private static let chave = "aparencia.letra"
    static var guardada: Aparencia { Preferencias.casa.data(forKey: chave).flatMap { try? JSONDecoder().decode(Aparencia.self, from: $0) } ?? Aparencia() }

    /// A que as fontes leem. Só muda na thread principal, junto com a do estado do app.
    nonisolated(unsafe) static var emUso = guardada

    func guardar() {
        Aparencia.emUso = self
        Preferencias.casa.set(try? JSONEncoder().encode(self), forKey: Self.chave)
    }

    /// A altura de uma linha de lista, na densidade e na escala em uso.
    static func altura(_ normal: CGFloat) -> CGFloat {
        let folga: CGFloat = switch emUso.densidade { case .compacta: -5; case .normal: 0; case .confortavel: 6 }
        return (normal + folga) * CGFloat(max(1, emUso.escala))
    }

    /// O respiro acima e abaixo de uma linha que cresce com o conteúdo.
    static func respiro(_ normal: CGFloat) -> CGFloat {
        switch emUso.densidade { case .compacta: max(1, normal - 2.5); case .normal: normal; case .confortavel: normal + 3 }
    }
}

extension Font {
    /// A letra da interface (Geist, se o Pedro não escolheu outra).
    static func metis(_ tamanho: CGFloat, _ peso: Font.Weight = .regular) -> Font { Font(Fontes.ns(tamanho, peso.ns)) }

    /// Números, caminhos e versões (Geist Mono).
    static func metisMono(_ tamanho: CGFloat, _ peso: Font.Weight = .regular) -> Font { Font(Fontes.nsMono(tamanho * CGFloat(Aparencia.emUso.escala), peso.ns)) }

    /// Bricolage Grotesque: títulos e a marca.
    static func metisTitulo(_ tamanho: CGFloat, _ peso: Font.Weight = .semibold) -> Font {
        let nome = switch peso {
        case .bold, .heavy, .black: "BricolageGrotesque96ptExtraBold-Bold"
        case .medium: "BricolageGrotesque96ptExtraBold-Medium"
        default: "BricolageGrotesque96ptExtraBold-SemiBold"
        }
        return .custom(nome, fixedSize: tamanho * CGFloat(Aparencia.emUso.escala))
    }
}

private extension Font.Weight {
    var ns: NSFont.Weight {
        switch self {
        case .bold, .heavy, .black: .bold
        case .semibold: .semibold
        case .medium: .medium
        default: .regular
        }
    }
}
