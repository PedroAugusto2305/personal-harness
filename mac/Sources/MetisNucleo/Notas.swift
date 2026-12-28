import Foundation

// Etapas 9b e 9c: as notas do vault na tela. O que é do Obsidian (callouts, [[links]], ![[anexos]] e as
// perguntas do agente de estudo) vira pedaços; o Markdown de cada pedaço segue pelo desenho da conversa.

/// Uma nota aberta (`BrainNote`): as propriedades, o corpo sem o frontmatter e quem a cita.
public struct NotaDoBrain: Codable, Sendable, Equatable {
    public var path: String
    public var title: String
    public var tipo: String?
    public var projeto: String?
    public var status: String?
    public var data: String?
    public var resumo: String?
    public var meta: [String: String]
    public var body: String
    public var backlinks: [AchadoDoBrain]

    /// As pastas até ela, sem o arquivo.
    public var pastas: [String] { path.split(separator: "/").dropLast().map(String.init) }
}

/// Uma pergunta que o agente de estudo escreveu na nota (`> [!pergunta]`).
public struct PerguntaDaNota: Sendable, Equatable {
    /// A ordem na nota (0: a primeira).
    public var ordem: Int
    public var titulo: String
    public var pergunta: String
    public var opcoes: [(texto: String, marcada: Bool)]
    public var resposta: String
    public var respondida: Int? { opcoes.firstIndex { $0.marcada } }

    public static func == (a: Self, b: Self) -> Bool {
        a.ordem == b.ordem && a.titulo == b.titulo && a.pergunta == b.pergunta && a.resposta == b.resposta && a.opcoes.map(\.texto) == b.opcoes.map(\.texto) && a.opcoes.map(\.marcada) == b.opcoes.map(\.marcada)
    }
}

public enum PedacoDaNota: Sendable, Equatable {
    case markdown(String)
    /// `> [!tipo] título` com o corpo sem as marcas de citação.
    case callout(tipo: String, titulo: String, corpo: String)
    case pergunta(PerguntaDaNota)
}

public enum Nota {
    // Literais de regex não são `Sendable`; estes nunca mudam.
    nonisolated(unsafe) private static let abertura = /^>\s*\[!([\w-]+)\][+-]?\s*(.*)$/
    nonisolated(unsafe) private static let opcao = /^>\s*-\s*\[( |x|X)\]\s*(.*)$/
    nonisolated(unsafe) private static let respondeu = /^>\s*[Rr]esposta:\s*(.*)$/

    /// O corpo em pedaços, na ordem. O título `# …` do alto sai (a tela já mostra o nome).
    public static func pedacos(_ corpo: String) -> [PedacoDaNota] {
        let linhas = corpo.replacing(/^\s*# [^\n]*\n/, with: "").replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var saida: [PedacoDaNota] = [], solto: [String] = [], cerca = false, perguntas = 0, i = 0
        let fechar = { (s: inout [String], saida: inout [PedacoDaNota]) in
            let texto = s.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !texto.vazio { saida.append(.markdown(texto)) }
            s = []
        }
        while i < linhas.count {
            let linha = linhas[i]
            if linha.trimmingCharacters(in: .whitespaces).hasPrefix("```") { cerca.toggle() }
            guard !cerca, let m = linha.wholeMatch(of: abertura) else { solto.append(linha); i += 1; continue }
            fechar(&solto, &saida)
            var dentro: [String] = []
            i += 1
            while i < linhas.count, linhas[i].hasPrefix(">") { dentro.append(linhas[i]); i += 1 }
            let tipo = m.1.lowercased(), titulo = m.2.trimmingCharacters(in: .whitespaces)
            if tipo == "pergunta" {
                saida.append(.pergunta(ler(dentro, ordem: perguntas, titulo: titulo)))
                perguntas += 1
            } else {
                saida.append(.callout(tipo: tipo, titulo: titulo, corpo: dentro.map { String($0.dropFirst($0.hasPrefix("> ") ? 2 : 1)) }.joined(separator: "\n").trimmingCharacters(in: .newlines)))
            }
        }
        fechar(&solto, &saida)
        return saida
    }

    private static func ler(_ linhas: [String], ordem: Int, titulo: String) -> PerguntaDaNota {
        var p = PerguntaDaNota(ordem: ordem, titulo: titulo.nadaSeVazio ?? "Pergunta", pergunta: "", opcoes: [], resposta: "")
        for linha in linhas {
            if let m = linha.wholeMatch(of: opcao) { p.opcoes.append((m.2.trimmingCharacters(in: .whitespaces), m.1.lowercased() == "x")) } else if let m = linha.wholeMatch(of: respondeu) { p.resposta = m.1.trimmingCharacters(in: .whitespaces) } else {
                p.pergunta = "\(p.pergunta) \(linha.drop { $0 == ">" || $0 == " " })".trimmingCharacters(in: .whitespaces)
            }
        }
        return p
    }

    /// Marca a alternativa da n-ésima pergunta e guarda a confiança e o raciocínio embaixo dela.
    public static func marcar(_ texto: String, pergunta ordem: Int, opcao escolhida: String, resumo: String) -> String {
        var linhas = texto.components(separatedBy: "\n"), vista = -1, cerca = false
        for i in linhas.indices {
            // O exemplo dentro de um bloco de código não é pergunta.
            if linhas[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { cerca.toggle() }
            if cerca { continue }
            guard let m = linhas[i].wholeMatch(of: abertura), m.1.lowercased() == "pergunta" else { continue }
            vista += 1
            guard vista == ordem else { continue }
            var fim = i
            while fim + 1 < linhas.count, linhas[fim + 1].hasPrefix(">") {
                fim += 1
                if let o = linhas[fim].wholeMatch(of: opcao), o.2.trimmingCharacters(in: .whitespaces) == escolhida { linhas[fim] = linhas[fim].replacing(/\[( |x|X)\]/, with: "[x]", maxReplacements: 1) }
            }
            linhas.insert("> Resposta: " + resumo.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces), at: fim + 1)
            return linhas.joined(separator: "\n")
        }
        return texto
    }

    /// O Markdown do Obsidian no do resto do mundo: `[[links]]` viram `metis-nota:` e `![[anexos]]`, o nome do
    /// anexo. Dentro de bloco de código o texto fica como está.
    public static func preparar(_ markdown: String) -> String {
        markdown.components(separatedBy: "```").enumerated().map { i, parte in
            guard i % 2 == 0 else { return parte }
            return parte.replacing(/(!?)\[\[([^\]|#^]+)([#^][^\]|]*)?(?:\|([^\]]*))?\]\]/) { m in
                let titulo = m.2.trimmingCharacters(in: .whitespaces), rotulo = m.4.map(String.init)?.nadaSeVazio ?? titulo + (m.3.map(String.init) ?? "")
                return m.1.isEmpty ? "[\(rotulo)](\(Nota.endereco(titulo)))" : "`\(rotulo)`"
            }
        }.joined(separator: "```")
    }

    public static func endereco(_ titulo: String) -> String { "metis-nota:" + (titulo.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") }

    /// As etiquetas de uma propriedade (`[a, b]`, `a b` ou `#a`).
    public static func etiquetas(_ valor: String) -> [String] {
        valor.split { "[], \t\n\"'".contains($0) }.map { $0.hasPrefix("#") ? String($0.dropFirst()) : String($0) }.filter { !$0.isEmpty }
    }

    /// `[[Nota]]` ou `"[[Nota|x]]"` numa propriedade: o título da nota.
    public static func alvo(_ valor: String) -> String? {
        valor.firstMatch(of: /\[\[([^\]|#]+)/).map { $0.1.trimmingCharacters(in: .whitespaces) }
    }

    /// O trecho da busca em partes; as achadas vêm marcadas.
    public static func trecho(_ snippet: String) -> [(texto: String, achou: Bool)] {
        let limpo = snippet.replacing(/\s+/, with: " ").replacing(/\[![\w-]+\][+-]?/, with: "").replacing(/(^|\s)(#{1,6}|>)(?=\s)/, with: { String($0.1) }).replacing(/\s{2,}/, with: " ").trimmingCharacters(in: .whitespaces)
        var saida: [(String, Bool)] = []
        for (i, parte) in limpo.components(separatedBy: "\u{02}").enumerated() {
            guard i > 0, let fim = parte.firstIndex(of: "\u{03}") else { if !parte.isEmpty { saida.append((parte, false)) }; continue }
            saida.append((String(parte[..<fim]), true))
            let resto = String(parte[parte.index(after: fim)...])
            if !resto.isEmpty { saida.append((resto, false)) }
        }
        return saida
    }

    public static let tipos: [(id: String, rotulo: String, plural: String)] = [
        ("decisao", "Decisão", "Decisões"), ("incidente", "Incidente", "Incidentes"), ("aprendizado", "Aprendizado", "Aprendizados"), ("entrega", "Entrega", "Entregas"),
        ("projeto", "Projeto", "Projetos"), ("permanente", "Permanente", "Permanentes"), ("literatura", "Literatura", "Literatura"), ("moc", "Mapa", "Mapas"), ("daily", "Diário", "Diários"),
    ]
    public static func rotulo(_ tipo: String?) -> String? { tipos.first { $0.id == tipo }?.rotulo }
}

/// Uma pasta ou nota da árvore do vault (`GET /brain/arvore`).
public struct NoDoVault: Codable, Sendable, Equatable, Identifiable {
    public var nome: String
    public var caminho: String
    /// Nil: é uma nota.
    public var filhos: [NoDoVault]?
    public var id: String { caminho }
    public var pasta: Bool { filhos != nil }

    /// Só o que casa com a busca (pasta com filho que casa fica).
    public static func filtrar(_ nos: [NoDoVault], _ busca: String) -> [NoDoVault] {
        let alvo = Kanban.dobrar(busca).trimmingCharacters(in: .whitespaces)
        guard !alvo.isEmpty else { return nos }
        return nos.compactMap { no in
            guard let filhos = no.filhos else { return Kanban.dobrar(no.nome).contains(alvo) ? no : nil }
            let dentro = filtrar(filhos, busca)
            guard !dentro.isEmpty else { return nil }
            var copia = no
            copia.filhos = dentro
            return copia
        }
    }
}

public struct TextoDaNota: Codable, Sendable, Equatable {
    public var path: String
    public var texto: String
    public var utf8: Bool?
    public var hash: String
}

extension Nucleo {
    public func nota(caminho: String) async throws -> NotaDoBrain { try await get("/brain/note?path=\(Nucleo.codificar(caminho))") }
    public func nota(titulo: String) async throws -> NotaDoBrain { try await get("/brain/note?title=\(Nucleo.codificar(titulo))") }
    public func textoDaNota(_ caminho: String) async throws -> TextoDaNota { try await get("/brain/note/texto?path=\(Nucleo.codificar(caminho))") }
    /// Só grava se a nota ainda for a que foi aberta; se o Obsidian gravou depois, o núcleo recusa (409). Devolve o hash novo.
    @discardableResult
    public func gravarNota(_ caminho: String, texto: String, hash: String) async throws -> String {
        struct R: Decodable { var hash: String }
        return try await enviar("PUT", "/brain/note/texto", json: ["path": caminho, "texto": texto, "hash": hash], como: R.self).hash
    }
    public func arvoreDoVault() async throws -> [NoDoVault] { try await get("/brain/arvore") }
    public func abrirNoObsidian(_ caminho: String) async throws { try await enviar("POST", "/brain/obsidian", json: ["path": caminho]) }
}
