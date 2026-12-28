import AppKit
import MetisNucleo
import SwiftUI

/// A folha de cada diálogo de worktree e de projeto.
struct FolhaDeWorktree: View {
    let estado: EstadoApp
    let dialogo: DialogoDeWorktree
    @Environment(\.tema) private var tema

    var body: some View {
        Group {
            switch dialogo {
            case .workspace(let projeto, let origem): NovoWorkspaceView(estado: estado, inicial: projeto, origem: origem)
            case .projeto(let voltar): AdicionarProjeto(estado: estado, voltar: voltar)
            case .scripts(let projeto): ScriptsDoProjeto(estado: estado, projeto: projeto)
            case .apagar(let projeto, let w): ApagarWorktree(estado: estado, projeto: projeto, worktree: w)
            }
        }
        .background(tema.cor("side"))
    }
}

/// O alto das folhas: o título e uma linha do que ela faz.
private struct Alto: View {
    let titulo: String
    var texto = ""
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo).font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
            if !texto.isEmpty { Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

private struct Campo<Conteudo: View>: View {
    let rotulo: String
    @ViewBuilder let conteudo: Conteudo
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rotulo).font(.metis(12, .medium)).foregroundStyle(tema.cor("mut"))
            conteudo
        }
    }
}

/// Uma escolha entre várias, em pílula.
private struct PilulaDeEscolha<Marca: View>: View {
    let rotulo: String
    let ligada: Bool
    var dica = ""
    let acao: () -> Void
    @ViewBuilder let marca: Marca
    @Environment(\.tema) private var tema

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 6) {
                marca
                Text(rotulo).font(.metis(12.5, ligada ? .medium : .regular)).foregroundStyle(tema.cor(ligada ? "tx" : "mut")).lineLimit(1)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(ligada ? tema.cor("acc").opacity(0.2) : tema.cor("bg"), in: Capsule())
            .overlay { Capsule().stroke(ligada ? tema.cor("acc") : .clear, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).help(dica).accessibilityAddTraits(ligada ? .isSelected : [])
    }
}

// MARK: - Novo workspace

/// Novo workspace (⌘N): a worktree e o que abre nela, com o pedido inicial (`NewWorkspaceDialog`).
private struct NovoWorkspaceView: View {
    let estado: EstadoApp
    let inicial: String?
    let origem: NovoWorkspace.Origem
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar
    @State private var novo = NovoWorkspace(abrir: Preferencias.casa.string(forKey: "workspace.abrir") ?? "claude")
    @State private var busca = ""
    @State private var origens: OrigensDeWorktree?
    @State private var raiz = "~/metis/worktrees"
    @State private var mais = false
    @State private var criando = false
    @State private var problema: String?
    @FocusState private var noNome: Bool

    private var projeto: Projeto? { estado.projetos.first { $0.id == novo.projeto } }
    private var casa: [Agente] { estado.agentes.filter { $0.cli == "claude" || $0.cli == "codex" } }
    private var pasta: String {
        let nome = NovoWorkspace.pasta(novo.nome.vazio && novo.origem == .branch ? (novo.base ?? "") : novo.nome)
        return "\(raiz)/\(projeto.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "projeto")/\(nome.nadaSeVazio ?? "nome")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Alto(titulo: "Novo workspace", texto: "Uma worktree com o agente já aberto.").padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    projetos
                    Campo(rotulo: "Criar a partir de") { Segmentado(opcoes: NovoWorkspace.Origem.allCases.map { ($0, $0.rotulo) }, escolhida: $novo.origem) }
                    if novo.origem != .nova { escolhaDeOrigem }
                    Campo(rotulo: novo.precisaDeNome ? "Nome do workspace" : "Nome da pasta (opcional)") {
                        LinhaDeTexto(dica: novo.precisaDeNome ? "ex.: login-com-google" : "usa o nome do branch", texto: $novo.nome, aoEnviar: criar).focused($noNome)
                        Text(novo.origem == .branch ? "Em \(pasta)" : "Branch novo com esse nome, em \(pasta)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                    }
                    abrirNele
                    if novo.aceitaPedido(casa) {
                        Campo(rotulo: "Pedido inicial (opcional)") { CampoLongo(dica: "O que o agente faz primeiro. Ex.: implemente o login com Google seguindo o padrão do projeto.", texto: $novo.pedido, altura: 64) }
                    }
                    Toggle("Copiar o .env do projeto", isOn: $novo.copiarEnv).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
                    if let problema { CaixaDeErro(texto: problema) }
                }
                .padding(.horizontal, 26).padding(.bottom, 18)
            }
            Rectangle().fill(tema.hair).frame(height: 1)
            HStack(spacing: 8) {
                Toggle("Criar mais", isOn: $mais).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).help("Depois de criar, a folha fica aberta para o próximo")
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(criando ? "Criando…" : "Criar workspace", action: criar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command).disabled(!novo.pronto || criando).help("⌘↵")
            }
            .padding(.horizontal, 26).padding(.vertical, 14)
        }
        .frame(width: 580, height: novo.origem == .nova ? 610 : 720)
        .task {
            novo.projeto = inicial.flatMap { id in estado.projetos.first { $0.id == id }?.id } ?? estado.projetos.first?.id ?? ""
            novo.origem = origem
            noNome = true
            if let pasta = try? await estado.nucleo?.pastaDasWorktrees() { raiz = Formato.caminhoCurto(pasta) }
        }
        .task(id: "\(novo.projeto)|\(novo.origem)|\(busca)") {
            guard novo.origem != .nova, !novo.projeto.isEmpty, let nucleo = estado.nucleo else { return }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            do { origens = try await nucleo.origens(novo.projeto, busca: busca); problema = nil } catch { if !Task.isCancelled { origens = OrigensDeWorktree(); problema = error.localizedDescription } }
        }
        .onChange(of: novo.origem) { busca = "" }
        .onChange(of: novo.projeto) { origens = nil }
    }

    private var projetos: some View {
        Campo(rotulo: "Projeto") {
            FlowDeAnexos {
                ForEach(Array(estado.projetos.enumerated()), id: \.element.id) { i, p in
                    PilulaDeEscolha(rotulo: p.name, ligada: p.id == novo.projeto, dica: Formato.caminhoCurto(p.path)) { novo.projeto = p.id; novo.base = nil } marca: {
                        RoundedRectangle(cornerRadius: 3).fill(Tema.ns(Worktrees.cor(p.id, posicao: i, barra: estado.barra)).swiftUI).frame(width: 9, height: 9)
                    }
                }
                PilulaDeEscolha(rotulo: "Adicionar projeto", ligada: false) { estado.terminais.dialogo = .projeto(voltar: true) } marca: { Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(tema.cor("mut")) }
            }
        }
    }

    private var abrirNele: some View {
        Campo(rotulo: "Abrir nele") {
            FlowDeAnexos {
                ForEach([("claude", "Claude Code"), ("codex", "Codex"), ("shell", "Terminal")], id: \.0) { tipo, nome in
                    PilulaDeEscolha(rotulo: nome, ligada: novo.abrir == tipo) { novo.abrir = tipo } marca: { IconeDoTipo(tipo: tipo) }
                }
                ForEach(casa) { a in PilulaDeEscolha(rotulo: a.name, ligada: novo.abrir == a.id, dica: a.description ?? "") { novo.abrir = a.id } marca: { Busto(agente: a, estado: estado, tamanho: 18) } }
                PilulaDeEscolha(rotulo: "Nada", ligada: novo.abrir == "nada") { novo.abrir = "nada" } marca: { EmptyView() }
            }
        }
    }

    private var escolhaDeOrigem: some View {
        VStack(alignment: .leading, spacing: 6) {
            LinhaDeTexto(dica: novo.origem == .branch ? "Procurar branch (local ou origin/…)" : "Procurar commit (sha ou mensagem)", texto: $busca)
            ScrollView {
                LazyVStack(spacing: 1) {
                    if let origens {
                        if novo.origem == .branch {
                            ForEach(origens.branches) { b in linha(b.nome, b.em_uso != nil ? "já aberto" : b.titulo ?? "", valor: b.nome).disabled(b.em_uso != nil).help(b.em_uso.map { "Já aberto em \(Formato.caminhoCurto($0))" } ?? "") }
                        } else {
                            ForEach(origens.commits) { c in linha(c.curto, c.titulo, valor: c.sha).help(c.autor ?? "") }
                        }
                        if (novo.origem == .branch ? origens.branches.isEmpty : origens.commits.isEmpty) { Text("Nada com isso.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(8) }
                    } else { Text("Lendo…").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(8) }
                }
                .padding(4)
            }
            .frame(height: 138).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func linha(_ nome: String, _ titulo: String, valor: String) -> some View {
        let ligada = novo.base == valor
        return Button { novo.base = valor } label: {
            HStack(spacing: 10) {
                Text(nome).font(.metisMono(12)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(1)
                Text(titulo).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                Spacer(minLength: 0)
                if ligada { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(tema.cor("acct")) }
            }
            .padding(.horizontal, 8).frame(height: 26).background(ligada ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
    }

    private func criar() {
        guard novo.pronto, !criando else { return }
        criando = true
        problema = nil
        Preferencias.casa.set(novo.abrir, forKey: "workspace.abrir")
        Task {
            defer { criando = false }
            do {
                try await estado.terminais.criar(novo)
                guard mais else { return fechar() }
                novo.recomecar()
                noNome = true
            } catch { problema = error.localizedDescription }
        }
    }
}

// MARK: - Adicionar projeto

/// Adicionar projeto: abrir uma pasta, um repositório que já está no Mac, clonar ou criar (`AddProjectDialog`).
private struct AdicionarProjeto: View {
    enum Passo { case inicio, clonar, criar }

    let estado: EstadoApp
    let voltar: Bool
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar
    @State private var passo = Passo.inicio
    @State private var achados: [RepositorioAchado]?
    @State private var filtro = ""
    @State private var pasta = ""
    @State private var url = ""
    @State private var nome = ""
    @State private var ocupado: String?
    @State private var problema: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch passo {
            case .inicio: inicio
            case .clonar:
                Alto(titulo: "Clonar de uma URL", texto: "Um repositório do GitHub ou de outro lugar.")
                Campo(rotulo: "Endereço do repositório") { LinhaDeTexto(dica: "https://github.com/dono/repositorio.git", texto: $url, mono: true, aoEnviar: clonar) }
                ondeFica
                if !Worktrees.pastaDoClone(url).isEmpty { Text("Vai para \(Formato.caminhoCurto(pasta))/\(Worktrees.pastaDoClone(url))").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")) }
            case .criar:
                Alto(titulo: "Só uma pasta com git", texto: "Cria a pasta com git, um README e o primeiro commit, sem nota no Brain.")
                Campo(rotulo: "Nome do projeto") { LinhaDeTexto(dica: "meu-projeto", texto: $nome, aoEnviar: criar) }
                ondeFica
            }
            if let problema { CaixaDeErro(texto: problema) }
            HStack(spacing: 8) {
                if passo != .inicio { Button("Voltar") { passo = .inicio; problema = nil }.buttonStyle(BotaoMetis(papel: .fantasma)).disabled(ocupado != nil) }
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                switch passo {
                case .inicio: EmptyView()
                case .clonar: Button(ocupado != nil ? "Clonando…" : "Clonar e adicionar", action: clonar).buttonStyle(BotaoMetis(papel: .primario)).disabled(url.vazio || ocupado != nil)
                case .criar: Button(ocupado != nil ? "Criando…" : "Criar projeto", action: criar).buttonStyle(BotaoMetis(papel: .primario)).disabled(nome.vazio || ocupado != nil)
                }
            }
        }
        .padding(26).frame(width: 540)
        .task {
            do {
                let r = try await estado.nucleo?.repositoriosNoMac()
                achados = r?.achados ?? []
                if pasta.isEmpty { pasta = r?.pasta ?? "" }
            } catch { achados = [] }
        }
    }

    @ViewBuilder
    private var inicio: some View {
        Alto(titulo: "Adicionar um projeto", texto: "Uma pasta em que os agentes trabalham, com git ou sem.")
        opcao("folder", "Abrir pasta", "Uma pasta que já está no Mac", destaque: true) { if let p = escolher("Adicionar") { entrar(p) } }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Repositórios no seu Mac").font(.metis(12, .medium)).foregroundStyle(tema.cor("mut"))
                Spacer()
                if (achados?.count ?? 0) > 6 { LinhaDeTexto(dica: "Filtrar", texto: $filtro).frame(width: 170) }
            }
            if let achados {
                let lista = Worktrees.filtrar(achados, filtro)
                if lista.isEmpty { Text(achados.isEmpty ? "Nenhum repositório novo nas pastas de costume. Use Abrir pasta." : "Nada com esse filtro.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) } else {
                    ScrollView {
                        LazyVStack(spacing: 1) { ForEach(lista) { repo($0) } }.padding(4)
                    }
                    .frame(height: min(208, CGFloat(lista.count) * 31 + 8)).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10))
                }
            } else { Text("Procurando nas pastas de projetos…").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
        }
        VStack(spacing: 6) {
            opcao("arrow.down.circle", "Clonar de uma URL", "Um repositório do GitHub ou de outro lugar") { passo = .clonar }
            opcao("map", "Criar um projeto novo", "Na aba Projetos: nota no Brain, roadmap, kanban e, se quiser, o repositório") { fechar(); estado.tela = .projetos }
            opcao("plus", "Só uma pasta com git", "Pasta nova com git e o primeiro commit, sem nota no Brain") { passo = .criar }
        }
    }

    private func repo(_ r: RepositorioAchado) -> some View {
        ComMouse { sobre in
            Button { entrar(r.path) } label: {
                HStack(spacing: 9) {
                    Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(tema.cor("mut"))
                    Text(r.name).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(1)
                    Text(Formato.caminhoCurto(URL(fileURLWithPath: r.path).deletingLastPathComponent().path)).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Text(ocupado == r.path ? "adicionando…" : r.atualizado.map { Formato.ha($0) } ?? "").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).fixedSize()
                }
                .padding(.horizontal, 9).frame(height: 30).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(ocupado != nil).help(r.path)
        }
    }

    private func opcao(_ simbolo: String, _ titulo: String, _ dica: String, destaque: Bool = false, acao: @escaping () -> Void) -> some View {
        ComMouse { sobre in
            Button(action: acao) {
                HStack(spacing: 12) {
                    Image(systemName: simbolo).font(.system(size: destaque ? 17 : 14)).foregroundStyle(tema.cor(destaque ? "acct" : "mut")).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titulo).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                        Text(dica).font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13).padding(.vertical, destaque ? 12 : 9)
                .background(destaque ? tema.cor("acc").opacity(sobre ? 0.24 : 0.15) : sobre ? tema.realce : tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(ocupado != nil)
        }
    }

    private var ondeFica: some View {
        Campo(rotulo: "Pasta onde fica") {
            HStack(spacing: 8) {
                LinhaDeTexto(dica: "~/metis/projetos", texto: $pasta, mono: true)
                Button("Escolher…") { if let p = escolher("Escolher") { pasta = p } }.buttonStyle(BotaoMetis(papel: .normal))
            }
        }
    }

    private func escolher(_ botao: String) -> String? {
        let painel = NSOpenPanel()
        painel.canChooseDirectories = true
        painel.canChooseFiles = false
        painel.canCreateDirectories = true
        painel.prompt = botao
        return painel.runModal() == .OK ? painel.url?.path : nil
    }

    private func entrar(_ caminho: String) { rodar(caminho) { try await $0.cadastrarProjeto(caminho) } }
    private func clonar() { if !url.vazio { rodar("clonar") { try await $0.clonar(url, em: pasta) } } }
    private func criar() { if !nome.vazio { rodar("criar") { try await $0.criarRepositorio(nome, em: pasta) } } }

    private func rodar(_ qual: String, _ acao: @escaping (Nucleo) async throws -> Projeto) {
        guard let nucleo = estado.nucleo, ocupado == nil else { return }
        ocupado = qual
        problema = nil
        Task {
            defer { ocupado = nil }
            do {
                let projeto = try await acao(nucleo)
                await estado.terminais.entrou(projeto, voltar: voltar)
                if !voltar { fechar() }
            } catch { problema = error.localizedDescription }
        }
    }
}

// MARK: - Scripts

/// O script de setup roda num terminal à vista em cada worktree nova; o de arquivar, antes de apagar uma.
private struct ScriptsDoProjeto: View {
    let estado: EstadoApp
    let projeto: Projeto
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar
    @State private var scripts: ScriptsDaWorktree?
    @State private var salvando = false
    @State private var problema: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Alto(titulo: "Scripts da worktree", texto: "\(projeto.name) · rodam no zsh, dentro da pasta da worktree. Vazio: nada roda.")
            if scripts != nil {
                let s = Binding(get: { scripts ?? ScriptsDaWorktree() }, set: { scripts = $0 })
                Campo(rotulo: "Ao criar a worktree (num terminal à vista)") { CampoLongo(dica: "ex.: pnpm install && cp ../.env.local .", texto: s.setup, altura: 78, mono: true) }
                Campo(rotulo: "Antes de apagar a worktree (se falhar, não apaga)") { CampoLongo(dica: "ex.: docker compose down", texto: s.arquivar, altura: 56, mono: true) }
            } else if problema == nil { Text("Lendo…").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
            if let problema { CaixaDeErro(texto: problema) }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(salvando ? "Salvando…" : "Salvar", action: salvar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command).disabled(scripts == nil || salvando)
            }
        }
        .padding(26).frame(width: 520)
        .task { do { scripts = try await estado.nucleo?.scripts(projeto.id) } catch { problema = error.localizedDescription } }
    }

    private func salvar() {
        guard let nucleo = estado.nucleo, let scripts else { return }
        salvando = true
        Task {
            defer { salvando = false }
            do { try await nucleo.gravar(scripts, projeto: projeto.id); fechar() } catch { problema = error.localizedDescription }
        }
    }
}

// MARK: - Apagar

/// Apagar uma worktree: diz antes o que fecha e o que se perde, e só passa por cima do que está escrito aqui.
private struct ApagarWorktree: View {
    let estado: EstadoApp
    let projeto: Projeto
    let worktree: Worktree
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar
    /// Contadas ao abrir a folha: a lista da coluna pode ter 15 segundos.
    @State private var mudancas: Int?
    @State private var recusa: RecusaDeApagar?
    @State private var apagando = false
    @State private var problema: String?

    private var abertos: [Sessao] { estado.terminais.abas.filter { $0.viva && estado.terminais.lugarDaAba($0.id) == worktree.path } }
    private var porSalvar: [String] { estado.terminais.documentos.filter { $0.raiz == worktree.path && estado.terminais.sujos.contains($0.id) }.map(\.nome) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Alto(titulo: "Apagar \(estado.barra.nomes[worktree.path] ?? worktree.rotulo)?", texto: Formato.caminhoCurto(worktree.path))
            Text("A pasta sai do disco. O branch **\(worktree.branch ?? "—")** sai junto se já foi juntado; se tiver commits só dele, fica guardado.")
                .font(.metis(13)).foregroundStyle(tema.cor("tx")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if !abertos.isEmpty { aviso("terminal", "wait", "\(Texto.plural(abertos.count, "terminal aberto fecha", "terminais abertos fecham")): \(Texto.lista(abertos.map(\.title))).") }
            if let n = mudancas, n > 0 { aviso("exclamationmark.triangle", "err", "\(Texto.plural(n, "mudança sem commit se perde", "mudanças sem commit se perdem")).") }
            if !porSalvar.isEmpty { aviso("pencil", "err", "Aberto aqui e ainda não salvo: \(Texto.lista(porSalvar)).") }
            if let recusa { aviso("hand.raised", "err", recusa.texto) }
            if let problema { CaixaDeErro(texto: problema) }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(rotulo, action: apagar).buttonStyle(BotaoMetis(papel: .perigo)).disabled(apagando || mudancas == nil)
            }
            .padding(.top, 4)
        }
        .padding(26).frame(width: 480)
        // Uma pasta que sumiu não tem o que contar.
        .task { mudancas = (try? await estado.nucleo?.git(worktree.path).files.count) ?? worktree.changes ?? 0 }
    }

    private var rotulo: String {
        if apagando { return "Apagando…" }
        if recusa?.forca == true { return "Apagar mesmo assim" }
        if (mudancas ?? 0) > 0 { return "Apagar e perder as mudanças" }
        return abertos.isEmpty ? "Apagar" : "Fechar e apagar"
    }

    private func aviso(_ simbolo: String, _ cor: String, _ texto: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: simbolo).font(.system(size: 12, weight: .medium)).foregroundStyle(tema.cor(cor)).frame(width: 16)
            Text(texto).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 9).background(tema.cor(cor).opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
    }

    private func apagar() {
        apagando = true
        problema = nil
        let aceitas = (mudancas ?? 0) > 0, forcar = recusa?.forca == true
        Task {
            defer { apagando = false }
            do {
                do { try await estado.terminais.apagar(projeto, worktree, forcar: forcar) } catch ErroNucleo.http(409, let detalhe) {
                    let nova = RecusaDeApagar(detalhe)
                    // As mudanças estavam escritas aqui quando você clicou; o resto é novidade e pede outro clique.
                    guard case .mudancas = nova, aceitas, !forcar else { recusa = nova; return }
                    try await estado.terminais.apagar(projeto, worktree, forcar: true)
                }
                fechar()
            } catch ErroNucleo.http(409, let detalhe) { recusa = RecusaDeApagar(detalhe) } catch { problema = error.localizedDescription }
        }
    }
}
