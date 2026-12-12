import AppKit
import MetisNucleo
import SwiftUI

/// Um item da paleta: o que aparece e o que faz.
struct ItemDaPaleta: Identifiable {
    var id: String
    var grupo: String
    var rotulo: String
    var dica: String = ""
    var tipo: String?
    var acao: () -> Void
}

/// ⌘K (salto rápido: abas e ações) e ⌘J (pular para: recentes, worktrees e telas), como a `Palette`
/// da MÊTIS atual. Setas escolhem, ↵ abre, Esc fecha.
struct PaletaDosTerminais: View {
    let estado: EstadoApp
    let modo: TerminaisEstado.Paleta
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var indice = 0
    @FocusState private var focado: Bool

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        let itens = filtrados
        CaixaFlutuante {
            HStack(spacing: 8) {
                Image(systemName: modo == .pular ? "arrow.uturn.right" : "command").foregroundStyle(tema.cor("fnt"))
                TextField(modo == .pular ? "Pular para uma aba, worktree ou tela" : "Abas e ações", text: $busca)
                    .textFieldStyle(.plain).font(.metis(15)).focused($focado)
                    .onSubmit { abrir(itens) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Rectangle().fill(tema.hair).frame(height: 1)
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(itens.enumerated()), id: \.element.id) { i, item in
                            if i == 0 || itens[i - 1].grupo != item.grupo {
                                Text(item.grupo.uppercased()).font(.metisMono(10, .medium)).foregroundStyle(tema.cor("fnt"))
                                    .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
                            }
                            linha(item, ligado: i == indice).id(i)
                                .onTapGesture { indice = i; abrir(itens) }
                        }
                        if itens.isEmpty {
                            Text("Nada com esse nome.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(16)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: 380)
                .onChange(of: indice) { _, novo in rolagem.scrollTo(novo) }
            }
        }
        .onAppear { focado = true }
        .onChange(of: busca) { indice = 0 }
        .onKeyPress(.downArrow) { indice = min(indice + 1, max(0, itens.count - 1)); return .handled }
        .onKeyPress(.upArrow) { indice = max(indice - 1, 0); return .handled }
        .onExitCommand { fechar() }
    }

    private func linha(_ item: ItemDaPaleta, ligado: Bool) -> some View {
        HStack(spacing: 10) {
            if let tipo = item.tipo { IconeDoTipo(tipo: tipo) } else { Color.clear.frame(width: 16, height: 1) }
            Text(item.rotulo).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
            Spacer()
            Text(item.dica).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .background(ligado ? tema.cor("elev") : .clear)
        .contentShape(Rectangle())
    }

    private func fechar() {
        t.paleta = nil
        if let aba = t.focada { t.focarDepois(aba) }
    }

    private func abrir(_ itens: [ItemDaPaleta]) {
        guard indice < itens.count else { return }
        let item = itens[indice]
        t.paleta = nil
        item.acao()
    }

    private var filtrados: [ItemDaPaleta] {
        let palavras = busca.lowercased().split(separator: " ").map(String.init)
        let todos = modo == .pular ? itensDePular : itensDeTudo
        guard !palavras.isEmpty else { return todos }
        return todos.filter { item in
            let alvo = "\(item.rotulo) \(item.dica) \(item.grupo)".lowercased()
            return palavras.allSatisfy { alvo.contains($0) }
        }
    }

    private func itemDaAba(_ s: Sessao, grupo: String) -> ItemDaPaleta {
        let lugar = t.lugarDe(s.cwd)
        let onde = lugar.map { "\($0.projeto.name) · \($0.worktree.rotulo)" } ?? Formato.caminhoCurto(s.cwd)
        return ItemDaPaleta(id: "aba-\(s.id)", grupo: grupo, rotulo: s.title,
                            dica: "\(onde) · \(s.hibernando == true ? "hibernando" : EstadoSessao.rotulo(s.status))",
                            tipo: s.kind) { t.selecionar(s.id) }
    }

    private var itensDeWorktrees: [ItemDaPaleta] {
        estado.projetos.flatMap { projeto in
            (t.worktrees[projeto.id] ?? []).map { w in
                ItemDaPaleta(id: "lugar-\(w.path)", grupo: "Worktrees", rotulo: "\(projeto.name) · \(estado.barra.nomes[w.path] ?? w.rotulo)",
                             dica: Formato.caminhoCurto(w.path)) { t.irPara(w.path) }
            }
        } + [ItemDaPaleta(id: "lugar-fora", grupo: "Worktrees", rotulo: "Fora dos projetos", dica: "terminais em outras pastas") { t.irPara("") }]
    }

    /// ⌘J: as abas pelas mais recentes, depois as worktrees e as telas.
    private var itensDePular: [ItemDaPaleta] {
        let recentes = t.recentes.compactMap { estado.sessoes[$0] }.filter { $0.tag != "float" }
        let resto = t.abas.filter { !t.recentes.contains($0.id) }
        let telas = Tela.navegacao.map { item in
            ItemDaPaleta(id: "tela-\(item.rotulo)", grupo: "Telas", rotulo: item.rotulo, dica: "⌘\(item.atalho)") { estado.tela = item.tela }
        }
        return (recentes + resto).map { itemDaAba($0, grupo: "Recentes") } + itensDeWorktrees + telas
    }

    /// ⌘K: as abas e as ações da tela.
    private var itensDeTudo: [ItemDaPaleta] {
        let aqui = t.rotuloDoLugar
        let acoes: [ItemDaPaleta] = [
            ItemDaPaleta(id: "novo-claude", grupo: "Ações", rotulo: "Novo Claude", dica: aqui, tipo: "claude") { t.criar("claude") },
            ItemDaPaleta(id: "novo-codex", grupo: "Ações", rotulo: "Novo Codex", dica: aqui, tipo: "codex") { t.criar("codex") },
            ItemDaPaleta(id: "novo-shell", grupo: "Ações", rotulo: "Novo terminal", dica: aqui, tipo: "shell") { t.criar("shell") },
            ItemDaPaleta(id: "historico", grupo: "Ações", rotulo: "Retomar uma conversa…", dica: "Claude e Codex, todas as contas") { t.historicoAberto = true },
            ItemDaPaleta(id: "dividir-d", grupo: "Ações", rotulo: "Dividir à direita", dica: "⌘D") { t.dividir(.direita) },
            ItemDaPaleta(id: "dividir-b", grupo: "Ações", rotulo: "Dividir para baixo", dica: "⌘⇧D") { t.dividir(.baixo) },
            ItemDaPaleta(id: "tirar", grupo: "Ações", rotulo: "Tirar o painel da divisão", dica: "⌘⇧W") { t.tirarPainel() },
            ItemDaPaleta(id: "juntar", grupo: "Ações", rotulo: "Juntar tudo num painel") { t.juntarTudo() },
            ItemDaPaleta(id: "flutuante", grupo: "Ações", rotulo: t.flutuanteAberto ? "Esconder o terminal flutuante" : "Terminal flutuante", dica: "⌃`") { t.alternarFlutuante() },
            ItemDaPaleta(id: "pular", grupo: "Ações", rotulo: "Pular para…", dica: "⌘J recentes, worktrees e telas") {
                DispatchQueue.main.async { MainActor.assumeIsolated { t.paleta = .pular } }
            },
        ]
        return t.abas.map { itemDaAba($0, grupo: "Abas") } + acoes + itensDeWorktrees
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
                            linha(item, ligado: i == indice).id(i)
                                .onTapGesture { indice = i; Task { await retomar(lista) } }
                        }
                        if itens != nil && lista.isEmpty {
                            Text("Nenhuma conversa com esse texto.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(16)
                        }
                    }
                }
                .frame(maxHeight: 420)
                .onChange(of: indice) { _, novo in rolagem.scrollTo(novo) }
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
