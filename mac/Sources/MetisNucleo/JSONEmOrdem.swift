import Foundation

/// JSON que guarda a ordem das chaves. O núcleo grava o YAML das automações na ordem em que recebe: com um dicionário, a
/// cada gravação o arquivo sairia embaralhado, e a diferença entre versões também.
public enum JSONEmOrdem: Sendable, Equatable {
    case nulo
    case bool(Bool)
    case numero(Double)
    case texto(String)
    case lista([JSONEmOrdem])
    case objeto(Campos)

    public struct Par: Sendable, Equatable { public var chave: String; public var valor: JSONEmOrdem }

    public struct Campos: Sendable, Equatable, ExpressibleByDictionaryLiteral {
        public private(set) var pares: [Par]
        public init(_ pares: [Par] = []) { self.pares = pares }
        public init(dictionaryLiteral elementos: (String, JSONEmOrdem)...) { pares = elementos.map { Par(chave: $0.0, valor: $0.1) } }
        public var chaves: [String] { pares.map(\.chave) }
        /// Mudar fica no lugar, chave nova vai para o fim e nil tira.
        public subscript(_ chave: String) -> JSONEmOrdem? {
            get { pares.first { $0.chave == chave }?.valor }
            set {
                let i = pares.firstIndex { $0.chave == chave }
                switch (i, newValue) {
                case (let i?, let v?): pares[i].valor = v
                case (let i?, nil): pares.remove(at: i)
                case (nil, let v?): pares.append(Par(chave: chave, valor: v))
                case (nil, nil): break
                }
            }
        }
    }

    public subscript(_ chave: String) -> JSONEmOrdem? { campos?[chave] }
    public var campos: Campos? { if case .objeto(let c) = self { c } else { nil } }
    public var itens: [JSONEmOrdem]? { if case .lista(let l) = self { l } else { nil } }
    public var texto: String? { if case .texto(let t) = self { t } else { nil } }
    public var numero: Double? { if case .numero(let n) = self { n } else { nil } }
    public var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
    /// Nil também quando é `null`.
    public var cheio: JSONEmOrdem? { self == .nulo ? nil : self }

    /// Como aparece numa célula ou num campo: o texto cru, ou o JSON numa linha.
    public var corrido: String {
        switch self {
        case .nulo: ""
        case .texto(let t): t
        default: escrever()
        }
    }

    // MARK: Escrever

    public func escrever(identado: Bool = false) -> String { var s = ""; escrever(em: &s, nivel: identado ? 0 : nil); return s }

    private func escrever(em s: inout String, nivel: Int?) {
        func linha(_ n: Int) { s += "\n" + String(repeating: "  ", count: n) }
        switch self {
        case .nulo: s += "null"
        case .bool(let b): s += b ? "true" : "false"
        case .numero(let n): s += n.isFinite ? (n.rounded() == n && abs(n) < 9e15 ? String(Int64(n)) : String(n)) : "null"
        case .texto(let t): Self.citar(t, em: &s)
        case .lista(let l):
            guard !l.isEmpty else { s += "[]"; return }
            s += "["
            for (i, v) in l.enumerated() { if i > 0 { s += "," }; if let nivel { linha(nivel + 1) }; v.escrever(em: &s, nivel: nivel.map { $0 + 1 }) }
            if let nivel { linha(nivel) }
            s += "]"
        case .objeto(let c):
            guard !c.pares.isEmpty else { s += "{}"; return }
            s += "{"
            for (i, p) in c.pares.enumerated() {
                if i > 0 { s += "," }
                if let nivel { linha(nivel + 1) }
                Self.citar(p.chave, em: &s)
                s += nivel == nil ? ":" : ": "
                p.valor.escrever(em: &s, nivel: nivel.map { $0 + 1 })
            }
            if let nivel { linha(nivel) }
            s += "}"
        }
    }

    private static func citar(_ t: String, em s: inout String) {
        s += "\""
        for u in t.unicodeScalars {
            switch u {
            case "\"": s += "\\\""
            case "\\": s += "\\\\"
            case "\n": s += "\\n"
            case "\r": s += "\\r"
            case "\t": s += "\\t"
            case _ where u.value < 0x20: s += String(format: "\\u%04x", u.value)
            default: s.unicodeScalars.append(u)
            }
        }
        s += "\""
    }

    // MARK: Ler

    public static func ler(_ texto: String) -> JSONEmOrdem? { ler(Data(texto.utf8)) }

    /// Nil: não é JSON.
    public static func ler(_ dados: Data) -> JSONEmOrdem? {
        var l = Leitor(b: [UInt8](dados))
        guard let v = l.valor(0) else { return nil }
        l.pular()
        return l.i == l.b.count ? v : nil
    }

    private struct Leitor {
        let b: [UInt8]
        var i = 0

        mutating func pular() { while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 } }
        private mutating func comer(_ c: UInt8) -> Bool { pular(); guard i < b.count, b[i] == c else { return false }; i += 1; return true }
        private mutating func palavra(_ p: StaticString) -> Bool {
            let n = p.utf8CodeUnitCount
            guard i + n <= b.count, (0..<n).allSatisfy({ b[i + $0] == p.utf8Start[$0] }) else { return false }
            i += n
            return true
        }

        /// O fundo tem limite: as tarefas do Swift rodam em pilhas de 512 KB, e um JSON sem fim derrubaria o app.
        mutating func valor(_ fundo: Int) -> JSONEmOrdem? {
            pular()
            guard i < b.count, fundo < 120 else { return nil }
            switch b[i] {
            case UInt8(ascii: "{"):
                i += 1
                var pares: [Par] = [], onde: [String: Int] = [:]
                if comer(UInt8(ascii: "}")) { return .objeto(Campos()) }
                repeat {
                    pular()
                    guard let k = cadeia(), comer(UInt8(ascii: ":")), let v = valor(fundo + 1) else { return nil }
                    if let j = onde[k] { pares[j].valor = v } else { onde[k] = pares.count; pares.append(Par(chave: k, valor: v)) }
                } while comer(UInt8(ascii: ","))
                return comer(UInt8(ascii: "}")) ? .objeto(Campos(pares)) : nil
            case UInt8(ascii: "["):
                i += 1
                var itens: [JSONEmOrdem] = []
                if comer(UInt8(ascii: "]")) { return .lista([]) }
                repeat { guard let v = valor(fundo + 1) else { return nil }; itens.append(v) } while comer(UInt8(ascii: ","))
                return comer(UInt8(ascii: "]")) ? .lista(itens) : nil
            case UInt8(ascii: "\""): return cadeia().map(JSONEmOrdem.texto)
            case UInt8(ascii: "t"): return palavra("true") ? .bool(true) : nil
            case UInt8(ascii: "f"): return palavra("false") ? .bool(false) : nil
            case UInt8(ascii: "n"): return palavra("null") ? .nulo : nil
            default:
                let de = i
                while i < b.count, (b[i] >= 0x30 && b[i] <= 0x39) || [0x2B, 0x2D, 0x2E, 0x45, 0x65].contains(b[i]) { i += 1 }
                return i > de ? Double(String(decoding: b[de..<i], as: UTF8.self)).map(JSONEmOrdem.numero) : nil
            }
        }

        private mutating func cadeia() -> String? {
            guard i < b.count, b[i] == UInt8(ascii: "\"") else { return nil }
            let de = i
            var escapes = false
            i += 1
            while i < b.count, b[i] != UInt8(ascii: "\"") {
                if b[i] < 0x20 { return nil }
                if b[i] == UInt8(ascii: "\\") { escapes = true; i += 1 }
                i += 1
            }
            guard i < b.count else { return nil }
            i += 1
            return escapes ? try? JSONDecoder().decode(String.self, from: Data(b[de..<i])) : String(decoding: b[(de + 1)..<(i - 1)], as: UTF8.self)
        }
    }
}
