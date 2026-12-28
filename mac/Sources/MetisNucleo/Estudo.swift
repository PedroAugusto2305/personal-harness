import Foundation

// Etapa 9b: o Estudo. Os planos (projetos do Brain com cronograma), o mapa do que você sabe, a proposta do
// agente de estudo, o NotebookLM e o Pomodoro. A tela só desenha o que sai daqui.

/// O placar do estudo (`GET /estudo`).
public struct ResumoDoEstudo: Codable, Sendable, Equatable {
    public struct Dia: Codable, Sendable, Equatable { public var day: String; public var minutes: Double }
    public struct PlanoAtivo: Codable, Sendable, Equatable { public var nome: String; public var semana_atual: SemanaDoPlano? }

    public var today: Double
    public var floor: Double
    public var week: [Dia]
    public var week_total: Double
    public var streak: Int
    public var rest_day: Bool
    public var risk: Bool
    public var vencidos: Int?
    public var semana_atual: SemanaDoPlano?
    /// O agente conectado aos botões do Estudo (vazio: nenhum).
    public var agente: String?
    /// O plano em foco (vazio: nenhum ativo) e os ativos.
    public var foco: String?
    public var planos: [PlanoAtivo]?
    public var por_plano: [String: Double]?

    /// Quanto do piso do dia já foi (0 a 1).
    public var parteDoPiso: Double { min(1, today / max(1, floor)) }
}

/// Uma semana do cronograma.
public struct SemanaDoPlano: Codable, Sendable, Equatable, Identifiable {
    public var numero: Int
    public var inicio: String?
    public var fim: String?
    public var foco: String
    public var entrega: String?
    public var atual: Bool?
    public var id: Int { numero }
}

/// Uma semana em edição, sem o número (o núcleo numera pela data).
public struct SemanaEmEdicao: Codable, Sendable, Equatable {
    public var inicio: String
    public var fim: String
    public var foco: String
    public var entrega: String

    public init(inicio: String, fim: String, foco: String = "", entrega: String = "") { (self.inicio, self.fim, self.foco, self.entrega) = (inicio, fim, foco, entrega) }
    public init(_ s: SemanaDoPlano) { self.init(inicio: s.inicio ?? "", fim: s.fim ?? "", foco: s.foco, entrega: s.entrega ?? "") }

    var corpo: [String: Any] { ["inicio": inicio, "fim": fim, "foco": foco, "entrega": entrega] }

    /// A próxima semana da lista: sete dias depois da última, ou a partir do começo do plano.
    public static func seguinte(_ lista: [SemanaEmEdicao], inicioDoPlano: String?, hoje: String = DiaIso.hoje()) -> SemanaEmEdicao {
        let inicio = lista.last.flatMap { DiaIso.somar($0.inicio, 7) } ?? inicioDoPlano.flatMap { DiaIso.data($0) == nil ? nil : $0 } ?? hoje
        return SemanaEmEdicao(inicio: inicio, fim: lista.last.flatMap { DiaIso.somar($0.fim, 7) } ?? DiaIso.somar(inicio, 6) ?? inicio)
    }
}

/// Os dias em `AAAA-MM-DD`, no fuso do Mac.
public enum DiaIso {
    public static func data(_ iso: String, _ cal: Calendar = .current) -> Date? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        return iso.count == 10 && p.count == 3 ? cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }
    public static func iso(_ d: Date, _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public static func hoje() -> String { iso(Date()) }
    public static func somar(_ iso: String, _ dias: Int, _ cal: Calendar = .current) -> String? { data(iso, cal).flatMap { cal.date(byAdding: .day, value: dias, to: $0) }.map { self.iso($0, cal) } }
    /// 16/11
    public static func curto(_ iso: String?) -> String { iso.map { data($0) == nil ? ($0.nadaSeVazio ?? "sem data") : "\($0.suffix(2))/\($0.dropFirst(5).prefix(2))" } ?? "sem data" }
    /// 16/11/2026
    public static func inteiro(_ iso: String?) -> String { iso.map { data($0) == nil ? ($0.nadaSeVazio ?? "sem data") : "\(curto($0))/\($0.prefix(4))" } ?? "sem data" }
}

/// Um plano de estudos: um projeto do Brain com o cronograma na nota.
public struct PlanoDeEstudo: Codable, Sendable, Equatable, Identifiable {
    public var nome: String
    public var caminho: String?
    /// `ativo` ou `inativo`.
    public var estado: String
    public var em_foco: Bool
    public var tema: String
    public var inicio: String
    public var fim: String
    public var semanas: Int
    public var semanas_com_foco: Int?
    public var semana_atual: SemanaDoPlano?
    public var objetivo: String?
    public var conceitos: Int?
    public var estudados: Int?
    public var vencidos: Int?
    public var minutos_semana: Double?
    public var reiniciado: String?
    /// As conversas de estudo abertas deste plano (o reinício encerra).
    public var conversas: Int?
    public var nivel: String?
    public var horas_semana: String?
    /// Só na lista: `gerando`, `pronta` ou vazia.
    public var proposta: String?
    /// Só ao pedir um plano.
    public var cronograma: [SemanaDoPlano]?

    public var id: String { nome }
    public var ativo: Bool { estado == "ativo" }

    /// Dá para recomeçar as datas quando hoje já passou da semana 1.
    public func podeRecomecar(hoje: String = DiaIso.hoje()) -> Bool {
        guard semanas > 0 else { return false }
        return semana_atual.map { $0.numero > 1 } ?? (!inicio.isEmpty && inicio < hoje)
    }

    /// As horas por semana, em minutos (nil: o plano não diz).
    public var metaDaSemana: Double? { horas_semana.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }.flatMap { $0 > 0 ? $0 * 60 : nil } }

    /// Quanto do cronograma já passou (0 a 1).
    public func andado(hoje: String = DiaIso.hoje()) -> Double {
        let lista = cronograma ?? []
        return lista.isEmpty ? 0 : Double(lista.count { ($0.fim ?? "") < hoje && !($0.fim ?? "").isEmpty }) / Double(lista.count)
    }
}

public struct RascunhoDePlano: Sendable, Equatable {
    public var nome = ""
    public var tema = ""
    public var inicio: String
    public var fim: String
    public var objetivo = ""
    public var nivel = ""
    public var horas = ""

    /// Um plano novo: oito semanas a partir de hoje.
    public init(hoje: String = DiaIso.hoje()) {
        inicio = hoje
        fim = DiaIso.somar(hoje, 8 * 7 - 1) ?? hoje
    }

    public init(_ p: PlanoDeEstudo) {
        (nome, tema, inicio, fim, objetivo, nivel, horas) = (p.nome, p.tema, p.inicio, p.fim, p.objetivo ?? "", p.nivel ?? "", p.horas_semana ?? "")
    }

    public var pronto: Bool { !nome.vazio && DiaIso.data(inicio) != nil && DiaIso.data(fim) != nil && inicio <= fim }
    var corpo: [String: Any] { ["tema": tema, "inicio": inicio, "fim": fim, "objetivo": objetivo, "nivel": nivel, "horas_semana": horas.replacingOccurrences(of: ",", with: ".")] }
}

public struct ReinicioDoPlano: Codable, Sendable, Equatable {
    public struct Datas: Codable, Sendable, Equatable { public var de: [String]; public var para: [String] }
    public var nome: String
    public var historico_titulo: String
    public var conceitos: Int
    public var conversas_encerradas: Int
    public var datas: Datas?

    public var recado: String {
        ["\(nome) recomeçou do zero: \(Texto.plural(conceitos, "conceito", "conceitos")) sem progresso", datas.map { "semana 1 a partir de \(DiaIso.curto($0.para.first))" },
         conversas_encerradas > 0 ? Texto.plural(conversas_encerradas, "conversa encerrada", "conversas encerradas") : nil].compactMap { $0 }.joined(separator: ", ") + ". O de antes ficou na nota de histórico."
    }
}

// MARK: - A proposta do agente

public struct PropostaDeCronograma: Codable, Sendable, Equatable {
    public struct Semana: Codable, Sendable, Equatable {
        public var inicio: String
        public var fim: String
        public var foco: String
        public var entrega: String
        /// As semanas do plano que cruzam estas datas.
        public var atual: [SemanaEmEdicao]
        public var igual: Bool
        /// Troca o que o Pedro escreveu à mão, ou mudou depois da proposta: vem desmarcada.
        public var do_pedro: Bool
        public var mudou_depois: Bool
        public var marcada: Bool
    }
    public struct Sobra: Codable, Sendable, Equatable {
        public var inicio: String, fim: String, foco: String, entrega: String, do_pedro: Bool
    }
    public var plano: String
    public var autor: String
    public var criada: Double
    public var pedido: String
    public var resumo: String
    public var semanas: [Semana]
    public var sobram: [Sobra]

    public var chave: String { "\(plano):\(criada)" }
    public var mudancas: Int { semanas.count { !$0.igual } }
}

public struct SituacaoDaProposta: Codable, Sendable, Equatable {
    /// `nenhuma`, `gerando`, `erro` ou `pronta`.
    public var estado: String
    public var erro: String?
    public var proposta: PropostaDeCronograma?
    public var pronta: PropostaDeCronograma? { estado == "pronta" ? proposta : nil }
}

/// A revisão da proposta: o que entra, com as suas edições.
public struct RevisaoDaProposta: Sendable, Equatable {
    public struct Linha: Sendable, Equatable {
        public var semana: SemanaEmEdicao
        public var entra: Bool
        public let origem: PropostaDeCronograma.Semana
        public var editada: Bool { semana != SemanaEmEdicao(inicio: origem.inicio, fim: origem.fim, foco: origem.foco, entrega: origem.entrega) }
        /// O que o plano tem hoje nessas datas e o que acontece com ele.
        public var hoje: String? {
            if origem.igual, !editada { return nil }
            guard !origem.atual.isEmpty else { return "Semana nova: o plano não tem nada nessas datas." }
            return "Hoje: " + origem.atual.map { ($0.foco.nadaSeVazio ?? "sem foco") + ($0.entrega.isEmpty ? "" : " · \($0.entrega)") }.joined(separator: "; ") + (entra ? ". Será trocada." : ". Fica como está.")
        }
    }

    public let chave: String
    public var linhas: [Linha]
    /// As semanas do plano que a proposta não cobre e que você mandou tirar (pelo começo).
    public var tirar: Set<String> = []

    public init(_ p: PropostaDeCronograma) {
        chave = p.chave
        linhas = p.semanas.map { Linha(semana: SemanaEmEdicao(inicio: $0.inicio, fim: $0.fim, foco: $0.foco, entrega: $0.entrega), entra: $0.marcada, origem: $0) }
    }

    public var entram: [SemanaEmEdicao] { linhas.filter(\.entra).map(\.semana) }
    public var aplicavel: Bool { !entram.isEmpty || !tirar.isEmpty }
    public mutating func marcar(_ todas: Bool) { for i in linhas.indices { linhas[i].entra = todas } }
}

// MARK: - O que você sabe

public struct Conceito: Codable, Sendable, Equatable, Identifiable {
    public var titulo: String
    public var caminho: String
    /// De 0 (não vi) a 4 (consigo ensinar).
    public var dominio: Int
    public var confianca_media: Double?
    public var calibracao: Double?
    public var proxima_revisao: String?
    public var vencido: Bool
    public var acertos: Int
    public var erros: Int
    public var semana: JSONValor?
    public var id: String { caminho }

    public static let dominios = ["não vi", "ouvi falar", "entendo com ajuda", "faço sozinho", "consigo ensinar"]
    public var nivel: Int { min(4, max(0, dominio)) }
    public var respostas: Int { acertos + erros }

    /// O medido: a taxa de acerto das respostas; sem resposta, o domínio marcado.
    public var medido: Double { respostas > 0 ? Double(acertos) / Double(respostas) : Double(nivel) / 4 }
    /// O que você achava: a confiança média das mesmas respostas.
    public var achava: Double? { respostas > 0 ? confianca_media.map { min(1, max(0, ($0 - 1) / 4)) } : nil }
    /// O que vale dizer da barra, e se é para chamar atenção.
    public var recado: String? {
        if vencido { return "revisar hoje" }
        let diferenca = achava.map { $0 - medido } ?? 0
        return diferenca >= 0.25 ? "achava que sabia mais" : diferenca <= -0.25 ? "sabe mais do que acha" : nil
    }
    public var detalhe: String {
        [Conceito.dominios[nivel], respostas > 0 ? "\(Texto.plural(acertos, "acerto", "acertos")) e \(Texto.plural(erros, "erro", "erros"))" : "sem resposta registrada",
         achava.map { "você achava \(Int(($0 * 100).rounded()))%" }, "revisão \(vencido ? "hoje" : proxima_revisao.map(DiaIso.curto) ?? "sem data")"].compactMap { $0 }.joined(separator: " · ")
    }

    var numeroDaSemana: Int? { switch semana { case .numero(let n): Int(n); case .texto(let t): Int(t); default: nil } }
}

public struct MapaDoEstudo: Codable, Sendable, Equatable {
    public struct Resumo: Codable, Sendable, Equatable { public var total: Int; public var vencidos: Int; public var calibracao_media: Double? }
    public var projeto: String
    public var conceitos: [Conceito]
    public var resumo: Resumo

    /// Os que valem a barra no Hoje: os vencidos, os da semana e os mais descalibrados.
    public func destaques(semana: Int?, limite: Int = 7) -> [Conceito] {
        let peso = { (c: Conceito) in (c.vencido ? 8.0 : 0) + (semana != nil && c.numeroDaSemana == semana ? 4 : 0) + (c.respostas > 0 ? 2 : 0) + abs(c.achava.map { $0 - c.medido } ?? 0) }
        return Array(conceitos.sorted { peso($0) != peso($1) ? peso($0) > peso($1) : $0.titulo.localizedCompare($1.titulo) == .orderedAscending }.prefix(limite))
    }

    /// Do que você ensina ao que não viu, com os vencidos na frente.
    public var porDominio: [(nivel: Int, conceitos: [Conceito])] {
        (0...4).reversed().compactMap { n in
            let lista = conceitos.filter { $0.nivel == n }.sorted { $0.vencido != $1.vencido ? $0.vencido : $0.titulo.localizedCompare($1.titulo) == .orderedAscending }
            return lista.isEmpty ? nil : (n, lista)
        }
    }

    public var calibracao: String {
        guard let c = resumo.calibracao_media else { return "sem dado" }
        return c < 0.2 ? "calibrada" : c < 0.4 ? "um pouco descalibrada" : "descalibrada"
    }
}

public enum SessaoDeEstudo: String, Sendable, CaseIterable {
    case medir, aprender, praticar, revisar, conversa, planejar
}

public enum Estudo {
    /// 35 → "35 min"; 250 → "4 h 10"; 120 → "2 h".
    public static func minutos(_ total: Double) -> String {
        let m = Int(total.rounded())
        return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h " + String(format: "%02d", m % 60)
    }

    /// Os cinco degraus da confiança (o núcleo registra de 1 a 5).
    public static let confiancas = [10, 30, 50, 70, 90]

    /// A resposta que vai ao agente de estudo, e o resumo que fica na nota.
    public static func responder(_ p: PerguntaDaNota, nota: String, opcao: Int, confianca: Int, raciocinio: String) -> (mensagem: String, resumo: String) {
        let letra = String(UnicodeScalar(UInt8(65 + opcao))), nivel = min(5, max(1, Int((Double(confianca) / 25).rounded()) + 1)), razao = raciocinio.trimmingCharacters(in: .whitespacesAndNewlines)
        let mensagem = ["Minha resposta à pergunta «\(p.pergunta)» (nota \(nota)): \(letra)) \(p.opcoes[opcao].texto).", "Confiança: \(nivel) de 5 (\(confianca)%).", razao.nadaSeVazio.map { "Raciocínio: \($0)" }].compactMap { $0 }.joined(separator: " ")
        return (mensagem, "\(letra) · confiança \(confianca)%" + (razao.isEmpty ? "" : " · \(razao)"))
    }
}

// MARK: - Pomodoro

/// O relógio do foco: cada foco terminado vira um bloco no núcleo, que escreve na nota do dia do Brain.
public struct Pomodoro: Codable, Sendable, Equatable {
    public enum Fase: String, Codable, Sendable { case parado, foco, pausa }
    /// O que contar no núcleo.
    public struct Bloco: Sendable, Equatable { public var minutos: Double; public var assunto: String; public var plano: String }

    public var fase: Fase = .parado
    public var comecou: Date?
    public var acaba: Date?
    public var assunto = ""
    /// O plano em foco quando o foco começou: o bloco vai para ele.
    public var plano = ""
    public var foco = 25
    public var pausa = 5

    public static let duracoes = [(25, 5), (50, 10), (15, 3)]

    public init() {}

    public var correndo: Bool { fase != .parado }
    public func resta(_ agora: Date = Date()) -> TimeInterval { acaba.map { max(0, $0.timeIntervalSince(agora)) } ?? Double(foco * 60) }
    public func rotulo(_ agora: Date = Date()) -> String {
        let s = Int(resta(agora).rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    public mutating func comecar(_ assunto: String, plano: String, agora: Date = Date()) {
        (fase, comecou, acaba) = (.foco, agora, agora.addingTimeInterval(Double(foco * 60)))
        self.assunto = assunto.trimmingCharacters(in: .whitespacesAndNewlines)
        self.plano = plano
    }

    /// Passou da hora? O foco vira pausa e devolve o bloco para contar; a pausa acaba.
    public mutating func andar(_ agora: Date = Date()) -> (acabou: Fase, bloco: Bloco?)? {
        guard let acaba, agora >= acaba else { return nil }
        if fase == .foco {
            let bloco = Bloco(minutos: Double(foco), assunto: assunto, plano: plano)
            // O Mac dormiu durante a pausa inteira: ela também já passou.
            let fim = acaba.addingTimeInterval(Double(pausa * 60))
            if agora >= fim { (fase, comecou, self.acaba) = (.parado, nil, nil) } else { (fase, comecou, self.acaba) = (.pausa, acaba, fim) }
            return (.foco, bloco)
        }
        (fase, comecou, self.acaba) = (.parado, nil, nil)
        return (.pausa, nil)
    }

    /// Para antes da hora: foco de 5 minutos ou mais conta, pelo tempo feito.
    public mutating func parar(_ agora: Date = Date()) -> Bloco? {
        defer { (fase, comecou, acaba) = (.parado, nil, nil) }
        guard fase == .foco, let comecou else { return nil }
        let feitos = agora.timeIntervalSince(comecou) / 60
        return feitos >= 5 ? Bloco(minutos: min(Double(foco), feitos), assunto: assunto, plano: plano) : nil
    }
}

public struct BlocoDeEstudo: Codable, Sendable, Equatable {
    public var minutes: Double?
    public var plano: String?
    public var note: String?
}

// MARK: - NotebookLM

public struct CadernoEscolhido: Codable, Sendable, Equatable { public var id: String; public var titulo: String; public var url: String }

/// O NotebookLM pelo CLI do notebooklm-py.
public struct SituacaoDoNotebook: Codable, Sendable, Equatable {
    public struct Entrada: Codable, Sendable, Equatable { public var rodando: Bool; public var ok: Bool?; public var erro: String?; public var navegador: String? }
    public var instalado: Bool
    public var versao_ok: Bool
    public var logado: Bool
    public var erro: String?
    public var entrando: Entrada?
    public var caderno: CadernoEscolhido?

    /// O que dizer enquanto não está ligado à conversa (nil: está).
    public var recado: String? {
        if logado { return nil }
        if entrando?.rodando == true { return "Entre na sua conta do Google na janela do \(entrando?.navegador == "chrome" ? "Chrome" : "Chromium") que abriu. A MÊTIS confere sozinha." }
        if entrando?.ok == false { return "O login não terminou: \(entrando?.erro ?? "sem detalhe")" }
        // Instalado e em dia, o que falta é só entrar: o erro cru do CLI (um arquivo que não existe) não ajuda.
        return instalado && versao_ok ? "Entre para o agente de estudo responder com base num caderno." : erro ?? "O NotebookLM não está ligado à conversa."
    }
    public var podeEntrar: Bool { !logado && instalado && versao_ok && entrando?.rodando != true }
}

public struct Caderno: Codable, Sendable, Equatable, Identifiable { public var id: String; public var titulo: String; public var url: String? }

public struct DetalheDoCaderno: Codable, Sendable, Equatable {
    public struct Fonte: Codable, Sendable, Equatable, Identifiable {
        public var id: String, titulo: String
        public var tipo: String?, url: String?
        public var rotulo: String {
            ["pdf": "PDF", "youtube": "YouTube", "web_page": "site", "website": "site", "url": "site", "text": "texto", "pasted_text": "texto", "google_docs": "Docs", "google_slides": "Slides", "audio": "áudio", "video": "vídeo", "image": "imagem"][tipo ?? ""] ?? tipo ?? "fonte"
        }
    }
    public var id: String
    public var fontes: [Fonte]
    public var resumo: String
    public var topicos: [String]
}

// MARK: - Rotas

extension Nucleo {
    public func estudo() async throws -> ResumoDoEstudo { try await get("/estudo") }
    public func mapaDoEstudo() async throws -> MapaDoEstudo { try await get("/estudo/mapa") }
    public func conectarAoEstudo(_ agente: String) async throws { try await enviar("PUT", "/estudo/agente", json: ["id": agente]) }
    public func focarPlano(_ nome: String) async throws { try await enviar("PUT", "/estudo/foco", json: ["plano": nome]) }
    public func contar(_ b: Pomodoro.Bloco) async throws -> BlocoDeEstudo {
        try await enviar("POST", "/estudo/blocos", json: ["minutos": (b.minutos * 10).rounded() / 10, "assunto": b.assunto, "plano": b.plano.nadaSeVazio ?? NSNull()])
    }
    public func criarConceito(_ nome: String) async throws -> Conceito { try await enviar("POST", "/estudo/conceitos", json: ["nome": nome]) }

    /// Abre uma conversa de estudo: com o agente conectado ou o pedido, no plano em foco ou no dito.
    public func estudar(_ tipo: SessaoDeEstudo, conceito: String? = nil, plano: String? = nil, agente: String? = nil) async throws -> Sessao {
        try await enviar("POST", "/estudo/sessao", json: ["tipo": tipo.rawValue, "conceito": conceito ?? NSNull(), "plano": plano ?? NSNull(), "agente": agente ?? NSNull()])
    }

    private func plano(_ nome: String) -> String { "/estudo/planos/\(Nucleo.codificar(nome))" }
    public func planosDeEstudo() async throws -> (planos: [PlanoDeEstudo], foco: String) {
        struct R: Decodable { var planos: [PlanoDeEstudo]; var foco: String }
        let r: R = try await get("/estudo/planos")
        return (r.planos, r.foco)
    }
    public func planoDeEstudo(_ nome: String) async throws -> PlanoDeEstudo { try await get(plano(nome)) }
    public func criar(_ r: RascunhoDePlano) async throws -> PlanoDeEstudo { try await enviar("POST", "/estudo/planos", json: r.corpo.merging(["nome": r.nome.trimmingCharacters(in: .whitespacesAndNewlines)]) { $1 }) }
    public func gravar(_ r: RascunhoDePlano) async throws -> PlanoDeEstudo { try await enviar("PATCH", plano(r.nome), json: r.corpo) }
    @discardableResult
    public func ativarPlano(_ nome: String, _ ativo: Bool) async throws -> PlanoDeEstudo { try await enviar("PUT", plano(nome) + "/estado", json: ["ativo": ativo]) }
    @discardableResult
    public func gravarCronograma(_ nome: String, _ semanas: [SemanaEmEdicao]) async throws -> PlanoDeEstudo { try await enviar("PUT", plano(nome) + "/cronograma", json: ["semanas": semanas.map(\.corpo)]) }
    /// A pasta vai para o arquivo do vault; nada é apagado.
    public func excluirPlano(_ nome: String) async throws { try await enviar("DELETE", plano(nome)) }
    public func reiniciarPlano(_ nome: String, datas: Bool) async throws -> ReinicioDoPlano { try await enviar("POST", plano(nome) + "/reiniciar", json: ["recomecar": datas]) }

    public func proposta(_ nome: String) async throws -> SituacaoDaProposta { try await get(plano(nome) + "/proposta") }
    @discardableResult
    public func pedirProposta(_ nome: String, pedido: String) async throws -> SituacaoDaProposta { try await enviar("POST", plano(nome) + "/proposta", json: ["pedido": pedido]) }
    @discardableResult
    public func aplicar(_ r: RevisaoDaProposta, plano nome: String) async throws -> PlanoDeEstudo {
        try await enviar("POST", plano(nome) + "/proposta/aplicar", json: ["semanas": r.entram.map(\.corpo), "tirar": r.tirar.sorted()])
    }
    public func descartarProposta(_ nome: String) async throws { try await enviar("DELETE", plano(nome) + "/proposta") }

    private func longo(_ caminho: String) -> URLRequest {
        var p = pedido("GET", caminho)
        p.timeoutInterval = 90 // o CLI do NotebookLM vai à rede
        return p
    }
    public func notebook(conferir: Bool = false) async throws -> SituacaoDoNotebook { try JSONDecoder().decode(SituacaoDoNotebook.self, from: try await enviar(longo("/estudo/notebooklm\(conferir ? "?fresh=true" : "")"))) }
    public func cadernos(conferir: Bool = false) async throws -> [Caderno] { try JSONDecoder().decode([Caderno].self, from: try await enviar(longo("/estudo/notebooklm/cadernos\(conferir ? "?fresh=true" : "")"))) }
    public func caderno(_ id: String) async throws -> DetalheDoCaderno { try JSONDecoder().decode(DetalheDoCaderno.self, from: try await enviar(longo("/estudo/notebooklm/cadernos/\(Nucleo.codificar(id))"))) }
    public func escolherCaderno(_ id: String, titulo: String) async throws -> CadernoEscolhido { try await enviar("PUT", "/estudo/notebooklm/caderno", json: ["id": id, "titulo": titulo]) }
    public func entrarNoNotebook() async throws { try await enviar("POST", "/estudo/notebooklm/entrar") }
}
