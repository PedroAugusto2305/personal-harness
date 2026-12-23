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

/// A cópia que o núcleo guarda de um artefato publicado (ou lido inteiro) por um agente (`StoredArtifact`).
public struct CopiaDeArtefato: Codable, Sendable, Equatable, Identifiable {
    /// O id do link ou, sem link, o slug.
    public var id: String
    public var slug: String
    public var url: String
    public var titulo: String
    /// A chave pública dos arquivos: a página não recebe o token do núcleo.
    public var chave: String
    /// O que o agente publicou do disco e já não estava lá quando a MÊTIS leu.
    public var faltando: [String]
    /// Uma edição não casou com a cópia: a do claude.ai está mais nova.
    public var desatualizado: Bool
    public var cwd: String
    public var versao: String
    public var atualizado: String
    public var entrada: String
    public var pronto: Bool
    /// O transcript da conversa que publicou por último.
    public var transcript: String?

    public var nome: String { titulo.trimmingCharacters(in: .whitespaces).isEmpty ? "Artefato sem título" : titulo.trimmingCharacters(in: .whitespaces) }
    /// A pasta em que o agente publicou, só o nome.
    public var lugar: String { cwd.split(separator: "/").last.map(String.init) ?? "" }
    public var incompleto: Bool { !pronto || desatualizado || !faltando.isEmpty }
    /// Muda a cada versão: a página recarrega.
    public var edicao: String { "\(chave):\(versao):\(atualizado)" }

    /// O aviso em cima da página.
    public var aviso: String? {
        if desatualizado { return "Esta cópia pode estar atrás da versão do claude.ai: uma edição do agente não casou com ela." }
        if faltando.isEmpty { return nil }
        return "\(faltando.count == 1 ? "Faltou um arquivo" : "Faltaram \(faltando.count) arquivos") que o agente publicou do disco (\(faltando.joined(separator: ", ")))."
    }

    /// "hoje, 10:42", "ontem, 18:05" ou "08/12, 16:04".
    public func quando(agora: Date = Date()) -> String {
        guard let data = Self.data(atualizado) else { return "" }
        return "\(Kanban.diaCurto(Kanban.dia(data), agora: agora)), \(Texto.hora(data))"
    }

    /// O carimbo do núcleo vem com ou sem fração de segundo e fuso.
    static func data(_ iso: String) -> Date? {
        for opcoes: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            let f = ISO8601DateFormatter()
            f.formatOptions = opcoes
            if let d = f.date(from: iso) { return d }
        }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return local.date(from: String(iso.prefix(19)))
    }

    /// A cópia de um link do claude.ai (ou de um id).
    public static func achar(_ copias: [CopiaDeArtefato], _ link: String) -> CopiaDeArtefato? {
        let id = ArtefatoCitado.achar(link).first?.id ?? link
        return copias.first { $0.id == id || (!$0.slug.isEmpty && $0.slug == id) }
    }

    public static func filtrar(_ copias: [CopiaDeArtefato], busca: String) -> [CopiaDeArtefato] {
        let q = Kanban.dobrar(busca.trimmingCharacters(in: .whitespaces))
        return q.isEmpty ? copias : copias.filter { Kanban.dobrar("\($0.nome) \($0.lugar) \($0.url)").contains(q) }
    }
}

extension Nucleo {
    /// `procurar`: relê as conversas antes de responder.
    public func artefatos(procurar: Bool = false) async throws -> [CopiaDeArtefato] {
        struct R: Decodable { var itens: [CopiaDeArtefato] }
        return try await get("/artefatos" + (procurar ? "?atualizar=true" : ""), como: R.self).itens
    }
    public func esquecerArtefato(_ id: String) async throws { try await enviar("DELETE", "/artefatos/\(Nucleo.codificar(id))") }
    /// A página, pela chave e sem o token.
    public func pagina(do a: CopiaDeArtefato) -> URL? {
        URL(string: "\(runtime.url)/artefatos/ver/\(Nucleo.codificar(a.chave))/\(a.entrada.split(separator: "/").map { Nucleo.codificar(String($0)) }.joined(separator: "/"))")
    }
}
