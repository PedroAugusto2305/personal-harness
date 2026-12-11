import Foundation

/// A tela que cobre a janela enquanto a versão nova entra (A4), sem interface: a porta de
/// `app/src/lib/aplicar.ts`, com as mesmas frases, mais o que é só da MÊTIS nativa (F1): quando ela
/// fecha sozinha para o ajudante trocar o app dela e quando ela só se religa ao núcleo novo.
public enum Atualizacao {
    public struct Passo: Sendable, Equatable {
        public var id: String
        public var rotulo: String
    }

    /// Os passos que aparecem na tela, na ordem (o `voltando` só aparece quando a troca volta).
    public static let passos = [
        Passo(id: "trocando", rotulo: "Trocando o app"),
        Passo(id: "reiniciando", rotulo: "Reiniciando o núcleo"),
        Passo(id: "religando", rotulo: "Religando os terminais"),
        Passo(id: "abrindo", rotulo: "Abrindo a MÊTIS nova"),
    ]

    public enum EstadoDoPasso: String, Sendable { case feito, agora, falta }

    /// Em que pé está cada passo. `preparando` ainda não começou nenhum; `pronta` terminou todos.
    public static func estados(_ passo: String?) -> [EstadoDoPasso] {
        if passo == "pronta" { return passos.map { _ in .feito } }
        guard let em = passos.firstIndex(where: { $0.id == passo }) else { return passos.map { _ in .falta } }
        return passos.indices.map { $0 < em ? .feito : $0 == em ? .agora : .falta }
    }

    public enum Modo: Sendable, Equatable { case nada, passos, fim }

    /// Nada, os passos (a troca andando) ou o fim (as novidades ou o aviso, até fechar).
    public static func modo(_ estado: Aplicar?) -> Modo {
        guard let estado, let atual = estado.estado else { return .nada }
        if atual == "aplicando" { return .passos }
        return estado.visto == true ? .nada : .fim
    }

    public static func titulo(_ e: Aplicar) -> String {
        let para = e.para ?? "a versão nova"
        switch e.estado {
        case "aplicando": return e.voltar == true ? "Voltando para a \(para)" : "Atualizando para a \(para)"
        case "aplicada": return e.voltar == true ? "A MÊTIS voltou para a \(para)" : "A MÊTIS \(para) está de pé"
        case "voltou":
            return e.voltar == true ? "A MÊTIS não voltou para a \(para)" : "A \(para) não subiu: a MÊTIS voltou para a \(e.de ?? "anterior")"
        default: return "A troca para a \(para) parou no meio"
        }
    }

    public static func texto(_ e: Aplicar, nativaTrocada: Bool = true) -> String {
        let erro = e.erro ?? ""
        switch e.estado {
        case "aplicando":
            if e.passo == "voltando" {
                return "O núcleo novo não respondeu. Voltando para a \(e.de ?? "versão anterior"): \(erro)".trimmingCharacters(in: .whitespaces)
            }
            if !nativaTrocada { return "Os terminais e os agentes seguem vivos durante a troca. Esta janela se religa sozinha ao núcleo novo." }
            if e.passo == "abrindo" { return "A janela fecha e abre de novo sozinha, já na versão nova." }
            return "Os terminais e os agentes seguem vivos durante a troca. A janela fecha e abre de novo sozinha."
        case "aplicada":
            return e.voltar == true ? "Os terminais e os agentes seguiram vivos." : "Os terminais e os agentes seguiram vivos. Veja o que mudou:"
        case "voltou":
            if e.voltar == true { return "\(erro.isEmpty ? "O núcleo não respondeu." : erro) Segue a \(e.de ?? "versão de antes")." }
            return "\(erro.isEmpty ? "O núcleo novo não respondeu." : erro) A \(e.para ?? "versão nova") fica com erro e não entra de novo sozinha: Ajustes → Sobre → Tentar de novo."
        default:
            return erro.isEmpty ? "Confira a versão em Ajustes → Sobre." : erro
        }
    }

    /// De onde veio a troca, para a linha pequena da tela.
    public static func origem(_ gatilho: String?) -> String {
        switch gatilho {
        case "ocioso": "Ninguém estava trabalhando, então a versão pronta entrou sozinha."
        case "abertura": "A versão pronta entrou ao abrir a MÊTIS."
        case "agora": "Você pediu Atualizar agora."
        case "voltar": "Você pediu para voltar de versão."
        default: ""
        }
    }

    // MARK: - Só da MÊTIS nativa (F1)

    /// O app da nativa entra na troca (o ajudante troca e abre de novo). Sem a parte `nativa` (núcleo
    /// de antes da F1), não: a nativa só se religa.
    public static func nativaTrocada(_ e: Aplicar) -> Bool { e.nativa?.trocar == true }

    /// No passo `abrindo`, a nativa fecha sozinha se o app dela foi trocado e a janela que o ajudante
    /// espera é esta (ou nenhuma em particular).
    public static func deveFechar(_ e: Aplicar, pid: Int32) -> Bool {
        guard e.estado == "aplicando", e.passo == "abrindo", nativaTrocada(e) else { return false }
        let janela = e.nativa?.janela ?? 0
        return janela == 0 || janela == Int(pid)
    }

    /// A troca acabou e esta janela segue aberta: ela se liga ao núcleo que estiver no ar agora (o
    /// novo, ou o anterior quando voltou).
    public static func deveReligar(_ e: Aplicar) -> Bool {
        guard let estado = e.estado else { return false }
        if estado == "voltou" || estado == "parou" { return true }
        return estado == "aplicada" && !nativaTrocada(e)
    }

    // MARK: - "O que há de novo": o Markdown do CHANGELOG.md, no pouco que ele usa

    public struct Trecho: Sendable, Equatable {
        public var texto: String
        public var negrito = false
        public var codigo = false

        public init(_ texto: String, negrito: Bool = false, codigo: Bool = false) {
            self.texto = texto
            self.negrito = negrito
            self.codigo = codigo
        }
    }

    public struct Bloco: Sendable, Equatable {
        public enum Tipo: String, Sendable { case titulo, item, paragrafo }
        public var tipo: Tipo
        /// 0 no primeiro nível de lista, 1 no seguinte.
        public var nivel: Int
        public var partes: [Trecho]
    }

    /// `**negrito**`, `` `código` `` e `[texto](link)` (fica só o texto).
    public static func trechos(_ texto: String) -> [Trecho] {
        let padrao = /\*\*([^*]+)\*\*|`([^`]+)`|\[([^\]]+)\]\([^)]*\)/
        var partes: [Trecho] = []
        var resto = texto[...]
        while let achado = resto.firstMatch(of: padrao) {
            if achado.range.lowerBound > resto.startIndex {
                partes.append(Trecho(String(resto[resto.startIndex..<achado.range.lowerBound])))
            }
            if let negrito = achado.output.1 {
                partes.append(Trecho(String(negrito), negrito: true))
            } else if let codigo = achado.output.2 {
                partes.append(Trecho(String(codigo), codigo: true))
            } else if let link = achado.output.3 {
                partes.append(contentsOf: trechos(String(link)))
            }
            resto = resto[achado.range.upperBound...]
        }
        if !resto.isEmpty { partes.append(Trecho(String(resto))) }
        return partes.filter { !$0.texto.isEmpty }
    }

    /// Os blocos de uma entrada: `### títulos`, itens de lista (`-` e `1.`) e parágrafos.
    public static func blocos(_ markdown: String) -> [Bloco] {
        var achados: [Bloco] = []
        var paragrafo: [String] = []
        func fechar() {
            if !paragrafo.isEmpty { achados.append(Bloco(tipo: .paragrafo, nivel: 0, partes: trechos(paragrafo.joined(separator: " ")))) }
            paragrafo = []
        }
        for bruta in markdown.components(separatedBy: "\n") {
            let linha = String(bruta.reversed().drop(while: { $0 == " " || $0 == "\t" }).reversed())
            if linha.trimmingCharacters(in: .whitespaces).isEmpty {
                fechar()
                continue
            }
            if let titulo = linha.firstMatch(of: /^#{3,6}\s+(.*)$/) {
                fechar()
                achados.append(Bloco(tipo: .titulo, nivel: 0, partes: trechos(String(titulo.output.1))))
            } else if let item = linha.firstMatch(of: /^(\s*)(?:[-*]|\d+\.)\s+(.*)$/) {
                fechar()
                achados.append(Bloco(tipo: .item, nivel: item.output.1.count >= 2 ? 1 : 0, partes: trechos(String(item.output.2))))
            } else if linha.firstMatch(of: /^\s{2,}\S/) != nil, let ultimo = achados.last, ultimo.tipo == .item, paragrafo.isEmpty {
                achados[achados.count - 1].partes = ultimo.partes + [Trecho(" ")] + trechos(linha.trimmingCharacters(in: .whitespaces))
            } else {
                paragrafo.append(linha.trimmingCharacters(in: .whitespaces))
            }
        }
        fechar()
        return achados
    }

    /// O passo atual gravado pelo ajudante (`<dados>/aplicar.json`): é por ele que a janela acompanha
    /// a troca, porque o núcleo sai do ar no meio.
    public static func lerArquivo(_ pasta: URL = Runtime.pasta()) -> Aplicar? {
        guard let dados = try? Data(contentsOf: pasta.appendingPathComponent("aplicar.json")) else { return nil }
        return try? JSONDecoder().decode(Aplicar.self, from: dados)
    }

    /// Só manda "atividade" ao núcleo de tanto em tanto (uma tecla não vira um pedido).
    public final class Freio: @unchecked Sendable {
        private let intervalo: TimeInterval
        private var ultimo = Date.distantPast
        private let trava = NSLock()

        public init(intervalo: TimeInterval) { self.intervalo = intervalo }

        public func pode(agora: Date = Date()) -> Bool {
            trava.lock()
            defer { trava.unlock() }
            guard agora.timeIntervalSince(ultimo) >= intervalo else { return false }
            ultimo = agora
            return true
        }
    }
}
