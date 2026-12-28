import Foundation

/// O que roda, rodou e pode entrar numa automação: execuções, versões, catálogo, propostas e as rotas.
public enum EstadoDaExecucao: String, Sendable {
    case rodando, ok, erro, recusada, cancelada, pulada, interrompida
    public var rotulo: String { self == .cancelada ? "parada" : rawValue }
    /// Como o teste terminou, em frase.
    public var fimDoTeste: String {
        switch self {
        case .rodando: "Testando…"; case .ok: "Teste concluído"; case .erro: "O teste deu erro"; case .recusada: "O teste parou numa aprovação recusada"
        case .cancelada: "Teste parado por você"; case .pulada: "Teste pulado"; case .interrompida: "Teste interrompido"
        }
    }
    public var cor: String { switch self { case .ok: "ok"; case .erro: "err"; case .rodando: "run"; case .recusada: "warn"; default: "fnt" } }
}

public enum EstadoDoPasso: String, Sendable {
    case rodando, ok, erro, esperando, pulado, recusado
    public var rotulo: String { self == .esperando ? "esperando você" : rawValue }
    public var cor: String { switch self { case .ok: "ok"; case .erro: "err"; case .rodando: "run"; case .esperando: "wait"; case .recusado: "warn"; case .pulado: "fnt" } }
}

public struct ResumoDaExecucao: Sendable, Equatable, Identifiable {
    public var id: Int, automacao: String, teste: Bool, origem: String, versao: String, estado: EstadoDaExecucao
    public var comecou: Double, acabou: Double?, erro: String?, nota: String?

    init?(_ j: JSONEmOrdem?) {
        guard let j, let id = j["id"]?.numero else { return nil }
        (self.id, automacao, teste) = (Int(id), j["automation"]?.texto ?? "", j["mode"]?.texto == "teste")
        (origem, versao, estado) = (j["origem"]?.texto ?? "", j["versao"]?.corrido ?? "", j["status"]?.texto.flatMap(EstadoDaExecucao.init(rawValue:)) ?? .rodando)
        (comecou, acabou, erro, nota) = (j["started"]?.numero ?? 0, j["ended"]?.numero, j["error"]?.texto?.nadaSeVazio, j["nota"]?.texto?.nadaSeVazio)
    }

    public var modo: String { teste ? "teste" : "produção" }
    /// "Teste do rascunho" ou "v3, agendado".
    public var deOnde: String { teste ? "Teste do rascunho" : "\(versao), \(origem)" }
    /// O que deu errado numa linha: do rastro do Python ou do Node fica o nome do passo e a última linha, que é a causa.
    public var erroCurto: String? {
        guard let erro else { return nil }
        let linhas = erro.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard linhas.count > 1, let marca = linhas[0].range(of: "Traceback (most recent call last):"), let causa = linhas.last else { return linhas.first }
        return linhas[0][..<marca.lowerBound] + causa
    }
    public var durou: String { acabou.map { Relogio.duracao($0 - comecou) } ?? "" }
    /// "3,2 s", "rodando" ou como parou.
    public var resultado: String { estado == .rodando ? "rodando" : estado == .ok ? durou : estado.rotulo }
}

public struct PassoExecutado: Sendable, Equatable {
    public var estado: EstadoDoPasso, comecou: Double?, acabou: Double?, entrada: JSONEmOrdem?, saida: JSONEmOrdem?
    public var itens: Int, erro: String?, nota: String?, sessao: String?

    init?(_ j: JSONEmOrdem) {
        guard let e = j["status"]?.texto.flatMap(EstadoDoPasso.init(rawValue:)) else { return nil }
        (estado, comecou, acabou, entrada, saida) = (e, j["started"]?.numero, j["ended"]?.numero, j["entrada"]?.cheio, j["saida"]?.cheio)
        itens = j["itens"]?.numero.map { Int($0) } ?? Self.contar(saida)
        (erro, nota, sessao) = (j["erro"]?.texto?.nadaSeVazio, j["nota"]?.texto?.nadaSeVazio, j["sessao"]?.texto?.nadaSeVazio)
    }

    public static func contar(_ v: JSONEmOrdem?) -> Int { v.map { $0.itens?.count ?? 1 } ?? 0 }
    public static func rotulo(_ n: Int) -> String { "\(n) \(n == 1 ? "item" : "itens")" }
    public var durou: String { comecou.flatMap { c in acabou.map { Relogio.duracao($0 - c) } } ?? "" }
}

public struct ExecucaoDaAutomacao: Sendable, Equatable {
    public var resumo: ResumoDaExecucao
    public var desenho: DesenhoDaAutomacao
    public var passos: [String: PassoExecutado]

    init?(_ j: JSONEmOrdem) {
        guard let r = ResumoDaExecucao(j) else { return nil }
        (resumo, desenho) = (r, DesenhoDaAutomacao(j["flow"] ?? .nulo))
        passos = Dictionary(j["steps"]?.campos?.pares.compactMap { p in PassoExecutado(p.valor).map { (p.chave, $0) } } ?? []) { $1 }
    }

    /// O primeiro passo, na ordem do desenho, num estado.
    public func passo(_ e: EstadoDoPasso) -> String? { ([DesenhoDaAutomacao.gatilho] + desenho.passos.map(\.id)).first { passos[$0]?.estado == e } }
    public var prontos: Int { passos.values.filter { $0.estado != .rodando && $0.estado != .esperando }.count }
}

public struct ResumoDaAutomacao: Sendable, Equatable, Identifiable {
    public enum Situacao: Sendable { case erro, ativa, pausada, rascunho }
    public var id: String, nome: String, gatilho: GatilhoDaAutomacao?, ativa: Bool, publicada: Int?, mudou: Bool
    public var conectores: [String], ultima: ResumoDaExecucao?, alterado: Double, erro: String?

    init?(_ j: JSONEmOrdem) {
        guard let id = j["id"]?.texto else { return nil }
        (self.id, nome, gatilho) = (id, j["nome"]?.texto ?? id, j["gatilho"]?.campos.map { GatilhoDaAutomacao(campos: $0) })
        (ativa, publicada, mudou) = (j["ativa"]?.bool == true, j["publicada"]?.numero.map { Int($0) }, j["mudou"]?.bool == true)
        conectores = j["conectores"]?.itens?.compactMap(\.texto) ?? []
        (ultima, alterado, erro) = (ResumoDaExecucao(j["ultima"]), j["alterado"]?.numero ?? 0, j["erro"]?.texto?.nadaSeVazio)
    }

    public var situacao: Situacao { erro != nil ? .erro : ativa ? .ativa : publicada == nil ? .rascunho : .pausada }
    /// O que o ponto da lista diz.
    public var dica: String {
        let s = switch situacao { case .erro: "Não abre: o YAML tem um erro"; case .ativa: "Ativa: roda sozinha"; case .pausada: "Pausada"; case .rascunho: "Rascunho, nunca publicada" }
        return ([s] + (ultima.map { ["última \(Relogio.quando($0.comecou)), \($0.estado.rotulo)"] } ?? []) + (conectores.isEmpty ? [] : ["usa \(conectores.joined(separator: ", "))"])).joined(separator: " · ")
    }
}

public struct DetalheDaAutomacao: Sendable, Equatable {
    public struct Versao: Sendable, Equatable, Identifiable { public var id: String; public var numero: Int; public var quando: Double }
    public var resumo: ResumoDaAutomacao, rascunho: DesenhoDaAutomacao, publicada: DesenhoDaAutomacao?
    public var versoes: [Versao], diferenca: String, arquivo: String

    init?(_ j: JSONEmOrdem) {
        guard let r = ResumoDaAutomacao(j) else { return nil }
        (resumo, rascunho, publicada) = (r, DesenhoDaAutomacao(j["rascunho"] ?? .nulo), j["publicada_desenho"]?.cheio.map { DesenhoDaAutomacao($0) })
        versoes = j["versoes"]?.itens?.compactMap { v in v["hash"]?.texto.map { Versao(id: $0, numero: Int(v["number"]?.numero ?? 0), quando: v["when"]?.numero ?? 0) } } ?? []
        (diferenca, arquivo) = (j["diferenca"]?.texto ?? "", j["arquivo"]?.texto ?? "")
    }
}

// MARK: - Catálogo

public struct FerramentaDoCatalogo: Sendable, Equatable, Identifiable {
    public struct Argumento: Sendable, Equatable, Identifiable {
        public var id: String, tipo: String, descricao: String, opcoes: [String], obrigatorio: Bool
        /// Pede um campo de várias linhas.
        public var longo: Bool { id.lowercased().contains(/texto|mensagem|corpo|descri|conteudo|content|body|text|prompt|markdown/) }
    }
    public var nome: String, descricao: String, conta: String, contaNome: String, pessoas: Bool, argumentos: [Argumento]
    public var id: String { nome }

    init?(_ j: JSONEmOrdem) {
        guard let nome = j["nome"]?.texto else { return nil }
        (self.nome, conta, contaNome, pessoas) = (nome, j["conta"]?.texto ?? "", j["conta_nome"]?.texto ?? "", j["pessoas"]?.bool == true)
        // A conta já aparece no grupo: sai do começo da descrição.
        descricao = (j["descricao"]?.texto ?? "").replacing(/^\[[^\]]*\]\s*/, with: "")
        let pede = Set(j["esquema"]?["required"]?.itens?.compactMap(\.texto) ?? [])
        argumentos = j["esquema"]?["properties"]?.campos?.pares.map { p in
            let t = p.valor["type"]
            return Argumento(id: p.chave, tipo: t?.texto ?? t?.itens?.compactMap(\.texto).first { $0 != "null" } ?? "string", descricao: p.valor["description"]?.texto ?? "",
                             opcoes: p.valor["enum"]?.itens?.map(\.corrido) ?? [], obrigatorio: pede.contains(p.chave))
        } ?? []
    }

    /// `slack-pessoal__mensagem_para_mim` é `mensagem_para_mim`.
    public static func curto(_ nome: String) -> String { nome.range(of: "__").map { String(nome[$0.upperBound...]) } ?? nome }
    private static let daCasa = ["brain_buscar": "Buscar no Brain", "brain_ler": "Ler uma nota", "brain_precedentes": "Precedentes", "brain_conflitos": "Conflitos com decisões", "brain_sugestoes": "Sugestões de precedente",
                                 "tarefas": "Tarefas do kanban", "tarefa_mover": "Mover uma tarefa", "tarefa_nova": "Nova tarefa", "lembrete": "Lembrete no Slack"]
    /// "Mensagem para mim".
    public static func titulo(_ nome: String) -> String {
        if let t = daCasa[nome] { return t }
        let t = curto(nome).replacing(/[_-]+/, with: " ").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nome : t.prefix(1).uppercased() + t.dropFirst()
    }
    public var titulo: String { Self.titulo(nome) }

    /// A marca da conta (o desenho do serviço): `brain`, `metis`, `slack`…
    public static func marca(_ nome: String) -> String {
        if nome.hasPrefix("brain_") { return "brain" }
        guard let i = nome.range(of: "__") else { return "metis" }
        let conta = String(nome[..<i.lowerBound]), tipo = conta.split(separator: "-").first.map(String.init) ?? conta
        return ["slack", "clickup", "github", "notion", "google"].contains(tipo) ? tipo : Marcas.de("mcp", pistas: [conta])
    }
    public var grupo: (id: String, nome: String) { conta.isEmpty ? nome.hasPrefix("brain_") ? ("brain", "Brain") : ("metis", "MÊTIS") : (conta, contaNome.nadaSeVazio ?? conta) }

    /// As ferramentas por conta, na ordem em que vieram.
    public static func porConta(_ lista: [FerramentaDoCatalogo]) -> [(id: String, nome: String, ferramentas: [FerramentaDoCatalogo])] {
        var ordem: [(String, String)] = [], por: [String: [FerramentaDoCatalogo]] = [:]
        for f in lista { let g = f.grupo; if por[g.id] == nil { ordem.append(g) }; por[g.id, default: []].append(f) }
        return ordem.map { ($0.0, $0.1, por[$0.0]!) }
    }
}

public struct CatalogoDasAutomacoes: Sendable, Equatable {
    public struct AgenteDoCatalogo: Sendable, Equatable, Identifiable { public var id: String, nome: String, cli: String }
    public var ferramentas: [FerramentaDoCatalogo], agentes: [AgenteDoCatalogo]
    public init(ferramentas: [FerramentaDoCatalogo] = [], agentes: [AgenteDoCatalogo] = []) { (self.ferramentas, self.agentes) = (ferramentas, agentes) }
    init(_ j: JSONEmOrdem) {
        ferramentas = j["ferramentas"]?.itens?.compactMap(FerramentaDoCatalogo.init) ?? []
        // Outra CLI não fala com a central: a saída do passo não voltaria.
        agentes = j["agentes"]?.itens?.compactMap { a in a["id"]?.texto.map { AgenteDoCatalogo(id: $0, nome: a["nome"]?.texto ?? $0, cli: a["cli"]?.texto ?? "claude") } }.filter { ["claude", "codex"].contains($0.cli) } ?? []
    }
    public func ferramenta(_ nome: String) -> FerramentaDoCatalogo? { ferramentas.first { $0.nome == nome } }
}

public struct PropostaDeAutomacao: Sendable, Equatable {
    public struct Revisar: Sendable, Equatable { public var passo: String, motivo: String }
    public var nome: String, desenho: DesenhoDaAutomacao, explicacao: String, revisar: [Revisar]
    init(_ j: JSONEmOrdem) {
        desenho = DesenhoDaAutomacao(j["proposta"] ?? .nulo)
        (nome, explicacao) = (j["nome"]?.texto?.nadaSeVazio ?? desenho.nome, j["explicacao"]?.texto ?? "")
        revisar = j["revisar"]?.itens?.map { Revisar(passo: $0["passo"]?.texto ?? "", motivo: $0["motivo"]?.texto ?? "") } ?? []
    }
}

public struct EstrategiaDeAgentes: Sendable, Equatable, Identifiable {
    public struct Parametro: Sendable, Equatable, Identifiable { public var id: String, rotulo: String, tipo: String, padrao: JSONEmOrdem }
    public var id: String, nome: String, descricao: String, parametros: [Parametro]
    init?(_ j: JSONEmOrdem) {
        guard let id = j["id"]?.texto else { return nil }
        (self.id, nome, descricao) = (id, j["nome"]?.texto ?? id, j["descricao"]?.texto ?? "")
        parametros = j["parametros"]?.itens?.compactMap { p in p["nome"]?.texto.map { Parametro(id: $0, rotulo: p["rotulo"]?.texto ?? $0, tipo: p["tipo"]?.texto ?? "texto", padrao: p["padrao"] ?? .texto("")) } } ?? []
    }
    public var simbolo: String { ["explorar-e-construir": "point.topleft.down.to.point.bottomright.curvepath", "planejar-e-executar": "list.bullet.indent", "melhor-de-n": "arrow.triangle.branch", "portao-de-revisao": "checkmark.seal"][id] ?? "point.topleft.down.to.point.bottomright.curvepath" }
}

// MARK: - Ver os dados

/// Os dados de um passo como tabela. Uma lista de objetos vira linhas; num objeto, cada lista vira uma tabela à parte.
public struct TabelaDeDados: Sendable, Equatable {
    public var titulo: String?, colunas: [String], linhas: [[String]], numericas: Set<Int>

    public static func de(_ v: JSONEmOrdem) -> [TabelaDeDados]? {
        func linhas(_ v: JSONEmOrdem) -> [JSONEmOrdem.Campos]? { v.itens.flatMap { l in let c = l.compactMap(\.campos); return !l.isEmpty && c.count == l.count ? c : nil } }
        if let l = linhas(v) { return [TabelaDeDados(nil, l)] }
        guard let c = v.campos, !c.pares.isEmpty else { return nil }
        let soltos = c.pares.filter { linhas($0.valor) == nil }
        return (soltos.isEmpty ? [] : [TabelaDeDados(nil, [.init(soltos)])]) + c.pares.compactMap { p in linhas(p.valor).map { TabelaDeDados(p.chave, $0) } }
    }

    private init(_ titulo: String?, _ objetos: [JSONEmOrdem.Campos]) {
        var ordem: [String] = [], vistas: Set<String> = []
        for o in objetos { for k in o.chaves where vistas.insert(k).inserted { ordem.append(k) } }
        self.titulo = titulo
        colunas = ordem
        linhas = objetos.map { o in ordem.map { o[$0]?.corrido ?? "" } }
        numericas = Set(ordem.indices.filter { i in objetos.contains { $0[ordem[i]]?.numero != nil } && objetos.allSatisfy { ($0[ordem[i]]?.cheio).map { $0.numero != nil } ?? true } })
    }
}

public enum Relogio {
    /// "hoje 08:30", "ontem 20:50", "sex 06/11 08:30".
    public static func quando(_ epoch: Double?, agora: Date = Date(), _ cal: Calendar = .current) -> String {
        guard let epoch, epoch > 0 else { return "" }
        let d = Date(timeIntervalSince1970: epoch), c = cal.dateComponents([.hour, .minute, .day, .month, .weekday], from: d), hora = String(format: "%02d:%02d", c.hour!, c.minute!)
        if cal.isDate(d, inSameDayAs: agora) { return "hoje \(hora)" }
        if let o = cal.date(byAdding: .day, value: -1, to: agora), cal.isDate(d, inSameDayAs: o) { return "ontem \(hora)" }
        return "\(["dom", "seg", "ter", "qua", "qui", "sex", "sáb"][c.weekday! - 1]) \(String(format: "%02d/%02d", c.day!, c.month!)) \(hora)"
    }

    /// "340 ms", "3,2 s", "2 min 05 s", "1 h 20 min".
    public static func duracao(_ s: Double?) -> String {
        guard let s, s >= 0 else { return "" }
        if s < 1 { return "\(Int((s * 1000).rounded())) ms" }
        if s < 60 { return "\(String(format: s < 10 ? "%.1f" : "%.0f", s).replacingOccurrences(of: ".", with: ",")) s" }
        let m = Int(s) / 60
        return m < 60 ? "\(m) min \(String(format: "%02d", Int(s) % 60)) s" : "\(m / 60) h \(String(format: "%02d", m % 60)) min"
    }
}

// MARK: - Rotas

extension Nucleo {
    /// O catálogo pergunta a cada conector e a proposta espera o Claude: `espera` é o limite em segundos.
    @discardableResult
    private func emOrdem(_ metodo: String, _ caminho: String, _ corpo: JSONEmOrdem? = nil, espera: Double = 20) async throws -> JSONEmOrdem {
        var p = pedido(metodo, caminho, corpo: corpo.map { Data($0.escrever().utf8) } ?? (metodo == "GET" ? nil : Data("{}".utf8)))
        p.timeoutInterval = espera
        return JSONEmOrdem.ler(try await enviar(p)) ?? .nulo
    }
    private func ler<T>(_ v: T?) throws -> T { if let v { v } else { throw ErroNucleo.http(200, "O núcleo respondeu de um jeito que a MÊTIS não entende.") } }
    private func rota(_ id: String, _ resto: String = "") -> String { "/automacoes/\(Nucleo.codificar(id))\(resto)" }
    private func numero(_ j: JSONEmOrdem) throws -> Int { try ler(j["execucao"]?.numero.map { Int($0) }) }

    public func automacoes() async throws -> [ResumoDaAutomacao] { try await emOrdem("GET", "/automacoes").itens?.compactMap(ResumoDaAutomacao.init) ?? [] }
    public func automacao(_ id: String) async throws -> DetalheDaAutomacao { try ler(DetalheDaAutomacao(try await emOrdem("GET", rota(id)))) }
    public func catalogoDasAutomacoes() async throws -> CatalogoDasAutomacoes { CatalogoDasAutomacoes(try await emOrdem("GET", "/automacoes/catalogo", espera: 60)) }
    public func criarAutomacao(_ nome: String) async throws -> ResumoDaAutomacao { try ler(ResumoDaAutomacao(try await emOrdem("POST", "/automacoes", .objeto(["nome": .texto(nome)])))) }
    public func salvarAutomacao(_ id: String, _ d: DesenhoDaAutomacao) async throws -> ResumoDaAutomacao { try ler(ResumoDaAutomacao(try await emOrdem("PUT", rota(id), .objeto(["desenho": d.json])))) }
    /// Sai da lista e para de rodar; os arquivos vão para `arquivadas/`.
    public func arquivarAutomacao(_ id: String) async throws { try await emOrdem("DELETE", rota(id)) }
    /// `versao`: o commit de uma versão antiga; vazio publica o rascunho.
    public func publicarAutomacao(_ id: String, versao: String = "") async throws -> ResumoDaAutomacao { try ler(ResumoDaAutomacao(try await emOrdem("POST", rota(id, "/publicar"), .objeto(["versao": .texto(versao)])))) }
    public func ativarAutomacao(_ id: String, _ ativa: Bool) async throws -> ResumoDaAutomacao { try ler(ResumoDaAutomacao(try await emOrdem("PUT", rota(id, "/ativa"), .objeto(["ativa": .bool(ativa)])))) }
    /// Roda o rascunho salvo em ensaio: inteiro, ou só um passo com as entradas de outra execução.
    public func testarAutomacao(_ id: String, passo: String? = nil, execucao: Int? = nil) async throws -> Int {
        try numero(try await emOrdem("POST", rota(id, "/testar"), .objeto(["desde": .texto(""), "passo": .texto(passo ?? ""), "execucao": .numero(Double(execucao ?? 0))])))
    }
    /// Roda a publicada de verdade.
    public func rodarAutomacao(_ id: String) async throws -> Int { try numero(try await emOrdem("POST", rota(id, "/rodar"))) }
    public func execucoes(_ id: String) async throws -> [ResumoDaExecucao] { try await emOrdem("GET", rota(id, "/execucoes?limit=50")).itens?.compactMap(ResumoDaExecucao.init) ?? [] }
    public func execucao(_ n: Int) async throws -> ExecucaoDaAutomacao { try ler(ExecucaoDaAutomacao(try await emOrdem("GET", "/execucoes/\(n)"))) }
    public func reexecutar(_ n: Int, desde: String) async throws -> Int { try numero(try await emOrdem("POST", "/execucoes/\(n)/reexecutar", .objeto(["desde": .texto(desde)]))) }
    public func pararExecucao(_ n: Int) async throws { try await emOrdem("POST", "/execucoes/\(n)/parar") }
    /// Um Claude com o rascunho e o erro; devolve a sessão dele.
    public func pedirConserto(_ n: Int) async throws -> String { try ler(try await emOrdem("POST", "/execucoes/\(n)/conserto")["session"]?.texto) }

    public func proporAutomacao(_ frase: String, atual: DesenhoDaAutomacao? = nil) async throws -> PropostaDeAutomacao {
        PropostaDeAutomacao(try await emOrdem("POST", "/automacoes/proposta", .objeto(["descricao": .texto(frase), "atual": atual?.json ?? .nulo]), espera: 400))
    }
    public func escreverCodigo(_ descricao: String, _ linguagem: String, exemplo: JSONEmOrdem?) async throws -> String {
        try ler(try await emOrdem("POST", "/automacoes/codigo/escrever", .objeto(["descricao": .texto(descricao), "linguagem": .texto(linguagem), "entrada_exemplo": exemplo ?? .nulo]), espera: 400)["codigo"]?.texto)
    }
    public func importarDoN8n(_ json: JSONEmOrdem) async throws -> PropostaDeAutomacao { PropostaDeAutomacao(try await emOrdem("POST", "/automacoes/importar-n8n", .objeto(["fluxo": json]), espera: 60)) }
    public func importarDoN8n(conta: String, fluxo: String) async throws -> PropostaDeAutomacao {
        PropostaDeAutomacao(try await emOrdem("POST", "/automacoes/importar-n8n", .objeto(["conta": .texto(conta), "workflow_id": .texto(fluxo)]), espera: 90))
    }
    public struct FluxoDoN8n: Sendable, Equatable, Identifiable { public var id: String, nome: String, ativo: Bool }
    public func fluxosDoN8n(_ conta: String) async throws -> [FluxoDoN8n] {
        try await emOrdem("GET", "/automacoes/n8n/fluxos?conta=\(Nucleo.codificar(conta))", espera: 90)["fluxos"]?.itens?.compactMap { f in f["id"]?.corrido.nadaSeVazio.map { FluxoDoN8n(id: $0, nome: f["nome"]?.texto ?? $0, ativo: f["ativo"]?.bool == true) } } ?? []
    }
    public func estrategias() async throws -> [EstrategiaDeAgentes] { try await emOrdem("GET", "/automacoes/estrategias")["estrategias"]?.itens?.compactMap(EstrategiaDeAgentes.init) ?? [] }
    /// Nasce um rascunho pronto; devolve o id.
    public func criarDaEstrategia(_ id: String, _ parametros: JSONEmOrdem.Campos) async throws -> String { try ler(try await emOrdem("POST", "/automacoes/estrategias/\(Nucleo.codificar(id))", .objeto(["parametros": .objeto(parametros)]))["id"]?.texto) }
}
