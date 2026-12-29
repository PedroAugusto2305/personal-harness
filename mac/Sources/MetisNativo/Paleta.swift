import AppKit
import MetisNucleo
import SwiftUI

/// Um item da paleta: o que aparece e o que faz.
struct ItemDaPaleta: Identifiable {
    var id: String
    var grupo: String
    var rotulo: String
    var dica: String = ""
    /// O atalho, à parte da dica.
    var tecla: String = ""
    var tipo: String?
    var simbolo: String?
    var agente: Agente?
    var cor: Color?
    /// Só aparece com texto na busca (as tarefas, as telas…): o ⌘K vazio fica curto.
    var soNaBusca = false
    /// Texto que também acha o item, sem aparecer (os rótulos da tarefa).
    var chaves: String = ""
    /// A dica só diz onde vai abrir: buscar pelo nome da worktree não traz todo agente que abriria nela.
    var dicaDeLugar = false
    var acao: () -> Void
}

/// ⌘K (abas, tarefas, agentes, telas e ações), ⌘J (recentes, worktrees e telas) e ⌘⇧K (comandos salvos), de qualquer tela, como a
/// `Palette` da MÊTIS em Tauri. Setas escolhem, ⏎ abre, Esc fecha.
struct Paleta: View {
    let estado: EstadoApp
    let modo: TerminaisEstado.Paleta
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var indice = 0
    /// Montados ao abrir: digitar só filtra.
    @State private var todos: [ItemDaPaleta] = []
    /// O que o núcleo achou para o texto (arquivos, notas, conversas, páginas), depois da lista pronta.
    @State private var achados: [ItemDaPaleta] = []
    @State private var arquivos: [String] = []
    @FocusState private var focado: Bool

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        let itens = filtrados + (busca.vazio ? [] : achados)
        CaixaFlutuante(largura: 640) {
            HStack(spacing: 11) {
                Image(systemName: modo == .pular ? "arrow.uturn.right" : modo == .comandos ? "terminal" : "magnifyingglass").font(.system(size: 15)).foregroundStyle(tema.cor("fnt"))
                TextField(dicaDaBusca, text: $busca)
                    .textFieldStyle(.plain).font(.metis(16)).foregroundStyle(tema.cor("tx")).focused($focado)
                    .onSubmit { abrir(itens, indice) }
                tecla("esc")
            }
            .padding(.horizontal, 18).frame(height: 54)
            Rectangle().fill(tema.hair).frame(height: 1)
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(itens.enumerated()), id: \.element.id) { i, item in
                            // Título e linha juntos, com o id do item: soltos na lista preguiçosa, o título de um item que saiu ficava na tela.
                            VStack(alignment: .leading, spacing: 0) {
                                if i == 0 || itens[i - 1].grupo != item.grupo {
                                    Text(item.grupo).font(.metis(11.5, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 10).padding(.top, i == 0 ? 4 : 12).padding(.bottom, 4)
                                }
                                linha(item, ligado: i == indice).onTapGesture { abrir(itens, i) }
                            }
                        }
                        if itens.isEmpty { Text("Nada com “\(busca)”.").font(.metis(13)).foregroundStyle(tema.cor("mut")).padding(14) }
                    }
                    .padding(8)
                }
                .frame(height: altura(itens))
                .onChange(of: indice) { _, novo in if itens.indices.contains(novo) { rolagem.scrollTo(itens[novo].id) } }
            }
            Rectangle().fill(tema.hair).frame(height: 1)
            HStack(spacing: 14) {
                Text("↑↓ navega")
                Text("⏎ abre")
                Spacer()
                Text(itens.count == Self.teto ? "\(Self.teto)+ resultados" : Texto.plural(itens.count, "resultado", "resultados"))
            }
            .font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 18).frame(height: 34)
        }
        .onAppear {
            todos = montar(modo)
            busca = estado.pedido.paleta != nil ? estado.pedido.buscar ?? "" : ""
            focado = true
        }
        .task {
            // As tarefas só são lidas no Início e no Kanban: numa abertura direta nos Terminais, lê aqui.
            guard modo == .tudo, !estado.kanban.lido else { return }
            await estado.kanban.ler()
            todos = itensDeTudo
        }
        .task {
            let raiz = AchadosDaPaleta.raiz(estado)
            if modo == .tudo, !raiz.isEmpty { arquivos = (try? await estado.nucleo?.arquivos(raiz)) ?? [] }
        }
        .task(id: "\(modo)|\(busca)|\(arquivos.count)") {
            guard modo == .tudo else { achados = []; return }
            try? await Task.sleep(for: .milliseconds(170))
            guard !Task.isCancelled else { return }
            let novos = await AchadosDaPaleta.buscar(busca, estado: estado, arquivos: arquivos)
            if !Task.isCancelled { achados = novos }
        }
        .onChange(of: modo) { _, novo in todos = montar(novo); busca = ""; indice = 0 }
        .onChange(of: busca) { indice = 0 }
        .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in indice = min(indice + 1, max(0, itens.count - 1)); return .handled }
        .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in indice = max(indice - 1, 0); return .handled }
        .onExitCommand { fechar() }
    }

    /// A lista cresce com os resultados até um teto: 36 por linha e 28 por título de grupo.
    private func altura(_ itens: [ItemDaPaleta]) -> CGFloat {
        let grupos = zip(itens, itens.dropFirst()).count { $0.grupo != $1.grupo } + 1
        return min(400, max(60, CGFloat(itens.count) * 36 + CGFloat(grupos) * 34 + 8))
    }

    private func tecla(_ texto: String) -> some View {
        Text(texto).font(.metisMono(10.5)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 6).padding(.vertical, 2).background(tema.realce, in: RoundedRectangle(cornerRadius: 5))
    }

    private func linha(_ item: ItemDaPaleta, ligado: Bool) -> some View {
        HStack(spacing: 11) {
            Group {
                if let a = item.agente { Busto(agente: a, estado: estado, tamanho: 22) }
                else if let tipo = item.tipo { IconeDoTipo(tipo: tipo) }
                else if let cor = item.cor { RoundedRectangle(cornerRadius: 3).fill(cor).frame(width: 9, height: 9) }
                else { Image(systemName: item.simbolo ?? "chevron.right").font(.system(size: 13)).foregroundStyle(tema.cor("mut")) }
            }
            .frame(width: 22)
            Text(item.rotulo).font(.metis(13.5)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 12)
            if !item.dica.isEmpty { Text(item.dica).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1) }
            if !item.tecla.isEmpty { tecla(item.tecla) } else if ligado { tecla("⏎") }
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(ligado ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityAddTraits(ligado ? [.isButton, .isSelected] : .isButton)
    }

    private func fechar() {
        t.paleta = nil
        if estado.tela == .terminais, let aba = t.focada { t.focarDepois(aba) }
    }

    private func abrir(_ itens: [ItemDaPaleta], _ i: Int) {
        guard i < itens.count else { return }
        t.paleta = nil
        itens[i].acao()
    }

    private static let teto = 200

    private var filtrados: [ItemDaPaleta] {
        let palavras = Kanban.dobrar(busca).split(separator: " ")
        guard !palavras.isEmpty else { return todos.filter { !$0.soNaBusca } }
        return Array(todos.lazy.filter { item in
            let alvo = Kanban.dobrar("\(item.rotulo) \(item.dicaDeLugar ? "" : item.dica) \(item.grupo) \(item.chaves)")
            return palavras.allSatisfy { alvo.contains($0) }
        }.prefix(Self.teto))
    }

    // MARK: - Os itens

    private var dicaDaBusca: String {
        switch modo {
        case .pular: "Pular para uma aba, worktree ou tela"
        case .comandos: "Rodar um comando ou mandar um prompt salvo"
        case .tudo: "Um terminal, uma tarefa, um arquivo, uma nota, um endereço ou uma ação…"
        }
    }

    private func montar(_ modo: TerminaisEstado.Paleta) -> [ItemDaPaleta] {
        switch modo {
        case .pular: itensDePular
        case .comandos: itensDeComandos(soNaBusca: false) + [ItemDaPaleta(id: "comandos-editar", grupo: "Comandos salvos", rotulo: estado.comandosDaqui.isEmpty ? "Nenhum comando salvo aqui: criar um…" : "Editar os comandos salvos…",
                                                                      dica: "Ajustes → Comandos salvos", simbolo: "plus") { estado.tela = .ajustes(.comandos) }]
        case .tudo: itensDeTudo
        }
    }

    private func tecla(de id: String) -> String { estado.atalhos.rotulo(id) }

    /// Os comandos e prompts salvos: os do projeto daqui e os de todos.
    private func itensDeComandos(soNaBusca: Bool) -> [ItemDaPaleta] {
        estado.comandosDaqui.map { c in
            let primeira = c.texto.split(separator: "\n").first.map(String.init) ?? ""
            return ItemDaPaleta(id: "comando-\(c.id)", grupo: c.projeto == nil ? "Comandos · todos os projetos" : "Comandos · \(estado.terminais.lugarAtual?.projeto.name ?? "projeto")", rotulo: c.nome, dica: primeira,
                                simbolo: c.prompt ? "text.bubble" : "terminal", soNaBusca: soNaBusca, chaves: c.texto) { estado.rodar(c) }
        }
    }

    private func itemDaAba(_ s: Sessao, grupo: String) -> ItemDaPaleta {
        let lugar = t.lugarDe(s.cwd)
        let onde = lugar.map { "\($0.projeto.name) · \($0.worktree.rotulo)" } ?? Formato.caminhoCurto(s.cwd)
        return ItemDaPaleta(id: "aba-\(s.id)", grupo: grupo, rotulo: s.title,
                            dica: "\(onde) · \(s.hibernando == true ? "hibernando" : EstadoSessao.rotulo(s.status))",
                            tipo: s.kind, agente: estado.agentes.first { $0.id == s.agent }) { t.selecionar(s.id) }
    }

    private func itensDeWorktrees(soNaBusca: Bool) -> [ItemDaPaleta] {
        estado.projetos.flatMap { projeto in
            (t.worktrees[projeto.id] ?? []).map { w in
                ItemDaPaleta(id: "lugar-\(w.path)", grupo: "Worktrees", rotulo: "\(projeto.name) · \(estado.barra.nomes[w.path] ?? w.rotulo)",
                             dica: Formato.caminhoCurto(w.path), simbolo: "arrow.triangle.branch", soNaBusca: soNaBusca) { t.irPara(w.path) }
            }
        } + [ItemDaPaleta(id: "lugar-fora", grupo: "Worktrees", rotulo: "Fora dos projetos", dica: "terminais em outras pastas", simbolo: "folder", soNaBusca: soNaBusca) { t.irPara("") }]
    }

    private var itensDeTelas: [ItemDaPaleta] {
        Tela.navegacao.map { item in
            ItemDaPaleta(id: "tela-\(item.rotulo)", grupo: "Telas", rotulo: item.rotulo, tecla: "⌘\(item.atalho)", simbolo: item.simbolo) { estado.tela = item.tela }
        } + [ItemDaPaleta(id: "tela-terminais", grupo: "Telas", rotulo: "Terminais", tecla: tecla(de: "terminais"), simbolo: "terminal") { estado.tela = .terminais }]
    }

    /// ⌘J: as abas pelas mais recentes, depois as worktrees e as telas.
    private var itensDePular: [ItemDaPaleta] {
        let recentes = t.recentes.compactMap { estado.sessoes[$0] }.filter { $0.tag != "float" }
        let resto = t.abas.filter { !t.recentes.contains($0.id) }
        return (recentes + resto).map { itemDaAba($0, grupo: "Recentes") } + itensDeWorktrees(soNaBusca: false) + itensDeTelas
    }

    /// ⌘K: as abas, o que dá para abrir, as telas; e, com texto, também as tarefas, as worktrees, os ajustes e os temas.
    private var itensDeTudo: [ItemDaPaleta] {
        t.abas.map { itemDaAba($0, grupo: "Abas") } + itensDeAbrir + itensDeDivisao + itensDoKanban + itensDeTelas + itensDeTarefas + itensDeWorktrees(soNaBusca: true) + itensDeComandos(soNaBusca: true) + AchadosDaPaleta.comandos(estado) + itensDeAjustes
    }

    private var itensDeAbrir: [ItemDaPaleta] {
        let aqui = t.rotuloDoLugar, grupo = "Abrir"
        let agentes = estado.agentes.map { a in
            ItemDaPaleta(id: "agente-\(a.id)", grupo: grupo, rotulo: "Abrir \(a.name)", dica: aqui, agente: a, dicaDeLugar: true) { estado.kanban.abrirAgente(a) }
        }
        return agentes + [
            ItemDaPaleta(id: "novo-claude", grupo: grupo, rotulo: "Novo Claude", dica: aqui, tipo: "claude", dicaDeLugar: true) { t.criar("claude") },
            ItemDaPaleta(id: "novo-codex", grupo: grupo, rotulo: "Novo Codex", dica: aqui, tipo: "codex", dicaDeLugar: true) { t.criar("codex") },
            ItemDaPaleta(id: "novo-shell", grupo: grupo, rotulo: "Novo terminal", dica: aqui, tecla: tecla(de: "terminal.novo"), tipo: "shell", dicaDeLugar: true) { t.criar("shell") },
            ItemDaPaleta(id: "workspace", grupo: grupo, rotulo: "Novo workspace…", dica: "uma worktree com o agente já aberto", tecla: tecla(de: "workspace.novo"), simbolo: "arrow.triangle.branch") { estado.fazer("workspace.novo") },
            ItemDaPaleta(id: "pomodoro", grupo: grupo, rotulo: estado.estudo.pomodoro.correndo ? "Parar o Pomodoro" : "Começar um Pomodoro de \(estado.estudo.pomodoro.foco) minutos", dica: estado.estudo.resumo?.foco ?? "", simbolo: "timer") {
                if estado.estudo.pomodoro.correndo { estado.estudo.pararFoco() } else { estado.estudo.comecarFoco(); estado.tela = .estudo }
            },
            ItemDaPaleta(id: "novo-agente", grupo: grupo, rotulo: "Novo agente…", dica: "o papel e a sprite", simbolo: "person.badge.plus") { estado.tela = .agentes; estado.casa.editar(nil) },
            ItemDaPaleta(id: "projeto-pasta", grupo: grupo, rotulo: "Adicionar projeto…", dica: "abrir uma pasta, clonar ou criar", simbolo: "folder.badge.plus") { t.dialogo = .projeto(voltar: false) },
            ItemDaPaleta(id: "historico", grupo: grupo, rotulo: "Retomar uma conversa…", dica: "Claude e Codex, todas as contas", simbolo: "clock.arrow.circlepath") {
                estado.tela = .terminais
                t.historicoAberto = true
            },
            ItemDaPaleta(id: "flutuante", grupo: grupo, rotulo: t.flutuanteAberto ? "Esconder o terminal flutuante" : "Terminal flutuante", tecla: tecla(de: "flutuante"), simbolo: "macwindow.on.rectangle") { t.alternarFlutuante() },
        ]
    }

    /// A divisão mexe no painel em foco: só com os Terminais à vista.
    private var itensDeDivisao: [ItemDaPaleta] {
        guard estado.tela == .terminais else { return [] }
        let grupo = "Divisão"
        return [
            ItemDaPaleta(id: "dividir-d", grupo: grupo, rotulo: "Dividir à direita", tecla: tecla(de: "dividir.direita"), simbolo: "rectangle.split.2x1") { t.dividir(.direita) },
            ItemDaPaleta(id: "dividir-b", grupo: grupo, rotulo: "Dividir para baixo", tecla: tecla(de: "dividir.baixo"), simbolo: "rectangle.split.1x2") { t.dividir(.baixo) },
            ItemDaPaleta(id: "tirar", grupo: grupo, rotulo: "Tirar o painel da divisão", tecla: tecla(de: "dividir.fechar"), simbolo: "rectangle.badge.minus") { t.tirarPainel() },
            ItemDaPaleta(id: "juntar", grupo: grupo, rotulo: "Juntar tudo num painel", simbolo: "rectangle") { t.juntarTudo() },
        ]
    }

    private var itensDoKanban: [ItemDaPaleta] {
        let k = estado.kanban!, grupo = "Kanban"
        return [
            ItemDaPaleta(id: "tarefa-nova", grupo: grupo, rotulo: "Nova tarefa", dica: "nas Próximas ações do projeto", tecla: tecla(de: "tarefa.nova"), simbolo: "plus") { k.comecarNova() },
            ItemDaPaleta(id: "kanban-agentes", grupo: grupo, rotulo: "Painel de agentes", dica: "quem trabalha, espera ou terminou", simbolo: "person.3") { k.abrir(modo: .agentes) },
            ItemDaPaleta(id: "kanban-projetos", grupo: grupo, rotulo: "Projetos por estágio", simbolo: "square.stack.3d.up") { k.abrir(modo: .projetos) },
        ]
    }

    /// As tarefas abertas primeiro; as concluídas também se acham, no fim.
    private var itensDeTarefas: [ItemDaPaleta] {
        let ordem: [EstadoDaTarefa] = [.emAndamento, .emTeste, .pendente, .concluida]
        let porEstado = Dictionary(grouping: estado.kanban.tarefas, by: \.state)
        return ordem.flatMap { porEstado[$0] ?? [] }.map { tarefa in
            ItemDaPaleta(id: "tarefa-\(tarefa.chave)", grupo: "Tarefas", rotulo: Texto.limpo(tarefa.titulo), dica: "\(tarefa.projeto) · \(tarefa.state.rotulo)",
                         cor: tema.cor(tarefa.state.cor), soNaBusca: true, chaves: tarefa.etiquetas.map { "#\($0)" }.joined(separator: " ")) { estado.kanban.abrir(tarefa) }
        }
    }

    /// As seções e, com o texto da busca, cada ajuste: ⏎ abre na linha dele.
    private var itensDeAjustes: [ItemDaPaleta] {
        let secoes = SecaoAjustes.allCases.map { s in
            ItemDaPaleta(id: "ajuste-\(s.rawValue)", grupo: "Ajustes", rotulo: s.rotulo, tecla: s == .contas ? tecla(de: "ajustes") : "", simbolo: s.simbolo, soNaBusca: true) { estado.tela = .ajustes(s) }
        }
        let linhas = BuscaNosAjustes.fixos.filter { $0.rotulo != $0.secao.rotulo }.map { a in
            ItemDaPaleta(id: "ajuste-\(a.id)", grupo: "Ajustes", rotulo: a.rotulo, dica: a.secao.rotulo, simbolo: a.secao.simbolo, soNaBusca: true, chaves: a.termos) { estado.abrirAjuste(a) }
        }
        let temas = estado.opcoesDeTema.map { o in
            ItemDaPaleta(id: "tema-\(o.nome)", grupo: "Aparência", rotulo: "Tema \(o.rotulo)", dica: o.nome == estado.temaNome ? "em uso" : "", simbolo: "paintpalette", soNaBusca: true) { estado.trocarTema(o.nome) }
        }
        return secoes + linhas + temas
    }
}

/// "Retomar uma conversa" (v0.9.2): as conversas do Claude e do Codex no disco, de todas as contas,
/// mais novas primeiro; retomar abre a CLI com `--resume` na pasta e na conta em que ela aconteceu.
struct PainelDoHistorico: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var soAqui = false
    @State private var itens: [ItemDoHistorico]?
    @State private var indice = 0
    @State private var erro: String?
    @State private var abrindo: String?
    @FocusState private var focado: Bool

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        let lista = itens ?? []
        CaixaFlutuante(largura: 680) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(tema.cor("fnt"))
                TextField("Retomar uma conversa: título, primeiro pedido ou pasta", text: $busca)
                    .textFieldStyle(.plain).font(.metis(15)).focused($focado)
                    .onSubmit { Task { await retomar(lista) } }
                Toggle("Só \(t.lugar.isEmpty ? "aqui" : t.rotuloDoLugar)", isOn: $soAqui).toggleStyle(.checkbox).font(.metis(11.5))
                    .disabled(t.lugar.isEmpty)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Rectangle().fill(tema.hair).frame(height: 1)
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if itens == nil { ProgressView().padding(20).frame(maxWidth: .infinity) }
                        ForEach(Array(lista.enumerated()), id: \.element.id) { i, item in
                            linha(item, ligado: i == indice)
                                .onTapGesture { indice = i; Task { await retomar(lista) } }
                        }
                        if itens != nil && lista.isEmpty {
                            Text("Nenhuma conversa com esse texto.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(16)
                        }
                    }
                }
                .frame(maxHeight: 420)
                .onChange(of: indice) { _, novo in if lista.indices.contains(novo) { rolagem.scrollTo(lista[novo].id) } }
            }
            if let erro {
                Text(erro).font(.metis(12)).foregroundStyle(tema.cor("err")).padding(12)
            }
        }
        .onAppear { focado = true }
        .task(id: "\(busca)|\(soAqui)") { await carregar() }
        .onKeyPress(.downArrow) { indice = min(indice + 1, max(0, lista.count - 1)); return .handled }
        .onKeyPress(.upArrow) { indice = max(indice - 1, 0); return .handled }
        .onExitCommand { t.historicoAberto = false }
    }

    private func linha(_ item: ItemDoHistorico, ligado: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            IconeDoTipo(tipo: item.cli).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.titulo.isEmpty ? item.primeiro : item.titulo).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                if !item.titulo.isEmpty && !item.primeiro.isEmpty {
                    Text(item.primeiro).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                }
                Text("\(Formato.caminhoCurto(item.cwd)) · \(item.conta)").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            }
            Spacer()
            if abrindo == item.id { ProgressView().controlSize(.small) }
            Text(Formato.ha(item.atualizado)).font(.metis(11)).foregroundStyle(tema.cor("fnt"))
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(ligado ? tema.cor("elev") : .clear)
        .contentShape(Rectangle())
    }

    private func carregar() async {
        guard let nucleo = estado.nucleo else { return }
        if itens != nil { try? await Task.sleep(for: .milliseconds(250)) }
        if Task.isCancelled { return }
        do {
            itens = try await nucleo.historico(busca: busca.trimmingCharacters(in: .whitespaces), pasta: soAqui ? t.lugar : "")
            indice = 0
            erro = nil
        } catch {
            if !Task.isCancelled { erro = error.localizedDescription }
        }
    }

    private func retomar(_ lista: [ItemDoHistorico]) async {
        guard indice < lista.count, abrindo == nil else { return }
        let item = lista[indice]
        abrindo = item.id
        erro = nil
        let problema = await t.retomar(item)
        abrindo = nil
        if let problema { erro = problema } else { t.historicoAberto = false }
    }
}

/// A caixa da paleta e do histórico: no alto, por cima da tela, com sombra.
struct CaixaFlutuante<Conteudo: View>: View {
    @Environment(\.tema) private var tema
    var largura: CGFloat = 600
    @ViewBuilder var conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { conteudo }
            .frame(width: largura)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(tema.cor("line2"), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 10)
    }
}
