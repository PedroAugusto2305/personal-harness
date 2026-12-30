import MetisNucleo
import SwiftUI

/// O Brain (etapa 9c): a busca e a árvore à esquerda; no meio, o grafo ou a nota, para ler e editar; à direita, o que há
/// em volta dela ou uma conversa sobre o vault.
struct BrainTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        let b = estado.brain!
        GeometryReader { g in
            HStack(spacing: 0) {
                ColunaDoBrain(estado: estado, brain: b).frame(width: g.size.width < 940 ? 236 : 272)
                Rectangle().fill(tema.hair).frame(width: 1)
                if b.situacao?.available == false {
                    semVault
                } else if b.noGrafo {
                    GrafoDoBrainView(motor: b.motor, achadas: b.busca.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Set(b.achados.map(\.path)), atual: b.atual) { b.abrir(caminho: $0) }.background(tema.cor("bg"))
                } else {
                    NotaAberta(estado: estado, brain: b).frame(maxWidth: .infinity, maxHeight: .infinity)
                    if g.size.width >= 940 || b.conversando {
                        Rectangle().fill(tema.hair).frame(width: 1)
                        LadoDoBrain(estado: estado, brain: b).frame(width: b.conversando ? min(420, g.size.width * 0.38) : 272)
                    }
                }
            }
        }
        .task(id: estado.mudancas[.brain]) { await b.ler() }
        .task(id: "\(b.busca)|\(b.tipo ?? "")|\(b.projeto)|\(estado.mudancas[.brain] ?? 0)") { await b.procurar() }
        .onAppear { b.atender(estado.pedido) }
    }

    private var semVault: some View {
        VStack(spacing: 12) {
            Image(systemName: "brain").font(.system(size: 32, weight: .light)).foregroundStyle(tema.cor("fnt"))
            Text("Não achei o vault").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
            Text("Ele deveria estar em \(Formato.caminhoCurto(estado.brain.situacao?.vault ?? "~/Documents/Brain")). Para usar outra pasta, aponte o vault do perfil em Ajustes.").font(.metis(13)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - A busca e a árvore

private struct ColunaDoBrain: View {
    let estado: EstadoApp
    @Bindable var brain: BrainEstado
    @Environment(\.tema) private var tema
    @FocusState private var procurando: Bool
    @State private var varrendo = false

    private static let registros = ["decisao", "aprendizado", "entrega", "incidente"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Brain").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                Spacer(minLength: 0)
                Segmentado(opcoes: [(true, "Grafo"), (false, "Notas")], escolhida: Binding(get: { brain.noGrafo }, set: { if $0 { brain.noGrafo = true } else { brain.mostrarNotas() } }))
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                TextField("Buscar no Brain", text: $brain.busca).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).focused($procurando)
                    .onSubmit { if let p = brain.achados.first { brain.abrir(caminho: p.path) } }.onExitCommand { brain.busca = "" }
                if brain.buscando { ProgressView().controlSize(.mini) } else if !brain.busca.isEmpty { BotaoDeSimbolo(simbolo: "xmark", ajuda: "Limpar", tamanho: 18) { brain.busca = "" } }
            }
            .padding(.horizontal, 10).frame(height: 32).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 4) {
                ForEach(Self.registros, id: \.self) { t in contador(t) }
            }
            if brain.procurando { resultados } else {
                ArvoreDoVault(estado: estado, chave: "brain.pastas", comeca: ["01-PROJETOS"], atual: brain.atual, comFiltro: false) { brain.abrir(caminho: $0.caminho) }.padding(.horizontal, -12)
            }
            Spacer(minLength: 0)
            rodape
        }
        .padding(.horizontal, 16).padding(.top, 40).padding(.bottom, 12)
    }

    private func contador(_ t: String) -> some View {
        let cat = GrafoInteiro.categorias.first { $0.id == t }!, ligado = brain.tipo == t
        return Button { brain.tipo = ligado ? nil : t } label: {
            VStack(spacing: 2) {
                Text(brain.situacao?.types?[t].map(String.init) ?? "–").font(.metis(14, .semibold)).foregroundStyle(tema.cor(cat.cor))
                Text(cat.rotulo).font(.metis(10)).foregroundStyle(tema.cor(ligado ? "tx" : "fnt")).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 6).background(ligado ? tema.cor("acc").opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(ligado ? "Voltar à árvore" : "\(cat.rotulo), os mais recentes").accessibilityAddTraits(ligado ? .isSelected : [])
    }

    private var resultados: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(brain.buscando && brain.achados.isEmpty ? "Procurando…" : Texto.plural(brain.achados.count, "nota", "notas")).font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                Spacer()
                Menu {
                    Button("Todos os projetos") { brain.projeto = "" }
                    Divider()
                    ForEach(estado.inicio.projetos.map(\.name).sorted(), id: \.self) { p in Button(p) { brain.projeto = p } }
                } label: { Text.comSeta(brain.projeto.nadaSeVazio ?? "Todos os projetos").font(.metis(12)) }
                    .menuStyle(.button).buttonStyle(.plain).foregroundStyle(tema.cor("mut")).lineLimit(1).frame(maxWidth: 150, alignment: .trailing)
            }
            if brain.achados.isEmpty, !brain.buscando { Text("Nada encontrado. Tente outra palavra do título ou do resumo.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) { ForEach(brain.achados) { achado($0) } }.padding(.horizontal, 4)
            }
            .padding(.horizontal, -12)
        }
        .task { if estado.inicio.projetos.isEmpty, let nucleo = estado.nucleo { await estado.inicio.lerQuadro(nucleo) } }
    }

    private func achado(_ a: AchadoDoBrain) -> some View {
        let aqui = a.path == brain.atual
        return ComMouse { sobre in
            Button { brain.abrir(caminho: a.path) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.title).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(3).multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Circle().fill(tema.cor(GrafoInteiro.categorias.first { $0.id == GrafoInteiro.categoria(a.tipo) }!.cor)).frame(width: 6, height: 6)
                        Text([a.projeto.nadaSeVazio, a.data?.nadaSeVazio.map(DiaIso.curto)].compactMap { $0 }.joined(separator: " · ")).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    }
                    if let t = (a.snippet ?? a.resumo).nadaSeVazio { trecho(t).font(.metis(12)).lineLimit(3).multilineTextAlignment(.leading) }
                }
                .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                .background(aqui ? tema.cor("acc").opacity(0.16) : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func trecho(_ t: String) -> Text {
        Nota.trecho(String(t.prefix(260))).reduce(Text("")) { junto, p in Text("\(junto)\(Text(p.texto).foregroundStyle(tema.cor(p.achou ? "acct" : "mut")).fontWeight(p.achou ? .semibold : .regular))") }
    }

    @ViewBuilder
    private var rodape: some View {
        if let s = brain.situacao, s.available {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(s.total.formatted(.number.locale(Locale(identifier: "pt_BR")))) notas" + (brain.semantica.map { ". \($0.rotulo)" } ?? "")).fixedSize(horizontal: false, vertical: true).help(brain.semantica?.model.error?.nadaSeVazio ?? brain.semantica.map { "\($0.index.vectors) de \($0.index.notes) notas com vetor" } ?? "")
                HStack(spacing: 12) {
                    if brain.semantica?.model.state == "ausente" { BotaoDeTexto(texto: "Baixar (500 MB)") { estado.pedir { try await $0.baixarSemantica(); brain.semantica = try await $0.semanticaDoBrain() } } }
                    BotaoDeTexto(texto: varrendo ? "Procurando…" : "Procurar precedentes") { varrendo = true; Task { await brain.procurarPrecedentes(); varrendo = false } }.disabled(varrendo)
                }
            }
            .font(.metis(12)).foregroundStyle(tema.cor("fnt"))
        }
    }
}

// MARK: - A nota

private struct NotaAberta: View {
    let estado: EstadoApp
    let brain: BrainEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 0) {
            abas
            Rectangle().fill(tema.hair).frame(height: 1)
            if let nota = brain.nota {
                if let e = brain.editor { EditorDaNota(estado: estado, editor: e) } else { leitura(nota) }
            } else {
                VStack(spacing: 8) {
                    Text("Nenhuma nota aberta").font(.metisTitulo(18)).foregroundStyle(tema.cor("tx"))
                    Text("Escolha na árvore, na busca ou no grafo.").font(.metis(13)).foregroundStyle(tema.cor("mut"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var abas: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(brain.abertas, id: \.self) { c in
                        let ligada = c == brain.atual
                        HStack(spacing: 3) {
                            Button { if !ligada { brain.abrir(caminho: c) } } label: {
                                Text((c as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: "")).font(.metis(12.5, ligada ? .medium : .regular)).foregroundStyle(tema.cor(ligada ? "tx" : "mut")).lineLimit(1).frame(maxWidth: 170).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help(c)
                            BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar", tamanho: 17) { brain.fechar(c) }
                        }
                        .padding(.leading, 10).padding(.trailing, 4).frame(height: 27).background(ligada ? tema.cor(tema.claro ? "bg" : "elev") : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .scrollIndicators(.never)
            Spacer(minLength: 0)
            if let nota = brain.nota {
                Segmentado(opcoes: [(false, "Ler"), (true, "Editar")], escolhida: Binding(get: { brain.editando }, set: { if $0 != brain.editando { brain.alternarEdicao() } }))
                BotaoDeSimbolo(simbolo: "bubble.left.and.text.bubble.right", ajuda: brain.conversando ? "Fechar a conversa" : "Conversar sobre o Brain", ligado: brain.conversando, tamanho: 27) { brain.conversando.toggle() }
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais", tamanho: 27) {
                    Button("Abrir ao lado dos terminais") { brain.aoLado() }
                    if let p = nota.tipo == "projeto" ? nota.title : nota.projeto?.nadaSeVazio { Button("Tarefas de \(p)") { estado.kanban.abrir(projeto: p) } }
                    Divider()
                    Button("Abrir no Obsidian") { estado.pedir { try await $0.abrirNoObsidian(nota.path) } }
                    Button("Copiar o link") { copiar("[[\(nota.title)]]") }
                    if let v = brain.situacao?.vault { Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: v).appendingPathComponent(nota.path)]) } }
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 34).padding(.bottom, 8)
    }

    private func leitura(_ nota: NotaDoBrain) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if let r = Nota.rotulo(nota.tipo) { Etiqueta(texto: r, cor: tema.cor(GrafoInteiro.categorias.first { $0.id == GrafoInteiro.categoria(nota.tipo ?? "") }!.cor)) }
                    if let s = nota.status?.nadaSeVazio { Etiqueta(texto: s, cor: tema.cor(["aceita": "ok", "proposta": "wait", "substituida": "fnt"][s] ?? "mut")) }
                    Text(nota.pastas.dropFirst().joined(separator: " / ")).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                }
                NotaView(estado: estado, nota: nota, vez: brain.vez, abrir: { brain.abrir(titulo: $0) })
                if !nota.backlinks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(nota.backlinks.count == 1 ? "Uma nota cita esta" : "\(nota.backlinks.count) notas citam esta").font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx")).padding(.bottom, 4)
                        ForEach(nota.backlinks.prefix(30)) { c in
                            ComMouse { sobre in
                                Button { brain.abrir(caminho: c.path) } label: {
                                    HStack(spacing: 9) {
                                        Circle().fill(tema.cor(GrafoInteiro.categorias.first { $0.id == GrafoInteiro.categoria(c.tipo) }!.cor)).frame(width: 7, height: 7)
                                        Text(c.title).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                                        Spacer(minLength: 8)
                                        if c.projeto != nota.projeto { Text(c.projeto).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1) }
                                    }
                                    .padding(.horizontal, 9).frame(height: 28).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, -9).padding(.top, 20).padding(.leading, 9)
                }
            }
            .frame(maxWidth: 760, alignment: .leading).padding(.horizontal, 32).padding(.vertical, 24).frame(maxWidth: .infinity)
        }
        .id(nota.path)
    }
}

/// O editor da nota: o texto do vault com as cores do Markdown, `[[` completa títulos e grava sozinho.
private struct EditorDaNota: View {
    let estado: EstadoApp
    let editor: EditorDeArquivo
    @Environment(\.tema) private var tema

    /// Pedaços prontos do Obsidian: `cursor` é onde continuar escrevendo.
    private static let blocos: [(nome: String, texto: String, cursor: Int)] = [
        ("Título 2", "## ", 3), ("Título 3", "### ", 4), ("Tarefa", "- [ ] ", 6), ("Caixa: nota", "> [!note] \n> ", 10), ("Caixa: dica", "> [!tip] \n> ", 9), ("Caixa: atenção", "> [!warning] \n> ", 13),
        ("Tabela", "| Coluna | Coluna |\n|---|---|\n|  |  |", 2), ("Bloco de código", "```\n\n```", 4), ("Divisor", "---\n", 4), ("Link para nota", "[[", 2),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(editor.arquivo?.travado ?? (editor.salvando ? "Salvando…" : editor.sujo ? "Salva sozinho em instantes" : "Salvo no vault")).font(.metis(12)).foregroundStyle(tema.cor(editor.arquivo?.travado != nil ? "warn" : "fnt"))
                Spacer()
                Menu {
                    ForEach(Self.blocos, id: \.nome) { b in Button(b.nome) { inserir(b.texto, b.cursor) } }
                    Button("Data de hoje") { let d = DiaIso.hoje(); inserir(d, d.count) }
                } label: { Text.comSeta("Inserir").font(.metis(12.5)) }.menuStyle(.button).buttonStyle(.plain).foregroundStyle(tema.cor("mut")).fixedSize()
                BotaoDeSimbolo(simbolo: "magnifyingglass", ajuda: "Buscar na nota", tamanho: 24) { editor.buscar() }
            }
            .padding(.horizontal, 18).frame(height: 36)
            if editor.outro != nil {
                HStack(spacing: 8) {
                    Text("A nota mudou fora daqui enquanto você editava.").font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
                    Spacer()
                    Button("Ficar com a de fora") { editor.ficarComODisco() }.buttonStyle(BotaoMetis(papel: .normal))
                    Button("Gravar a minha por cima") { Task { await editor.salvar(porCima: true) } }.buttonStyle(BotaoMetis(papel: .perigo))
                }
                .padding(.horizontal, 18).padding(.vertical, 8).background(tema.cor("warn").opacity(0.12))
            }
            if editor.arquivo != nil { EditorNaTela(moldura: editor.moldura, tema: tema) } else if let erro = editor.erro { Text(erro).font(.metis(13)).foregroundStyle(tema.cor("err")).frame(maxWidth: .infinity, maxHeight: .infinity) } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task {
            await editor.ler()
            editor.focar()
            // O Obsidian (ou um agente) pode gravar a mesma nota.
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(2)); await editor.ler() }
        }
        .background { Button("Salvar") { Task { await editor.salvar() } }.keyboardShortcut("s", modifiers: .command).opacity(0).accessibilityHidden(true) }
    }

    private func inserir(_ texto: String, _ cursor: Int) {
        let campo = editor.moldura.campo, onde = campo.selectedRange()
        campo.insertText(texto, replacementRange: onde)
        campo.setSelectedRange(NSRange(location: onde.location + cursor, length: 0))
        campo.window?.makeFirstResponder(campo)
        if texto == "[[" { campo.complete(nil) }
    }
}

// MARK: - A direita

private struct LadoDoBrain: View {
    let estado: EstadoApp
    @Bindable var brain: BrainEstado
    @Environment(\.tema) private var tema
    @State private var precedentes: [Precedente] = []
    @State private var leitores: [(sessao: Sessao, via: [String])] = []
    @State private var pergunta = ""

    var body: some View {
        if brain.conversando { conversa } else { emVolta }
    }

    private var emVolta: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let nota = brain.nota {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { titulo("Em volta"); Spacer(); BotaoDeTexto(texto: "Ver no grafo") { brain.noGrafo = true } }
                        VizinhancaView(grafo: brain.motor.grafo, nota: nota) { brain.abrir(caminho: $0) }
                    }
                    let pendentes = precedentes.filter { $0.status == "pendente" }, decididos = precedentes.filter { $0.status != "pendente" }
                    if !precedentes.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            titulo("Pode servir em outro projeto")
                            ForEach(pendentes) { CartaoDePrecedente(estado: estado, item: $0) }
                            ForEach(decididos) { p in Text(p.status == "aceita" ? "Virou decisão em \(p.target_project)." : "Recusada para \(p.target_project).").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
                        }
                    }
                    if !leitores.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            titulo("Agentes que passaram por aqui").padding(.bottom, 4)
                            ForEach(leitores, id: \.sessao.id) { s, via in
                                Button { estado.tela = .terminal(s.id) } label: {
                                    HStack(spacing: 9) {
                                        if let a = estado.agentes.first(where: { $0.id == s.agent }) { Busto(agente: a, estado: estado, tamanho: 24) } else { IconeDoTipo(tipo: s.kind) }
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(s.title).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                                            Text(via.map { TrilhaDaSessao.vias[$0] ?? $0 }.joined(separator: ", ")).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .scrollIndicators(.never)
        .task(id: "\(brain.atual ?? "")|\(estado.mudancas[.precedentes] ?? 0)|\(estado.inicio.precedentes.count)") { await ler() }
    }

    private func titulo(_ t: String) -> some View { Text(t).font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx")) }

    private func ler() async {
        guard let caminho = brain.atual, let nucleo = estado.nucleo else { return }
        precedentes = (try? await nucleo.precedentes(daNota: caminho)) ?? []
        // Quem leu: as conversas abertas cuja trilha no Brain passou por esta nota.
        var achados: [(Sessao, [String])] = []
        for s in estado.sessoes.values where s.viva && s.kind != "shell" { if let no = try? await nucleo.trilha(s.id).nodes.first(where: { $0.path == caminho }) { achados.append((s, no.via)) } }
        if !Task.isCancelled { leitores = achados }
    }

    @ViewBuilder
    private var conversa: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(brain.conversas) { s in
                            let ligada = s.id == brain.conversa?.id
                            Button { brain.conversaEscolhida = s.id } label: {
                                HStack(spacing: 6) {
                                    if let a = estado.agentes.first(where: { $0.id == s.agent }) { Busto(agente: a, estado: estado, tamanho: 20) } else { IconeDoTipo(tipo: s.kind) }
                                    Text(s.title).font(.metis(12.5, ligada ? .medium : .regular)).foregroundStyle(tema.cor(ligada ? "tx" : "mut")).lineLimit(1).frame(maxWidth: 140)
                                }
                                .padding(.horizontal, 8).frame(height: 28).background(ligada ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.never)
                Spacer(minLength: 0)
                if let s = brain.conversa, brain.conversaEscolhida != "nova" { ContadorDaConversa(estado: estado, sessao: s) }
                if brain.conversa != nil { BotaoDeSimbolo(simbolo: "plus", ajuda: "Nova conversa sobre o Brain", tamanho: 26) { brain.conversaEscolhida = "nova" } }
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar a conversa", tamanho: 26) { brain.conversando = false }
            }
            .padding(.horizontal, 12).padding(.top, 30).frame(height: 70)
            Rectangle().fill(tema.hair).frame(height: 1)
            if let s = brain.conversa, brain.conversaEscolhida != "nova" { ConversaComBarra(estado: estado, sessao: s).id(s.id) } else {
                VStack(alignment: .leading, spacing: 12) {
                    if let h = brain.hermes { SpriteDoAgente(agente: h, estado: estado, pose: "idle", tamanho: 96) }
                    Text(brain.hermes.map { "Pergunte ao \($0.name)" } ?? "Pergunte ao Brain").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
                    Text("Ele procura nas suas notas, responde com as fontes e pode registrar o que você decidir.").font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
                    CampoLongo(dica: brain.nota.map { "O que mais sei sobre “\($0.title)”?" } ?? "O que você quer saber?", texto: $pergunta, altura: 70)
                    Button("Perguntar") { brain.perguntar(pergunta.trimmingCharacters(in: .whitespacesAndNewlines)); pergunta = "" }.buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command)
                        .disabled(pergunta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).help("⌘↵")
                }
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}
