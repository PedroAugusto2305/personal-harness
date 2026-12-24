import Foundation

/// `GET /uso/modelos?dias=N`: tokens e custo equivalente em API por modelo, dia e projeto, lidos dos registros das
/// CLIs. A barra de status e o Início usam o de hoje; Ajustes → Contas e uso, o período inteiro.
public struct UsoDosModelos: Codable, Sendable, Equatable {
    public struct Modelo: Codable, Sendable, Equatable, Identifiable {
        public var provedor: String
        public var modelo: String
        public var nome: String
        public var custo: Double
        public var tokens: Int
        public var respostas: Int?
        public var sessoes: Int?
        public var entrada: Int?
        public var saida: Int?
        public var cache_5m: Int?
        public var cache_1h: Int?
        public var cache_lido: Int?

        public var id: String { "\(provedor):\(modelo)" }
        public var familia: Familia { Familia.de(nome, provedor: provedor) }
        public var gravado: Int { (cache_5m ?? 0) + (cache_1h ?? 0) }
        /// O Codex registra só o total: não há entrada e saída para mostrar.
        public var soOTotal: Bool { provedor == "codex" && (entrada ?? 0) == 0 && (saida ?? 0) == 0 }
    }

    public struct Total: Codable, Sendable, Equatable {
        public var custo: Double
        public var tokens: Int
        public var respostas: Int?
        public var sessoes: Int?
        public var saida: Int?
        public var cache_5m: Int?
        public var cache_1h: Int?
        public var cache_lido: Int?

        public var gravado: Int { (cache_5m ?? 0) + (cache_1h ?? 0) }
    }

    public struct Dia: Codable, Sendable, Equatable {
        public var dia: String
        public var modelos: [String: Double]?
        public var tokens_modelos: [String: Double]?
    }

    public struct Projeto: Codable, Sendable, Equatable {
        public var projeto: String
        public var custo: Double
        public var tokens: Int
        public var modelos: [String: Double]?

        /// Os dois modelos que mais pesaram.
        public var principais: String { (modelos ?? [:]).sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(2).map(\.key).joined(separator: ", ") }
    }

    public var por_modelo: [Modelo]
    public var atualizado: Double
    public var dias: Int?
    public var desde: String?
    public var ate: String?
    public var total: Total?
    public var hoje: Total?
    public var por_dia: [Dia]?
    public var por_projeto: [Projeto]?
    public var sem_preco: [String]?

    public func gasto(_ provedor: String) -> (custo: Double, tokens: Int) {
        por_modelo.filter { $0.provedor == provedor }.reduce((0, 0)) { ($0.0 + $1.custo, $0.1 + $1.tokens) }
    }

    /// O modelo que mais gastou e a parte dele no custo, de 0 a 100.
    public var maisGastou: (modelo: Modelo, parte: Int)? {
        guard let m = por_modelo.first(where: { $0.custo > 0 }) else { return nil }
        let todo = total?.custo ?? 0
        return (m, todo > 0 ? Int((m.custo / todo * 100).rounded()) : 0)
    }

    // MARK: - O gráfico

    /// A cor segue a família, nunca a posição: a mesma em qualquer período.
    public enum Familia: String, CaseIterable, Sendable {
        case opus = "Opus", sonnet = "Sonnet", haiku = "Haiku", fable = "Fable", codex = "Codex", outros = "Outros"

        public static func de(_ nome: String, provedor: String? = nil) -> Familia {
            let n = nome.lowercased()
            let daOpenAI = n.hasPrefix("gpt") || n.contains("codex") || (n.first == "o" && n.dropFirst().first?.isNumber == true)
            if provedor == "codex" || daOpenAI { return .codex }
            let primeira = nome.split(separator: " ").first.map(String.init) ?? ""
            return primeira == "Mythos" ? .fable : Familia(rawValue: primeira) ?? .outros
        }

        /// As mesmas do `usage.css`, conferidas para daltonismo e contraste nos fundos escuro e claro.
        public func cor(claro: Bool) -> String {
            switch self {
            case .opus: claro ? "#2a78d6" : "#3987e5"
            case .sonnet: claro ? "#eb6834" : "#d95926"
            case .haiku: claro ? "#1baf7a" : "#199e70"
            case .fable: claro ? "#eda100" : "#c98500"
            case .codex: claro ? "#6250d6" : "#9085e9"
            case .outros: claro ? "#8a8a8f" : "#8b8b93"
            }
        }
    }

    public enum Medida: String, CaseIterable, Sendable { case custo, tokens }

    public struct Barra: Sendable, Equatable, Identifiable {
        public var dia: String
        /// Na ordem das famílias, sem as que não apareceram no dia.
        public var partes: [Familia: Double]
        public var total: Double { partes.values.reduce(0, +) }
        public var id: String { dia }
    }

    public func barras(_ medida: Medida) -> [Barra] {
        (por_dia ?? []).map { d in
            var partes: [Familia: Double] = [:]
            for (nome, valor) in (medida == .custo ? d.modelos : d.tokens_modelos) ?? [:] where valor > 0 { partes[Familia.de(nome), default: 0] += valor }
            return Barra(dia: d.dia, partes: partes)
        }
    }

    /// As marcas do eixo, do zero à primeira que cobre o maior valor: de 3 a 6, em passos redondos (1, 2 ou 5 vezes uma potência de dez).
    public static func eixo(_ maior: Double) -> [Double] {
        guard maior > 0 else { return [0, 1] }
        let bruto = maior / 5, base = pow(10, floor(log10(bruto)))
        let passo = ([1, 2, 5, 10].first { $0 * base >= bruto * 0.9999 } ?? 10) * base
        return (0...Int((maior / passo * 0.9999).rounded(.up))).map { Double($0) * passo }
    }
}

extension Formato {
    /// A partir de mil dólares, sem os centavos: "US$ 1.234".
    public static func dolarCurto(_ v: Double) -> String { v >= 1000 ? "US$ " + milhar(Int(v.rounded())) : dolar(v) }

    public static func milhar(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "pt_BR")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// "2026-12-24" → "24/12".
    public static func diaCurto(_ iso: String) -> String {
        let p = iso.split(separator: "-")
        return p.count == 3 ? "\(p[2])/\(p[1])" : iso
    }

    /// Quando a janela do plano zera: "zera às 14:30", "zera amanhã às 09:00" ou "zera em 4 d 6 h".
    public static func zera(_ ts: Double?, agora: Date = Date()) -> String {
        guard let ts, ts > 0 else { return "" }
        let quando = Date(timeIntervalSince1970: ts), cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: quando)
        let hora = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        if cal.isDate(quando, inSameDayAs: agora) { return "zera às \(hora)" }
        if let amanha = cal.date(byAdding: .day, value: 1, to: agora), cal.isDate(quando, inSameDayAs: amanha) { return "zera amanhã às \(hora)" }
        return quando < agora ? "" : "zera em \(falta(ate: ts, agora: agora))"
    }
}

extension Nucleo {
    /// A primeira leitura de um mês de registros demora (uns 10 s neste Mac).
    public func usoDosModelos(dias: Int = 1) async throws -> UsoDosModelos {
        var p = pedido("GET", "/uso/modelos?dias=\(dias)")
        p.timeoutInterval = 90
        return try JSONDecoder().decode(UsoDosModelos.self, from: try await enviar(p))
    }
}
