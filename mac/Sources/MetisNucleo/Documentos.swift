import Foundation

/// Uma aba que não é terminal (etapa 7c, `lib/docs.ts`): o diff de um arquivo, um arquivo, um conflito ou um
/// artefato. Mora na divisão da worktree ao lado dos terminais, pelo `id`.
public struct Documento: Codable, Sendable, Equatable, Identifiable {
    /// `nota`: do vault, aberta e gravada pela rota do Brain (o índice acompanha na hora).
    public enum Tipo: String, Codable, Sendable { case diff, arquivo, conflito, artefato, nota }
    public var tipo: Tipo
    /// A worktree (ou a pasta) do arquivo.
    public var raiz: String
    /// O caminho dentro da raiz; no artefato, o link.
    public var caminho: String
    /// O git não segue o arquivo.
    public var solto = false
    public var modo: ModoDoDiff?
    public var ref: String?

    public init(_ tipo: Tipo, raiz: String, caminho: String, solto: Bool = false, modo: ModoDoDiff? = nil, ref: String? = nil) {
        self.tipo = tipo
        self.raiz = raiz
        self.caminho = caminho
        self.solto = solto
        self.modo = modo
        self.ref = ref
    }

    public static let prefixo = "doc:"
    /// Comparar com uma ref é outra aba: dá para ter o diff normal e o contra o main lado a lado.
    public var id: String { "\(Self.prefixo)\(tipo.rawValue):\(raiz):\(caminho)" + (modo == .ref ? "@\(ref ?? "")" : "") }
    public var nome: String { caminho.split(separator: "/").last.map(String.init) ?? caminho }
    public var completo: String { raiz.hasSuffix("/") ? raiz + caminho : "\(raiz)/\(caminho)" }
    public var titulo: String {
        switch tipo {
        case .diff: "Δ \(nome)" + (modo == .ref ? " · \(ref ?? "")" : "")
        case .conflito: "Conflito · \(nome)"
        case .arquivo: nome
        case .artefato: "Artefato"
        case .nota: nome.hasSuffix(".md") ? String(nome.dropLast(3)) : nome
        }
    }

    /// Um arquivo pelo caminho inteiro: na worktree que o contém ou, fora dela, na própria pasta.
    public static func arquivo(_ completo: String, worktree: String?) -> Documento {
        let raiz = (worktree ?? "").hasSuffix("/") ? String(worktree!.dropLast()) : worktree ?? ""
        if !raiz.isEmpty, completo.hasPrefix(raiz + "/") { return Documento(.arquivo, raiz: raiz, caminho: String(completo.dropFirst(raiz.count + 1))) }
        let partes = completo as NSString
        return Documento(.arquivo, raiz: partes.deletingLastPathComponent, caminho: partes.lastPathComponent)
    }
}

/// Como mostrar um arquivo, pela extensão.
public enum TipoDeArquivo: Sendable, Equatable {
    case imagem, pdf, markdown, midia, html, tabela, texto

    public static func de(_ caminho: String) -> TipoDeArquivo {
        switch (caminho as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "bmp", "avif", "heic": .imagem
        case "pdf": .pdf
        case "md", "markdown", "mdx": .markdown
        case "mp3", "wav", "m4a", "aac", "ogg", "flac", "mp4", "mov", "webm", "m4v": .midia
        case "html", "htm": .html
        case "csv", "tsv": .tabela
        default: .texto
        }
    }
    /// Tem prévia além do texto.
    public var temPrevia: Bool { self == .markdown || self == .tabela || self == .html }
    public var temTexto: Bool { temPrevia || self == .texto }
}

public struct TextoDeArquivo: Codable, Sendable, Equatable {
    public var path: String
    public var size: Int
    public var binary: Bool
    public var truncated: Bool
    public var text: String
    /// sha256 do arquivo inteiro: o editor só grava se ninguém mudou desde que abriu.
    public var hash: String?
    public var utf8: Bool?

    public init(path: String, size: Int, binary: Bool, truncated: Bool, text: String, hash: String?, utf8: Bool?) {
        (self.path, self.size, self.binary, self.truncated, self.text, self.hash, self.utf8) = (path, size, binary, truncated, text, hash, utf8)
    }

    /// Por que não dá para editar (nil: dá).
    public var travado: String? {
        if binary { return "arquivo binário" }
        if truncated { return "maior que 2 MB: só leitura" }
        return utf8 == false ? "não está em UTF-8: só leitura (gravar estragaria os acentos)" : nil
    }
}

/// A árvore de pastas do explorador.
public struct NoDeArquivo: Sendable, Equatable, Identifiable {
    public var nome: String
    public var caminho: String
    /// nil: é arquivo.
    public var filhos: [NoDeArquivo]?
    public var id: String { caminho }

    public static func arvore(_ caminhos: [String]) -> [NoDeArquivo] {
        final class Pasta { var pastas: [String: Pasta] = [:]; var arquivos: [String] = [] }
        let raiz = Pasta()
        for c in caminhos {
            let partes = c.split(separator: "/").map(String.init)
            guard let nome = partes.last else { continue }
            var aqui = raiz
            for p in partes.dropLast() {
                if aqui.pastas[p] == nil { aqui.pastas[p] = Pasta() }
                aqui = aqui.pastas[p]!
            }
            aqui.arquivos.append(nome)
        }
        func montar(_ p: Pasta, _ prefixo: String) -> [NoDeArquivo] {
            let ordem: (String, String) -> Bool = { $0.localizedStandardCompare($1) == .orderedAscending }
            return p.pastas.keys.sorted(by: ordem).map { NoDeArquivo(nome: $0, caminho: prefixo + $0, filhos: montar(p.pastas[$0]!, prefixo + $0 + "/")) }
                + p.arquivos.sorted(by: ordem).map { NoDeArquivo(nome: $0, caminho: prefixo + $0) }
        }
        return montar(raiz, "")
    }

    /// As linhas à vista, com a profundidade, com só estas pastas abertas.
    public static func aVista(_ nos: [NoDeArquivo], abertas: Set<String>, nivel: Int = 0) -> [(no: NoDeArquivo, nivel: Int)] {
        nos.flatMap { no in [(no, nivel)] + (no.filhos.map { abertas.contains(no.caminho) ? aVista($0, abertas: abertas, nivel: nivel + 1) : [] } ?? []) }
    }

    /// Todas as palavras no caminho, sem acento nem maiúscula; o nome do arquivo que começa com a busca vem antes.
    public static func filtrar(_ caminhos: [String], _ busca: String, maximo: Int = 300) -> [String] {
        let palavras = Kanban.dobrar(busca).lowercased().split(separator: " ").map(String.init)
        guard let primeira = palavras.first else { return [] }
        let achados = caminhos.filter { c in let d = Kanban.dobrar(c).lowercased(); return palavras.allSatisfy(d.contains) }
        let (antes, depois) = achados.reduce(into: ([String](), [String]())) { r, c in
            if Kanban.dobrar((c as NSString).lastPathComponent).lowercased().hasPrefix(primeira) { r.0.append(c) } else { r.1.append(c) }
        }
        return Array((antes + depois).prefix(maximo))
    }
}

/// CSV e TSV em linhas, com aspas (até 2.000 linhas).
public enum Tabela {
    public static func ler(_ texto: String, tsv: Bool, maximo: Int = 2000) -> [[String]] {
        let primeira = texto.prefix { !$0.isNewline }
        let separador: Character = tsv ? "\t" : primeira.contains(";") ? ";" : ","
        var linhas: [[String]] = [], linha: [String] = [], campo = "", aspas = false
        func fechar() {
            linha.append(campo)
            campo = ""
            if linha != [""] { linhas.append(linha) }
            linha = []
        }
        var i = texto.startIndex
        while i < texto.endIndex, linhas.count < maximo {
            let c = texto[i]
            let proximo = texto.index(after: i)
            if aspas {
                if c == "\"" {
                    if proximo < texto.endIndex, texto[proximo] == "\"" { campo.append(c); i = texto.index(after: proximo); continue }
                    aspas = false
                } else { campo.append(c) }
            } else if c == "\"", campo.isEmpty { aspas = true }
            else if c == separador { linha.append(campo); campo = "" }
            else if c.isNewline { fechar() }
            else { campo.append(c) }
            i = proximo
        }
        if linhas.count < maximo, !campo.isEmpty || !linha.isEmpty { fechar() }
        return linhas
    }
}

extension Nucleo {
    public func arquivos(_ raiz: String) async throws -> [String] {
        struct R: Decodable { var files: [String] }
        return try await get("/fs/files?root=\(Nucleo.codificar(raiz))", como: R.self).files
    }
    public func texto(_ raiz: String, _ caminho: String) async throws -> TextoDeArquivo { try await get("/fs/text?root=\(Nucleo.codificar(raiz))&path=\(Nucleo.codificar(caminho))") }
    /// Grava só se o arquivo ainda for o do `hash` (409: mudou no disco). Devolve o hash novo.
    public func gravar(_ raiz: String, _ caminho: String, _ texto: String, hash: String) async throws -> String {
        struct R: Decodable { var hash: String }
        return try await enviar("PUT", "/fs/text", json: ["root": raiz, "path": caminho, "text": texto, "hash": hash], como: R.self).hash
    }
    public func cru(_ raiz: String, _ caminho: String) -> URL? { endereco("/fs/raw", query: ["root": raiz, "path": caminho]) }
}
