import Foundation

/// As automações (etapa 9e): o desenho (gatilho, passos, ligações e notas) e as contas do canvas. O arquivo é um YAML que
/// o Pedro também edita à mão, então tudo o que a tela não conhece volta como veio, na mesma ordem.
public protocol ComCampos { var campos: JSONEmOrdem.Campos { get set } }

extension ComCampos {
    public subscript(_ c: String) -> JSONEmOrdem? { get { campos[c] } set { campos[c] = newValue } }
    public func texto(_ c: String) -> String { campos[c]?.texto ?? "" }
    public func numero(_ c: String) -> Double? { campos[c]?.numero }
    public func inteiro(_ c: String) -> Int? { numero(c).flatMap { Int(exactly: $0.rounded()) } }
    public func ligado(_ c: String) -> Bool { campos[c]?.bool == true }
    public func nomes(_ c: String) -> [String] { campos[c]?.itens?.compactMap(\.texto) ?? [] }
    /// Texto vazio tira o campo: o arquivo fica limpo.
    public mutating func por(_ c: String, texto: String?) { campos[c] = texto?.nadaSeVazio.map(JSONEmOrdem.texto) }
    public mutating func por(_ c: String, numero: Double?) { campos[c] = numero.map(JSONEmOrdem.numero) }
    public mutating func por(_ c: String, ligado: Bool) { campos[c] = ligado ? .bool(true) : nil }
    public mutating func por(_ c: String, nomes: [String]) { campos[c] = .lista(nomes.map(JSONEmOrdem.texto)) }
}

public enum Ramo: String, Sendable, CaseIterable { case sim, nao = "não" }

public enum TipoDePasso: String, Sendable, CaseIterable {
    case gatilho, ferramenta, agente, condicao, aprovacao, brain, esperar, codigo
    public var rotulo: String {
        switch self {
        case .gatilho: "Gatilho"; case .ferramenta: "Ferramenta"; case .agente: "Agente"; case .condicao: "Condição"
        case .aprovacao: "Aprovação"; case .brain: "Brain"; case .esperar: "Esperar"; case .codigo: "Código"
        }
    }
    public var dica: String {
        switch self {
        case .gatilho: "Na mão, com hora marcada, por um evento ou por uma novidade"
        case .ferramenta: "Uma ferramenta dos conectores, sem gastar cota"
        case .agente: "Claude ou Codex num terminal da MÊTIS, pelo seu plano"
        case .condicao: "Uma regra de uma linha: segue pelo sim ou pelo não"
        case .aprovacao: "Pausa até você aprovar no cartão da MÊTIS"
        case .brain: "Buscar, ler, precedentes, tarefas ou linha no diário"
        case .esperar: "Um tempo antes de seguir (no teste, 3 s)"
        case .codigo: "Python ou JavaScript neste Mac; o Claude escreve pela descrição"
        }
    }
    public var simbolo: String {
        switch self {
        case .gatilho: "bolt"; case .ferramenta: "powerplug"; case .agente: "person"; case .condicao: "arrow.triangle.branch"
        case .aprovacao: "checkmark.shield"; case .brain: "brain"; case .esperar: "hourglass"; case .codigo: "chevron.left.forwardslash.chevron.right"
        }
    }
    /// Na ordem do menu de adicionar.
    public static let logica: [TipoDePasso] = [.condicao, .aprovacao, .esperar, .codigo, .brain]
}

// MARK: - Gatilho

public struct GatilhoDaAutomacao: ComCampos, Sendable, Equatable {
    public enum Tipo: String, Sendable, CaseIterable {
        case manual, agendado, evento, sondagem
        public var rotulo: String { ["Na mão", "Agendado", "Evento", "Novidade"][Tipo.allCases.firstIndex(of: self)!] }
        public var simbolo: String { ["hand.tap", "clock", "bolt", "arrow.triangle.2.circlepath"][Tipo.allCases.firstIndex(of: self)!] }
        public var dica: String {
            switch self {
            case .manual: "Pelo botão Rodar, pelo ⌘K ou por metis rodar no terminal"
            case .agendado: "Dias e hora; se o Mac dormir, roda ao acordar"
            case .evento: "Nota nova no Brain, tarefa que mudou, agente que terminou ou errou, worktree criada, captura"
            case .sondagem: "Pergunta a uma ferramenta de tempos em tempos e roda quando aparece item novo"
            }
        }
    }
    public static let eventos: [(id: String, rotulo: String, campos: String)] = [
        ("brain.nota", "nota nova no Brain", "caminho, titulo, projeto, tipo"),
        ("tarefa.moveu", "tarefa mudou de coluna", "projeto, id, texto, de, para"),
        ("agente.terminou", "agente terminou", "sessao, titulo, cli, cwd, previa"),
        ("agente.errou", "agente saiu com erro", "sessao, titulo, cli, cwd, codigo"),
        ("worktree.criada", "worktree criada", "projeto, caminho, branch"),
        ("captura", "captura rápida", "texto"),
    ]
    public static let dias = ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"]

    public var campos: JSONEmOrdem.Campos
    public init(campos: JSONEmOrdem.Campos = ["tipo": .texto("manual")]) { self.campos = campos }

    public var tipo: Tipo { Tipo(rawValue: texto("tipo")) ?? .manual }
    /// 0 é segunda, 6 é domingo.
    public var dias: [Int] { campos["dias"]?.itens?.compactMap { $0.numero.map { Int($0) } }.filter { (0...6).contains($0) } ?? [] }

    /// Trocar o jeito de começar: o que já estava preenchido fica, o que falta ganha o padrão.
    public mutating func trocar(para t: Tipo) {
        campos["tipo"] = .texto(t.rawValue)
        func padrao(_ c: String, _ v: JSONEmOrdem) { if campos[c]?.cheio == nil { campos[c] = v } }
        switch t {
        case .manual: break
        case .agendado:
            if dias.isEmpty { campos["dias"] = .lista((0...4).map { .numero(Double($0)) }) }
            if texto("hora").isEmpty { campos["hora"] = .texto("08:00") }
            padrao("recupera_min", .numero(60))
        case .evento: padrao("evento", .texto("agente.terminou"))
        case .sondagem:
            padrao("ferramenta", .texto("")); padrao("argumentos", .objeto([:])); padrao("cada_min", .numero(15)); padrao("chave", .texto("id"))
        }
    }

    public mutating func alternar(dia: Int) {
        let d = dias, novos = d.contains(dia) ? d.filter { $0 != dia } : (d + [dia]).sorted()
        campos["dias"] = .lista(novos.map { .numero(Double($0)) })
    }

    static func rotulo(dos dias: [Int]) -> String {
        let d = dias.sorted()
        switch d {
        case []: return "sem dias"
        case Array(0...6): return "todo dia"
        case Array(0...4): return "seg a sex"
        case Array(0...5): return "seg a sáb"
        case [5, 6]: return "fim de semana"
        default: return d.map { Self.dias[$0] }.joined(separator: ", ")
        }
    }

    /// "seg a sex · 08:00", "agente terminou", "a cada 15 min", "na mão".
    public var quando: String {
        switch tipo {
        case .manual: "na mão"
        case .agendado: "\(Self.rotulo(dos: dias)) · \(texto("hora").nadaSeVazio ?? "--:--")"
        case .evento: Self.eventos.first { $0.id == texto("evento") }?.rotulo ?? texto("evento").nadaSeVazio ?? "evento"
        case .sondagem: "a cada \(inteiro("cada_min") ?? 15) min"
        }
    }

    /// O filtro do evento, uma linha `campo=valor` por vez.
    public var filtro: String {
        get { campos["filtro"]?.campos?.pares.map { "\($0.chave)=\($0.valor.corrido)" }.joined(separator: "\n") ?? "" }
        set {
            var f = JSONEmOrdem.Campos()
            for l in newValue.split(separator: "\n") {
                guard let i = l.firstIndex(of: "="), i > l.startIndex else { continue }
                f[l[..<i].trimmingCharacters(in: .whitespaces)] = .texto(l[l.index(after: i)...].trimmingCharacters(in: .whitespaces))
            }
            campos["filtro"] = f.pares.isEmpty ? nil : .objeto(f)
        }
    }
}

// MARK: - Passos

public struct PassoDaAutomacao: ComCampos, Sendable, Equatable, Identifiable {
    public static let acoesDoBrain: [(id: String, rotulo: String)] = [("buscar", "buscar notas"), ("ler", "ler uma nota"), ("precedentes", "precedentes"), ("tarefas", "tarefas do kanban"), ("diario", "linha no diário")]
    public static let tiposDeSaida: [(id: String, rotulo: String)] = [("texto", "texto"), ("numero", "número"), ("lista", "lista"), ("objeto", "objeto"), ("sim/nao", "sim/não")]

    public var campos: JSONEmOrdem.Campos
    public init(campos: JSONEmOrdem.Campos) { self.campos = campos }

    /// Um passo novo, já com o que o tipo pede. O id e o lugar quem dá é o desenho.
    public init(_ tipo: TipoDePasso, titulo: String? = nil, _ mais: JSONEmOrdem.Campos = [:]) {
        campos = ["id": .texto(""), "tipo": .texto(tipo.rawValue), "titulo": .texto(titulo ?? tipo.rotulo)]
        let padrao: JSONEmOrdem.Campos = switch tipo {
        case .condicao: ["regra": .texto("")]
        case .aprovacao: ["mensagem": .texto(""), "prazo_min": .numero(60)]
        case .esperar: ["minutos": .numero(5)]
        case .codigo: ["linguagem": .texto("python"), "codigo": .texto(""), "descricao": .texto(""), "tempo_limite_s": .numero(30)]
        case .brain: ["acao": .texto("buscar"), "termos": .texto(""), "limite": .numero(10)]
        default: [:]
        }
        for p in padrao.pares + mais.pares { campos[p.chave] = p.valor }
    }

    public var id: String { texto("id") }
    public var tipo: TipoDePasso { TipoDePasso(rawValue: texto("tipo")) ?? .ferramenta }
    public var titulo: String { texto("titulo") }
    public var desligado: Bool { ligado("desligado") }
    /// Dados guardados de uma execução: no teste, valem no lugar da chamada.
    public var fixado: JSONEmOrdem? { campos["fixado"]?.cheio }
    public var cli: String { texto("cli").nadaSeVazio ?? "claude" }
    /// Os campos combinados da saída do agente, na ordem.
    public var saida: [(campo: String, tipo: String)] {
        get { campos["saida"]?.campos?.pares.map { ($0.chave, $0.valor.texto ?? "texto") } ?? [] }
        set {
            let cheios = newValue.filter { !$0.campo.isEmpty }
            campos["saida"] = cheios.isEmpty ? nil : .objeto(.init(cheios.map { .init(chave: $0.campo, valor: .texto($0.tipo)) }))
        }
    }

    /// A linha embaixo do nome.
    public var embaixo: String {
        switch tipo {
        case .gatilho: ""
        case .ferramenta: texto("ferramenta").nadaSeVazio.map(FerramentaDoCatalogo.curto) ?? "escolha a ferramenta"
        case .agente: "\(cli) · \(texto("modelo").nadaSeVazio ?? "padrão")"
        case .condicao: texto("regra").trimmingCharacters(in: .whitespaces).nadaSeVazio ?? "sem regra ainda"
        case .aprovacao: "responder em até \(inteiro("prazo_min") ?? 60) min"
        case .brain: Self.acoesDoBrain.first { $0.id == texto("acao") }?.rotulo ?? "escolha a ação"
        case .esperar: "\(Formato.umaCasa(numero("minutos") ?? 1)) min"
        case .codigo: (texto("linguagem") == "javascript" ? "JavaScript" : "Python") + (texto("codigo").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? " · sem código ainda" : "")
        }
    }
}

public struct LigacaoDaAutomacao: Sendable, Equatable, Identifiable {
    public var de: String, para: String, ramo: Ramo?
    public init(_ de: String, _ para: String, _ ramo: Ramo? = nil) { (self.de, self.para, self.ramo) = (de, para, ramo) }
    public var id: String { "\(de)>\(para)>\(ramo?.rawValue ?? "")" }
}

public struct NotaDaAutomacao: ComCampos, Sendable, Equatable, Identifiable {
    public var campos: JSONEmOrdem.Campos
    public init(campos: JSONEmOrdem.Campos) { self.campos = campos }
    public init(em p: PontoDaCena, titulo: String = "Nota", texto: String = "") {
        campos = ["id": .texto("nota-" + Quadro.idNovo().prefix(8)), "titulo": .texto(titulo), "texto": .texto(texto), "x": .numero(p.x.rounded()), "y": .numero(p.y.rounded()), "w": .numero(260)]
    }
    public var id: String { texto("id") }
    public var x: Double { numero("x") ?? 0 }
    public var y: Double { numero("y") ?? 0 }
    public var largura: Double { numero("w") ?? 240 }
}

// MARK: - O desenho

/// Um bloco do canvas: o gatilho ou um passo, com lugar garantido (um YAML escrito à mão pode vir sem).
public struct BlocoDaAutomacao: Sendable, Equatable, Identifiable {
    public static let lado = 84.0, larguraDoAgente = 240.0, vao = 130.0
    public var id: String, tipo: TipoDePasso, titulo: String, x: Double, y: Double, passo: PassoDaAutomacao?

    public static func largura(_ t: TipoDePasso) -> Double { t == .agente ? larguraDoAgente : lado }
    public var largura: Double { Self.largura(tipo) }
    public var lugar: Retangulo { Retangulo(x: x, y: y, largura: largura, altura: Self.lado) }
    /// Com o nome embaixo, ou com o que fica pendurado no agente.
    public var ocupa: Retangulo { Retangulo(x: x - 46, y: y, largura: largura + 92, altura: Self.lado + (tipo == .agente ? 92 : 60)) }
    public var entrada: PontoDaCena { PontoDaCena(x, y + Self.lado / 2) }
    public func saida(_ r: Ramo?) -> PontoDaCena { PontoDaCena(x + largura, y + Self.lado * (tipo == .condicao ? (r == .nao ? 0.7 : 0.3) : 0.5)) }
    /// A condição tem duas saídas.
    public var ramos: [Ramo?] { tipo == .condicao ? [.sim, .nao] : [nil] }
}

public struct PontaSolta: Sendable, Identifiable {
    public var bloco: BlocoDaAutomacao, ramo: Ramo?
    public var id: String { "\(bloco.id).\(ramo?.rawValue ?? "")" }
}

/// Onde entra o passo novo.
public enum OndeEntra: Sendable, Equatable {
    case solto
    case depois(String, Ramo?)
    case entre(LigacaoDaAutomacao)
    /// Não é passo: troca o jeito de começar.
    case gatilho
}

public struct DesenhoDaAutomacao: Sendable, Equatable {
    public static let gatilho = "gatilho"
    public var nome: String
    public var descricao: String
    public var gatilho: GatilhoDaAutomacao
    public var passos: [PassoDaAutomacao]
    public var ligacoes: [LigacaoDaAutomacao]
    public var notas: [NotaDaAutomacao]

    public init(nome: String = "", descricao: String = "", gatilho: GatilhoDaAutomacao = .init(), passos: [PassoDaAutomacao] = [], ligacoes: [LigacaoDaAutomacao] = [], notas: [NotaDaAutomacao] = []) {
        (self.nome, self.descricao, self.gatilho, self.passos, self.ligacoes, self.notas) = (nome, descricao, gatilho, passos, ligacoes, notas)
    }

    public init(_ j: JSONEmOrdem) {
        self.init(nome: j["nome"]?.texto ?? "", descricao: j["descricao"]?.texto ?? "", gatilho: j["gatilho"]?.campos.map { GatilhoDaAutomacao(campos: $0) } ?? .init(),
                  passos: j["passos"]?.itens?.compactMap { $0.campos.map { PassoDaAutomacao(campos: $0) } } ?? [],
                  ligacoes: j["ligacoes"]?.itens?.compactMap { l in l["de"]?.texto.flatMap { de in l["para"]?.texto.map { LigacaoDaAutomacao(de, $0, l["ramo"]?.texto.flatMap(Ramo.init(rawValue:))) } } } ?? [],
                  notas: j["notas"]?.itens?.compactMap { $0.campos.map { NotaDaAutomacao(campos: $0) } } ?? [])
    }

    public var json: JSONEmOrdem {
        .objeto(["nome": .texto(nome), "descricao": .texto(descricao), "gatilho": .objeto(gatilho.campos), "passos": .lista(passos.map { .objeto($0.campos) }),
                 "ligacoes": .lista(ligacoes.map { l in
                     var c: JSONEmOrdem.Campos = ["de": .texto(l.de), "para": .texto(l.para)]
                     c["ramo"] = l.ramo.map { .texto($0.rawValue) }
                     return .objeto(c)
                 }),
                 "notas": .lista(notas.map { .objeto($0.campos) })])
    }

    public func passo(_ id: String) -> PassoDaAutomacao? { passos.first { $0.id == id } }
    public func titulo(_ id: String) -> String { id == Self.gatilho ? "gatilho" : passo(id)?.titulo ?? id }

    // MARK: Blocos

    /// A camada de cada bloco, pelo caminho mais longo a partir do gatilho (a regra do motor).
    var camadas: [String: Int] {
        var c = [Self.gatilho: 0]
        for _ in 0...(passos.count + 1) {
            var mudou = false
            for l in ligacoes { if let de = c[l.de], c[l.para] ?? -1 < de + 1 { c[l.para] = de + 1; mudou = true } }
            if !mudou { break }
        }
        return c
    }

    public var blocos: [BlocoDaAutomacao] {
        let c = camadas
        var porCamada: [Int: Int] = [:]
        return [BlocoDaAutomacao(id: Self.gatilho, tipo: .gatilho, titulo: gatilho.quando.prefix(1).uppercased() + gatilho.quando.dropFirst(), x: gatilho.numero("x") ?? 0, y: gatilho.numero("y") ?? 0, passo: nil)]
            + passos.map { p in
                var (x, y) = (p.numero("x"), p.numero("y"))
                if x == nil || y == nil {
                    let camada = c[p.id] ?? 1, i = porCamada[camada, default: 0]
                    porCamada[camada] = i + 1
                    x = x ?? Double(camada) * (BlocoDaAutomacao.lado + BlocoDaAutomacao.vao)
                    y = y ?? Double(i) * 160
                }
                return BlocoDaAutomacao(id: p.id, tipo: p.tipo, titulo: p.titulo, x: x!, y: y!, passo: p)
            }
    }

    /// O retângulo que enquadra tudo.
    public var moldura: Retangulo {
        Retangulo.juntar(blocos.map(\.ocupa) + notas.map { Retangulo(x: $0.x, y: $0.y, largura: $0.largura, altura: 130) })!
    }

    /// Saídas livres: ganham o "+" na ponta.
    public var pontas: [PontaSolta] {
        blocos.flatMap { b in b.ramos.filter { r in !ligacoes.contains { $0.de == b.id && (b.tipo != .condicao || $0.ramo == r) } }.map { PontaSolta(bloco: b, ramo: $0) } }
    }

    public mutating func mover(_ id: String, _ x: Double, _ y: Double) {
        func ir(_ c: inout some ComCampos) { c["x"] = .numero(x.rounded()); c["y"] = .numero(y.rounded()) }
        if id == Self.gatilho { ir(&gatilho) }
        else if let i = passos.firstIndex(where: { $0.id == id }) { ir(&passos[i]) }
        else if let i = notas.firstIndex(where: { $0.id == id }) { ir(&notas[i]) }
    }

    public mutating func mudar(_ id: String, _ f: (inout PassoDaAutomacao) -> Void) { if let i = passos.firstIndex(where: { $0.id == id }) { f(&passos[i]) } }
    public mutating func mudar(nota id: String, _ f: (inout NotaDaAutomacao) -> Void) { if let i = notas.firstIndex(where: { $0.id == id }) { f(&notas[i]) } }

    public mutating func tirar(_ id: String) {
        guard id != Self.gatilho else { return }
        passos.removeAll { $0.id == id }
        notas.removeAll { $0.id == id }
        ligacoes.removeAll { $0.de == id || $0.para == id || $0.id == id }
    }

    // MARK: Ligações

    /// Dá para sair de `de` e chegar em `a`?
    public func chega(_ de: String, a: String) -> Bool {
        var vistos: Set<String> = [], fila = [de]
        while let id = fila.popLast() {
            if id == a { return true }
            if vistos.insert(id).inserted { fila += ligacoes.filter { $0.de == id }.map(\.para) }
        }
        return false
    }

    /// O que vem antes de um passo, do mais perto ao mais longe (o que as expressões dele enxergam).
    public func antes(de id: String) -> [String] {
        var saida: [String] = [], fila = [id]
        while !fila.isEmpty {
            let atual = fila.removeFirst()
            for l in ligacoes where l.para == atual && !saida.contains(l.de) { saida.append(l.de); fila.append(l.de) }
        }
        return saida
    }

    public func ramoLivre(_ id: String) -> Ramo { ligacoes.contains { $0.de == id && $0.ramo == .sim } ? .nao : .sim }

    /// O motivo, se não der para ligar.
    public mutating func ligar(_ de: String, _ para: String, _ ramo: Ramo? = nil) -> String? {
        if para == Self.gatilho { return "O gatilho é o começo: nada liga nele." }
        let r = passo(de)?.tipo == .condicao ? ramo ?? ramoLivre(de) : nil, nova = LigacaoDaAutomacao(de, para, r)
        if ligacoes.contains(nova) { return nil }
        if chega(para, a: de) { return "Essa ligação fecharia um ciclo; a automação anda sempre para a frente." }
        ligacoes.append(nova)
        return nil
    }

    // MARK: Nomes

    /// O motor recusa dois passos com o mesmo nome: as expressões usam o nome.
    public func usado(_ titulo: String, menos: String? = nil) -> Bool {
        let k = Kanban.dobrar(titulo.trimmingCharacters(in: .whitespaces))
        return k == Self.gatilho || passos.contains { $0.id != menos && Kanban.dobrar($0.titulo) == k }
    }

    public func tituloLivre(_ base: String, menos: String? = nil) -> String {
        let limpo = base.trimmingCharacters(in: .whitespaces).nadaSeVazio ?? "Passo"
        return usado(limpo, menos: menos) ? (2...).lazy.map { "\(limpo) \($0)" }.first { !usado($0, menos: menos) }! : limpo
    }

    /// Minúsculas, números e hífen; não muda depois de criado.
    public func idLivre(_ titulo: String) -> String {
        let base = Kanban.dobrar(titulo).split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-").prefix(40).trimmingCharacters(in: ["-"]).nadaSeVazio ?? "passo"
        let tomados = Set(passos.map(\.id) + [Self.gatilho])
        return tomados.contains(base) ? (2...).lazy.map { "\(base)-\($0)" }.first { !tomados.contains($0) }! : base
    }

    /// Trocar o nome leva junto as expressões dos outros passos. Devolve o motivo, se não der.
    public mutating func renomear(_ id: String, _ titulo: String) -> String? {
        guard let velho = passo(id)?.titulo else { return nil }
        let novo = titulo.trimmingCharacters(in: .whitespaces)
        if novo.isEmpty { return "O passo precisa de um nome." }
        if usado(novo, menos: id) { return "Já existe um passo «\(novo)». As expressões usam o nome, então ele precisa ser único." }
        if novo == velho { return nil }
        passos = passos.map { p in
            var p = p
            p.campos = Expressao.trocar(.objeto(p.campos), de: velho, para: novo).campos ?? p.campos
            if p.id == id { p["titulo"] = .texto(novo) }
            return p
        }
        return nil
    }

    // MARK: Passo novo

    /// Põe o passo no lugar certo, já ligado, e devolve o id dele.
    public mutating func por(_ novo: PassoDaAutomacao, _ onde: OndeEntra, centro: PontoDaCena) -> String {
        let bs = blocos, titulo = tituloLivre(novo.titulo), id = idLivre(titulo), w = BlocoDaAutomacao.largura(novo.tipo)
        let ocupado = { (x: Double, y: Double) in bs.contains { abs($0.x - x) < 170 && abs($0.y - y) < BlocoDaAutomacao.lado + 60 } }
        var (x, y) = ((centro.x - w / 2).rounded(), (centro.y - BlocoDaAutomacao.lado / 2).rounded())
        var livre = true
        switch onde {
        case .entre(let l):
            if let a = bs.first(where: { $0.id == l.de }), let b = bs.first(where: { $0.id == l.para }) {
                (x, y, livre) = (b.x, (a.tipo == .condicao ? b.y : (a.y + b.y) / 2).rounded(), false)
                for n in bs where n.x >= b.x && n.passo != nil { mover(n.id, n.x + w + BlocoDaAutomacao.vao, n.y) }
                ligacoes.removeAll { $0 == l }
                ligacoes += [LigacaoDaAutomacao(a.id, id, l.ramo), LigacaoDaAutomacao(id, b.id, novo.tipo == .condicao ? .sim : nil)]
            }
        case .depois(let de, let ramo):
            if let a = bs.first(where: { $0.id == de }) {
                let r = a.tipo == .condicao ? ramo ?? ramoLivre(de) : nil
                (x, y) = (a.x + a.largura + BlocoDaAutomacao.vao, a.y + (r == .sim ? -80 : r == .nao ? 100 : 0))
                ligacoes.append(LigacaoDaAutomacao(de, id, r))
            }
        case .solto, .gatilho: break
        }
        while livre, ocupado(x, y) { y += BlocoDaAutomacao.lado + 70 }
        var p = novo
        (p["id"], p["titulo"], p["x"], p["y"]) = (.texto(id), .texto(titulo), .numero(x), .numero(y))
        passos.append(p)
        return id
    }

    /// A ligação acendeu nessa execução? (os dois lados rodaram, pelo ramo certo)
    public func acesa(_ l: LigacaoDaAutomacao, _ passos: [String: PassoExecutado]) -> Bool {
        guard let a = passos[l.de], a.estado == .ok, let b = passos[l.para], b.estado != .pulado, b.estado != .recusado else { return false }
        return l.ramo == nil || a.saida?["ramo"]?.texto == l.ramo?.rawValue
    }
}

/// `{{Nome do passo.campo}}`.
public enum Expressao {
    public static func tem(_ t: String) -> Bool { t.contains(/\{\{[^}]+\}\}/) }

    /// O texto em pedaços: o que é expressão (sem as chaves) e o que é texto.
    public static func pedacos(_ t: String) -> [(texto: String, expressao: Bool)] {
        var saida: [(String, Bool)] = [], fim = t.startIndex
        for m in t.matches(of: /\{\{([^}]+)\}\}/) {
            if m.range.lowerBound > fim { saida.append((String(t[fim..<m.range.lowerBound]), false)) }
            saida.append((m.1.trimmingCharacters(in: .whitespaces), true))
            fim = m.range.upperBound
        }
        if fim < t.endIndex { saida.append((String(t[fim...]), false)) }
        return saida
    }

    static func trocar(_ v: JSONEmOrdem, de: String, para: String) -> JSONEmOrdem {
        let nome = NSRegularExpression.escapedPattern(for: de.trimmingCharacters(in: .whitespaces))
        guard let r = try? NSRegularExpression(pattern: "\\{\\{(\\s*)\(nome)(?=\\s*(?:\\.|\\[|\\}\\}))", options: .caseInsensitive) else { return v }
        let por = "{{$1" + NSRegularExpression.escapedTemplate(for: para)
        func andar(_ v: JSONEmOrdem) -> JSONEmOrdem {
            switch v {
            case .texto(let t): .texto(r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: por))
            case .lista(let l): .lista(l.map(andar))
            case .objeto(let c): .objeto(.init(c.pares.map { .init(chave: $0.chave, valor: andar($0.valor)) }))
            default: v
            }
        }
        return andar(v)
    }
}
