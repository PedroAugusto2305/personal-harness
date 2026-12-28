import AppKit
import MetisNucleo
import SwiftUI

/// Os diálogos de projeto e worktree, abertos de qualquer tela (⌘N, a coluna dos Terminais, a paleta).
enum DialogoDeWorktree: Identifiable, Equatable {
    case workspace(projeto: String?, origem: NovoWorkspace.Origem = .nova)
    /// `voltar`: veio do Novo workspace, e volta para ele com o projeto que entrou.
    case projeto(voltar: Bool)
    case scripts(Projeto)
    case apagar(Projeto, Worktree)

    var id: String {
        switch self {
        case .workspace: "workspace"
        case .projeto: "projeto"
        case .scripts(let p): "scripts:\(p.id)"
        case .apagar(_, let w): "apagar:\(w.path)"
        }
    }
}

/// A coluna da esquerda dos Terminais: as worktrees fixadas, os projetos com as suas e o que está fora deles.
/// Etapa 7e: criar, apagar, fixar, apelidar e colorir daqui, como no `Sidebar.tsx`.
struct ColunaDeWorktrees: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    /// O id da sessão ou o caminho da worktree com o nome em edição.
    @State private var renomeando: String?
    @State private var texto = ""

    private var t: TerminaisEstado { estado.terminais }
    private var filtrando: Bool { !t.filtro.vazio || !t.filtroEstado.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text("PROJETOS").font(.metisMono(10.5, .medium)).foregroundStyle(tema.cor("fnt"))
                Spacer()
                BotaoDeSimbolo(simbolo: "clock.arrow.circlepath", ajuda: "Retomar uma conversa") { t.historicoAberto = true }
                BotaoDeSimbolo(simbolo: "folder.badge.plus", ajuda: "Adicionar um projeto") { t.dialogo = .projeto(voltar: false) }
                Button { t.dialogo = .workspace(projeto: t.lugarAtual?.projeto.id) } label: { Label("Novo", systemImage: "plus").labelStyle(Junto()) }
                    .buttonStyle(BotaoMetis(papel: .primario)).fixedSize().help("Novo workspace: uma worktree com o agente já aberto\(teclas("workspace.novo"))")
            }
            .disabled(estado.nucleo == nil)
            .padding(.leading, 14).padding(.trailing, 12).padding(.top, 36).padding(.bottom, 8)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(tema.cor("fnt"))
                TextField("Filtrar worktrees e terminais", text: Bindable(t).filtro)
                    .textFieldStyle(.plain).font(.metis(12.5)).onExitCommand { t.filtro = "" }
                if !t.filtro.isEmpty { Button { t.filtro = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(tema.cor("fnt")) }.buttonStyle(.plain).help("Limpar o filtro") }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    chip("esperando", "Esperando") { $0.contains { $0.status == "waiting" } }
                    chip("trabalhando", "Rodando") { $0.contains { $0.status == "working" } }
                    chip("mudancas", "Mudanças") { _ in false }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never).padding(.vertical, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    fixadas
                    ForEach(Array(estado.projetos.enumerated()), id: \.element.id) { i, projeto in projetoView(projeto, i) }
                    if estado.projetos.isEmpty, estado.nucleo != nil { vazio }
                    if filtrando, !estado.projetos.contains(where: { p in (t.worktrees[p.id] ?? []).contains { passa(p, $0) } }) {
                        Text("Nada com esse filtro.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(12)
                    }
                    if !filtrando { foraDosProjetos }
                }
                .padding(.horizontal, 8).padding(.bottom, 16)
            }
        }
    }

    private var vazio: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Adicione uma pasta, com git ou sem, para abrir agentes nela.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
            Button("Adicionar projeto") { t.dialogo = .projeto(voltar: false) }.buttonStyle(BotaoMetis(papel: .normal))
        }
        .padding(12)
    }

    // MARK: - Filtro

    /// O estado e quantas worktrees estão nele agora.
    private func chip(_ chave: String, _ rotulo: String, _ conta: ([Sessao]) -> Bool) -> some View {
        let ligado = t.filtroEstado.contains(chave)
        let quantas = estado.projetos.flatMap { t.worktrees[$0.id] ?? [] }.count { chave == "mudancas" ? ($0.changes ?? 0) > 0 : conta(sessoesEm($0)) }
        return Button {
            if ligado { t.filtroEstado.remove(chave) } else { t.filtroEstado.insert(chave) }
        } label: {
            HStack(spacing: 4) {
                Text(rotulo)
                if quantas > 0 { Text("\(quantas)").font(.metisMono(10.5)).foregroundStyle(tema.cor(ligado ? "onacc" : "tx")) }
            }
            .font(.metis(11.5)).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(tema.cor(ligado ? "onacc" : "mut"))
            .background(ligado ? tema.cor("acc") : tema.cor("bg"), in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligado ? .isSelected : [])
    }

    private func sessoesEm(_ w: Worktree) -> [Sessao] { t.abas.filter { t.lugarDaAba($0.id) == w.path } }

    /// Filtro por nome (projeto, worktree, branch ou terminal) e pelos estados ligados.
    private func passa(_ projeto: Projeto, _ w: Worktree) -> Bool {
        let dentro = sessoesEm(w)
        for chave in t.filtroEstado {
            switch chave {
            case "esperando": if !dentro.contains(where: { $0.status == "waiting" }) { return false }
            case "trabalhando": if !dentro.contains(where: { $0.status == "working" }) { return false }
            case "mudancas": if (w.changes ?? 0) == 0 { return false }
            default: break
            }
        }
        let palavras = Kanban.dobrar(t.filtro).lowercased().split(separator: " ")
        guard !palavras.isEmpty else { return true }
        let alvo = Kanban.dobrar(([projeto.name, w.rotulo, estado.barra.nomes[w.path] ?? ""] + dentro.map(\.title)).joined(separator: " ")).lowercased()
        return palavras.allSatisfy { alvo.contains($0) }
    }

    // MARK: - Projetos

    /// As fixadas sobem, com o nome do projeto na frente, e saem da lista dele.
    @ViewBuilder
    private var fixadas: some View {
        let lista = estado.projetos.flatMap { p in (t.worktrees[p.id] ?? []).filter { estado.barra.fixados.contains($0.path) && passa(p, $0) }.map { (projeto: p, worktree: $0) } }
        if !lista.isEmpty {
            Text("FIXADAS").font(.metisMono(10, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.top, 6)
            // Outro id que o da lista do projeto: com o mesmo, a pilha preguiçosa reaproveita a linha de lá, sem o alfinete nem o projeto.
            ForEach(lista.map { (id: "fixada:\($0.worktree.path)", projeto: $0.projeto, worktree: $0.worktree) }, id: \.id) { cartao($0.projeto, $0.worktree, comProjeto: true) }
        }
    }

    @ViewBuilder
    private func projetoView(_ projeto: Projeto, _ posicao: Int) -> some View {
        let todas = t.worktrees[projeto.id] ?? []
        let lista = todas.filter { !estado.barra.fixados.contains($0.path) && passa(projeto, $0) }
        if !lista.isEmpty || !filtrando {
            let recolhido = t.recolhidos.contains(projeto.id) && !filtrando
            ComMouse { sobre in
                HStack(spacing: 7) {
                    Button { t.corDe = t.corDe == projeto.id ? nil : projeto.id } label: {
                        RoundedRectangle(cornerRadius: 3).fill(Tema.ns(Worktrees.cor(projeto.id, posicao: posicao, barra: estado.barra)).swiftUI).frame(width: 10, height: 10).padding(4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Cor do projeto").accessibilityLabel("Cor de \(projeto.name)")
                    .popover(isPresented: Binding(get: { t.corDe == projeto.id }, set: { if !$0 { t.corDe = nil } }), arrowEdge: .bottom) { cores(projeto) }
                    Button { if recolhido { t.recolhidos.remove(projeto.id) } else { t.recolhidos.insert(projeto.id) } } label: {
                        HStack(spacing: 6) {
                            Text(projeto.name).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                            if todas.count > 1 { Text("\(todas.count)").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")) }
                            Image(systemName: recolhido ? "chevron.right" : "chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(tema.cor("fnt"))
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(Formato.caminhoCurto(projeto.path))
                    if sobre {
                        BotaoDeSimbolo(simbolo: "plus", ajuda: "Novo workspace em \(projeto.name)", tamanho: 20) { t.dialogo = .workspace(projeto: projeto.id) }
                        MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais de \(projeto.name)", tamanho: 20) { menuDoProjeto(projeto, recolhido) }
                    }
                }
                .padding(.horizontal, 4).frame(minHeight: Aparencia.altura(28))
                .contentShape(Rectangle())
                .contextMenu { menuDoProjeto(projeto, recolhido) }
            }
            .padding(.top, 6)
            if !recolhido { ForEach(lista) { w in cartao(projeto, w) } }
        }
    }

    @ViewBuilder
    private func menuDoProjeto(_ projeto: Projeto, _ recolhido: Bool) -> some View {
        Button("Novo workspace neste projeto") { t.dialogo = .workspace(projeto: projeto.id) }
        Button("Scripts da worktree…") { t.dialogo = .scripts(projeto) }
        Button("Cor do projeto…") { t.corDe = projeto.id }
        Divider()
        Button(recolhido ? "Abrir" : "Recolher") { if recolhido { t.recolhidos.remove(projeto.id) } else { t.recolhidos.insert(projeto.id) } }
        Button("Copiar o caminho") { copiar(projeto.path) }
        Button("Abrir no Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: projeto.path)) }
        Divider()
        Button("Tirar da lista (a pasta fica no disco)", role: .destructive) { t.tirar(projeto) }
    }

    private func cores(_ projeto: Projeto) -> some View {
        HStack(spacing: 8) {
            ForEach(Worktrees.cores, id: \.self) { cor in
                let ligada = estado.barra.cores[projeto.id] == cor
                Button { t.colorir(projeto, cor); t.corDe = nil } label: {
                    Circle().fill(Tema.ns(cor).swiftUI).frame(width: 18, height: 18)
                        .overlay { if ligada { Circle().stroke(tema.cor("tx"), lineWidth: 2).padding(-3) } }.padding(3).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Cor \(cor)").accessibilityAddTraits(ligada ? .isSelected : [])
            }
            BotaoDeSimbolo(simbolo: "xmark", ajuda: "Sem cor própria", tamanho: 22) { t.colorir(projeto, ""); t.corDe = nil }
        }
        .padding(12).background(tema.cor("bg"))
    }

    // MARK: - Worktree

    private func apelidar(_ w: Worktree) {
        texto = estado.barra.nomes[w.path] ?? ""
        renomeando = w.path
    }

    private func cartao(_ projeto: Projeto, _ w: Worktree, comProjeto: Bool = false) -> some View {
        let aqui = t.lugar == w.path && estado.tela == .terminais
        let dentro = sessoesEm(w), fixada = estado.barra.fixados.contains(w.path), apelido = estado.barra.nomes[w.path]
        return VStack(alignment: .leading, spacing: 2) {
            ComMouse { sobre in
                HStack(spacing: 7) {
                    Image(systemName: fixada ? "pin.fill" : w.main == true ? "folder" : "arrow.triangle.branch").font(.system(size: 11)).foregroundStyle(tema.cor(fixada ? "acct" : "mut")).frame(width: 14)
                    if renomeando == w.path {
                        CampoDeNome(dica: w.rotulo, texto: $texto) { t.apelidar(w, texto); renomeando = nil } desistir: { renomeando = nil }
                    } else {
                        HStack(spacing: 5) {
                            if comProjeto { Text("\(projeto.name) ·").foregroundStyle(tema.cor("fnt")).layoutPriority(-1) }
                            Text(apelido ?? w.rotulo).font(.metis(12.5, aqui ? .semibold : .regular)).foregroundStyle(tema.cor("tx")).layoutPriority(1)
                            if apelido != nil, apelido != w.rotulo { Text(w.rotulo).foregroundStyle(tema.cor("fnt")) }
                        }
                        .font(.metis(12)).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    // Com o mouse em cima, as ações entram no lugar dos números.
                    if sobre, renomeando != w.path {
                        BotaoDeSimbolo(simbolo: fixada ? "pin.slash" : "pin", ajuda: fixada ? "Desafixar" : "Fixar no topo", tamanho: 20) { t.fixar(w, !fixada) }
                        BotaoDeSimbolo(simbolo: "pencil", ajuda: "Dar um apelido (o branch continua o mesmo)", tamanho: 20) { apelidar(w) }
                        if w.main != true { BotaoDeSimbolo(simbolo: "trash", ajuda: "Apagar a worktree…", tamanho: 20) { t.dialogo = .apagar(projeto, w) } }
                    } else {
                        if w.missing == true { Text("sumiu").font(.metis(10.5)).foregroundStyle(tema.cor("warn")) }
                        if let n = w.changes, n > 0 { Text("●\(n)").font(.metisMono(10.5)).foregroundStyle(tema.cor("warn")).help(Texto.plural(n, "mudança sem commit", "mudanças sem commit")) }
                        if let n = w.ahead, n > 0 { Text("↑\(n)").font(.metisMono(10.5)).foregroundStyle(tema.cor("run")).help("commits para subir") }
                        if let n = w.behind, n > 0 { Text("↓\(n)").font(.metisMono(10.5)).foregroundStyle(tema.cor("wait")).help("commits para puxar") }
                    }
                }
                .padding(.leading, 8).padding(.trailing, 6).frame(minHeight: Aparencia.altura(30))
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { apelidar(w) }
                .simultaneousGesture(TapGesture().onEnded { if renomeando != w.path { t.irPara(w.path) } })
                .accessibilityElement(children: .combine).accessibilityAddTraits(aqui ? [.isButton, .isSelected] : .isButton).accessibilityAction { t.irPara(w.path) }
                .help(Formato.caminhoCurto(w.path) + (w.main == true ? " · pasta principal" : "") + (apelido != nil ? " · branch \(w.rotulo)" : "") + " · duplo clique dá um apelido")
                .contextMenu {
                    Button("Abrir") { t.irPara(w.path) }
                    Button(fixada ? "Desafixar" : "Fixar no topo") { t.fixar(w, !fixada) }
                    Button("Dar um apelido…") { apelidar(w) }
                    Button("Copiar o caminho") { copiar(w.path) }
                    Button("Abrir no Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: w.path)) }
                    Divider()
                    Button("Novo workspace neste projeto") { t.dialogo = .workspace(projeto: projeto.id) }
                    if w.main != true {
                        Divider()
                        Button("Apagar a worktree…", role: .destructive) { t.dialogo = .apagar(projeto, w) }
                    }
                }
            }
            ForEach(dentro) { s in linhaDeSessao(s) }
            if aqui { botoesDeCriar.padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 4) }
        }
        .background(aqui ? tema.cor("bg") : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay { if aqui { RoundedRectangle(cornerRadius: 10).stroke(tema.cor("line"), lineWidth: 1) } }
    }

    /// As sessões fora de qualquer worktree (outra pasta, o flutuante não conta).
    @ViewBuilder
    private var foraDosProjetos: some View {
        let soltas = t.abas.filter { t.lugarDaAba($0.id) == "" }
        if !soltas.isEmpty || t.lugar.isEmpty {
            let aqui = t.lugar.isEmpty
            VStack(alignment: .leading, spacing: 2) {
                Button { t.irPara("") } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "tray").font(.system(size: 11)).foregroundStyle(tema.cor("mut")).frame(width: 14)
                        Text("Fora dos projetos").font(.metis(12.5, aqui ? .semibold : .regular)).foregroundStyle(tema.cor("tx"))
                        Spacer()
                    }
                    .padding(.horizontal, 8).frame(minHeight: Aparencia.altura(30)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(soltas) { s in linhaDeSessao(s) }
                if aqui { botoesDeCriar.padding(.horizontal, 6).padding(.vertical, 4) }
            }
            .background(aqui ? tema.cor("bg") : .clear, in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 10)
        }
    }

    // MARK: - Sessões

    private func linhaDeSessao(_ s: Sessao) -> some View {
        let focada = t.focada == s.id && estado.tela == .terminais
        let cor = s.hibernando == true ? "fnt" : EstadoSessao.token(s.status)
        return Button { t.selecionar(s.id) } label: {
            HStack(spacing: 8) {
                IconeDoTipo(tipo: s.kind)
                if renomeando == s.id {
                    CampoDeNome(dica: "Nome do terminal", texto: $texto) { t.renomear(s.id, texto); renomeando = nil } desistir: { renomeando = nil }
                } else {
                    Text(s.title).font(.metis(12.5)).foregroundStyle(tema.cor(s.viva ? "tx" : "fnt")).lineLimit(1)
                }
                Spacer(minLength: 4)
                if s.dono == "janela" {
                    Image(systemName: "macwindow").font(.system(size: 9.5)).foregroundStyle(tema.cor("fnt")).help("Aberto na MÊTIS atual")
                }
                Text(s.hibernando == true ? "hibernando" : EstadoSessao.rotulo(s.status)).font(.metis(10.5)).foregroundStyle(tema.cor(cor)).lineLimit(1)
                Circle().fill(tema.cor(cor)).frame(width: 6, height: 6)
            }
            .padding(.leading, 22).padding(.trailing, 8).padding(.vertical, Aparencia.respiro(4))
            .background(focada ? tema.cor("elev") : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { MenuDaSessao(estado: estado, sessao: s) { texto = s.title; renomeando = s.id } }
    }

    private var botoesDeCriar: some View {
        HStack(spacing: 5) {
            BotaoCriar(tipo: "claude", rotulo: "Claude") { t.criar("claude") }
            BotaoCriar(tipo: "codex", rotulo: "Codex") { t.criar("codex") }
            BotaoCriar(tipo: "shell", rotulo: "Terminal") { t.criar("shell") }
            MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Abrir um agente ou o navegador aqui", tamanho: 22) {
                let casa = estado.agentes.filter { $0.cli == "claude" || $0.cli == "codex" }
                if !casa.isEmpty {
                    Section("Abrir um agente aqui") { ForEach(casa) { a in Button(a.name) { estado.kanban.abrirAgente(a, pasta: t.pastaAqui) } } }
                }
                Button("Navegador") { estado.fazer("web.aba") }
            }
        }
        .disabled(estado.nucleo == nil)
    }
}

/// O nome em edição no lugar do texto: já com o foco, ⏎ grava e Esc desiste.
private struct CampoDeNome: View {
    let dica: String
    @Binding var texto: String
    let gravar: () -> Void
    let desistir: () -> Void
    @FocusState private var foco: Bool
    @Environment(\.tema) private var tema

    var body: some View {
        TextField(dica, text: $texto).textFieldStyle(.plain).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
            .padding(.horizontal, 5).padding(.vertical, 2).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(tema.cor("acc"), lineWidth: 1))
            .focused($foco).onAppear { foco = true }.onSubmit(gravar).onExitCommand(perform: desistir)
    }
}
