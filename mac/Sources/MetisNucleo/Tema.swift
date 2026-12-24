import Foundation

/// Os tokens de cor da MÊTIS (as variáveis `--bar`, `--bg`, `--acc`… do `app/src/styles.css`)
/// em forma de dado, para o SwiftUI ler. Os três temas da casa estão aqui; os feitos por prompt
/// ou importados vêm de `~/.harness/temas/<id>.json` e entram por cima do de base, cor por cor,
/// como o `applyTheme` da tela React.
public struct Tema: Sendable, Equatable {
    public var id: String
    public var nome: String
    public var claro: Bool
    /// Chave do token (sem os dois traços) → cor em `#rrggbb`.
    public var cores: [String: String]
    /// Sobe quando a letra ou a densidade mudam: as telas leem o tema, então se redesenham junto.
    public var variante = 0

    public static let chaves = ["bar", "side", "bg", "elev", "line", "line2", "term", "tx", "mut", "fnt",
                                "acc", "acct", "onacc", "run", "wait", "warn", "err", "sel", "ok"]

    public subscript(_ chave: String) -> String { cores[chave] ?? Tema.dracula.cores[chave] ?? "#ff00ff" }

    public static let dracula = Tema(id: "dracula", nome: "Drácula azul", claro: false, cores: [
        "bar": "#191a21", "side": "#21222c", "bg": "#282a36", "elev": "#343746", "line": "#3b3e4f",
        "line2": "#44475a", "term": "#1e1f29", "tx": "#f8f8f2", "mut": "#a9aec9", "fnt": "#8f95b2",
        "acc": "#82a0ff", "acct": "#a9bcff", "onacc": "#191a21", "run": "#8be9fd", "wait": "#bd93f9",
        "warn": "#ff79c6", "err": "#ff5555", "sel": "#44475a", "ok": "#7ee2a8",
    ])

    public static let grafite = Tema(id: "grafite", nome: "Grafite", claro: false, cores: [
        "bar": "#18181a", "side": "#202023", "bg": "#1c1c1f", "elev": "#2a2a2f", "line": "#323238",
        "line2": "#3d3d44", "term": "#222428", "tx": "#e8e8ec", "mut": "#a6a6b0", "fnt": "#94949e",
        "acc": "#6ea8fe", "acct": "#9ec5fe", "onacc": "#101012", "run": "#79c0ff", "wait": "#d2a8ff",
        "warn": "#ffa198", "err": "#ff7b72", "sel": "#34343b", "ok": "#7ee2a8",
    ])

    public static let claroPadrao = Tema(id: "claro", nome: "Claro", claro: true, cores: [
        "bar": "#e8e9ef", "side": "#f1f2f6", "bg": "#ffffff", "elev": "#f3f4f8", "line": "#dfe1e8",
        "line2": "#c9ccd8", "term": "#f6f7fb", "tx": "#1f2330", "mut": "#4f5568", "fnt": "#5e6478",
        "acc": "#3b63d6", "acct": "#2f53c0", "onacc": "#ffffff", "run": "#0b7ea8", "wait": "#7c4dcc",
        "warn": "#c2307a", "err": "#d03030", "sel": "#e3e6f0", "ok": "#1f8a55",
    ])

    public static let daCasa = [dracula, grafite, claroPadrao]

    /// As 16 cores ANSI do terminal (as mesmas `ANSI_DARK` e `ANSI_LIGHT` do `TerminalView.tsx`).
    public var ansi: [String] { claro ? Tema.ansiClaro : Tema.ansiEscuro }

    static let ansiEscuro = ["#21222c", "#ff5555", "#50fa7b", "#f1fa8c", "#82a0ff", "#ff79c6", "#8be9fd", "#f8f8f2",
                             "#6272a4", "#ff6e6e", "#69ff94", "#ffffa5", "#a9bcff", "#ff92df", "#a4ffff", "#ffffff"]
    static let ansiClaro = ["#1f2330", "#c62828", "#2e7d32", "#8a6d00", "#2f53c0", "#a12a7a", "#0b7ea8", "#5e6478",
                            "#4f5568", "#d32f2f", "#388e3c", "#9a7b00", "#3b63d6", "#b33a8a", "#0e8fbf", "#1f2330"]

    /// Um tema do núcleo (`~/.harness/temas/<id>.json`, o mesmo formato do `/temas-app`).
    public static func doNucleo(_ dados: Data) throws -> Tema {
        struct Arquivo: Decodable {
            var id: String
            var nome: String
            var base: String
            var cores: [String: String?]
        }
        let arquivo = try JSONDecoder().decode(Arquivo.self, from: dados)
        let claro = arquivo.base == "claro"
        var tema = claro ? claroPadrao : dracula
        tema.id = arquivo.id
        tema.nome = arquivo.nome
        for (chave, valor) in arquivo.cores {
            if let valor, Tema.rgb(valor) != nil { tema.cores[chave] = valor }
        }
        return tema
    }

    /// Escolhe pelo nome: `dracula`, `grafite`, `claro` ou o id de um tema do núcleo.
    public static func escolher(_ id: String?, pasta: URL = Runtime.pasta()) -> Tema {
        guard let id, !id.isEmpty else { return dracula }
        if let daCasa = daCasa.first(where: { $0.id == id }) { return daCasa }
        let arquivo = pasta.appendingPathComponent("temas/\(id).json")
        if let dados = try? Data(contentsOf: arquivo), let tema = try? doNucleo(dados) { return tema }
        return dracula
    }

    /// `#rrggbb` → (r, g, b) de 0 a 1.
    public static func rgb(_ hex: String) -> (Double, Double, Double)? {
        var texto = hex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let n = UInt32(texto, radix: 16) else { return nil }
        return (Double((n >> 16) & 255) / 255, Double((n >> 8) & 255) / 255, Double(n & 255) / 255)
    }
}

/// Os mesmos formatadores do `app/src/lib/format.ts`, para os números saírem iguais nos dois apps.
public enum Formato {
    public static func megabytes(_ mb: Double) -> String {
        mb >= 1024 ? "\(umaCasa(mb / 1024)) GB" : "\(Int(mb.rounded())) MB"
    }

    public static func cpu(_ valor: Double) -> String {
        "\(Int(valor.rounded()))%"
    }

    /// `trim` do format.ts: uma casa, sem ",0", vírgula decimal.
    public static func umaCasa(_ valor: Double) -> String {
        var texto = String(format: "%.1f", valor)
        if texto.hasSuffix(".0") { texto.removeLast(2) }
        return texto.replacingOccurrences(of: ".", with: ",")
    }

    /// `ago` do format.ts: "agora", "há 5 min", "há 3 h", "ontem", "há 4 dias", "12/11" (segundos desde 1970).
    public static func ha(_ segundos: Double, agora: Date = Date()) -> String {
        let minutos = Int((agora.timeIntervalSince1970 - segundos) / 60)
        if minutos < 1 { return "agora" }
        if minutos < 60 { return "há \(minutos) min" }
        let horas = minutos / 60
        if horas < 24 { return "há \(horas) h" }
        let dias = horas / 24
        if dias == 1 { return "ontem" }
        if dias < 7 { return "há \(dias) dias" }
        let data = Date(timeIntervalSince1970: segundos)
        let cal = Calendar.current
        let dm = String(format: "%02d/%02d", cal.component(.day, from: data), cal.component(.month, from: data))
        return cal.component(.year, from: data) == cal.component(.year, from: agora) ? dm : "\(dm)/\(cal.component(.year, from: data))"
    }

    /// "4 d 6 h", "2 h 10 min", "35 min", "agora" (o `resetIn` do format.ts).
    public static func falta(ate instante: Double, agora: Date = Date()) -> String {
        let minutos = Int(((instante - agora.timeIntervalSince1970) / 60).rounded(.up))
        if minutos <= 0 { return "agora" }
        if minutos < 60 { return "\(minutos) min" }
        let horas = minutos / 60
        let (inteiro, u1, resto, u2) = horas >= 48 ? (horas / 24, "d", horas % 24, "h") : (horas, "h", minutos % 60, "min")
        return resto == 0 ? "\(inteiro) \(u1)" : "\(inteiro) \(u1) \(resto) \(u2)"
    }

    public static func caminhoCurto(_ caminho: String) -> String {
        let casa = FileManager.default.homeDirectoryForCurrentUser.path
        return caminho.hasPrefix(casa) ? "~" + caminho.dropFirst(casa.count) : caminho
    }
}
