import Foundation

/// Um aviso guardado no sino (`inbox.ts`): o que houve, de quem, e o que dá para fazer com ele.
public struct AvisoDoSino: Codable, Sendable, Equatable, Identifiable {
    public enum Tipo: String, Codable, Sendable { case terminou, espera, aprovacao, erro, versao, estudo }
    /// Um botão no aviso: publicar a versão lançada ou aplicar agora a que está pronta.
    public enum Acao: Codable, Sendable, Equatable { case publicar(String), atualizar(String) }

    public var id: String
    public var tipo: Tipo
    public var titulo: String
    public var texto: String
    public var quando: Double
    public var lido = false
    public var sessao: String?
    public var aprovacao: String?
    public var automacao: String?
    public var acao: Acao?
    /// Aviso com a mesma chave não entra de novo (o lançamento, lido outra vez ao religar).
    public var chave: String?

    public init(_ tipo: Tipo, _ titulo: String, _ texto: String, quando: Double = Date().timeIntervalSince1970, sessao: String? = nil,
                aprovacao: String? = nil, automacao: String? = nil, acao: Acao? = nil, chave: String? = nil) {
        id = UUID().uuidString
        self.tipo = tipo
        self.titulo = titulo
        self.texto = texto
        self.quando = quando
        self.sessao = sessao
        self.aprovacao = aprovacao
        self.automacao = automacao
        self.acao = acao
        self.chave = chave
    }

    /// Para onde o clique leva, também no aviso do Mac.
    public var alvo: String {
        if let aprovacao { return "aprovacao:\(aprovacao)" }
        if let sessao { return "sessao:\(sessao)" }
        if let automacao { return "automacao:\(automacao)" }
        return tipo == .versao ? "versao:" : tipo == .estudo ? "estudo:" : ""
    }

    /// Esperar você e pedir aprovação tocam duas notas; o resto, uma.
    public var notas: Int { tipo == .espera || tipo == .aprovacao ? 2 : 1 }
}

/// A caixa do sino: os últimos 50, os novos em cima.
public struct CaixaDeAvisos: Codable, Sendable, Equatable {
    public static let limite = 50
    public private(set) var avisos: [AvisoDoSino] = []

    public init(_ avisos: [AvisoDoSino] = []) { self.avisos = Array(avisos.prefix(Self.limite)) }

    public var porLer: Int { avisos.count { !$0.lido } }

    /// Guarda o aviso. Devolve false quando o tipo está desligado nos Ajustes ou a chave já veio.
    public mutating func receber(_ aviso: AvisoDoSino, regras: Ajustes.Avisos?) -> Bool {
        if let regras {
            let ligado = switch aviso.tipo {
            case .terminou: regras.terminou
            case .espera: regras.espera
            case .aprovacao: regras.aprovacao
            case .erro: regras.erro
            case .versao, .estudo: true
            }
            if !ligado { return false }
        }
        if let chave = aviso.chave, avisos.contains(where: { $0.chave == chave }) { return false }
        avisos = Array(([aviso] + avisos).prefix(Self.limite))
        return true
    }

    public mutating func ler(_ id: String) { mudar({ $0.id == id }) { $0.lido = true } }
    /// Abrir a sessão já é ler o que ela avisou.
    public mutating func ler(sessao: String) { mudar({ $0.sessao == sessao }) { $0.lido = true } }
    public mutating func lerTudo() { mudar({ _ in true }) { $0.lido = true } }
    public mutating func limpar() { avisos = [] }
    /// A ação foi feita, ou não vale mais: o botão some e o aviso fica lido.
    public mutating func resolver(_ chave: String) { mudar({ $0.chave == chave }) { $0.acao = nil; $0.lido = true } }

    private mutating func mudar(_ quais: (AvisoDoSino) -> Bool, _ acao: (inout AvisoDoSino) -> Void) {
        for i in avisos.indices where quais(avisos[i]) { acao(&avisos[i]) }
    }
}

/// O fim de um `metis lancar` (ou do lançamento de um lote): `GET /sistema/lancamento` e o evento `lancamento`.
public struct Lancamento: Codable, Sendable, Equatable {
    /// `lancando`, `publicar` (pronta, falta o push), `publicada`, `erro` ou `nada`.
    public var estado: String?
    public var versao: String?
    public var titulo: String?
    public var erro: String?
    public var push_erro: String?

    /// O aviso do sino; nil quando não há o que avisar.
    public var aviso: AvisoDoSino? {
        let v = versao?.nadaSeVazio ?? "a versão nova"
        switch estado {
        case "publicar":
            let porque = push_erro?.nadaSeVazio.map { " O push: \($0.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(160))" } ?? ""
            return AvisoDoSino(.versao, "Publicar \(v)", "A \(v) está pronta, com a tag no repositório; falta o push do main e da tag.\(porque)", acao: .publicar(v), chave: "publicar:\(v)")
        case "publicada":
            return AvisoDoSino(.versao, "MÊTIS \(v) lançada", "O main e a tag estão no GitHub\(titulo?.nadaSeVazio.map { ": \($0)" } ?? "").", chave: "publicada:\(v)")
        case "erro":
            return AvisoDoSino(.erro, "Lançamento \(versao?.nadaSeVazio.map { "da \($0)" } ?? "da MÊTIS") parou", erro?.nadaSeVazio ?? "Veja o registro do lançamento.",
                               chave: "erro:\(versao ?? ""):\(erro ?? "")")
        default: return nil
        }
    }

    public init(estado: String? = nil, versao: String? = nil, titulo: String? = nil, erro: String? = nil, push_erro: String? = nil) {
        self.estado = estado
        self.versao = versao
        self.titulo = titulo
        self.erro = erro
        self.push_erro = push_erro
    }
}

/// O toque do sino, sem arquivo de som: 880 Hz e 660 Hz, 0,3 s cada, com ataque curto e queda suave (o `chime`).
public enum Toque {
    public static let taxa = 44_100.0

    public static func amostras(notas: Int, volume: Double) -> [Float] {
        let pico = 0.25 * min(1, max(0, volume))
        guard pico >= 0.001, notas > 0 else { return [] }
        let passo = 0.35, dura = 0.32
        var saida = [Float](repeating: 0, count: Int(((Double(notas - 1) * passo + dura) * taxa).rounded()))
        for n in 0..<notas {
            let comeco = Int(Double(n) * passo * taxa), hz = 880.0 - Double(n) * 220
            for i in 0..<Int(dura * taxa) where comeco + i < saida.count {
                let t = Double(i) / taxa
                let ganho = t < 0.02 ? 0.0001 * pow(pico / 0.0001, t / 0.02) : pico * pow(0.0001 / pico, min(1, (t - 0.02) / 0.28))
                saida[comeco + i] += Float(sin(2 * .pi * hz * t) * ganho)
            }
        }
        return saida
    }
}

extension Nucleo {
    /// O nome de cada automação, para o aviso do erro dizer qual foi.
    public func nomesDasAutomacoes() async throws -> [String: String] {
        struct A: Decodable { var id: String; var name: String? }
        return Dictionary(try await get("/automations", como: [A].self).map { ($0.id, $0.name ?? $0.id) }) { a, _ in a }
    }

    public func lancamento() async throws -> Lancamento { try await get("/sistema/lancamento") }

    /// O push do main e da tag que o lançamento deixou prontos (rede: até 3 minutos).
    public func publicarLancamento() async throws -> Lancamento {
        var p = pedido("POST", "/sistema/lancamento/publicar", corpo: Data("{}".utf8))
        p.timeoutInterval = 180
        return try JSONDecoder().decode(Lancamento.self, from: try await enviar(p))
    }
}
