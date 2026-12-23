import MetisNucleo
import SwiftUI

/// O Kanban (etapa 7b, o `KanbanView.tsx`): as tarefas das notas por estado, com a coluna Auto; os projetos por
/// estágio; e os agentes abertos pelo que estão fazendo.
struct KanbanTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @FocusState private var noQuadro: Bool
    @FocusState private var naBusca: Bool
    @State private var atendeu = false

    var body: some View {
        @Bindable var kanban = estado.kanban!
        let recorte = Kanban.filtrar(kanban.tarefas, projeto: kanban.projeto, rotulos: kanban.rotulos, busca: kanban.busca)
        let colunas = Kanban.colunas(recorte, fila: kanban.fila, lotes: kanban.lotes, projeto: kanban.projeto)
        VStack(spacing: 0) {
            cabecalho
            if kanban.modo == .tarefas {
                filtros
                if kanban.escolhendo { faixaDoLote }
            }
            Group {
                switch kanban.modo {
                case .tarefas: QuadroDeTarefas(estado: estado, colunas: colunas)
                case .projetos: QuadroPorEstagio(estado: estado)
                case .agentes: PainelDeAgentes(estado: estado)
                }
            }
            .padding(.top, 14)
            rodape(recorte)
        }
        .focusable().focusEffectDisabled().focused($noQuadro)
        .onKeyPress(phases: [.down, .repeat]) { teclar($0, colunas) }
        .overlay { if let t = kanban.tarefa(kanban.aberta) { TarefaAberta(estado: estado, tarefa: t).id(t.projeto).transition(.opacity) } }
        .animation(.easeOut(duration: 0.14), value: kanban.aberta == nil)
        .sheet(item: $kanban.rodar) { RodarSozinha(estado: estado, tarefa: $0).environment(\.tema, tema) }
        .sheet(isPresented: $kanban.montandoLote) { RodarEmLote(estado: estado, tarefas: kanban.escolhidas.compactMap(kanban.tarefa)).environment(\.tema, tema) }
        .alert("Excluir a tarefa?", isPresented: Binding { kanban.excluindo != nil } set: { if !$0 { kanban.excluindo = nil } }, presenting: kanban.excluindo) { t in
            Button("Excluir", role: .destructive) { kanban.excluir(t) }
            Button("Cancelar", role: .cancel) {}
        } message: { t in Text("\"\(Texto.limpo(t.titulo))\"\n\n\(Kanban.aoExcluir(t))") }
        .task(id: Chave(estado, .brain)) {
            await kanban.ler()
            if !atendeu, kanban.lido { atendeu = true; kanban.atender(estado.pedido) }
        }
        .task(id: "\(kanban.projeto ?? "")|\(kanban.modo)|\(estado.nucleo?.runtime.token ?? "")") { if kanban.modo == .tarefas { await kanban.lerGitHub() } }
        .onAppear { noQuadro = true }
        .onChange(of: kanban.aberta) { _, nova in if nova == nil { noQuadro = true } }
        .onChange(of: kanban.buscando) { _, sim in if sim { naBusca = true } }
    }

    // MARK: - Teclado

    /// Setas andam pelos cartões, ⏎ abre, ⌫ exclui, espaço marca no lote, / busca.
    private func teclar(_ tecla: KeyPress, _ c: Kanban.Colunas) -> KeyPress.Result {
        let kanban = estado.kanban!
        guard kanban.modo == .tarefas, kanban.aberta == nil, tecla.modifiers.subtracting([.numericPad, .function]).isEmpty else { return .ignored }
        let passo: (Int, Int)? = switch tecla.key {
        case .leftArrow: (-1, 0)
        case .rightArrow: (1, 0)
        case .upArrow: (0, -1)
        case .downArrow: (0, 1)
        default: nil
        }
        if let passo {
            let lista = { (e: EstadoDaTarefa) in kanban.recolhidas.contains(e) ? [] : e == .concluida ? c.concluidas(todas: kanban.todasConcluidas) : c.lista(e) }
            let ordem = [lista(.pendente), c.auto, lista(.emAndamento), lista(.emTeste), lista(.concluida)].map { $0.map(\.chave) }
            kanban.cursor = Kanban.andar(ordem, de: kanban.cursor, x: passo.0, y: passo.1)
            return .handled
        }
        if tecla.characters == "/" { kanban.buscando = true; naBusca = true; return .handled }
        if tecla.key == .escape, kanban.escolhendo { kanban.escolhendo = false; return .handled }
        guard let t = kanban.tarefa(kanban.cursor) else { return .ignored }
        let item = Kanban.porTarefa(kanban.fila.itens)[t.chave]
        switch tecla.key {
        case .return: kanban.aberta = t.chave
        case .delete, .deleteForward: if item?.status != .rodando { kanban.excluindo = t }
        case .space where kanban.escolhendo: if kanban.escolhidas.contains(t.chave) || kanban.porQueNao(t, item) == nil { kanban.alternarEscolha(t.chave) }
        default: return .ignored
        }
        return .handled
    }

    // MARK: - Cabeçalho

    private var cabecalho: some View {
        @Bindable var kanban = estado.kanban!
        return HStack(spacing: 10) {
            Text("Kanban").font(.metisTitulo(26)).foregroundStyle(tema.cor("tx")).padding(.trailing, 8)
            Picker("Quadro", selection: $kanban.modo) { ForEach(KanbanEstado.Modo.allCases, id: \.self) { Text($0.rotulo).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer(minLength: 8)
            if kanban.modo == .tarefas {
                resumoDoAuto
                busca
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Atualizar, nota e repositório", tamanho: 30) {
                    Button("Atualizar") { Task { await kanban.ler() } }
                    if let p = kanban.projetos.first(where: { $0.name == kanban.projeto }) {
                        Divider()
                        Button("Abrir a nota de \(p.name) no Brain") { estado.abrirNota(p.name) }
                        if !p.directory.isEmpty { Button("Abrir o repositório") { abrirRepositorio(p, estado) } }
                    }
                }
                Button { kanban.comecarNova() } label: { Label("Nova tarefa", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario)).help("Escreve nas Próximas ações do projeto (⌘N)")
            }
        }
        .padding(.horizontal, 24).padding(.top, 38)
    }

    private var resumoDoAuto: some View {
        let fila = estado.kanban.fila
        return HStack(spacing: 6) {
            Image(systemName: "bolt.fill").font(.system(size: 11)).foregroundStyle(tema.cor(fila.rodando > 0 ? "run" : "fnt"))
            Text("\(Text("\(fila.rodando) rodando").foregroundStyle(tema.cor("tx"))) · \(fila.na_fila) na fila")
        }
        .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize().padding(.horizontal, 11).frame(height: 28).background(tema.cor("bar"), in: Capsule())
        .help("A coluna Auto roda \(fila.limite) por vez")
    }

    @ViewBuilder
    private var busca: some View {
        @Bindable var kanban = estado.kanban!
        if kanban.buscando || !kanban.busca.isEmpty {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                TextField("Buscar tarefa", text: $kanban.busca).textFieldStyle(.plain).font(.metis(13)).focused($naBusca)
                    .onSubmit { noQuadro = true }
                    .onExitCommand { kanban.busca = ""; kanban.buscando = false; noQuadro = true }
                if !kanban.busca.isEmpty { BotaoDeSimbolo(simbolo: "xmark", ajuda: "Limpar a busca", tamanho: 20) { kanban.busca = ""; kanban.buscando = false } }
            }
            .padding(.leading, 11).padding(.trailing, 5).frame(width: 210, height: 28).background(tema.cor("bg"), in: Capsule())
            .overlay { Capsule().stroke(tema.cor(naBusca ? "acc" : "line2"), lineWidth: 1) }
        } else {
            BotaoDeSimbolo(simbolo: "magnifyingglass", ajuda: "Buscar tarefa (⌘F)", tamanho: 28) { kanban.buscando = true }
        }
    }

    private var filtros: some View {
        let kanban = estado.kanban!
        let (aVista, outros) = Kanban.pilulas(kanban.projetos, escolhido: kanban.projeto)
        let rotulos = Kanban.rotulos(kanban.tarefas, projeto: kanban.projeto)
        return VStack(alignment: .leading, spacing: 9) {
            FlowDeAnexos(espaco: 5) {
                pilula(nil, "Todos", nil)
                ForEach(aVista) { p in pilula(p.name, p.name, tema.matiz(p.name)).help("\(p.name): \(Texto.plural(p.abertas, "aberta", "abertas"))") }
                if !outros.isEmpty {
                    Menu("Outros projetos") { ForEach(outros) { p in Button(p.name) { kanban.projeto = p.name } } }
                        .menuStyle(.button).buttonStyle(.plain).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("mut")).fixedSize().padding(.horizontal, 8).frame(height: 28)
                }
            }
            if !rotulos.isEmpty {
                FlowDeAnexos(espaco: 6) {
                    ForEach(rotulos.prefix(14), id: \.self) { r in
                        let ligado = kanban.rotulos.contains(r)
                        Rotulo(nome: r, ligado: ligado) { kanban.rotulos = ligado ? kanban.rotulos.filter { $0 != r } : kanban.rotulos + [r] }
                    }
                    if !kanban.rotulos.isEmpty { Button("limpar") { kanban.rotulos = [] }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct")).padding(.horizontal, 4).padding(.vertical, 2) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pilula(_ valor: String?, _ nome: String, _ cor: Color?) -> some View {
        let ligada = estado.kanban.projeto == valor
        return Button { estado.kanban.projeto = valor } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3).fill(cor ?? tema.cor("tx")).frame(width: 8, height: 8)
                Text(nome).font(.metis(12.5, .medium)).lineLimit(1)
            }
            .foregroundStyle(tema.cor(ligada ? "tx" : "mut")).padding(.horizontal, 11).frame(height: 28).background(ligada ? tema.realce : .clear, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
    }

    private var faixaDoLote: some View {
        let kanban = estado.kanban!, n = kanban.escolhidas.count
        return HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.merge").foregroundStyle(tema.cor("acc"))
            Text("**Rodar em lote:** marque de \(Lote.minimo) a \(Lote.maximo) cartões de um projeto só. Cada um roda na sua worktree e um orquestrador integra tudo no main.").foregroundStyle(tema.cor("mut")).lineLimit(2)
            Spacer(minLength: 8)
            Text(Texto.plural(n, "escolhida", "escolhidas")).font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).fixedSize()
            Button("Cancelar") { kanban.escolhendo = false }.buttonStyle(BotaoMetis(papel: .normal))
            Button("Rodar em lote…") { kanban.montandoLote = true }.buttonStyle(BotaoMetis(papel: .primario)).disabled(n < Lote.minimo).opacity(n < Lote.minimo ? 0.5 : 1)
        }
        .font(.metis(12.5)).padding(.horizontal, 14).padding(.vertical, 9).background(tema.cor("acc").opacity(0.1), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 24).padding(.top, 12)
    }

    private func rodape(_ recorte: [Tarefa]) -> some View {
        let kanban = estado.kanban!
        let abertas = kanban.projetos.reduce(0) { $0 + $1.abertas }, concluidas = recorte.count { $0.state == .concluida }
        let texto = switch kanban.modo {
        case .projetos: "\(Texto.plural(kanban.projetos.count, "projeto", "projetos")) · \(Texto.plural(abertas, "ação aberta", "ações abertas"))"
        case .tarefas: "\(Texto.plural(recorte.count - concluidas, "aberta", "abertas")) · \(Texto.plural(concluidas, "concluída", "concluídas"))"
        case .agentes: "os Claude e Codex abertos, pelo estado"
        }
        return Text(texto).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 28).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Cadastra o repositório na barra lateral, se preciso, e vai para ele nos Terminais.
@MainActor
func abrirRepositorio(_ p: ProjetoDoQuadro, _ estado: EstadoApp) {
    estado.pedir { nucleo in
        let cadastrado = try await nucleo.cadastrarProjeto(p.directory)
        if !estado.projetos.contains(where: { $0.id == cadastrado.id }) { estado.projetos.append(cadastrado) }
        await estado.terminais.lerWorktrees()
        estado.tela = .projeto(cadastrado.id)
    }
}

/// As colunas dividem a largura por igual, com um mínimo; quando não cabem, o quadro rola para o lado.
struct LinhaDeColunas<Conteudo: View>: View {
    /// Quantas abertas e quantas recolhidas.
    let abertas: Int
    var recolhidas = 0
    @ViewBuilder let conteudo: (CGFloat) -> Conteudo

    var body: some View {
        GeometryReader { g in
            let vaos = CGFloat(abertas + recolhidas - 1) * 12, livre = g.size.width - 48 - vaos - CGFloat(recolhidas) * 44
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) { conteudo(max(236, livre / CGFloat(max(1, abertas)))) }.padding(.horizontal, 24).frame(height: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }
}

// MARK: - As tarefas

private struct QuadroDeTarefas: View {
    let estado: EstadoApp
    let colunas: Kanban.Colunas
    @Environment(\.tema) private var tema

    private var kanban: KanbanEstado { estado.kanban }
    private static let simbolos: [EstadoDaTarefa: String] = [.pendente: "hourglass", .emAndamento: "circle.lefthalf.filled", .emTeste: "eye", .concluida: "checkmark.circle.fill"]
    private static let vazios: [EstadoDaTarefa: String] = [
        .pendente: "Nada pendente. O + escreve uma tarefa nas Próximas ações do projeto.", .emAndamento: "Nenhuma tarefa em andamento.",
        .emTeste: "O trabalho pronto espera aqui a sua revisão.", .concluida: "Nada concluído ainda.",
    ]

    var body: some View {
        let itens = Kanban.porTarefa(kanban.fila.itens)
        let partes = Dictionary(kanban.lotes.flatMap(\.tarefas).map { ($0.item, $0.estado) }) { _, novo in novo }
        let projeto = kanban.projetos.first { $0.name == kanban.projeto }
        let clickup = projeto != nil && estado.conectores.contains { $0.kind == "clickup" }
        let deFora = (clickup ? 1 : 0) + (kanban.github != nil && projeto != nil ? 1 : 0)
        LinhaDeColunas(abertas: 5 - kanban.recolhidas.count + deFora, recolhidas: kanban.recolhidas.count) { largura in
            coluna(.pendente, colunas.lista(.pendente), itens, partes, largura)
            auto(itens).frame(width: largura)
            coluna(.emAndamento, colunas.lista(.emAndamento), itens, partes, largura)
            coluna(.emTeste, colunas.lista(.emTeste), itens, partes, largura)
            coluna(.concluida, colunas.concluidas(todas: kanban.todasConcluidas), itens, partes, largura)
            if clickup, let projeto { ColunaDoClickUp(estado: estado, projeto: projeto).id(projeto.name).frame(width: largura) }
            if let github = kanban.github, let projeto { ColunaDoGitHub(estado: estado, projeto: projeto, itens: github).frame(width: largura) }
        }
        .overlay { if !kanban.lido { ProgressView() } }
    }

    private func soltar(_ chaves: [String], em destino: EstadoDaTarefa) { chaves.compactMap(kanban.tarefa).forEach { kanban.mover($0, para: destino) } }

    @ViewBuilder
    private func coluna(_ e: EstadoDaTarefa, _ lista: [Tarefa], _ itens: [String: ItemDoAuto], _ partes: [String: Lote.Parte.Estado], _ largura: CGFloat) -> some View {
        let total = colunas.lista(e).count, simbolo = Self.simbolos[e]!
        if kanban.recolhidas.contains(e) {
            ColunaRecolhida(titulo: e.rotulo, simbolo: simbolo, cor: tema.cor(e.cor), conta: total) { kanban.recolhidas.remove(e) } soltar: { soltar($0, em: e) }
        } else {
            ColunaDoQuadro(titulo: e.rotulo, simbolo: simbolo, cor: tema.cor(e.cor), conta: total, recolher: { kanban.recolhidas.insert(e) },
                           cursor: lista.contains { $0.chave == kanban.cursor } ? kanban.cursor : nil, soltar: { soltar($0, em: e) }) {
                if e == .pendente { BotaoDeSimbolo(simbolo: "plus", ajuda: "Nova tarefa", tamanho: 22) { kanban.comecarNova() } }
            } conteudo: {
                if e == .pendente, kanban.nova != nil { NovaTarefa(estado: estado) }
                ForEach(lista, id: \.chave) { t in
                    let item = itens[t.chave]
                    CartaoDeTarefa(estado: estado, tarefa: t, item: item, parte: item.flatMap { $0.noLote ? partes[$0.id] : nil })
                }
                if lista.isEmpty, kanban.lido, kanban.nova == nil || e != .pendente { ColunaVazia(simbolo: simbolo, texto: kanban.recortado ? "Nada aqui com esse recorte." : Self.vazios[e]!) }
            } pe: {
                if e == .concluida, total > Kanban.concluidasAVista {
                    Button(kanban.todasConcluidas ? "só as recentes" : "ver todas (\(total))") { kanban.todasConcluidas.toggle() }
                        .buttonStyle(.plain).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("acct")).padding(.vertical, 10)
                }
            }
            .frame(width: largura)
        }
    }

    private func auto(_ itens: [String: ItemDoAuto]) -> some View {
        ColunaDoQuadro(titulo: "Auto", simbolo: "bolt.fill", cor: tema.cor("acc"), conta: colunas.auto.count, recolher: nil,
                       cursor: colunas.auto.contains { $0.chave == kanban.cursor } ? kanban.cursor : nil,
                       soltar: { $0.compactMap(kanban.tarefa).first.map(kanban.pedirParaRodar) }) {
            BotaoDeSimbolo(simbolo: "arrow.triangle.merge", ajuda: kanban.escolhendo ? "Desistir do lote" : "Rodar em lote: escolha os cartões e um orquestrador integra tudo no main", ligado: kanban.escolhendo) { kanban.escolhendo.toggle() }
            Menu("\(kanban.fila.limite) por vez") { ForEach(1...4, id: \.self) { n in Button("\(n) por vez") { kanban.limite(n) } } }
                .menuStyle(.button).buttonStyle(.plain).font(.metisMono(11)).foregroundStyle(tema.cor("mut")).fixedSize().help("Quantas tarefas da fila rodam ao mesmo tempo")
        } conteudo: {
            ForEach(colunas.lotes) { PainelDoLote(estado: estado, lote: $0) }
            ForEach(colunas.auto, id: \.chave) { t in if let item = itens[t.chave] { CartaoNaFila(estado: estado, tarefa: t, item: item) } }
            ForEach(colunas.erros) { erro($0) }
            if !colunas.erros.isEmpty { link("limpar os avisos") { kanban.limparErros() } }
            if colunas.auto.isEmpty, colunas.erros.isEmpty, colunas.lotes.isEmpty {
                ColunaVazia(simbolo: "bolt", texto: "Arraste uma tarefa para cá ou use o raio dela. Ela começa sozinha, numa worktree, e vai para Em teste quando o agente terminar.")
            }
        } pe: { EmptyView() }
    }

    private func link(_ texto: String, _ acao: @escaping () -> Void) -> some View { Button(texto, action: acao).buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct")) }

    private func erro(_ item: ItemDoAuto) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("**Não rodou:** \(Texto.corrido(Texto.limpo(item.texto), 80))").foregroundStyle(tema.cor("tx"))
            if !item.erro.isEmpty { Text(item.erro).foregroundStyle(tema.cor("mut")) }
            if !item.sessao.isEmpty { link("ver o terminal") { estado.verTerminal(item.sessao) } }
        }
        .font(.metis(12.5)).fixedSize(horizontal: false, vertical: true).padding(11).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("err").opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// O rascunho de uma tarefa, no alto de Pendente.
private struct NovaTarefa: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @FocusState private var focado: Bool

    var body: some View {
        let kanban = estado.kanban!
        let rascunho = Binding { kanban.nova ?? .init(projeto: "") } set: { if kanban.nova != nil { kanban.nova = $0 } }
        VStack(alignment: .leading, spacing: 10) {
            TextField("O que precisa ser feito? (#rótulo vira rótulo)", text: rascunho.texto, axis: .vertical).textFieldStyle(.plain).font(.metis(13.5)).foregroundStyle(tema.cor("tx")).lineLimit(2...6).focused($focado)
                .onSubmit { kanban.gravarNova() }.onExitCommand { kanban.nova = nil }
            HStack(spacing: 6) {
                Picker("Projeto", selection: rascunho.projeto) { ForEach(kanban.projetos) { Text($0.name).tag($0.name) } }.labelsHidden()
                Spacer(minLength: 0)
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Desistir (Esc)") { kanban.nova = nil }
                BotaoDeEnviar(ligado: !rascunho.wrappedValue.texto.vazio, ajuda: "Adicionar (⏎)") { kanban.gravarNova() }
            }
        }
        .modifier(FundoDeCartao(marcado: true))
        .onAppear { focado = true }
    }
}

// MARK: - Os projetos por estágio

private struct QuadroPorEstagio: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    private static let cores = ["": "line2", "ideia": "fnt", "planejando": "wait", "construindo": "run", "em-producao": "acc", "pausado": "line2"]

    var body: some View {
        let projetos = estado.kanban.projetos
        let colunas = ProjetoDoQuadro.estagios.map { e in (chave: e.chave, rotulo: e.rotulo, dentro: projetos.filter { $0.stage == e.chave }.sorted { $0.updated > $1.updated }) }.filter { !$0.chave.isEmpty || !$0.dentro.isEmpty }
        LinhaDeColunas(abertas: colunas.count) { largura in
            ForEach(colunas, id: \.chave) { c in
                ColunaDoQuadro(titulo: c.rotulo, cor: tema.cor(Self.cores[c.chave]!), conta: c.dentro.count, soltar: { nomes in nomes.forEach { estado.inicio.mover($0, para: c.chave, estado) } }) {
                    ForEach(c.dentro) { cartao($0) }
                    if c.dentro.isEmpty { ColunaVazia(simbolo: "tray", texto: "Arraste um projeto para cá: o estágio vai para a nota.") }
                }
                .frame(width: largura)
            }
        }
    }

    private func cartao(_ p: ProjetoDoQuadro) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if !p.area.isEmpty { PontoDoProjeto(nome: p.area).font(.metis(12)).foregroundStyle(tema.cor("mut")) }
            Text(p.name).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
            if let proxima = p.proxima { Text(proxima).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineSpacing(2).lineLimit(2) }
            HStack(spacing: 4) {
                Text(Texto.plural(p.abertas, "aberta", "abertas") + ((p.tasks["em-andamento"] ?? 0) > 0 ? " · \(p.tasks["em-andamento"]!) andando" : "")).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                BotaoDeSimbolo(simbolo: "note.text", ajuda: "Abrir a nota") { estado.abrirNota(p.name) }
                if !p.directory.isEmpty { BotaoDeSimbolo(simbolo: "folder", ajuda: "Abrir o repositório (\(p.directory))") { abrirRepositorio(p, estado) } }
            }
        }
        .modifier(FundoDeCartao())
        .onTapGesture { estado.kanban.abrir(projeto: p.name) }
        .draggable(p.name)
    }
}

// MARK: - Os agentes abertos

private struct PainelDeAgentes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var agentes: [AgenteNoPainel]?

    var body: some View {
        LinhaDeColunas(abertas: 4) { largura in
            ForEach(AgenteNoPainel.colunas, id: \.chave) { c in
                let dentro = (agentes ?? []).filter { $0.coluna == c.chave }.sorted { $0.desde > $1.desde }
                ColunaDoQuadro(titulo: c.rotulo, cor: tema.cor(c.cor), conta: dentro.count) {
                    ForEach(dentro) { cartao($0) }
                    if dentro.isEmpty, agentes != nil { ColunaVazia(simbolo: "person", texto: "Ninguém aqui: \(c.dica).") }
                }
                .frame(width: largura)
            }
        }
        .task(id: estado.nucleo?.runtime.token) {
            while !Task.isCancelled {
                if let lidos = try? await estado.nucleo?.painelDeAgentes(), lidos != agentes { agentes = lidos }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    private func cartao(_ a: AgenteNoPainel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                QuemRoda(estado: estado, jeito: JeitoDeRodar(cli: a.cli, agente: a.agente ?? ""))
                Text(a.titulo).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(2)
            }
            if !a.previa.isEmpty { Text(Texto.corrido(a.previa, 180)).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(2).lineLimit(4) }
            Text(Formato.caminhoCurto(a.cwd)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 0) {
                Text(Formato.ha(a.desde) + (a.custo_usd.map { " · \(Formato.dolar($0))" } ?? "") + (a.tag.map { " · \($0)" } ?? ""))
                Spacer(minLength: 0)
            }
            .font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
        }
        .modifier(FundoDeCartao())
        .onTapGesture { estado.verTerminal(a.id) }.help("Ir para o terminal")
    }
}
