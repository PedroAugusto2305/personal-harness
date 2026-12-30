import Foundation

// O Kanban (etapa 7b, o `KanbanView.tsx`): as tarefas das notas do Brain, a coluna Auto, os lotes e o
// que o cartão aberto mostra. As regras moram aqui, sem tela, para ter teste.

// MARK: - Formatos do núcleo

/// As colunas do quadro que são estado da tarefa na nota (a Auto é uma fila à parte).
public enum EstadoDaTarefa: String, Codable, Sendable, CaseIterable, Identifiable {
    case pendente, emAndamento = "em-andamento", emTeste = "em-teste", concluida

    public var id: String { rawValue }
    public var rotulo: String {
        switch self {
        case .pendente: "Pendente"
        case .emAndamento: "Em andamento"
        case .emTeste: "Em teste"
        case .concluida: "Concluído"
        }
    }
    /// A cor do tema (`Tema`).
    public var cor: String { ["pendente": "fnt", "em-andamento": "run", "em-teste": "ok", "concluida": "wait"][rawValue]! }
    /// O passo seguinte (a última fica nela).
    public var seguinte: EstadoDaTarefa { Self.allCases[min(Self.allCases.firstIndex(of: self)! + 1, Self.allCases.count - 1)] }
}

public enum Prioridade: String, Codable, Sendable, CaseIterable, Identifiable {
    case urgente, alta, media, normal = "", baixa, minima

    public var id: String { rawValue }
    public var rotulo: String {
        switch self {
        case .urgente: "Urgente"
        case .alta: "Alta"
        case .media: "Média"
        case .normal: "Normal"
        case .baixa: "Baixa"
        case .minima: "Mínima"
        }
    }
    public var cor: String { ["urgente": "err", "alta": "warn", "media": "acct"][rawValue] ?? "fnt" }
}

public struct Subtarefa: Codable, Sendable, Equatable, Identifiable {
    public var indice: Int
    public var texto: String
    public var feita: Bool
    public var id: String { "\(indice)-\(texto)" }
}

/// Uma tarefa de qualquer projeto (`BoardTask`, `GET /kanban/tarefas`).
public struct Tarefa: Codable, Sendable, Equatable, Identifiable {
    /// O id muda quando o título muda; `chave` junta o projeto.
    public var id: String
    public var text: String
    public var state: EstadoDaTarefa
    public var subtasks_done: Int
    public var subtasks_total: Int
    public var cancelled: Bool
    public var done_on: String
    public var projeto: String
    /// O número da tarefa na nota (#n).
    public var n: Int
    public var rotulos: [String]?
    /// O texto sem os rótulos.
    public var texto: String?
    public var subtarefas: [Subtarefa]?
    public var prioridade: Prioridade?
    /// AAAA-MM-DD, ou vazio.
    public var inicio: String?
    public var entrega: String?
    public var criada: String?
    public var descricao: String?
    public var comentarios: Int?
    public var anexos: Int?

    public init(id: String, projeto: String, n: Int = 1, text: String, state: EstadoDaTarefa = .pendente, rotulos: [String] = [], entrega: String = "", done_on: String = "") {
        self.id = id
        self.projeto = projeto
        self.n = n
        self.text = text
        self.texto = text
        self.state = state
        self.rotulos = rotulos
        self.entrega = entrega
        self.done_on = done_on
        subtasks_done = 0
        subtasks_total = 0
        cancelled = false
    }

    public var chave: String { "\(projeto)::\(id)" }
    public var titulo: String { texto ?? text }
    public var etiquetas: [String] { rotulos ?? [] }

    public func atrasada(hoje: String = Kanban.dia()) -> Bool { state != .concluida && !(entrega ?? "").isEmpty && entrega! < hoje }
}

/// O jeito de rodar uma tarefa (`AutoSettings`): quem, com que modelo e força, com que permissão e onde.
public struct JeitoDeRodar: Codable, Sendable, Equatable {
    public var cli = "claude"
    public var agente = ""
    public var modelo = ""
    /// Vazio (o padrão), `low`, `medium`, `high`, `xhigh`, `max` ou `ultra` (o que o modelo aceitar).
    public var esforco = ""
    /// `auto`, `manual`, `padrao` ou `yolo`.
    public var permissao = "auto"
    /// `worktree` ou `pasta`.
    public var onde = "worktree"

    public init(cli: String = "claude", agente: String = "", modelo: String = "", esforco: String = "", permissao: String = "auto", onde: String = "worktree") {
        self.cli = cli
        self.agente = agente
        self.modelo = modelo
        self.esforco = esforco
        self.permissao = permissao
        self.onde = onde
    }

    /// As versões para escolher. A guardada que saiu da lista (ou a lista que ainda não chegou) continua aparecendo.
    public func opcoesDeModelo(_ lista: ModelosDaSessao?, agente: Agente? = nil) -> [(valor: String, rotulo: String)] {
        let padrao = lista?.nome(lista?.padrao.modelo) ?? ""
        var opcoes = [("", agente?.model.flatMap(\.nadaSeVazio).map { "o do agente (\(lista?.nome($0) ?? RegrasDaBarra.nomeDoModelo($0)))" } ?? (padrao.isEmpty ? "padrão da CLI" : "padrão da CLI (\(padrao))"))]
        opcoes += lista?.modelos.map { ($0.id, $0.rotulo) } ?? []
        if !modelo.isEmpty, !opcoes.contains(where: { $0.0 == modelo }) {
            opcoes.append((modelo, RegrasDaBarra.nomeDoModelo(modelo) + (lista?.foraDaLista(modelo) == true ? " (indisponível)" : "")))
        }
        return opcoes
    }

    /// As forças que o modelo escolhido (ou o do agente, ou o padrão) aceita.
    public func opcoesDeForca(_ lista: ModelosDaSessao?, agente: Agente? = nil) -> [(valor: String, rotulo: String)] {
        let aceitas = lista?.forcas(modelo.nadaSeVazio ?? agente?.model?.nadaSeVazio) ?? ["low", "medium", "high", "xhigh"]
        return Self.esforcos.filter { $0.valor.isEmpty || aceitas.contains($0.valor) || $0.valor == esforco }
    }

    /// Depois de trocar o modelo: a força que ele não aceita volta ao padrão.
    public func comForcaAceita(_ lista: ModelosDaSessao?, agente: Agente? = nil) -> JeitoDeRodar {
        guard let lista, !esforco.isEmpty, !lista.forcas(modelo.nadaSeVazio ?? agente?.model?.nadaSeVazio).contains(esforco) else { return self }
        var novo = self
        novo.esforco = ""
        return novo
    }

    public static let esforcos: [(valor: String, rotulo: String)] = [
        ("", "padrão"), ("minimal", "mínimo"), ("low", "baixo"), ("medium", "médio"), ("high", "alto"), ("xhigh", "extra alto"), ("max", "máximo"), ("ultra", "ultra"),
    ]
    public static let permissoes: [(valor: String, rotulo: String)] = [
        ("auto", "Automático (a CLI decide o que é seguro)"), ("manual", "Pedir aprovação (para no meio, à sua espera)"),
        ("padrao", "Como está configurado na CLI"), ("yolo", "Acesso total, sem perguntar"),
    ]

    /// Um agente apagado volta para a CLI (sem mandar um id morto); o agente manda na CLI.
    public func valido(_ agentes: [Agente]) -> JeitoDeRodar {
        guard !agente.isEmpty else { return self }
        var novo = self
        if let a = agentes.first(where: { $0.id == agente }) {
            if let cli = a.cli, cli == "claude" || cli == "codex" { novo.cli = cli }
        } else {
            novo.agente = ""
            novo.modelo = ""
        }
        return novo
    }

    func nomeDoModelo(_ agente: Agente?) -> String {
        RegrasDaBarra.nomeDoModelo(modelo.nadaSeVazio ?? agente?.model ?? "")
    }

    /// Quem roda: o agente ou a CLI.
    public func quem(_ agentes: [Agente]) -> String {
        if agente.isEmpty { return cli == "codex" ? "Codex" : "Claude Code" }
        return agentes.first { $0.id == agente }?.name ?? agente
    }

    /// "Claude Code · Opus · worktree"
    public func resumo(_ agentes: [Agente]) -> String {
        let a = agentes.first { $0.id == agente }
        return [quem(agentes), nomeDoModelo(a), onde == "worktree" ? "worktree" : "pasta do projeto"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Claude · Opus · alto"
    public func modeloPorExtenso(_ agentes: [Agente]) -> String {
        let nome = nomeDoModelo(agentes.first { $0.id == agente })
        let forca = esforco.isEmpty ? "" : Self.esforcos.first { $0.valor == esforco }?.rotulo ?? esforco
        return [cli == "codex" ? "Codex" : "Claude", nome.isEmpty ? "modelo padrão" : nome, forca].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var corpo: [String: Any] { ["cli": cli, "agente": agente, "modelo": modelo, "esforco": esforco, "permissao": permissao, "onde": onde] }
}

/// Uma tarefa que passou pela coluna Auto (`AutoItem`).
public struct ItemDoAuto: Codable, Sendable, Equatable, Identifiable {
    public enum Situacao: String, Codable, Sendable {
        case fila, rodando, feito, erro, cancelado

        public var rotulo: String {
            ["fila": "na fila do Auto", "rodando": "rodando sozinha", "feito": "pronta para revisar", "erro": "não rodou", "cancelado": "saiu da fila"][rawValue]!
        }
        public var cor: String { ["rodando": "run", "feito": "ok", "erro": "err"][rawValue] ?? "fnt" }
        /// O estado da sprite de quem roda.
        public var pose: String { ["rodando": "working", "feito": "done", "erro": "error"][rawValue] ?? "idle" }
    }

    public var id: String
    public var projeto: String
    public var tarefa: String
    public var texto: String
    public var criado: Double
    public var cli: String
    public var agente: String
    public var modelo: String
    public var esforco: String
    public var permissao: String
    public var onde: String
    public var status: Situacao
    public var sessao: String
    public var pasta: String
    public var erro: String
    public var inicio: Double
    public var fim: Double
    /// O lote da tarefa (vazio: tarefa única).
    public var lote: String?

    public var jeito: JeitoDeRodar { .init(cli: cli, agente: agente, modelo: modelo, esforco: esforco, permissao: permissao, onde: onde) }
    public var noLote: Bool { !(lote ?? "").isEmpty }
    public var vivo: Bool { status == .fila || status == .rodando }
}

/// A fila da coluna Auto (`AutoQueueView`, `GET /kanban/auto` e o evento `kanban.auto`).
public struct FilaDoAuto: Codable, Sendable, Equatable {
    public var limite: Int
    public var rodando: Int
    public var na_fila: Int
    public var itens: [ItemDoAuto]

    public init(limite: Int = 1, rodando: Int = 0, na_fila: Int = 0, itens: [ItemDoAuto] = []) {
        self.limite = limite
        self.rodando = rodando
        self.na_fila = na_fila
        self.itens = itens
    }
}

/// Um lote (`Lote`): várias tarefas de um projeto ao mesmo tempo, cada uma na sua worktree, e um
/// orquestrador que junta tudo num branch e só no fim leva ao main.
public struct Lote: Codable, Sendable, Equatable, Identifiable {
    public enum Situacao: String, Codable, Sendable {
        case rodando, verificando, esperando, concluido, encerrado

        public var rotulo: String {
            ["rodando": "rodando", "verificando": "verificando antes do main", "esperando": "esperando você", "concluido": "no main", "encerrado": "encerrado"][rawValue]!
        }
        public var cor: String { ["rodando": "run", "verificando": "acc", "esperando": "warn", "concluido": "ok", "encerrado": "fnt"][rawValue]! }
    }

    public struct Parte: Codable, Sendable, Equatable, Identifiable {
        public enum Estado: String, Codable, Sendable {
            case naFila = "na-fila", rodando, pronta, integrando, integrada, conflito, falhou, semMudanca = "sem-mudanca", cancelada

            public var rotulo: String {
                switch self {
                case .naFila: "na fila"
                case .rodando: "rodando"
                case .pronta: "pronta, esperando integrar"
                case .integrando: "integrando"
                case .integrada: "integrada"
                case .conflito: "com conflito"
                case .falhou: "falhou"
                case .semMudanca: "sem mudança"
                case .cancelada: "cancelada"
                }
            }
            public var cor: String {
                switch self {
                case .naFila, .semMudanca, .cancelada: "fnt"
                case .rodando, .pronta, .integrando: "run"
                case .integrada: "ok"
                case .conflito, .falhou: "err"
                }
            }
            /// Já não muda sozinha: entrou ou ficou de fora.
            var resolvida: Bool { ![.naFila, .rodando, .pronta, .integrando].contains(self) }
        }
        public var tarefa: String
        public var texto: String
        public var item: String
        public var estado: Estado
        public var branch: String
        public var sessao: String
        public var nota: String
        public var id: String { tarefa }
    }

    public var id: String
    public var projeto: String
    public var status: Situacao
    public var base: String
    public var branch: String
    public var pasta: String
    public var sessao: String
    /// A tarefa que o orquestrador está integrando.
    public var atual: String
    public var aviso: String
    public var tarefas: [Parte]
    /// v1.14.0: ainda na coluna Auto. O núcleo de antes não manda.
    public var ativo: Bool?

    /// Terminado, ele sai da coluna; as tarefas ficam onde estão.
    public var naColuna: Bool { ativo ?? ([.rodando, .verificando, .esperando].contains(status) && !tarefas.isEmpty) }
    public var integradas: Int { tarefas.count { $0.estado == .integrada } }
    public var resolvidas: Int { tarefas.count { $0.estado.resolvida } }
    /// Dá para levar ao main sem as que ficaram de fora.
    public var podeLevar: Bool { status == .esperando && integradas > 0 && !tarefas.contains { [.naFila, .rodando, .pronta].contains($0.estado) } }

    public static let minimo = 2, maximo = 8
}

/// O que a tela manda para começar um lote (`LoteNovo`).
public struct PedidoDeLote: Sendable, Equatable {
    public var projeto: String
    public var tarefas: [String]
    /// `ao-terminar` ou `no-fim`.
    public var estrategia = "ao-terminar"
    public var paralelo: Int
    public var jeito: JeitoDeRodar
    public var orquestrador = JeitoDeRodar()

    public init(projeto: String, tarefas: [String], jeito: JeitoDeRodar) {
        self.projeto = projeto
        self.tarefas = tarefas
        self.jeito = jeito
        paralelo = min(3, tarefas.count)
    }

    var corpo: [String: Any] {
        var c = jeito.corpo
        c["onde"] = nil  // no lote, cada tarefa roda sempre numa worktree
        c["projeto"] = projeto
        c["tarefas"] = tarefas
        c["estrategia"] = estrategia
        c["paralelo"] = paralelo
        c["orquestrador"] = ["cli": orquestrador.cli, "agente": orquestrador.agente, "modelo": orquestrador.modelo, "esforco": orquestrador.esforco]
        return c
    }
}

// MARK: - A atividade do cartão aberto

/// Uma linha da atividade da tarefa (`TaskEvent`): quem fez o quê, ou um comentário.
public struct EventoDaTarefa: Decodable, Sendable, Equatable, Identifiable {
    /// Os dados soltos de cada tipo de linha: só textos, listas de texto e sim ou não interessam.
    public enum Valor: Decodable, Sendable, Equatable {
        case texto(String), lista([String]), logico(Bool), outro

        public init(from leitor: Decoder) throws {
            let caixa = try leitor.singleValueContainer()
            if let t = try? caixa.decode(String.self) { self = .texto(t) }
            else if let l = try? caixa.decode([String].self) { self = .lista(l) }
            else if let b = try? caixa.decode(Bool.self) { self = .logico(b) }
            else { self = .outro }
        }
        var sim: Bool {
            switch self {
            case .texto(let t): !t.isEmpty
            case .lista(let l): !l.isEmpty
            case .logico(let b): b
            case .outro: false
            }
        }
    }

    public var id: Int
    public var ts: Double
    public var quem: String
    public var tipo: String
    public var texto: String
    public var dados: [String: Valor]

    public var ehComentario: Bool { tipo == "comentario" }
    public var pessoa: String { quem == "Pedro" ? "Você" : quem == "Auto" ? "Coluna Auto" : quem }

    private func t(_ chave: String) -> String { if case .texto(let t)? = dados[chave] { t } else { "" } }
    private func l(_ chave: String) -> [String] { if case .lista(let l)? = dados[chave] { l } else { [] } }

    /// O que aconteceu, em palavras, com o que importa em **negrito** (Markdown de uma linha).
    public func frase(_ agentes: [Agente] = []) -> String {
        let b = { (s: String) in s.isEmpty ? "" : "**\(s.replacing(/[*\n]/, with: " ").trimmingCharacters(in: .whitespaces))**" }
        let coluna = { (s: String) in b(EstadoDaTarefa(rawValue: s)?.rotulo ?? s) }
        let marcas = { (rotulos: [String]) in b(rotulos.map { "#\($0)" }.joined(separator: " ")) }
        switch tipo {
        case "criou": return "criou esta tarefa em \(coluna(t("estado").isEmpty ? "pendente" : t("estado")))"
        case "moveu": return "moveu de \(coluna(t("de"))) para \(coluna(t("para")))"
        case "rotulos":
            let (antes, depois) = (l("antes"), l("depois"))
            let postas = depois.filter { !antes.contains($0) }, tiradas = antes.filter { !depois.contains($0) }
            if !postas.isEmpty, tiradas.isEmpty { return "pôs \(postas.count > 1 ? "as etiquetas" : "a etiqueta") \(marcas(postas))" }
            if !tiradas.isEmpty, postas.isEmpty { return "tirou \(tiradas.count > 1 ? "as etiquetas" : "a etiqueta") \(marcas(tiradas))" }
            return "trocou as etiquetas para \(depois.isEmpty ? b("nenhuma") : marcas(depois))"
        case "subtarefa":
            let item = b(t("texto"))
            switch t("acao") {
            case "criou": return "pôs \(item) no checklist"
            case "marcou": return "concluiu \(item)"
            case "desmarcou": return "desmarcou \(item)"
            case "apagou": return "tirou \(item) do checklist"
            default: return "renomeou um item do checklist para \(item)"
            }
        case "titulo": return "mudou o título para \(b(t("para")))"
        case "descricao": return dados["antes"]?.sim != true ? "escreveu a descrição" : dados["depois"]?.sim != true ? "apagou a descrição" : "editou a descrição"
        case "prioridade":
            let nome = { (s: String) in b((Prioridade(rawValue: s) ?? .normal).rotulo) }
            return "alterou a prioridade de \(nome(t("de"))) para \(nome(t("para")))"
        case "data":
            let campo = t("campo") == "inicio" ? "de início" : "de entrega"
            return t("para").isEmpty ? "tirou a data \(campo)" : "definiu a data \(campo) para \(b(Kanban.diaMes(t("para"))))"
        case "anexo": return t("acao") == "anexou" ? "anexou \(b(t("nome")))" : "tirou o anexo \(b(t("nome")))"
        case "auto":
            switch t("status") {
            case "fila":
                let jeito = JeitoDeRodar(cli: t("cli"), agente: t("agente"), modelo: t("modelo"), esforco: t("esforco"), onde: t("onde"))
                return "pôs na fila (\(jeito.resumo(agentes)))"
            case "rodando": return "começou a rodar sozinha"
            case "feito": return "terminou o turno; a tarefa foi para \(b("Em teste"))"
            case "erro": return "não rodou: \(t("erro").isEmpty ? "erro" : t("erro"))"
            default: return "tirou da fila"
            }
        case "comentario": return "comentou"
        default: return texto
        }
    }
}

public struct AnexoDaTarefa: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var ts: Double
    public var nome: String
    public var caminho: String
    public var tamanho: Int

    public var ehImagem: Bool { ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "heic"].contains((nome as NSString).pathExtension.lowercased()) }
}

public struct AtividadeDaTarefa: Decodable, Sendable, Equatable {
    public var eventos: [EventoDaTarefa]
    public var anexos: [AnexoDaTarefa]

    /// Com muita coisa, ficam à vista o primeiro, os comentários e os seis últimos (`nil` em `escondidas`: tudo aparece).
    public func aVista(tudo: Bool) -> (eventos: [EventoDaTarefa], escondidas: Int) {
        guard !tudo, eventos.count > 8 else { return (eventos, 0) }
        let ficam = eventos.enumerated().filter { i, e in e.ehComentario || i == 0 || i >= eventos.count - 6 }.map(\.element)
        return (ficam, eventos.count - ficam.count)
    }
}

// MARK: - O que vem de fora

/// As issues e os PRs abertos do repositório do projeto (`GET /github/itens`).
public struct ItensDoGitHub: Codable, Sendable, Equatable {
    public struct Issue: Codable, Sendable, Equatable, Identifiable {
        public var numero: Int
        public var titulo: String
        public var url: String
        public var rotulos: [String]
        public var id: Int { numero }
    }
    public struct Checks: Codable, Sendable, Equatable {
        public var ok: Int?
        public var falhou: Int?
        public var pendente: Int?
    }
    public struct PR: Codable, Sendable, Equatable, Identifiable {
        public var numero: Int
        public var titulo: String
        public var url: String
        public var rascunho: Bool
        public var cabeca: String
        public var checks: Checks?
        public var id: Int { numero }

        /// "branch · rascunho · ✗2"
        public var detalhe: String {
            let marca: String? = if let n = checks?.falhou, n > 0 { "✗\(n)" } else if let n = checks?.pendente, n > 0 { "⏳\(n)" } else if let n = checks?.ok, n > 0 { "✓\(n)" } else { nil }
            return [cabeca, rascunho ? "rascunho" : nil, marca].compactMap { $0 }.joined(separator: " · ")
        }
    }
    public var issues: [Issue]
    public var prs: [PR]
}

/// A lista do ClickUp ligada ao projeto (`GET /kanban/{projeto}/clickup`).
public struct QuadroDoClickUp: Codable, Sendable, Equatable {
    public struct Ligacao: Codable, Sendable, Equatable { public var conta: String, lista: String, nome: String }
    public struct Status: Codable, Sendable, Equatable { public var nome: String, cor: String? }
    public struct Tarefa: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var nome: String
        public var status: String
        public var cor: String?
        public var url: String
        public var responsaveis: [String]
        public var prazo: Double?
        public var prioridade: String?
    }
    public struct Lista: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var nome: String
        public var espaco: String
        public var pasta: String
        public var caminho: String { [espaco, pasta, nome].filter { !$0.isEmpty }.joined(separator: " › ") }
    }
    public var ligacao: Ligacao?
    public var tarefas: [Tarefa]
    public var status: [Status]
}

/// Um Claude ou Codex aberto, na coluna do estado dele (`AgentPanelItem`, `GET /agentes/painel`).
public struct AgenteNoPainel: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var titulo: String
    public var cli: String
    public var agente: String?
    public var cwd: String
    /// `precisa`, `trabalhando`, `feito` ou `parado`.
    public var coluna: String
    public var desde: Double
    public var previa: String
    public var custo_usd: Double?
    public var duracao_s: Double
    public var tag: String?

    public static let colunas: [(chave: String, rotulo: String, cor: String, dica: String)] = [
        ("precisa", "Precisa de você", "warn", "uma pergunta ou um pedido de licença"), ("trabalhando", "Trabalhando", "run", "no meio de um turno"),
        ("feito", "Feito", "acc", "terminou o turno: veja o que ele fez"), ("parado", "Parado", "line2", "esperando sem pedir nada, hibernando ou fechado"),
    ]
}

// MARK: - As regras do quadro

public enum Kanban {
    /// Quantas concluídas aparecem antes do "ver todas" e quantos projetos viram pílula.
    public static let concluidasAVista = 15, pilulas = 6

    /// O item mais novo do Auto de cada tarefa (`projeto::id`).
    public static func porTarefa(_ itens: [ItemDoAuto]) -> [String: ItemDoAuto] {
        itens.reduce(into: [:]) { mapa, item in
            let chave = "\(item.projeto)::\(item.tarefa)"
            if mapa[chave].map({ item.criado > $0.criado }) ?? true { mapa[chave] = item }
        }
    }

    /// O recorte do quadro: o projeto escolhido (nil: todos), todos os rótulos e o texto da busca.
    public static func filtrar(_ tarefas: [Tarefa], projeto: String?, rotulos: [String], busca: String) -> [Tarefa] {
        let palavras = dobrar(busca).split(separator: " ").map(String.init)
        return tarefas.filter { t in
            guard projeto == nil || t.projeto == projeto, rotulos.allSatisfy(t.etiquetas.contains) else { return false }
            guard !palavras.isEmpty else { return true }
            let alvo = dobrar("\(t.titulo) \(t.projeto) \(t.etiquetas.joined(separator: " ")) #\(t.n)")
            return palavras.allSatisfy(alvo.contains)
        }
    }

    /// Sem acento e em minúsculas, para a busca ("atencao" acha "Atenção").
    public static func dobrar(_ texto: String) -> String { texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")) }

    public struct Colunas: Sendable, Equatable {
        public var porEstado: [EstadoDaTarefa: [Tarefa]] = [:]
        /// Os cartões soltos da fila (os do lote aparecem no painel dele).
        public var auto: [Tarefa] = []
        /// O que não rodou, no recorte (os três últimos).
        public var erros: [ItemDoAuto] = []
        public var lotes: [Lote] = []

        public func lista(_ estado: EstadoDaTarefa) -> [Tarefa] { porEstado[estado] ?? [] }
        /// As concluídas da mais nova para a mais velha.
        public func concluidas(todas: Bool) -> [Tarefa] { (todas ? lista(.concluida) : lista(.concluida).suffix(Kanban.concluidasAVista)).reversed() }
    }

    public static func colunas(_ recorte: [Tarefa], fila: FilaDoAuto, lotes: [Lote], projeto: String?) -> Colunas {
        let itens = porTarefa(fila.itens)
        var c = Colunas()
        for t in recorte {
            let item = itens[t.chave]
            if item?.status == .fila {
                if item?.noLote != true { c.auto.append(t) }
                // Na fila, a pendente sai de Pendente; as outras seguem na coluna delas.
                if t.state == .pendente { continue }
            }
            c.porEstado[t.state, default: []].append(t)
        }
        c.erros = fila.itens.filter { $0.status == .erro && !$0.noLote && (projeto == nil || $0.projeto == projeto) }.suffix(3)
        c.lotes = lotes.filter { $0.naColuna && (projeto == nil || $0.projeto == projeto) }
        return c
    }

    /// Os rótulos do recorte, do mais usado ao menos (no empate, em ordem alfabética).
    public static func rotulos(_ tarefas: [Tarefa], projeto: String?) -> [String] {
        let contas = tarefas.filter { projeto == nil || $0.projeto == projeto }.flatMap(\.etiquetas).reduce(into: [:]) { $0[$1, default: 0] += 1 }
        return contas.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// As pílulas: os projetos com mais tarefas abertas e o escolhido; o resto vai para "Outros projetos".
    public static func pilulas(_ projetos: [ProjetoDoQuadro], escolhido: String?) -> (aVista: [ProjetoDoQuadro], outros: [ProjetoDoQuadro]) {
        let ordenados = projetos.enumerated().filter { $0.element.abertas > 0 }
            .sorted { $0.element.abertas != $1.element.abertas ? $0.element.abertas > $1.element.abertas : $0.offset < $1.offset }.map(\.element)
        var aVista = Array(ordenados.prefix(pilulas))
        if let escolhido, !aVista.contains(where: { $0.name == escolhido }), let p = projetos.first(where: { $0.name == escolhido }) { aVista.append(p) }
        let nomes = Set(aVista.map(\.name))
        return (aVista, projetos.filter { !nomes.contains($0.name) })
    }

    /// Por que o cartão não entra no lote (nil: entra).
    public static func foraDoLote(_ t: Tarefa, item: ItemDoAuto?, temPasta: Bool, projetoDoLote: String?, lotes: [Lote], escolhidas: Int) -> String? {
        if t.state == .concluida { return "Já está concluída" }
        if item?.vivo == true { return "Já está na fila do Auto" }
        if !temPasta { return "O projeto não tem diretorio: na nota" }
        if let p = projetoDoLote, p != t.projeto { return "O lote é de um projeto só (\(p))" }
        if lotes.contains(where: { $0.projeto == t.projeto && $0.naColuna }) { return "\(t.projeto) já tem um lote em andamento" }
        if escolhidas >= Lote.maximo { return "No máximo \(Lote.maximo) tarefas por lote" }
        return nil
    }

    /// A linha do que o agente está fazendo no cartão: o texto, a cor do tema e se pulsa. O que já terminou
    /// e foi para Em teste ou Concluído não precisa dela.
    public static func aoVivo(_ t: Tarefa, item: ItemDoAuto?, noLote: Lote.Parte.Estado?) -> (texto: String, cor: String, vivo: Bool)? {
        guard let item else { return nil }
        if item.noLote, let estado = noLote { return ("lote · \(estado.rotulo)", estado.cor, [.rodando, .integrando].contains(estado)) }
        switch item.status {
        case .cancelado: return nil
        case .feito: return t.state == .emTeste || t.state == .concluida ? nil : ("terminou: pronta para revisar", item.status.cor, false)
        case .rodando: return ("rodando sozinha" + (item.onde == "worktree" ? " numa worktree" : ""), item.status.cor, true)
        case .erro: return ("não rodou" + (item.erro.isEmpty ? "" : ": \(item.erro)"), item.status.cor, false)
        case .fila: return ("na fila do Auto", item.status.cor, false)
        }
    }

    /// Rótulos digitados ("#bug, Front bug") → `["bug", "front"]`.
    public static func rotulosDe(_ texto: String) -> [String] {
        var vistos = Set<String>()
        return texto.split { $0 == "," || $0.isWhitespace }.map { $0.drop { $0 == "#" }.lowercased() }.filter { !$0.isEmpty && vistos.insert($0).inserted }
    }

    /// A cor estável de um projeto ou rótulo, em graus.
    public static func matiz(_ nome: String) -> Int { nome.unicodeScalars.reduce(0) { ($0 * 31 + Int(String($1).utf16.first!)) % 360 } }

    /// O que vai junto quando a tarefa é excluída.
    public static func aoExcluir(_ t: Tarefa) -> String {
        let naNota = [(t.descricao ?? "").isEmpty ? nil : "a descrição", t.subtasks_total > 0 ? "o checklist (\(Texto.plural(t.subtasks_total, "item", "itens")))" : nil].compactMap { $0 }
        let (c, a) = (t.comentarios ?? 0, t.anexos ?? 0)
        let noNucleo = ["a atividade", c == 0 ? nil : c == 1 ? "o comentário" : "os \(c) comentários", a == 0 ? nil : a == 1 ? "o anexo" : "os \(a) anexos"].compactMap { $0 }
        let some = Texto.lista(noNucleo)
        return "Ela sai das Próximas ações da nota \(t.projeto) no Brain" + (naNota.isEmpty ? "" : ", junto com \(Texto.lista(naNota))") + ". "
            + some.prefix(1).uppercased() + some.dropFirst() + (noNucleo.count > 1 ? " somem" : " some") + " da MÊTIS"
            + (a > 0 ? " (os arquivos guardados por ela também)" : "") + ". Não dá para desfazer."
    }

    /// O cartão para onde as setas levam: `x` muda de coluna (pulando as vazias, na mesma altura) e `y` anda nela.
    public static func andar(_ colunas: [[String]], de atual: String?, x: Int, y: Int) -> String? {
        let cheias = colunas.filter { !$0.isEmpty }
        guard let c = cheias.firstIndex(where: { $0.contains(atual ?? "") }), let l = cheias[c].firstIndex(of: atual ?? "") else { return cheias.first?.first }
        let coluna = cheias[min(max(0, c + x), cheias.count - 1)]
        return coluna[min(max(0, l + y), coluna.count - 1)]
    }

    // MARK: Datas

    /// AAAA-MM-DD de um dia daqui.
    public static func dia(_ data: Date = Date(), _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: data)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// "2025-12-23" → "23/12"
    public static func diaMes(_ iso: String) -> String {
        let p = iso.prefix(10).split(separator: "-")
        return p.count == 3 ? "\(p[2])/\(p[1])" : iso
    }

    /// "hoje", "ontem" ou "23/12".
    public static func diaCurto(_ iso: String, agora: Date = Date()) -> String {
        if iso.isEmpty { return "" }
        if iso == dia(agora) { return "hoje" }
        if let ontem = Calendar.current.date(byAdding: .day, value: -1, to: agora), iso == dia(ontem) { return "ontem" }
        return diaMes(iso)
    }

    /// "12 min", "2 h 10": há quanto tempo.
    public static func desde(_ ts: Double, agora: Date = Date()) -> String {
        let min = max(1, Int(((agora.timeIntervalSince1970 - ts) / 60).rounded()))
        return min < 60 ? "\(min) min" : min % 60 == 0 ? "\(min / 60) h" : "\(min / 60) h \(min % 60)"
    }

    // MARK: Executar agora

    /// O nome da worktree da tarefa: `tarefa-trocar-o-checkout`.
    public static func nomeDaWorktree(_ prefixo: String, _ texto: String, ate limite: Int = 36) -> String {
        let corpo = dobrar(texto).lowercased().replacing(/[^a-z0-9]+/, with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "\(prefixo)-\(corpo.prefix(limite))".trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// O pedido que vai para a barra do agente, para o Pedro revisar e mandar.
    public static func pedido(_ t: Tarefa, detalhes: String) -> String {
        (["Tarefa do kanban da MÊTIS · projeto \(t.projeto) · id \(t.id)", t.text] + (detalhes.isEmpty ? [] : ["", detalhes])
            + ["", "Ela já está em \"Em andamento\". Quando estiver pronta para eu testar, rode `metis tarefa mover \(t.id) em-teste`. Se precisar de uma decisão minha, pergunte antes de seguir."]).joined(separator: "\n")
    }

    public static func pedido(doClickUp t: QuadroDoClickUp.Tarefa, projeto: String) -> String {
        ["Tarefa do ClickUp · projeto \(projeto)", "\(t.nome) (tarefa do ClickUp: \(t.url))", "",
         "Quando estiver pronta para eu testar, me avise com um resumo do que mudou. Se precisar de uma decisão minha, pergunte antes de seguir."].joined(separator: "\n")
    }

    public static func pedido(daIssue i: ItensDoGitHub.Issue) -> String {
        ["Issue #\(i.numero) do GitHub · \(i.titulo)", i.url, "",
         "Leia a issue com `gh issue view \(i.numero)` (e os comentários) e resolva nesta worktree. Quando estiver pronto, abra um PR com \"Closes #\(i.numero)\" no texto. Se precisar de uma decisão minha, pergunte antes de seguir."].joined(separator: "\n")
    }
}

// MARK: - Rotas

extension Nucleo {
    private func daTarefa(_ projeto: String, _ id: String) -> String { "/brain/projects/\(Nucleo.codificar(projeto))/tasks/\(Nucleo.codificar(id))" }

    public func tarefas() async throws -> [Tarefa] { try await get("/kanban/tarefas") }
    public func novaTarefa(_ projeto: String, _ texto: String) async throws {
        try await enviar("POST", "/brain/projects/\(Nucleo.codificar(projeto))/tasks", json: ["text": texto, "state": "pendente"])
    }
    public func mover(_ t: Tarefa, para estado: EstadoDaTarefa) async throws { try await enviar("PUT", daTarefa(t.projeto, t.id), json: ["state": estado.rawValue]) }
    public func excluir(_ t: Tarefa) async throws { try await enviar("DELETE", daTarefa(t.projeto, t.id)) }

    /// Título, descrição, prioridade e datas (`titulo`, `descricao`, `prioridade`, `inicio`, `entrega`). Mudar o
    /// título muda o id: a resposta é o id novo.
    public func editar(_ t: Tarefa, _ campos: [String: String]) async throws -> String {
        struct R: Decodable { var id: String }
        return try await enviar("PATCH", daTarefa(t.projeto, t.id), json: campos, como: R.self).id
    }

    public func rotular(_ t: Tarefa, _ rotulos: [String]) async throws { try await enviar("PUT", daTarefa(t.projeto, t.id) + "/rotulos", json: ["rotulos": rotulos]) }
    public func novaSubtarefa(_ t: Tarefa, _ texto: String) async throws { try await enviar("POST", daTarefa(t.projeto, t.id) + "/subtarefas", json: ["texto": texto]) }
    public func marcar(_ t: Tarefa, _ indice: Int, _ feita: Bool) async throws { try await enviar("PUT", daTarefa(t.projeto, t.id) + "/subtarefas/\(indice)", json: ["feita": feita]) }
    public func renomearSubtarefa(_ t: Tarefa, _ indice: Int, _ texto: String) async throws {
        try await enviar("PUT", daTarefa(t.projeto, t.id) + "/subtarefas/\(indice)/texto", json: ["texto": texto])
    }
    public func tirarSubtarefa(_ t: Tarefa, _ indice: Int) async throws { try await enviar("DELETE", daTarefa(t.projeto, t.id) + "/subtarefas/\(indice)") }

    public func atividade(de t: Tarefa) async throws -> AtividadeDaTarefa { try await get(daTarefa(t.projeto, t.id) + "/atividade") }
    public func comentar(_ t: Tarefa, _ texto: String) async throws { try await enviar("POST", daTarefa(t.projeto, t.id) + "/comentarios", json: ["texto": texto]) }
    public func apagarComentario(_ t: Tarefa, _ evento: Int) async throws { try await enviar("DELETE", daTarefa(t.projeto, t.id) + "/comentarios/\(evento)") }
    /// O núcleo guarda uma cópia do arquivo.
    public func anexar(_ t: Tarefa, caminho: String) async throws { try await enviar("POST", daTarefa(t.projeto, t.id) + "/anexos/caminho", json: ["caminho": caminho]) }
    public func tirarAnexo(_ t: Tarefa, _ anexo: String) async throws { try await enviar("DELETE", daTarefa(t.projeto, t.id) + "/anexos/\(Nucleo.codificar(anexo))") }
    public func imagem(doAnexo id: String) -> URL? { endereco("/kanban/anexos/\(Nucleo.codificar(id))") }
    /// A descrição, o checklist, as datas e os anexos, para o pedido do Executar agora.
    public func detalhes(de t: Tarefa) async throws -> String {
        struct R: Decodable { var detalhes: String }
        return try await get(daTarefa(t.projeto, t.id) + "/pedido", como: R.self).detalhes
    }

    // A coluna Auto e os lotes
    public func filaDoAuto() async throws -> FilaDoAuto { try await get("/kanban/auto") }
    public func porNaFila(_ t: Tarefa, _ jeito: JeitoDeRodar) async throws {
        try await enviar("POST", "/kanban/auto", json: jeito.corpo.merging(["projeto": t.projeto, "tarefa": t.id]) { a, _ in a })
    }
    public func tirarDaFila(_ item: String) async throws { try await enviar("DELETE", "/kanban/auto/\(Nucleo.codificar(item))") }
    public func limparAuto() async throws { try await enviar("DELETE", "/kanban/auto") }
    public func limiteDoAuto(_ n: Int) async throws -> FilaDoAuto { try await enviar("PUT", "/kanban/auto/limite", json: ["limite": n]) }
    public func lotes() async throws -> [Lote] {
        struct R: Decodable { var lotes: [Lote] }
        return try await get("/kanban/lotes", como: R.self).lotes
    }
    public func comecar(_ lote: PedidoDeLote) async throws { try await enviar("POST", "/kanban/lotes", json: lote.corpo) }
    /// `retomar`, `levar` ou `encerrar`.
    public func lote(_ id: String, _ acao: String) async throws { try await enviar("POST", "/kanban/lotes/\(Nucleo.codificar(id))/\(acao)") }

    // De fora
    public func itensDoGitHub(_ pasta: String) async throws -> ItensDoGitHub { try await get("/github/itens?path=\(Nucleo.codificar(pasta))") }
    public func clickup(_ projeto: String) async throws -> QuadroDoClickUp { try await get("/kanban/\(Nucleo.codificar(projeto))/clickup") }
    public func listasDoClickup(_ conta: String) async throws -> [QuadroDoClickUp.Lista] {
        struct R: Decodable { var listas: [QuadroDoClickUp.Lista] }
        return try await get("/clickup/\(Nucleo.codificar(conta))/listas", como: R.self).listas
    }
    /// O token pessoal de uma conta (Configurações → Apps → API Token no ClickUp), quando ele recusa o do login. Vai para o Keychain.
    public func guardarTokenDoClickup(_ conta: String, _ token: String) async throws {
        try await enviar("PUT", "/clickup/\(Nucleo.codificar(conta))/token-api", json: ["token": token])
    }
    public func ligarClickup(_ projeto: String, conta: String, lista: QuadroDoClickUp.Lista) async throws {
        try await enviar("PUT", "/kanban/\(Nucleo.codificar(projeto))/clickup", json: ["conta": conta, "lista": lista.id, "nome": lista.caminho])
    }
    public func desligarClickup(_ projeto: String) async throws { try await enviar("DELETE", "/kanban/\(Nucleo.codificar(projeto))/clickup") }
    public func statusNoClickup(_ conta: String, _ tarefa: String, _ status: String) async throws {
        try await enviar("PATCH", "/clickup/\(Nucleo.codificar(conta))/tarefas/\(Nucleo.codificar(tarefa))", json: ["status": status])
    }
    public func painelDeAgentes() async throws -> [AgenteNoPainel] {
        struct R: Decodable { var agentes: [AgenteNoPainel] }
        return try await get("/agentes/painel", como: R.self).agentes
    }

    // Executar agora
    public func cadastrarProjeto(_ pasta: String) async throws -> Projeto { try await enviar("POST", "/projects", json: ["path": pasta]) }
    /// Uma worktree nova do projeto, com o `.env` copiado.
    public func criarWorktree(_ projeto: String, nome: String) async throws -> Worktree {
        var w = NovoWorkspace(projeto: projeto)
        w.nome = nome
        let criada = try await criar(w)
        return Worktree(path: criada.path, branch: criada.branch)
    }
}
