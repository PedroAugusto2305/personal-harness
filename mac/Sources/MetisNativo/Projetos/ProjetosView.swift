import MetisNucleo
import SwiftUI

/// A tela Projetos (etapa 7c, `ProjetosView.tsx`): os projetos do Brain por estágio, o roadmap de cada um em
/// quatro seções editáveis, o caminho para o kanban, a nota e os terminais, e os agentes de apoio.
struct ProjetosTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @AppStorage("projetos.atual") private var atual = ""
    @State private var projetos: [ProjetoDoQuadro]?
    @State private var busca = ""
    @State private var criando = false
    @State private var vez = 0

    var body: some View {
        HStack(spacing: 0) {
            lista.frame(width: 268).background(tema.cor("bar").opacity(0.45))
            Rectangle().fill(tema.hair).frame(width: 1)
            if let p = projetos?.first(where: { $0.name == atual }) {
                ProjetoAberto(estado: estado, projeto: p) { vez += 1 }.id(p.name)
            } else {
                Group {
                    if projetos == nil { ProgressView() }
                    else { ColunaVazia(simbolo: "map", texto: "Escolha um projeto à esquerda para ver o roadmap, ou crie um novo.").frame(width: 300) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: "\(Chave(estado, .brain).hashValue)|\(vez)") {
            guard let nucleo = estado.nucleo else { return }
            do {
                let lidos = try await nucleo.projetosComRoadmap()
                if lidos != projetos { projetos = lidos }
                atual = Projetos.aAbrir(lidos, ultimo: vez == 0 ? estado.pedido.projeto ?? atual : atual) ?? ""
            } catch { if !Task.isCancelled { estado.avisarAqui(error.localizedDescription) } }
        }
        .sheet(isPresented: $criando) {
            CriarProjeto(estado: estado) { nome in
                atual = nome
                vez += 1
            }
            .environment(\.tema, tema)
        }
        .onAppear { if estado.pedido.dialogo == "projeto" { criando = true } }
    }

    private var lista: some View {
        let grupos = Projetos.grupos(projetos ?? [], busca: busca)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Projetos").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                Spacer()
                BotaoDeSimbolo(simbolo: "plus", ajuda: "Novo projeto", tamanho: 28) { criando = true }
            }
            .padding(.leading, 18).padding(.trailing, 10).padding(.top, 40).padding(.bottom, 10)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                TextField("Filtrar projetos", text: $busca).textFieldStyle(.plain).font(.metis(13)).onExitCommand { busca = "" }
            }
            .padding(.horizontal, 10).frame(height: 30).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(grupos) { g in
                        Text("\(g.rotulo) · \(g.projetos.count)").font(.metis(11.5, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                        ForEach(g.projetos) { linha($0, g.chave) }
                    }
                    if projetos?.isEmpty == true {
                        ColunaVazia(simbolo: "map", texto: "Nenhum projeto no Brain ainda. Crie o primeiro pelo +.")
                    } else if projetos != nil, grupos.isEmpty {
                        Text("Nada com esse nome.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(12)
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 16)
            }
        }
    }

    private func linha(_ p: ProjetoDoQuadro, _ estagio: String) -> some View {
        let aqui = p.name == atual
        return Button { atual = p.name } label: {
            HStack(spacing: 9) {
                Circle().fill(tema.cor(Projetos.cor(estagio))).frame(width: 7, height: 7)
                Text(p.name).font(.metis(13.5, aqui ? .medium : .regular)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                Spacer(minLength: 4)
                if let r = p.roadmap, r.existe { Image(systemName: "map").font(.system(size: 10.5)).foregroundStyle(tema.cor("fnt")).help("Roadmap: \(r.preenchidas) de 4 seções escritas") }
                if p.abertas > 0 { Text("\(p.abertas)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).help("Tarefas abertas") }
            }
            .padding(.horizontal, 10).frame(height: 32).background(aqui ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(p.objetivo?.nadaSeVazio.map(Texto.limpo) ?? p.name).accessibilityAddTraits(aqui ? .isSelected : [])
    }
}

private struct ProjetoAberto: View {
    let estado: EstadoApp
    let projeto: ProjetoDoQuadro
    /// Algo mudou a lista (o roadmap nasceu, uma seção foi escrita).
    let mudou: () -> Void
    @Environment(\.tema) private var tema
    @State private var roadmap: Roadmap?
    @State private var problema: String?
    @State private var papeis: [PapelNoProjeto] = []
    @State private var acionando: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                cabecalho
                HStack(alignment: .top, spacing: 28) {
                    mapa.frame(maxWidth: .infinity, alignment: .leading)
                    lateral.frame(width: 268)
                }
            }
            .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 32).frame(maxWidth: 1240, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(estado.pedido.noFim ? .bottom : .top)
        .task(id: Chave(estado, .brain)) {
            guard let nucleo = estado.nucleo else { return }
            do {
                let lido = try await nucleo.roadmap(projeto.name)
                if lido != roadmap { roadmap = lido }
                problema = nil
            } catch { if !Task.isCancelled { problema = error.localizedDescription } }
        }
        .task(id: "\(estado.nucleo?.runtime.token ?? "")|\(estado.agentes.map(\.id))") { if let lidos = try? await estado.nucleo?.papeisDosProjetos() { papeis = lidos } }
    }

    private var cabecalho: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Circle().fill(tema.cor(Projetos.cor(projeto.stage))).frame(width: 8, height: 8)
                    Menu(Projetos.rotulo(projeto.stage)) {
                        ForEach(ProjetoDoQuadro.estagios.filter { !$0.chave.isEmpty }, id: \.chave) { e in
                            Button(e.rotulo) { estado.pedir { _ = try await $0.estagio(projeto.name, e.chave); mudou() } }
                        }
                    }
                    .menuStyle(.button).buttonStyle(.plain).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx")).fixedSize().help("Mudar o estágio na nota do projeto")
                }
                if !projeto.area.isEmpty { Text(projeto.area) }
                if let prazo = projeto.deadline, !prazo.isEmpty { Text("prazo \(Kanban.diaMes(prazo))") }
            }
            .font(.metis(12.5)).foregroundStyle(tema.cor("fnt"))
            Text(projeto.name).font(.metisTitulo(32)).foregroundStyle(tema.cor("tx"))
            if let objetivo = projeto.objetivo, !objetivo.isEmpty {
                Text(EmLinha.ler(objetivo)).font(.metis(15)).foregroundStyle(tema.cor("mut")).tint(tema.cor("acct")).lineSpacing(4).frame(maxWidth: 720, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Sem objetivo na nota do projeto.").font(.metis(14)).foregroundStyle(tema.cor("fnt"))
            }
            HStack(spacing: 8) {
                Button { estado.kanban.abrir(projeto: projeto.name) } label: { Label("Abrir kanban" + (projeto.abertas > 0 ? " · \(projeto.abertas)" : ""), systemImage: "rectangle.split.3x1").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario))
                Button { estado.abrirNota(projeto.name) } label: { Label("Nota do projeto", systemImage: "note.text").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal))
                if !projeto.directory.isEmpty { Button { abrirRepositorio(projeto, estado) } label: { Label("Terminais", systemImage: "terminal").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)).help(projeto.directory) }
            }
            .padding(.top, 6)
            contagens.padding(.top, 8)
        }
    }

    private var contagens: some View {
        HStack(spacing: 28) {
            ForEach([("pendente", "pendentes"), ("em-andamento", "em andamento"), ("em-teste", "em teste"), ("concluida", "concluídas")], id: \.0) { chave, rotulo in
                Button { estado.kanban.abrir(projeto: projeto.name) } label: { conta(projeto.tasks[chave] ?? 0, rotulo).contentShape(Rectangle()) }.buttonStyle(.plain).help("Abrir no kanban")
            }
            conta(projeto.records?.values.reduce(0, +) ?? 0, "registros").help("Decisões, incidentes, entregas e aprendizados na pasta do projeto")
        }
    }

    private func conta(_ n: Int, _ rotulo: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n)").font(.metis(17, .semibold)).foregroundStyle(tema.cor(n > 0 ? "tx" : "fnt")).monospacedDigit()
            Text(rotulo).font(.metis(12.5)).foregroundStyle(tema.cor("fnt"))
        }
    }

    // MARK: - Roadmap

    private var mapa: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Roadmap").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                if let roadmap {
                    Text(!roadmap.existe ? "nasce quando você escrever a primeira seção" : roadmap.atualizado.isEmpty ? "" : "atualizado em \(Kanban.diaMes(roadmap.atualizado))").font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    Spacer(minLength: 8)
                    Button(roadmap.existe ? "abrir no Brain" : "criar agora") {
                        if roadmap.existe { estado.abrirNota(roadmap.caminho) } else { gravar { try await $0.criarRoadmap(projeto.name) } }
                    }
                    .buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct")).fixedSize()
                }
            }
            if let problema { Text("Não deu para ler o roadmap: \(problema)").font(.metis(12.5)).foregroundStyle(tema.cor("err")) }
            if let roadmap {
                // Duas colunas de altura livre: cada seção ocupa só o que tem.
                HStack(alignment: .top, spacing: 14) {
                    ForEach([0, 1], id: \.self) { coluna in
                        VStack(spacing: 14) {
                            ForEach(roadmap.secoes.enumerated().filter { $0.offset % 2 == coluna }.map(\.element)) { s in
                                SecaoDoRoadmap(secao: s, projeto: projeto.name) { texto in
                                    guard let nucleo = estado.nucleo else { throw URLError(.notConnectedToInternet) }
                                    self.roadmap = try await nucleo.gravarSecao(projeto.name, s.chave, texto)
                                    mudou()
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            } else if problema == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
    }

    private func gravar(_ acao: @escaping @MainActor (Nucleo) async throws -> Roadmap) {
        estado.pedir { nucleo in
            roadmap = try await acao(nucleo)
            mudou()
        }
    }

    // MARK: - Agentes e o que vem agora

    private var lateral: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Agentes do projeto").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
            ForEach(papeis) { papel($0) }
            Text("O pedido vai para a barra do agente: revise antes de mandar. Ele lê e escreve o roadmap; tarefa no kanban só com o seu OK.")
                .font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if !projeto.next.isEmpty {
                Text("No kanban agora").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx")).padding(.top, 14)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(projeto.next.enumerated()), id: \.offset) { _, texto in
                        ComMouse { sobre in
                            Button { estado.kanban.abrir(projeto: projeto.name) } label: {
                                Text(Texto.semRotulos(texto)).font(.metis(13)).foregroundStyle(tema.cor(sobre ? "tx" : "mut")).lineLimit(2).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help("Abrir no kanban")
                        }
                    }
                }
            }
        }
    }

    private func papel(_ p: PapelNoProjeto) -> some View {
        let agente = estado.agentes.first { $0.id == p.agente }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let agente { Busto(agente: agente, estado: estado, tamanho: 40) }
                else { Image(systemName: "person.crop.circle.dashed").font(.system(size: 26)).foregroundStyle(tema.cor("fnt")).frame(width: 40, height: 40) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.nome).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                    Menu(agente?.name ?? "escolher agente") {
                        ForEach(estado.agentes) { a in Button(a.name) { escolher(p, a.id) } }
                        if agente != nil { Divider(); Button("Nenhum") { escolher(p, "") } }
                    }
                    .menuStyle(.button).buttonStyle(.plain).font(.metis(12)).foregroundStyle(tema.cor(agente == nil ? "acct" : "mut")).fixedSize().help("Agente que faz o papel de \(p.nome.lowercased())")
                }
            }
            Text(p.faz).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Button(acionando == p.papel ? "Abrindo…" : "Acionar") {
                guard let agente else { return }
                acionando = p.papel
                estado.pedir { nucleo in
                    defer { acionando = nil }
                    let pedido = try await nucleo.pedidoDoPapel(projeto.name, p.papel)
                    estado.kanban.abrirAgente(agente, pasta: pedido.pasta, pedido: pedido.texto)
                }
            }
            .buttonStyle(BotaoMetis(papel: .normal)).disabled(agente == nil || acionando != nil).opacity(agente == nil ? 0.5 : 1)
            .help(agente.map { "Abrir \($0.name) com o pedido na barra" } ?? "Escolha o agente do papel")
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
    }

    private func escolher(_ p: PapelNoProjeto, _ agente: String) {
        guard let i = papeis.firstIndex(where: { $0.papel == p.papel }) else { return }
        let antes = papeis
        papeis[i].agente = agente
        estado.pedir { nucleo in
            do { try await nucleo.escolherPapel(p.papel, agente: agente) } catch { papeis = antes; throw error }
        }
    }
}

/// Uma seção do roadmap: clicar edita, ⌘⏎ salva só ela na nota, Esc desiste.
private struct SecaoDoRoadmap: View {
    let secao: Roadmap.Secao
    let projeto: String
    let gravar: (String) async throws -> Void
    @Environment(\.tema) private var tema
    /// Guardado aqui: a nota que muda por fora não atropela o que está sendo escrito.
    @State private var rascunho: String?
    @State private var salvando = false
    @State private var problema: String?
    @FocusState private var focado: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: secao.simbolo).font(.system(size: 13)).foregroundStyle(tema.cor("acc")).frame(width: 18)
                Text(secao.nome).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer()
                if rascunho == nil { BotaoDeSimbolo(simbolo: "pencil", ajuda: "Editar \(secao.nome)") { editar() } }
            }
            if let texto = rascunho {
                TextEditor(text: Binding { texto } set: { rascunho = $0 }).font(.metis(13.5)).lineSpacing(3).scrollContentBackground(.hidden).focused($focado)
                    .frame(height: min(420, max(150, CGFloat(texto.split(separator: "\n", omittingEmptySubsequences: false).count) * 21 + 40))).campo(tema)
                    .onExitCommand { rascunho = nil }
                if let problema { Text(problema).font(.metis(12)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 8) {
                    Text("Markdown e [[notas]]").font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Cancelar") { rascunho = nil }.buttonStyle(BotaoMetis(papel: .normal)).disabled(salvando)
                    Button(salvando ? "Salvando…" : "Salvar") { salvar(texto) }.buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command).disabled(salvando || texto == secao.texto).help("⌘⏎ grava só esta seção da nota")
                }
            } else if secao.texto.isEmpty {
                Text(secao.convite).font(.metis(13)).foregroundStyle(tema.cor("fnt")).lineSpacing(3).frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading).contentShape(Rectangle()).onTapGesture { editar() }
            } else {
                MarkdownView(texto: Texto.comNotas(secao.texto), chave: "roadmap-\(projeto)-\(secao.chave)-\(secao.texto.hashValue)", tamanho: 13.5).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14))
        .overlay { if rascunho != nil { RoundedRectangle(cornerRadius: 14).stroke(tema.cor("acc").opacity(0.6), lineWidth: 1) } }
    }

    private func editar() {
        rascunho = secao.texto
        problema = nil
        focado = true
    }

    private func salvar(_ texto: String) {
        salvando = true
        Task {
            defer { salvando = false }
            do {
                try await gravar(texto)
                rascunho = nil
            } catch { problema = error.localizedDescription }
        }
    }
}

/// O projeto novo: a nota, o roadmap e o kanban no Brain e, se pedir, o repositório.
private struct CriarProjeto: View {
    let estado: EstadoApp
    let criado: (String) -> Void
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar
    @State private var novo = NovoProjeto()
    @State private var base = "~/metis/projetos"
    @State private var criando = false
    @State private var problema: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Novo projeto").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
            campo("Nome") { TextField("ex.: Portal do Aluno", text: $novo.nome).textFieldStyle(.plain).font(.metis(14)).campo(tema) }
            campo("Objetivo") { TextField("O resultado que define o projeto, numa ou duas frases.", text: $novo.objetivo, axis: .vertical).textFieldStyle(.plain).font(.metis(14)).lineLimit(3...5).campo(tema) }
            campo("Estágio") {
                Picker("Estágio", selection: $novo.estagio) { ForEach(ProjetoDoQuadro.estagios.filter { !$0.chave.isEmpty }, id: \.chave) { Text($0.rotulo).tag($0.chave) } }.labelsHidden().fixedSize()
            }
            campo("Código") {
                VStack(spacing: 6) {
                    opcao(.nenhum, "Só no Brain", "nota, roadmap e kanban; a pasta do código pode vir depois")
                    opcao(.criar, "Repositório novo", "\(base)/\(novo.nomeDaPasta), com git e o primeiro commit")
                    opcao(.pasta, "Pasta que já existe", "o repositório (ou a pasta) do código deste projeto")
                }
            }
            if novo.codigo == .pasta {
                HStack(spacing: 8) {
                    TextField("~/metis/projetos/meu-repositorio", text: $novo.pasta).textFieldStyle(.plain).font(.metisMono(12.5)).campo(tema)
                    Button("Escolher…", action: escolher).buttonStyle(BotaoMetis(papel: .normal))
                }
            }
            if let problema { Text(problema).font(.metis(12.5)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(criando ? "Criando…" : "Criar projeto", action: criar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.defaultAction).disabled(!novo.pronto || criando).opacity(novo.pronto ? 1 : 0.5)
            }
        }
        .padding(26).frame(width: 520).background(tema.cor("side"))
        .task { if let pasta = try? await estado.nucleo?.pastaDeProjetos() { base = Formato.caminhoCurto(pasta) } }
    }

    private func campo<C: View>(_ rotulo: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rotulo).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("mut"))
            conteudo()
        }
    }

    private func opcao(_ codigo: NovoProjeto.Codigo, _ titulo: String, _ dica: String) -> some View {
        let ligada = novo.codigo == codigo
        return Button { novo.codigo = codigo } label: {
            HStack(spacing: 11) {
                Image(systemName: ligada ? "largecircle.fill.circle" : "circle").foregroundStyle(tema.cor(ligada ? "acc" : "fnt"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                    Text(dica).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9).background(ligada ? tema.cor("acc").opacity(0.14) : tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
    }

    private func escolher() {
        let painel = NSOpenPanel()
        painel.canChooseDirectories = true
        painel.canChooseFiles = false
        painel.prompt = "Escolher"
        if painel.runModal() == .OK, let url = painel.url { novo.pasta = url.path }
    }

    private func criar() {
        guard let nucleo = estado.nucleo else { return }
        criando = true
        problema = nil
        Task {
            defer { criando = false }
            do {
                criado(try await nucleo.criarProjeto(novo))
                fechar()
            } catch { problema = error.localizedDescription }
        }
    }
}
