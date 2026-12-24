import Foundation

/// As regras do editor de arquivo que não dependem da tela: o recuo do arquivo e as quebras de linha.
public enum Recuo {
    /// O recuo que o arquivo já usa: tabulação ou 2, 4, 8 espaços (o menor passo que aparece). Sem pista, 4.
    public static func de(_ texto: String) -> String {
        var comTab = 0, menor = Int.max, comEspaco = 0
        for linha in texto.utf8.split(separator: 10).prefix(2000) {
            if linha.first == 9 { comTab += 1; continue }
            let n = linha.prefix { $0 == 32 }.count
            // Um espaço só é continuação de comentário (" * …"), não recuo.
            if n >= 2, n < linha.count { comEspaco += 1; menor = min(menor, n) }
        }
        if comTab > comEspaco { return "\t" }
        return String(repeating: " ", count: [2, 4, 8].contains(menor) ? menor : 4)
    }

    /// O que entra no Enter: o recuo da linha até o cursor, com um passo a mais depois de abrir um bloco.
    public static func novaLinha(depoisDe antes: String, passo: String) -> String {
        let branco = antes.prefix { $0 == " " || $0 == "\t" }
        let abre = antes.reversed().first { !$0.isWhitespace }.map { "{([:".contains($0) } ?? false
        return "\n" + branco + (abre ? passo : "")
    }

    /// As linhas um passo para dentro (Tab) ou para fora (⇧Tab). As vazias ficam como estão.
    public static func mover(_ linhas: String, paraDentro: Bool, passo: String) -> String {
        linhas.components(separatedBy: "\n").map { linha in
            if paraDentro { return linha.isEmpty ? linha : passo + linha }
            if linha.hasPrefix(passo) { return String(linha.dropFirst(passo.count)) }
            return linha.hasPrefix("\t") ? String(linha.dropFirst()) : String(linha.drop { $0 == " " })
        }
        .joined(separator: "\n")
    }
}

/// Um arquivo todo em CRLF é editado com "\n" e volta a CRLF ao gravar; o misto fica como está.
public struct QuebraDeLinha: Sendable, Equatable {
    public let texto: String
    public let crlf: Bool

    public init(lendo cru: String) {
        let sem = cru.replacingOccurrences(of: "\r\n", with: "\n")
        let tirados = cru.utf8.count - sem.utf8.count
        crlf = tirados > 0 && tirados == cru.utf8.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
        texto = crlf ? sem : cru
    }

    public func gravar(_ editado: String) -> String { crlf ? editado.replacingOccurrences(of: "\n", with: "\r\n") : editado }
}
