import Foundation

/// Um artefato do Claude citado na conversa (`lib/artifacts.ts`): o link e, quando dá para saber, o título.
public struct ArtefatoCitado: Sendable, Equatable, Identifiable {
    public var id: String
    public var url: String
    public var titulo: String?

    private static let formas = [
        #"https?://(?:www\.)?claude\.ai/(?:code/)?artifact/([A-Za-z0-9][A-Za-z0-9_-]{5,})"#,
        #"https?://(?:www\.)?claude\.ai/public/artifacts/([A-Za-z0-9][A-Za-z0-9_-]{5,})"#,
        #"https?://(?:www\.)?claude\.site/artifacts/([A-Za-z0-9][A-Za-z0-9_-]{5,})"#,
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    /// Os artefatos de um texto, na ordem, sem repetir. O título sai do link em Markdown (`[título](url)`).
    public static func achar(_ texto: String) -> [ArtefatoCitado] {
        guard texto.contains("claude.") else { return [] }
        let ns = texto as NSString
        let achados = formas.flatMap { $0.matches(in: texto, range: NSRange(location: 0, length: ns.length)) }.sorted { $0.range.location < $1.range.location }
        var vistos = Set<String>()
        return achados.compactMap { m in
            let id = ns.substring(with: m.range(at: 1))
            guard vistos.insert(id).inserted else { return nil }
            return ArtefatoCitado(id: id, url: ns.substring(with: m.range), titulo: tituloAntes(ns, m.range.location))
        }
    }

    private static func tituloAntes(_ texto: NSString, _ inicio: Int) -> String? {
        guard inicio >= 4, texto.substring(with: NSRange(location: inicio - 2, length: 2)) == "](" else { return nil }
        let abre = texto.range(of: "[", options: .backwards, range: NSRange(location: 0, length: inicio - 2))
        guard abre.location != NSNotFound, inicio - 2 - abre.location < 160 else { return nil }
        let t = texto.substring(with: NSRange(location: abre.location + 1, length: inicio - 3 - abre.location)).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t.hasPrefix("http") ? nil : t
    }

    /// Ferramenta que publica artefato (a do Claude Code e a do MCP).
    public static func publica(_ ferramenta: String?) -> Bool {
        guard let f = ferramenta?.lowercased(), f.contains("artifact") else { return false }
        return ["publish", "edit_version", "create_from_type", "copy_file"].contains(where: f.contains) || f == "artifact"
    }

    /// Os artefatos da resposta de uma ferramenta: o título vem no JSON que ela devolve.
    public static func publicados(_ saida: String) -> [ArtefatoCitado] {
        let titulo = saida.firstMatch(of: /"title"\s*:\s*("(?:[^"\\]|\\.)*")/).flatMap { try? JSONDecoder().decode(String.self, from: Data($0.1.utf8)) }
        return achar(saida).map { a in
            var a = a
            a.titulo = a.titulo ?? titulo.flatMap { $0.isEmpty ? nil : $0 }
            return a
        }
    }
}
