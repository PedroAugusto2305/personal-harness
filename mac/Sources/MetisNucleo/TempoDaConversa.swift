import Foundation

/// O tempo de trabalho de uma conversa (`GET /sessions/{id}/conversa/tempo`). Quem conta é o núcleo, pelas horas
/// do transcript (`tempo_conversa.py`); aqui ele só anda entre uma leitura e outra.
public struct TempoDaConversa: Sendable, Equatable {
    struct Lido: Decodable { var segundos: Double?; var correndo: Bool }

    /// O que já havia na leitura; correndo, conta a partir de `inicio` (agora menos o que já havia).
    public var segundos: Double
    public var inicio: Date
    public var correndo: Bool

    public init(segundos: Double, correndo: Bool, lidoEm: Date = Date()) {
        self.segundos = segundos
        self.correndo = correndo
        inicio = lidoEm.addingTimeInterval(-segundos)
    }

    public func total(em agora: Date) -> Double { correndo ? max(segundos, agora.timeIntervalSince(inicio)) : segundos }

    /// A leitura nova no lugar desta. Correndo nas duas e com o mesmo começo, fica a de antes: a tela não se redesenha.
    public func trocar(por nova: TempoDaConversa) -> TempoDaConversa {
        correndo && nova.correndo && abs(inicio.timeIntervalSince(nova.inicio)) < 2 ? self : nova
    }

    /// "<1min", "12min", "1h", "1h 25min".
    public static func texto(_ segundos: Double) -> String {
        let minutos = Int(segundos) / 60
        if minutos < 1 { return "<1min" }
        if minutos < 60 { return "\(minutos)min" }
        return minutos % 60 == 0 ? "\(minutos / 60)h" : "\(minutos / 60)h \(minutos % 60)min"
    }
}

extension Nucleo {
    /// nil: a conversa ainda não começou.
    public func tempoDaConversa(_ id: String) async throws -> TempoDaConversa? {
        let lido: TempoDaConversa.Lido = try await get("/sessions/\(Nucleo.codificar(id))/conversa/tempo")
        return lido.segundos.map { TempoDaConversa(segundos: $0, correndo: lido.correndo) }
    }
}
