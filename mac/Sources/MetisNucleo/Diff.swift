import Foundation

// O diff unificado do git em linhas com número (etapa 7c, porta de `lib/diff.ts` e `lib/patch.ts`): para
// mostrar, anotar e marcar por trecho ou por linha. As linhas são cortadas nos bytes: para o Swift "\r\n" é
// uma letra só, e um arquivo com CRLF viraria uma linha gigante.

enum Linhas {
    static func separar(_ texto: String) -> [String] {
        texto.utf8.split(separator: 10, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }
    static func semSinal(_ linha: String) -> String { String(decoding: linha.utf8.dropFirst(), as: UTF8.self) }
}

public struct LinhaDoGit: Sendable, Equatable, Identifiable {
    public enum Tipo: Sendable { case trecho, contexto, mais, menos, aviso }
    public var id: Int
    public var tipo: Tipo
    public var texto: String
    public var antes: Int?
    public var depois: Int?
    /// O trecho em que a linha está e a posição dela nele (a mesma do `Patch`).
    public var trecho: Int
    public var posicao: Int

    public var mudou: Bool { tipo == .mais || tipo == .menos }
    public var chave: ChaveDaLinha { ChaveDaLinha(trecho: trecho, posicao: posicao) }
}

public struct ChaveDaLinha: Hashable, Sendable {
    public var trecho: Int
    public var posicao: Int
    public init(trecho: Int, posicao: Int) { self.trecho = trecho; self.posicao = posicao }
}

public struct Diff: Sendable, Equatable {
    public var linhas: [LinhaDoGit] = []
    public var binario = false
    public var mais = 0
    public var menos = 0

    public init() {}

    public static func ler(_ cru: String) -> Diff {
        var d = Diff()
        var antes = 0, depois = 0, dentro = false, trecho = -1, posicao = 0
        func por(_ tipo: LinhaDoGit.Tipo, _ texto: String, antes: Int? = nil, depois: Int? = nil) {
            d.linhas.append(LinhaDoGit(id: d.linhas.count, tipo: tipo, texto: texto, antes: antes, depois: depois, trecho: trecho, posicao: posicao))
            if tipo != .trecho { posicao += 1 }
        }
        for linha in Linhas.separar(cru) {
            if linha.hasPrefix("@@"), let m = linha.firstMatch(of: /^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)$/) {
                antes = Int(m.1) ?? 0
                depois = Int(m.2) ?? 0
                dentro = true
                trecho += 1
                posicao = 0
                por(.trecho, m.3.trimmingCharacters(in: .whitespaces))
                continue
            }
            if !dentro {
                if (linha.hasPrefix("Binary files ") && linha.hasSuffix(" differ")) || linha.hasPrefix("GIT binary patch") { d.binario = true }
                continue
            }
            switch linha.utf8.first {
            case UInt8(ascii: "+"):
                por(.mais, Linhas.semSinal(linha), depois: depois)
                depois += 1
                d.mais += 1
            case UInt8(ascii: "-"):
                por(.menos, Linhas.semSinal(linha), antes: antes)
                antes += 1
                d.menos += 1
            case UInt8(ascii: " "):
                por(.contexto, Linhas.semSinal(linha), antes: antes, depois: depois)
                antes += 1
                depois += 1
            case UInt8(ascii: "\\"): por(.aviso, Linhas.semSinal(linha).trimmingCharacters(in: .whitespaces))
            default: if linha.hasPrefix("diff --git") { dentro = false }
            }
        }
        return d
    }
}

/// O patch só com o que foi escolhido, como o `git add -p`. O núcleo aplica com `git apply --recount`, então os
/// números do cabeçalho de cada trecho não precisam ser refeitos aqui.
public struct Patch: Sendable, Equatable {
    public struct Trecho: Sendable, Equatable {
        public var cabecalho: String
        /// As linhas com o sinal na frente (" ", "+", "-" ou "\").
        public var linhas: [String]
    }
    public var cabecalho: [String] = []
    public var trechos: [Trecho] = []

    /// Separa o diff de um arquivo em cabeçalho e trechos, na mesma ordem do `Diff.ler`.
    public init(_ cru: String) {
        for linha in Linhas.separar(cru) {
            if linha.hasPrefix("@@") { trechos.append(Trecho(cabecalho: linha, linhas: [])) }
            else if linha.hasPrefix("diff --git"), !trechos.isEmpty { break }
            else if trechos.isEmpty { if !linha.isEmpty { cabecalho.append(linha) } }
            else if let sinal = linha.utf8.first, " +-\\".utf8.contains(sinal) { trechos[trechos.count - 1].linhas.append(linha) }
        }
    }

    /// Linha não escolhida vira contexto do lado em que ela existe: aplicado direto (marcar), um "-" de fora
    /// continua no índice e fica como contexto, e um "+" de fora some; ao contrário (desmarcar, descartar), o
    /// inverso. nil: nada mudaria.
    public func montar(aoContrario: Bool, escolha: (ChaveDaLinha) -> Bool) -> String? {
        var saida: [String] = []
        var comContexto = false
        for (t, trecho) in trechos.enumerated() {
            var corpo: [String] = []
            var mudou = false, ficou = false, contexto = false
            for (i, linha) in trecho.linhas.enumerated() {
                switch linha.utf8.first {
                case UInt8(ascii: "\\"): if ficou { corpo.append(linha) }  // "sem linha no fim" vale para a linha anterior
                case UInt8(ascii: " "):
                    corpo.append(linha)
                    ficou = true
                    contexto = true
                default:
                    let menos = linha.utf8.first == UInt8(ascii: "-")
                    if escolha(ChaveDaLinha(trecho: t, posicao: i)) {
                        corpo.append(linha)
                        mudou = true
                        ficou = true
                    } else if menos != aoContrario {
                        corpo.append(" " + Linhas.semSinal(linha))
                        ficou = true
                        contexto = true
                    } else { ficou = false }
                }
            }
            if mudou {
                saida += [trecho.cabecalho] + corpo
                comContexto = comContexto || contexto
            }
        }
        if saida.isEmpty { return nil }
        // Parte de um arquivo novo (ou apagado) deixa contexto: aí o patch só muda linhas dele, e com o cabeçalho
        // de arquivo novo o git recusaria.
        return ((comContexto ? comoMudanca : cabecalho) + saida).joined(separator: "\n") + "\n"
    }

    private var comoMudanca: [String] {
        let velho = cabecalho.first { $0.hasPrefix("--- ") }, novo = cabecalho.first { $0.hasPrefix("+++ ") }
        return cabecalho.filter { !$0.hasPrefix("new file mode ") && !$0.hasPrefix("deleted file mode ") }.map { linha in
            if linha == "--- /dev/null", let novo { return "--- " + novo.dropFirst(4) }
            if linha == "+++ /dev/null", let velho { return "+++ " + velho.dropFirst(4) }
            return linha
        }
    }
}

extension Diff {
    /// O diff de dois textos daqui (o do disco e o que você está editando), com três linhas em volta de cada mudança.
    public static func entre(_ antes: String, _ depois: String, contexto: Int = 3) -> Diff {
        let a = Linhas.separar(antes), b = Linhas.separar(depois)
        var saem = Set<Int>(), entram = Set<Int>()
        for m in b.difference(from: a) {
            switch m {
            case .remove(let i, _, _): saem.insert(i)
            case .insert(let i, _, _): entram.insert(i)
            }
        }
        var todas: [(tipo: LinhaDoGit.Tipo, texto: String, antes: Int?, depois: Int?)] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, saem.contains(i) { todas.append((.menos, a[i], i + 1, nil)); i += 1 }
            else if j < b.count, entram.contains(j) { todas.append((.mais, b[j], nil, j + 1)); j += 1 }
            else if i < a.count, j < b.count { todas.append((.contexto, a[i], i + 1, j + 1)); i += 1; j += 1 }
            else { break }
        }
        var perto = Set<Int>()
        for (k, l) in todas.enumerated() where l.tipo != .contexto { perto.formUnion(max(0, k - contexto)...min(todas.count - 1, k + contexto)) }
        var d = Diff()
        d.mais = entram.count
        d.menos = saem.count
        var ultima = -2, trecho = -1, posicao = 0
        for k in perto.sorted() {
            if k != ultima + 1 {
                trecho += 1
                posicao = 0
                d.linhas.append(LinhaDoGit(id: d.linhas.count, tipo: .trecho, texto: "", trecho: trecho, posicao: 0))
            }
            let l = todas[k]
            d.linhas.append(LinhaDoGit(id: d.linhas.count, tipo: l.tipo, texto: l.texto, antes: l.antes, depois: l.depois, trecho: trecho, posicao: posicao))
            posicao += 1
            ultima = k
        }
        return d
    }
}
