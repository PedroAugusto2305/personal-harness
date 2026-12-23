import Foundation

/// Um bloco do Markdown do agente, pronto para o SwiftUI desenhar. Quem lê o texto é o leitor do
/// próprio Foundation (cmark com GFM: tabelas, listas, riscado), então não há biblioteca de fora nem
/// WebKit; aqui a lista plana de trechos que ele devolve vira uma árvore de blocos.
public indirect enum BlocoMd: Sendable, Equatable {
    case paragrafo(AttributedString)
    case titulo(Int, AttributedString)
    case lista(ordenada: Bool, itens: [ItemDeLista])
    case citacao([BlocoMd])
    case codigo(lingua: String, texto: String)
    case diagrama(String)
    case tabela(cabecalho: [AttributedString], linhas: [[AttributedString]])
    case regua

    public struct ItemDeLista: Sendable, Equatable {
        public var ordem: Int
        /// Item de tarefa (`- [x]`): marcado ou não; nil: item comum.
        public var marcado: Bool?
        public var blocos: [BlocoMd]
    }
}

public enum Markdown {
    public static func blocos(_ texto: String) -> [BlocoMd] {
        var opcoes = AttributedString.MarkdownParsingOptions()
        opcoes.interpretedSyntax = .full
        opcoes.failurePolicy = .returnPartiallyParsedIfPossible
        guard let lido = try? AttributedString(markdown: texto, options: opcoes) else { return [.paragrafo(AttributedString(texto))] }
        let raiz = No(nil, 0)
        for (intencao, faixa) in lido.runs[\.presentationIntent] {
            var no = raiz
            for parte in (intencao?.components ?? []).reversed() {  // de fora para dentro
                if let ultimo = no.filhos.last, ultimo.identidade == parte.identity { no = ultimo } else {
                    let novo = No(parte.kind, parte.identity)
                    no.filhos.append(novo)
                    no = novo
                }
            }
            no.texto.append(lido[faixa])
        }
        return raiz.filhos.flatMap(converter)
    }

    private final class No {
        let tipo: PresentationIntent.Kind?
        let identidade: Int
        var filhos: [No] = []
        var texto = AttributedString()
        init(_ tipo: PresentationIntent.Kind?, _ identidade: Int) {
            self.tipo = tipo
            self.identidade = identidade
        }
    }

    private static func converter(_ no: No) -> [BlocoMd] {
        switch no.tipo {
        case .header(let nivel): return [.titulo(nivel, embelezar(no.texto))]
        case .orderedList: return [.lista(ordenada: true, itens: no.filhos.map(itemDeLista))]
        case .unorderedList: return [.lista(ordenada: false, itens: no.filhos.map(itemDeLista))]
        case .blockQuote: return [.citacao(no.filhos.flatMap(converter))]
        case .thematicBreak: return [.regua]
        case .codeBlock(let dica):
            let lingua = (dica ?? "").split(separator: " ").first.map(String.init) ?? ""
            var texto = String(no.texto.characters)
            if texto.hasSuffix("\n") { texto.removeLast() }
            return [ehDiagrama(lingua, texto) ? .diagrama(texto) : .codigo(lingua: lingua, texto: texto)]
        case .table(let colunas):
            var cabecalho: [AttributedString] = []
            var linhas: [[AttributedString]] = []
            for linha in no.filhos {
                // Célula vazia não vem no texto lido: o lugar dela sai do índice da coluna.
                var celulas = Array(repeating: AttributedString(), count: colunas.count)
                for celula in linha.filhos {
                    if case .tableCell(let coluna) = celula.tipo, coluna < celulas.count { celulas[coluna] = embelezar(celula.texto) }
                }
                if case .tableHeaderRow = linha.tipo { cabecalho = celulas } else { linhas.append(celulas) }
            }
            return [.tabela(cabecalho: cabecalho, linhas: linhas)]
        default:
            if !no.filhos.isEmpty { return no.filhos.flatMap(converter) }
            return no.texto.characters.isEmpty ? [] : [.paragrafo(embelezar(no.texto))]
        }
    }

    private static func itemDeLista(_ no: No) -> BlocoMd.ItemDeLista {
        var ordem = 1
        if case .listItem(let n) = no.tipo { ordem = n }
        var blocos = no.filhos.flatMap(converter)
        // Item solto: o texto fica no próprio nó do item, antes dos filhos (uma sublista).
        if !no.texto.characters.isEmpty { blocos.insert(.paragrafo(embelezar(no.texto)), at: 0) }
        var marcado: Bool?
        if case .paragrafo(var texto)? = blocos.first {
            let cru = String(texto.characters.prefix(4))
            if cru.hasPrefix("[ ] ") || cru.lowercased().hasPrefix("[x] ") {
                marcado = !cru.hasPrefix("[ ]")
                texto.removeSubrange(texto.startIndex..<texto.index(texto.startIndex, offsetByCharacters: 4))
                blocos[0] = .paragrafo(texto)
            }
        }
        return .init(ordem: ordem, marcado: marcado, blocos: blocos)
    }

    /// Tira a marca de bloco (o SwiftUI não precisa dela), troca `<br>` por quebra e liga os endereços
    /// escritos soltos no texto, que o leitor do Foundation deixa como texto comum.
    static func embelezar(_ original: AttributedString) -> AttributedString {
        var texto = AttributedString()
        for trecho in original.runs {
            var pedaco = AttributedString(original[trecho.range])
            pedaco.presentationIntent = nil
            if trecho.inlinePresentationIntent?.contains(.inlineHTML) == true {
                let html = String(pedaco.characters).lowercased()
                if html.hasPrefix("<br") { texto.append(AttributedString("\n")) }
                continue  // as outras marcas soltas de HTML saem; o texto entre elas fica
            }
            let codigo = trecho.inlinePresentationIntent?.contains(.code) == true
            texto.append(trecho.link == nil && !codigo ? ligarEnderecos(pedaco) : pedaco)
        }
        return texto
    }

    private static func ligarEnderecos(_ trecho: AttributedString) -> AttributedString {
        let cru = String(trecho.characters)
        guard cru.contains("://"), let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return trecho }
        var saida = trecho
        for achado in detector.matches(in: cru, range: NSRange(cru.startIndex..., in: cru)) {
            guard let url = achado.url, ["http", "https"].contains(url.scheme ?? ""), let faixa = Range(achado.range, in: cru) else { continue }
            let de = saida.index(saida.startIndex, offsetByCharacters: cru.distance(from: cru.startIndex, to: faixa.lowerBound))
            let ate = saida.index(de, offsetByCharacters: cru.distance(from: faixa.lowerBound, to: faixa.upperBound))
            saida[de..<ate].link = url
        }
        return saida
    }

    private static let linguasDeDiagrama: Set<String> = [
        "mermaid", "mmd", "flowchart", "sequencediagram", "gantt", "classdiagram", "statediagram", "erdiagram",
        "mindmap", "journey", "timeline", "pie", "quadrantchart", "gitgraph",
    ]
    private static let comecosDeDiagrama = [
        "flowchart ", "graph TD", "graph TB", "graph BT", "graph RL", "graph LR", "sequenceDiagram", "classDiagram",
        "stateDiagram", "erDiagram", "gantt", "mindmap", "timeline", "gitGraph", "quadrantChart", "xychart-beta", "block-beta", "sankey-beta",
    ]

    /// Bloco do Mermaid: pela linguagem ou, sem linguagem, pelo começo do texto.
    public static func ehDiagrama(_ lingua: String, _ texto: String) -> Bool {
        if linguasDeDiagrama.contains(lingua.lowercased()) { return true }
        guard lingua.isEmpty else { return false }
        let comeco = texto.drop { $0.isWhitespace }
        return comecosDeDiagrama.contains { comeco.hasPrefix($0) }
    }
}
