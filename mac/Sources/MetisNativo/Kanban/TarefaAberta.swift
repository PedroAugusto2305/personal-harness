import AppKit
import MetisNucleo
import SwiftUI

/// O cartão aberto. À esquerda, o que mora na nota (título, estado, prioridade, datas, rótulos, descrição e
/// subtarefas), o agente e os anexos; à direita, a atividade e os comentários.
struct TarefaAberta: View {
    let estado: EstadoApp
    let tarefa: Tarefa
    @Environment(\.tema) private var tema
    @State private var atividade: AtividadeDaTarefa?
    @State private var titulo: String?
    @State private var descricao: String?
    @State private var rotulo: String?
    @State private var subtarefa: String?
    @State private var editando: (indice: Int, texto: String)?
    @State private var escolhendoQuem = false
    @State private var anexando = 0
    @State private var arquivoEmCima = false
    @State private var acoes = AcoesDaConversa()
    @FocusState private var noTitulo: Bool

    private var kanban: KanbanEstado { estado.kanban }
    private var concluida: Bool { tarefa.state == .concluida }
    private var item: ItemDoAuto? { Kanban.porTarefa(kanban.fila.itens)[tarefa.chave].flatMap { $0.status == .cancelado ? nil : $0 } }

    var body: some View {
        ZStack {
            tema.cor("bar").opacity(0.62).contentShape(Rectangle()).onTapGesture(perform: fechar).accessibilityHidden(true)
            VStack(spacing: 0) {
                cabecalho
                Rectangle().fill(tema.hair).frame(height: 1)
                HStack(spacing: 0) {
                    ScrollView { principal.padding(.horizontal, 28).padding(.vertical, 24) }
                        .defaultScrollAnchor(estado.pedido.noFim ? .bottom : .top)
                    Rectangle().fill(tema.hair).frame(width: 1)
                    AtividadeView(estado: estado, tarefa: tarefa, atividade: atividade) { mudar($0) }.frame(width: 320)
                }
            }
            .frame(maxWidth: 1120, maxHeight: 780)
            .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 18))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(tema.cor(arquivoEmCima ? "acc" : "line"), lineWidth: arquivoEmCima ? 2 : 1) }
            .shadow(color: .black.opacity(0.4), radius: 40, y: 16)
            .dropDestination(for: URL.self) { arquivos, _ in anexar(arquivos.filter(\.isFileURL).map(\.path)); return true } isTargeted: { arquivoEmCima = $0 }
            .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 24)
        }
        .background { Button("Fechar", action: sair).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .environment(\.acoesDaConversa, acoes)
        .task(id: "\(tarefa.chave)|\(estado.mudancas[.brain] ?? 0)|\(item?.status.rawValue ?? "")") { await ler() }
        .onAppear {
            acoes.abrirLink = { estado.abrirLink($0, fora: $1) }
            acoes.abrirArquivo = { NSWorkspace.shared.open(URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Tarefa: \(Texto.limpo(tarefa.titulo))").accessibilityAddTraits(.isModal)
    }

    // MARK: - Mudar

    private func ler() async {
        if let lida = try? await estado.nucleo?.atividade(de: tarefa), !Task.isCancelled { atividade = lida }
    }

    /// Muda a tarefa e relê o quadro e a atividade.
    private func mudar(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        kanban.mudar { nucleo in
            try await acao(nucleo)
            atividade = (try? await nucleo.atividade(de: tarefa)) ?? atividade
        }
    }

    private func editar(_ campos: [String: String]) {
        let t = tarefa
        kanban.mudar { nucleo in
            // Mudar o título muda o id: o cartão aberto segue o novo.
            let id = try await nucleo.editar(t, campos)
            if id != t.id, kanban.aberta == t.chave { kanban.aberta = "\(t.projeto)::\(id)" }
        }
    }

    private func gravarTitulo() {
        guard let novo = titulo?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        titulo = nil
        if !novo.isEmpty, novo != tarefa.titulo { editar(["titulo": novo]) }
    }

    private func gravarDescricao() {
        guard let nova = descricao else { return }
        descricao = nil
        if nova.trimmingCharacters(in: .whitespacesAndNewlines) != (tarefa.descricao ?? "").trimmingCharacters(in: .whitespacesAndNewlines) { editar(["descricao": nova]) }
    }

    /// Esc: desiste do que está sendo escrito; sem nada aberto, fecha o cartão.
    private func sair() {
        if titulo != nil { titulo = nil } else if descricao != nil { descricao = nil } else if rotulo != nil { rotulo = nil }
        else if editando != nil { editando = nil } else if subtarefa != nil { subtarefa = nil } else { fechar() }
    }

    /// Fechar no meio de uma edição grava o que foi escrito.
    private func fechar() {
        gravarTitulo()
        gravarDescricao()
        kanban.aberta = nil
    }

    private func anexar(_ caminhos: [String], apagarDepois: Bool = false) {
        guard !caminhos.isEmpty else { return }
        anexando += caminhos.count
        mudar { nucleo in
            defer {
                anexando -= caminhos.count
                if apagarDepois { caminhos.forEach { try? FileManager.default.removeItem(atPath: $0) } }
            }
            for c in caminhos { try await nucleo.anexar(tarefa, caminho: c) }
        }
    }

    private func escolherArquivos() {
        let painel = NSOpenPanel()
        painel.allowsMultipleSelection = true
        painel.prompt = "Anexar"
        if painel.runModal() == .OK { anexar(painel.urls.map(\.path)) }
    }

    /// Arquivos copiados no Finder ou um print: a imagem vira um PNG temporário, que o núcleo copia.
    private func colar() {
        let copiado = NSPasteboard.general
        if let urls = copiado.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return anexar(urls.map(\.path)) }
        guard let imagem = NSImage(pasteboard: copiado), let tiff = imagem.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            return estado.avisarAqui("Não há arquivo nem imagem copiados.")
        }
        let destino = FileManager.default.temporaryDirectory.appendingPathComponent("Colado \(Kanban.dia()) \(Texto.hora(Date()).replacingOccurrences(of: ":", with: "h")).png")
        do {
            try png.write(to: destino)
            anexar([destino.path], apagarDepois: true)
        } catch { estado.avisarAqui(error.localizedDescription) }
    }

    // MARK: - Cabeçalho

    private var cabecalho: some View {
        HStack(spacing: 10) {
            PontoDoProjeto(nome: tarefa.projeto).foregroundStyle(tema.cor("mut"))
            Text("#\(tarefa.n)").font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).help("id \(tarefa.id)").textSelection(.enabled)
            Spacer()
            if let criou = atividade?.eventos.first(where: { $0.tipo == "criou" }) {
                Text("criada \(Formato.ha(criou.ts)) por \(criou.quem == "Pedro" ? "você" : criou.pessoa)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            } else if let dia = tarefa.criada, !dia.isEmpty {
                Text("criada em \(Kanban.diaMes(dia))").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            }
            BotaoDeSimbolo(simbolo: "brain", ajuda: "Abrir a nota do projeto no Brain", tamanho: 30) { estado.abrirNota(tarefa.projeto) }
            MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais ações da tarefa", tamanho: 30) {
                Button("Anexar arquivos…", action: escolherArquivos)
                Button("Anexar o que está copiado", action: colar)
                Divider()
                Button("Excluir a tarefa…", role: .destructive) { kanban.excluindo = tarefa }.disabled(item?.status == .rodando)
            }
            BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar (Esc)", tamanho: 30, acao: fechar)
        }
        .font(.metis(13)).padding(.leading, 20).padding(.trailing, 12).frame(height: 50)
    }

    // MARK: - O que mora na nota

    private var principal: some View {
        VStack(alignment: .leading, spacing: 22) {
            tituloView
            VStack(alignment: .leading, spacing: 10) {
                faixaDoAgente
                if escolhendoQuem {
                    @Bindable var kanban = estado.kanban!
                    PainelDeRodar(estado: estado, jeito: $kanban.jeito).padding(14).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            propriedades
            descricaoView
            subtarefas
            anexos
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var tituloView: some View {
        if let texto = titulo {
            TextField("Título", text: Binding { texto } set: { titulo = $0 }, axis: .vertical).textFieldStyle(.plain).font(.metisTitulo(25)).foregroundStyle(tema.cor("tx")).focused($noTitulo)
                .onSubmit(gravarTitulo).onChange(of: noTitulo) { _, sim in if !sim { gravarTitulo() } }.onAppear { noTitulo = true }
        } else {
            Text(EmLinha.ler(tarefa.titulo)).font(.metisTitulo(25)).foregroundStyle(tema.cor("tx")).tint(tema.cor("acct")).strikethrough(tarefa.cancelled).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle()).onTapGesture { titulo = tarefa.titulo }.help("Clique para editar")
        }
    }

    /// Quem está na tarefa (ou quem vai rodar) e os dois jeitos de começar.
    private var faixaDoAgente: some View {
        let jeito = item?.jeito ?? kanban.jeito.valido(estado.agentes), quem = jeito.quem(estado.agentes), vivo = item?.vivo == true, pode = kanban.temPasta(tarefa) && !vivo
        let cor = item.map { tema.cor($0.status.cor) } ?? tema.cor("fnt")
        let frase = switch item?.status {
        case .rodando: "\(quem) está nesta tarefa"
        case .fila: "\(quem) vai rodar esta tarefa"
        case .feito: "\(quem) terminou esta tarefa"
        case .erro: "\(quem) não conseguiu rodar"
        default: concluida ? "Ninguém nesta tarefa" : quem
        }
        return HStack(spacing: 14) {
            if let a = estado.agentes.first(where: { $0.id == jeito.agente }) { SpriteDoAgente(agente: a, estado: estado, pose: item?.status.pose ?? "idle", tamanho: 56) }
            else { QuemRoda(estado: estado, jeito: jeito, tamanho: 44) }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(frase).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                    if let item {
                        HStack(spacing: 6) {
                            PontoVivo(cor: cor, vivo: item.status == .rodando)
                            Text(item.status == .rodando && item.inicio > 0 ? "há \(Kanban.desde(item.inicio))" : item.status.rotulo).font(.metis(12)).foregroundStyle(cor)
                        }
                    }
                }
                if let item, item.status == .erro, !item.erro.isEmpty { Text(item.erro).font(.metis(12)).foregroundStyle(tema.cor("err")).lineLimit(2).help(item.erro) }
                Button { escolhendoQuem.toggle() } label: {
                    HStack(spacing: 5) {
                        Text(item != nil ? jeito.resumo(estado.agentes) : jeito.modeloPorExtenso(estado.agentes) + (jeito.onde == "worktree" ? " · worktree" : " · pasta do projeto")).lineLimit(1)
                        if !vivo && !concluida { Image(systemName: escolhendoQuem ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold)) }
                    }
                    .font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(vivo || concluida).help("Escolher agente, modelo e onde roda")
            }
            Spacer(minLength: 4)
            if let id = item?.sessao, !id.isEmpty { Button("Ver o terminal") { estado.verTerminal(id) }.buttonStyle(BotaoMetis(papel: vivo ? .primario : .normal)) }
            if !vivo, !concluida {
                Button { kanban.executar(tarefa) } label: { Label("Executar agora", systemImage: "play.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(!pode)
                    .help(pode ? "Abre o agente com o pedido na barra, para você revisar e mandar" : "O projeto não tem diretorio: na nota")
                Button { kanban.porNaFila(tarefa) } label: { Label("Rodar sozinha", systemImage: "bolt.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario)).disabled(!pode)
                    .help(pode ? "Entra na fila do Auto e vai para Em teste quando o agente terminar" : "O projeto não tem diretorio: na nota")
            }
        }
        .lineLimit(1).padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 10).frame(minHeight: 72)
        .background(item == nil ? tema.cor("bg").opacity(0.6) : cor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var propriedades: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 6) {
            GridRow {
                propriedade("Estado", "circle.lefthalf.filled") {
                    Menu {
                        ForEach(EstadoDaTarefa.allCases) { e in Button(e.rotulo) { kanban.mover(tarefa, para: e) } }
                    } label: { valor(tarefa.state.rotulo, ponto: tema.cor(tarefa.state.cor)) }.menuStyle(.button).buttonStyle(.plain).fixedSize()
                    if !concluida { BotaoDeSimbolo(simbolo: "chevron.right", ajuda: "Passar para \(tarefa.state.seguinte.rotulo)") { kanban.mover(tarefa, para: tarefa.state.seguinte) } }
                    BotaoDeSimbolo(simbolo: "checkmark", ajuda: concluida ? "Reabrir (volta para Pendente)" : "Concluir", ligado: concluida) { kanban.mover(tarefa, para: concluida ? .pendente : .concluida) }
                }
                propriedade("Prioridade", "flag") {
                    let p = tarefa.prioridade ?? .normal
                    Menu {
                        ForEach(Prioridade.allCases) { nova in Button(nova.rotulo) { editar(["prioridade": nova.rawValue]) } }
                    } label: { valor(p.rotulo, cor: p == .normal ? nil : tema.cor(p.cor)) }.menuStyle(.button).buttonStyle(.plain).fixedSize()
                }
            }
            GridRow {
                propriedade("Datas", "calendar") {
                    CampoDeData(nome: "Início", iso: tarefa.inicio ?? "") { editar(["inicio": $0]) }
                    Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(tema.cor("fnt"))
                    CampoDeData(nome: "Entrega", iso: tarefa.entrega ?? "", atrasada: tarefa.atrasada()) { editar(["entrega": $0]) }
                }
                propriedade(item?.pasta.isEmpty == false && item?.onde == "worktree" ? "Worktree" : "Pasta", "folder") {
                    let pasta = item.flatMap { $0.pasta.nadaSeVazio } ?? kanban.projeto(de: tarefa)?.directory ?? ""
                    Text(pasta.isEmpty ? "sem diretorio: na nota" : Formato.caminhoCurto(pasta)).font(.metisMono(11.5)).foregroundStyle(tema.cor(pasta.isEmpty ? "fnt" : "mut")).lineLimit(1).truncationMode(.head).help(pasta).padding(.leading, 9)
                }
            }
            GridRow { propriedade("Rótulos", "tag") { rotulosView }.gridCellColumns(2) }
        }
    }

    private func propriedade<C: View>(_ nome: String, _ simbolo: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        HStack(spacing: 6) {
            Label(nome, systemImage: simbolo).labelStyle(Junto()).font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).frame(width: 92, alignment: .leading)
            conteudo()
            Spacer(minLength: 0)
        }
        .frame(minHeight: 34)
    }

    private func valor(_ texto: String, ponto: Color? = nil, cor: Color? = nil) -> some View {
        HStack(spacing: 7) {
            if let ponto { Circle().fill(ponto).frame(width: 8, height: 8) }
            Text(texto).font(.metis(13, .medium)).foregroundStyle(cor ?? tema.cor("tx"))
        }
        .padding(.horizontal, 9).frame(height: 28).background(tema.realce.opacity(0.7), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
    }

    private var rotulosView: some View {
        FlowDeAnexos(espaco: 6) {
            ForEach(tarefa.etiquetas, id: \.self) { r in
                HStack(spacing: 1) {
                    Rotulo(nome: r)
                    BotaoDeSimbolo(simbolo: "xmark", ajuda: "Tirar #\(r)", tamanho: 16) { mudar { try await $0.rotular(tarefa, tarefa.etiquetas.filter { $0 != r }) } }
                }
            }
            if let texto = rotulo {
                CampoCurto(dica: "rótulo e ⏎", texto: Binding { texto } set: { rotulo = $0 }) { rotular(Kanban.rotulosDe(texto)) } desistir: { rotulo = nil }.frame(width: 130)
                ForEach(Kanban.rotulos(kanban.tarefas, projeto: tarefa.projeto).filter { !tarefa.etiquetas.contains($0) && (texto.isEmpty || $0.hasPrefix(texto.lowercased())) }.prefix(6), id: \.self) { r in
                    Rotulo(nome: r) { rotular([r]) }.opacity(0.75).padding(.top, 4)
                }
            } else {
                BotaoDeSimbolo(simbolo: "plus", ajuda: "Adicionar rótulo", tamanho: 22) { rotulo = "" }
            }
        }
        .padding(.leading, 9)
    }

    private func rotular(_ novos: [String]) {
        rotulo = nil
        let todos = tarefa.etiquetas + novos.filter { !tarefa.etiquetas.contains($0) }
        if todos != tarefa.etiquetas { mudar { try await $0.rotular(tarefa, todos) } }
    }

    private func secao<C: View, F: View>(_ nome: String, @ViewBuilder _ conteudo: () -> C, @ViewBuilder fim: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(nome).font(.metis(13, .semibold)).foregroundStyle(tema.cor("mut")).fixedSize()
                fim()
            }
            conteudo()
        }
    }

    private var descricaoView: some View {
        secao("Descrição") {
            if let texto = descricao {
                VStack(alignment: .trailing, spacing: 8) {
                    TextEditor(text: Binding { texto } set: { descricao = $0 }).font(.metis(13.5)).lineSpacing(3).scrollContentBackground(.hidden)
                        .frame(height: min(360, max(110, CGFloat(texto.split(separator: "\n", omittingEmptySubsequences: false).count) * 20 + 40))).campo(tema)
                    HStack(spacing: 8) {
                        Text("Markdown, com [[notas do Brain]]").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                        Spacer()
                        Button("Cancelar") { descricao = nil }.buttonStyle(BotaoMetis(papel: .normal))
                        Button("Salvar", action: gravarDescricao).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command).help("⌘⏎")
                    }
                }
            } else if let texto = tarefa.descricao, !texto.isEmpty {
                MarkdownView(texto: Texto.comNotas(texto), chave: "tarefa-\(tarefa.chave)-\(texto.hashValue)", tamanho: 13.5)
            } else {
                Button("Adicionar uma descrição") { descricao = "" }.buttonStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("fnt"))
            }
        } fim: {
            if descricao == nil, tarefa.descricao?.isEmpty == false { BotaoDeSimbolo(simbolo: "pencil", ajuda: "Editar a descrição", tamanho: 22) { descricao = tarefa.descricao } }
        }
    }

    private var subtarefas: some View {
        secao("Subtarefas") {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(tarefa.subtarefas ?? []) { linha($0) }
                if let texto = subtarefa {
                    CampoCurto(dica: "Adicionar item e ⏎", texto: Binding { texto } set: { subtarefa = $0 }) {
                        let novo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !novo.isEmpty else { subtarefa = nil; return }
                        subtarefa = ""
                        mudar { try await $0.novaSubtarefa(tarefa, novo) }
                    } desistir: { subtarefa = nil }
                } else {
                    Button { subtarefa = "" } label: { Label("Adicionar subtarefa", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("fnt")).frame(height: 28)
                }
            }
        } fim: {
            if tarefa.subtasks_total > 0 { Segmentacao(feitas: tarefa.subtasks_done, total: tarefa.subtasks_total, cor: tema.cor("ok")).frame(maxWidth: 260) }
        }
    }

    private func linha(_ s: Subtarefa) -> some View {
        ComMouse { sobre in
            HStack(spacing: 9) {
                Button { mudar { try await $0.marcar(tarefa, s.indice, !s.feita) } } label: {
                    Image(systemName: s.feita ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(tema.cor(s.feita ? "ok" : "fnt")).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(s.texto), \(s.feita ? "feita" : "por fazer")")
                if let e = editando, e.indice == s.indice {
                    CampoCurto(dica: "", texto: Binding { e.texto } set: { editando = (s.indice, $0) }) {
                        let novo = e.texto.trimmingCharacters(in: .whitespacesAndNewlines)
                        editando = nil
                        if !novo.isEmpty, novo != s.texto { mudar { try await $0.renomearSubtarefa(tarefa, s.indice, novo) } }
                    } desistir: { editando = nil }
                } else {
                    Text(EmLinha.ler(s.texto)).font(.metis(13.5)).foregroundStyle(tema.cor(s.feita ? "fnt" : "tx")).tint(tema.cor("acct")).strikethrough(s.feita).fixedSize(horizontal: false, vertical: true)
                        .onTapGesture { editando = (s.indice, s.texto) }.help("Clique para editar")
                }
                Spacer(minLength: 0)
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Tirar do checklist", tamanho: 20) { mudar { try await $0.tirarSubtarefa(tarefa, s.indice) } }.opacity(sobre ? 1 : 0)
            }
            .frame(minHeight: 30)
        }
    }

    private var anexos: some View {
        let lista = atividade?.anexos ?? []
        return secao("Anexos") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(lista) { anexo($0) }
                Button(action: escolherArquivos) {
                    Label(anexando > 0 ? "Anexando \(anexando)…" : "Solte ou escolha um arquivo", systemImage: "paperclip").labelStyle(Junto()).font(.metis(12.5)).foregroundStyle(tema.cor("fnt"))
                        .frame(maxWidth: .infinity, minHeight: 56).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(tema.cor("line2"), style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } fim: { if !lista.isEmpty { Text("\(lista.count)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")) } }
    }

    private func anexo(_ a: AnexoDaTarefa) -> some View {
        ComMouse { sobre in
            HStack(spacing: 10) {
                Group {
                    if a.ehImagem, let url = estado.nucleo?.imagem(doAnexo: a.id) { AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { tema.cor("elev") } }
                    else { Image(systemName: "doc.text").font(.system(size: 17)).foregroundStyle(tema.cor("mut")) }
                }
                .frame(width: 40, height: 40).background(tema.cor("elev")).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.nome).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                    Text(RegrasDaBarra.tamanho(a.tamanho)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                }
                Spacer(minLength: 0)
                if sobre {
                    BotaoDeSimbolo(simbolo: "folder", ajuda: "Mostrar no Finder", tamanho: 22) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.caminho)]) }
                    BotaoDeSimbolo(simbolo: "trash", ajuda: "Tirar o anexo", tamanho: 22) { mudar { try await $0.tirarAnexo(tarefa, a.id) } }
                }
            }
            .padding(8).frame(minHeight: 56).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
            .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: a.caminho)) }.help("Abrir \(a.nome)")
        }
    }
}

/// Diz ao conteúdo se o mouse está em cima (os botões que só aparecem nessa hora).
struct ComMouse<Conteudo: View>: View {
    @ViewBuilder let conteudo: (Bool) -> Conteudo
    @State private var sobre = false

    var body: some View { conteudo(sobre).onHover { sobre = $0 } }
}

/// Uma data da nota, com o calendário do sistema em português.
private struct CampoDeData: View {
    let nome: String
    let iso: String
    var atrasada = false
    let mudar: (String) -> Void
    @Environment(\.tema) private var tema
    @State private var aberto = false

    var body: some View {
        Button { aberto = true } label: {
            Text(iso.isEmpty ? nome : Kanban.diaMes(iso)).font(.metis(13, iso.isEmpty ? .regular : .medium)).foregroundStyle(tema.cor(atrasada ? "err" : iso.isEmpty ? "fnt" : "tx"))
                .padding(.horizontal, 9).frame(height: 28).background(tema.realce.opacity(0.7), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(atrasada ? "Entrega atrasada" : iso.isEmpty ? "Escolher a data de \(nome.lowercased())" : nome)
        .popover(isPresented: $aberto, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                DatePicker(nome, selection: Binding { Texto.data(iso) ?? Date() } set: { escolher(Kanban.dia($0)) }, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().environment(\.locale, Locale(identifier: "pt_BR"))
                HStack {
                    Button("Hoje") { escolher(Kanban.dia()) }
                    Spacer()
                    if !iso.isEmpty { Button("Tirar a data") { escolher("") } }
                }
                .buttonStyle(BotaoMetis(papel: .normal))
            }
            .padding(12)
        }
    }

    private func escolher(_ novo: String) {
        aberto = false
        if novo != iso { mudar(novo) }
    }
}

/// A coluna da direita: quem fez o quê e os comentários.
private struct AtividadeView: View {
    let estado: EstadoApp
    let tarefa: Tarefa
    let atividade: AtividadeDaTarefa?
    let mudar: (@escaping @MainActor (Nucleo) async throws -> Void) -> Void
    @Environment(\.tema) private var tema
    @State private var soComentarios = false
    @State private var tudo = false
    @State private var comentario = ""

    var body: some View {
        let comentarios = atividade?.eventos.filter(\.ehComentario) ?? []
        let (aVista, escondidas) = atividade?.aVista(tudo: tudo) ?? ([], 0)
        let lista = soComentarios ? comentarios : aVista
        VStack(spacing: 0) {
            Picker("Mostrar", selection: $soComentarios) {
                Text("Atividade").tag(false)
                Text(comentarios.isEmpty ? "Comentários" : "Comentários \(comentarios.count)").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().padding(14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(lista) { e in
                        linha(e)
                        if !soComentarios, escondidas > 0, e.id == lista.first?.id {
                            Button("Mostrar mais \(Texto.plural(escondidas, "alteração", "alterações"))") { tudo = true }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct")).padding(.leading, 36)
                        }
                    }
                    if atividade != nil, lista.isEmpty {
                        Text(soComentarios ? "Nenhum comentário ainda." : "Nada registrado ainda. O que mudar daqui em diante, por você ou por um agente, aparece aqui.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).lineSpacing(3)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 14)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .sizeChanges)
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Comentar (⏎ envia, ⌥⏎ quebra a linha)", text: $comentario, axis: .vertical).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1...8).padding(.vertical, 6).onSubmit(enviar)
                BotaoDeEnviar(ligado: !comentario.vazio, ajuda: "Comentar", acao: enviar)
            }
            .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 4).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12)).padding(12)
        }
    }

    private func enviar() {
        let texto = comentario.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty else { return }
        comentario = ""
        mudar { nucleo in
            do { try await nucleo.comentar(tarefa, texto) } catch { comentario = texto; throw error }
        }
    }

    private func linha(_ e: EventoDaTarefa) -> some View {
        ComMouse { sobre in
            HStack(alignment: .top, spacing: 10) {
                quem(e)
                VStack(alignment: .leading, spacing: 5) {
                    Text(EmLinha.ler("**\(e.pessoa)** \(e.frase(estado.agentes))")).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    if e.ehComentario {
                        MarkdownView(texto: Texto.comNotas(e.texto), chave: "comentario-\(e.id)", tamanho: 13).padding(10).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10))
                    }
                    HStack(spacing: 8) {
                        Text(Formato.ha(e.ts)).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt"))
                        if e.ehComentario, e.quem == "Pedro", sobre { Button("apagar") { mudar { try await $0.apagarComentario(tarefa, e.id) } }.buttonStyle(.plain).font(.metis(11, .medium)).foregroundStyle(tema.cor("fnt")) }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func quem(_ e: EventoDaTarefa) -> some View {
        if let a = estado.agentes.first(where: { $0.name == e.quem || $0.id == e.quem }) {
            Busto(agente: a, estado: estado, tamanho: 26)
        } else {
            Group {
                if e.quem == "Auto" { Image(systemName: "bolt.fill").font(.system(size: 11)).foregroundStyle(tema.cor("acc")) }
                else { Text(e.quem.prefix(1).uppercased()).font(.metis(12, .semibold)).foregroundStyle(tema.cor("tx")) }
            }
            .frame(width: 26, height: 26).background(tema.realce, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
