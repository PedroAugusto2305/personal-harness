import Foundation

/// As cores do código na conversa, em Swift puro: um leitor só, por família de linguagem (comentário,
/// texto, número, palavra da linguagem, tipo, função). Não é um analisador: serve para ler um trecho.
public enum RealceDeCodigo {
    public enum Tipo: Sendable, Equatable { case normal, comentario, texto, numero, palavra, tipo, funcao, marca }

    public struct Pedaco: Sendable, Equatable {
        public var tipo: Tipo
        public var texto: String
        public init(_ tipo: Tipo, _ texto: String) {
            self.tipo = tipo
            self.texto = texto
        }
    }

    /// Acima disso o código sai sem cor.
    public static let maximo = 40_000

    struct Lingua {
        var palavras: Set<String>
        var linha: [String] = ["//"]
        var bloco: (String, String)? = ("/*", "*/")
        var aspas: Set<Character> = ["\"", "'"]
        var semCaixa = false
        /// `"""` do Python e do Swift.
        var triplas = false
    }

    static func lingua(_ nome: String) -> Lingua? {
        func p(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
        switch nome.lowercased() {
        case "swift":
            return Lingua(palavras: p("actor any as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough false fileprivate final for func get guard if import in init inout internal is isolated lazy let mutating nil nonisolated open operator override private protocol public repeat rethrows return self Self set some static struct subscript super switch throw throws true try typealias unowned var weak where while"), triplas: true)
        case "ts", "tsx", "js", "jsx", "mjs", "cjs", "typescript", "javascript", "vue":
            return Lingua(palavras: p("abstract any as async await boolean break case catch class const continue default delete do else enum export extends false finally for from function get if implements import in instanceof interface keyof let new null number of private protected public readonly return set static string super switch this throw true try type typeof undefined unknown var void while yield"), aspas: ["\"", "'", "`"])
        case "py", "python":
            return Lingua(palavras: p("and as assert async await break case class continue def del elif else except False finally for from global if import in is lambda match None nonlocal not or pass raise return self True try while with yield"), linha: ["#"], bloco: nil, triplas: true)
        case "sh", "bash", "zsh", "shell", "console", "fish":
            return Lingua(palavras: p("alias break case cd continue do done echo elif else esac eval exec exit export fi for function if in local read return set shift source then trap unset until while"), linha: ["#"], bloco: nil)
        case "rs", "rust":
            return Lingua(palavras: p("as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while"), aspas: ["\""])
        case "go":
            return Lingua(palavras: p("break case chan const continue default defer else fallthrough false for func go goto if import interface map nil package range return select struct switch true type var"), aspas: ["\"", "'", "`"])
        case "java", "kt", "kotlin", "cs", "csharp", "c", "h", "cpp", "c++", "hpp", "dart", "php", "scala":
            return Lingua(palavras: p("abstract auto bool boolean break case catch char class const constexpr continue default delete do double else enum extends extern false final finally float for foreach fun function if implements import in include inline int interface internal long namespace new null nullptr object override package private protected public return short signed sizeof static string struct super switch template this throw throws true try typedef typename union unsigned using val var virtual void volatile when while"))
        case "rb", "ruby":
            return Lingua(palavras: p("alias and begin break case class def do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield"), linha: ["#"], bloco: nil)
        case "sql":
            return Lingua(palavras: p("add all alter and as asc begin between by case check column commit constraint create cross default delete desc distinct drop else end exists false foreign from full function group having if in index inner insert into is join key left like limit not null on or order outer policy primary references replace returning right rollback select set table then true union unique update using values view when where with"), linha: ["--"], semCaixa: true)
        case "yaml", "yml", "toml", "ini", "conf", "dockerfile", "make", "makefile", "env":
            return Lingua(palavras: p("true false null yes no on off FROM RUN CMD COPY ADD ENV ARG WORKDIR EXPOSE ENTRYPOINT USER VOLUME"), linha: ["#"], bloco: nil)
        case "json", "jsonc":
            return Lingua(palavras: p("true false null"))
        case "css", "scss", "less":
            return Lingua(palavras: p("important media supports keyframes import from to var calc none auto inherit initial flex grid block inline absolute relative fixed"), linha: [])
        case "html", "xml", "svg":
            return Lingua(palavras: [], linha: [], bloco: ("<!--", "-->"))
        case "lua":
            return Lingua(palavras: p("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"), linha: ["--"], bloco: nil)
        default:
            return nil
        }
    }

    /// O Markdown das notas: o frontmatter, os títulos, as caixas do Obsidian, os links, o código e as tarefas.
    static func markdown(_ texto: String) -> [Pedaco] {
        var saida: [Pedaco] = []
        func por(_ tipo: Tipo, _ t: some StringProtocol) {
            if t.isEmpty { return }
            if saida.last?.tipo == tipo { saida[saida.count - 1].texto += t } else { saida.append(Pedaco(tipo, String(t))) }
        }
        let linhas = texto.split(separator: "\n", omittingEmptySubsequences: false)
        var cerca = false, cabeca = linhas.first == "---"
        let miudo = /`[^`]+`|!?\[\[[^\]]*\]\]|!?\[[^\]]*\]\([^)]*\)|\*\*[^*]+\*\*|https?:\/\/\S+/
        for (i, linha) in linhas.enumerated() {
            defer { if i < linhas.count - 1 { por(.normal, "\n") } }
            if cabeca {
                if linha == "---" { por(.comentario, linha); if i > 0 { cabeca = false } } else if let d = linha.firstIndex(of: ":") { por(.tipo, linha[..<d]); por(.normal, linha[d...]) } else { por(.normal, linha) }
                continue
            }
            let limpa = linha.drop { $0 == " " || $0 == "\t" }
            if limpa.hasPrefix("```") { cerca.toggle(); por(.comentario, linha); continue }
            if cerca { por(.texto, linha); continue }
            let nivel = linha.prefix { $0 == "#" }.count
            if (1...6).contains(nivel), linha.dropFirst(nivel).first == " " { por(.palavra, linha); continue }
            var resto = linha[...]
            if let m = linha.prefixMatch(of: /\s*(>\s*)*(\[![\w-]+\][+-]?|[-*+] \[[ xX]\] |[-*+] |\d+\. |>\s*)/) { por(.marca, linha[m.range]); resto = linha[m.range.upperBound...] }
            while let m = resto.firstMatch(of: miudo) {
                por(.normal, resto[..<m.range.lowerBound])
                por(resto[m.range].hasPrefix("`") ? .texto : resto[m.range].hasPrefix("**") ? .numero : .funcao, resto[m.range])
                resto = resto[m.range.upperBound...]
            }
            por(.normal, resto)
        }
        return saida
    }

    public static func pedacos(_ codigo: String, lingua nome: String) -> [Pedaco] {
        if codigo.utf8.count <= maximo, ["md", "markdown", "mdx"].contains(nome.lowercased()) { return markdown(codigo) }
        guard codigo.utf8.count <= maximo, let l = lingua(nome) else { return [Pedaco(.normal, codigo)] }
        let c = Array(codigo)
        var saida: [Pedaco] = []
        func por(_ tipo: Tipo, _ texto: String) {
            if saida.last?.tipo == tipo { saida[saida.count - 1].texto += texto } else { saida.append(Pedaco(tipo, texto)) }
        }
        func comeca(_ marca: String, _ i: Int) -> Bool {
            let m = Array(marca)
            return i + m.count <= c.count && !m.isEmpty && c[i..<(i + m.count)].elementsEqual(m)
        }
        var i = 0
        while i < c.count {
            let ch = c[i]
            if let b = l.bloco, comeca(b.0, i) {
                var j = i + b.0.count
                while j < c.count, !comeca(b.1, j) { j += 1 }
                j = min(c.count, j + b.1.count)
                por(.comentario, String(c[i..<j]))
                i = j
            } else if let marca = l.linha.first(where: { comeca($0, i) }), marca != "#" || i == 0 || c[i - 1].isWhitespace {
                var j = i
                while j < c.count, !c[j].isNewline { j += 1 }
                por(.comentario, String(c[i..<j]))
                i = j
            } else if l.aspas.contains(ch) {
                var j = i + 1
                if l.triplas, comeca("\"\"\"", i) {
                    j = i + 3
                    while j < c.count, !comeca("\"\"\"", j) { j += 1 }
                    j = min(c.count, j + 3)
                } else {
                    while j < c.count, c[j] != ch {
                        if c[j].isNewline, ch != "`" { break }  // aspas soltas não pintam o resto do arquivo
                        j += c[j] == "\\" ? 2 : 1
                    }
                    j = min(c.count, j + (j < c.count && c[j] == ch ? 1 : 0))
                }
                por(.texto, String(c[i..<j]))
                i = j
            } else if ch.isNumber {
                var j = i
                while j < c.count, c[j].isLetter || c[j].isNumber || c[j] == "." || c[j] == "_" { j += 1 }
                por(.numero, String(c[i..<j]))
                i = j
            } else if ch.isLetter || ch == "_" || ch == "@" || ch == "$" {
                var j = i + 1
                while j < c.count, c[j].isLetter || c[j].isNumber || c[j] == "_" { j += 1 }
                let palavra = String(c[i..<j])
                let tipo: Tipo =
                    if l.palavras.contains(l.semCaixa ? palavra.lowercased() : palavra) { .palavra }
                    else if ch == "@" || ch == "$" { .marca }
                    else if j < c.count, c[j] == "(" { .funcao }
                    else if ch.isUppercase, palavra.contains(where: \.isLowercase) { .tipo }
                    else { .normal }
                por(tipo, palavra)
                i = j
            } else {
                por(.normal, String(ch))
                i += 1
            }
        }
        return saida
    }
}
