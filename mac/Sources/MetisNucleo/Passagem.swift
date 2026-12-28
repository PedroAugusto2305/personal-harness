import Foundation

/// Passar o trabalho de uma CLI para a outra (v0.9.2): a sessão nova nasce na mesma pasta com o registro da conversa
/// e as últimas mensagens; a de origem continua aberta.
public enum Passagem {
    /// Para quem o trabalho pode ir (nil: não é uma conversa do Claude nem do Codex).
    public static func outra(_ cli: String) -> String? { ["claude": "codex", "codex": "claude"][cli] }

    public static func nome(_ cli: String) -> String { ["claude": "Claude", "codex": "Codex"][cli] ?? "terminal" }

    /// "Claude a 86%": a conta desta sessão passou de 80% da janela de 5 horas e a outra CLI tem folga.
    public static func aviso(_ s: Sessao, uso: Uso, contas: Contas) -> String? {
        guard let para = outra(s.kind) else { return nil }
        func usado(_ cli: String, _ conta: String?) -> Double? { (conta?.nadaSeVazio ?? contas[cli]?.active).flatMap { uso[cli]?[$0]?.five_hour?.used_pct } }
        guard let meu = usado(s.kind, s.account), meu >= 80, (usado(para, nil) ?? 0) < 80 else { return nil }
        return "\(nome(s.kind)) a \(Int(meu.rounded()))%"
    }
}

/// O que dá para copiar da conversa de uma sessão (`GET /sessions/{id}/conversa`).
public struct ConversaParaCopiar: Codable, Sendable, Equatable {
    public var id_conversa: String?
    public var transcript: String?
    public var texto: String

    public enum Parte: String, Sendable, CaseIterable {
        case id, transcript, mensagens

        public var rotulo: String {
            switch self {
            case .id: "Copiar o id da conversa"
            case .transcript: "Copiar o caminho do transcript"
            case .mensagens: "Copiar as últimas mensagens"
            }
        }
        /// O que dizer quando ainda não há nada.
        public var falta: String {
            switch self {
            case .id: "A conversa ainda não começou: o id nasce com a primeira mensagem."
            case .transcript: "A conversa ainda não tem transcript."
            case .mensagens: "Ainda não há mensagens nesta conversa."
            }
        }
    }

    public func parte(_ p: Parte) -> String? {
        switch p {
        case .id: id_conversa?.nadaSeVazio
        case .transcript: transcript?.nadaSeVazio
        case .mensagens: texto.trimmingCharacters(in: .whitespacesAndNewlines).nadaSeVazio
        }
    }
}

/// O endereço sob o mouse numa linha do terminal, para o menu do botão direito.
public enum LinkNaLinha {
    public static func em(_ linha: String, coluna: Int) -> URL? {
        let ns = linha as NSString
        guard coluna >= 0, coluna < ns.length, let achar = try? NSRegularExpression(pattern: #"https?://[^\s<>"'`│┃|]+"#, options: .caseInsensitive) else { return nil }
        for r in achar.matches(in: linha, range: NSRange(location: 0, length: ns.length)) {
            var texto = ns.substring(with: r.range)
            // A pontuação da frase não é do endereço; o parêntese só fica se abriu dentro dele.
            while let fim = texto.last, ".,;:!?".contains(fim) || (fim == ")" && !texto.contains("(")) || (fim == "]" && !texto.contains("[")) { texto.removeLast() }
            if coluna >= r.range.location, coluna < r.range.location + (texto as NSString).length { return URL(string: texto) }
        }
        return nil
    }
}

extension Nucleo {
    /// Abre a outra CLI na mesma pasta com a conversa desta (que continua aberta).
    public func passar(_ sessao: String, para: String, recado: String) async throws -> Sessao {
        try await enviar("POST", "/sessions/\(Nucleo.codificar(sessao))/passar", json: ["para": para, "nota": recado])
    }

    public func conversaParaCopiar(_ sessao: String) async throws -> ConversaParaCopiar { try await get("/sessions/\(Nucleo.codificar(sessao))/conversa") }
}
