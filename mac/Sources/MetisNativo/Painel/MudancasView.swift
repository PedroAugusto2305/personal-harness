import MetisNucleo
import SwiftUI

/// A aba Mudanças (`GitPanel.tsx`): o branch com o botão que muda com o estado, a operação parada no meio, o PR,
/// as notas da revisão, o commit, os arquivos e a comparação com outro branch.
struct MudancasView: View {
    let estado: EstadoApp
    let raiz: String
    @Environment(\.tema) private var tema
    /// O que está andando (o botão dele fica esperando).
    @State private var fazendo: String?
    @State private var subidaRecusada: String?
    @State private var commitRecusado: (saida: String, mensagem: String)?
    @State private var corrigir = false

    private var p: PainelEstado { estado.painel }

    var body: some View {
        if let motivo = p.semGit[raiz] {
            VStack(spacing: 6) {
                ColunaVazia(simbolo: "arrow.triangle.branch", texto: "Sem git nesta pasta: não há mudanças para mostrar.")
                Text(motivo).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).multilineTextAlignment(.center).lineLimit(4).padding(.horizontal, 24)
                Spacer()
            }
        } else if let git = p.git[raiz] {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    barraDoBranch(git)
                    if git.operacao != nil { operacao(git) }
                    CaixaDoPR(estado: estado, raiz: raiz, git: git)
                    if let notas = p.notas[raiz], !notas.isEmpty { caixaDasNotas(notas) }
                    commit(git)
                    if !git.conflitos.isEmpty { conflitos(git.conflitos) }
                    if !git.marcados.isEmpty { marcados(git.marcados) }
                    soltos(git)
                    Comparar(estado: estado, raiz: raiz)
                }
                .padding(.bottom, 24)
            }
            .task(id: raiz) { await p.buscarRemotoSeVelho(raiz) }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func fazer(_ nome: String, falhou: ((String) -> Void)? = nil, _ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        fazendo = nome
        p.fazer(raiz, falhou: falhou, fim: { fazendo = nil }, acao)
    }

    private func aoAgente(_ texto: String) { estado.terminais.pedirAoAgente(texto, em: raiz) }

    // MARK: - Branch

    private func barraDoBranch(_ git: EstadoDoGit) -> some View {
        let s = git.sincronia
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Text(git.branch ?? "sem branch").font(.metisMono(12.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                    .help(git.upstream.map { "segue \($0)" } ?? "sem branch remoto ainda").textSelection(.enabled)
                Spacer(minLength: 4)
                if let editor = estado.ajustes?.editor_externo, !editor.isEmpty {
                    BotaoDeSimbolo(simbolo: "chevron.left.forwardslash.chevron.right", ajuda: "Abrir a worktree no editor externo", tamanho: 26) { estado.pedir { try await $0.abrirNoEditor(editor, raiz) } }
                }
                BotaoDeSimbolo(simbolo: "arrow.clockwise", ajuda: "Buscar o remoto (fetch)", tamanho: 26) {
                    p.buscou(raiz)
                    fazer("fetch") { try await $0.buscarRemoto(raiz) }
                }
                .disabled(fazendo != nil)
                Button(fazendo == "sync" ? "Sincronizando…" : fazendo == "fetch" ? "Buscando…" : s.rotulo) { sincronizar() }
                    .buttonStyle(BotaoMetis(papel: s.parado ? .fantasma : .normal)).disabled(fazendo != nil || git.operacao != nil || s.parado).help(s.ajuda)
            }
            if let recusada = subidaRecusada {
                SaidaDeErro(texto: recusada) {
                    HStack {
                        if git.ahead > 0 {
                            BotaoConfirmado(rotulo: "Forçar (--force-with-lease)", confirmar: "Confirmar: forçar a subida") {
                                fazer("force", falhou: { subidaRecusada = $0 }) { nucleo in
                                    try await nucleo.forcarSubida(raiz)
                                    subidaRecusada = nil
                                    estado.avisarAqui("Subiu com --force-with-lease.")
                                }
                            }
                            .disabled(fazendo != nil).help("Sobrescreve o remoto, mas só se lá não houver commit que você ainda não puxou para este branch")
                        }
                        Spacer(minLength: 0)
                        BotaoDeTexto(texto: "fechar", cor: "mut") { subidaRecusada = nil }
                    }
                }
            }
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.top, 12)
    }

    private func sincronizar() {
        fazer("sync", falhou: { subidaRecusada = $0 }) { nucleo in
            let feito = try await nucleo.sincronizar(raiz)
            subidaRecusada = nil
            estado.avisarAqui(["nada": "Já estava em dia com o remoto.", "push": "Subiu.", "pull": "Puxou o que havia no remoto."][feito] ?? "Sincronizado: puxou o remoto e subiu os seus commits.")
        }
    }

    // MARK: - Merge ou rebase parado no meio

    private func operacao(_ git: EstadoDoGit) -> some View {
        let n = git.conflitos.count
        return VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(git.nomeDaOperacao) em andamento").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                Text(n == 0 ? "sem conflitos: dá para continuar" : Texto.plural(n, "arquivo em conflito", "arquivos em conflito")).font(.metis(12)).foregroundStyle(tema.cor("mut"))
            }
            if n > 0 { Button("Resolver com o agente") { aoAgente(git.pedidoDosConflitos) }.buttonStyle(BotaoMetis(papel: .primario)) }
            HStack(spacing: 8) {
                Button("Continuar") { fazer("continuar") { try await $0.operacao(raiz, "continuar") } }.buttonStyle(BotaoMetis(papel: n == 0 ? .primario : .normal)).disabled(fazendo != nil || n > 0)
                BotaoConfirmado(rotulo: "Abortar", confirmar: "Confirmar: abortar") { fazer("abortar") { try await $0.operacao(raiz, "abortar") } }.disabled(fazendo != nil)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("warn").opacity(0.12), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 12).padding(.top, 12)
    }

    // MARK: - Notas da revisão

    private func caixaDasNotas(_ notas: [NotaDeRevisao]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "text.bubble").font(.system(size: 13)).foregroundStyle(tema.cor("acct"))
            Text(Texto.plural(notas.count, "nota sua na revisão", "notas suas na revisão")).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
            Spacer(minLength: 4)
            Button("Mandar ao agente") { p.mandarNotas(raiz) }.buttonStyle(BotaoMetis(papel: .primario)).help("Vai para a barra do agente desta worktree, para você revisar antes de mandar")
            BotaoDeSimbolo(simbolo: "trash", ajuda: "Limpar as notas") { p.notas[raiz] = [] }
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 8)
        .background(tema.cor("acc").opacity(0.13), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 12).padding(.top, 12)
    }

    // MARK: - Commit

    private func commit(_ git: EstadoDoGit) -> some View {
        let mensagem = Binding(get: { p.mensagens[raiz] ?? "" }, set: { p.mensagens[raiz] = $0 })
        let limpa = mensagem.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = git.marcados.count
        let pode = fazendo == nil && (corrigir || (!limpa.isEmpty && n > 0))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Commit").font(.metis(12, .semibold)).foregroundStyle(tema.cor("mut"))
                Spacer()
                Button { pedirCommit(marcados: n) } label: { Label("Pedir ao agente", systemImage: "sparkle").labelStyle(Junto()).font(.metis(12)).foregroundStyle(tema.cor("acct")) }
                    .buttonStyle(.plain).disabled(git.files.isEmpty).opacity(git.files.isEmpty ? 0.4 : 1)
                    .help("O agente desta worktree escreve a mensagem e faz o commit, no terminal dele (a receita fica em Ajustes → Git)")
            }
            TextField(corrigir ? "Nova mensagem (vazio mantém a do último commit)" : n > 0 ? "Mensagem do commit" : "Marque arquivos ou peça ao agente", text: mensagem, axis: .vertical)
                .textFieldStyle(.plain).font(.metis(13)).lineLimit(2...8).campo(tema)
                .onKeyPress(keys: [.return], phases: .down) { t in
                    guard t.modifiers.contains(.command), pode else { return .ignored }
                    fazerCommit(limpa)
                    return .handled
                }
            if let ultimo = git.ultimo_commit {
                Toggle(isOn: $corrigir) {
                    Text("Corrigir o último: \(ultimo.assunto)").font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1).truncationMode(.tail)
                }
                .toggleStyle(.checkbox).controlSize(.small).help("\(ultimo.sha) \(ultimo.assunto)")
                if corrigir, ultimo.subiu { Text("Ele já subiu: depois vai precisar forçar a subida.").font(.metis(12)).foregroundStyle(tema.cor("warn")) }
            }
            Button { fazerCommit(limpa) } label: {
                Text(fazendo == "commit" ? "Fazendo o commit…" : corrigir ? "Corrigir o commit" : n > 0 ? "Fazer commit de \(Texto.plural(n, "arquivo", "arquivos"))" : "Fazer commit").frame(maxWidth: .infinity)
            }
            .buttonStyle(BotaoMetis(papel: pode ? .primario : .normal)).disabled(!pode).help(corrigir ? "Refaz o último commit com o que está marcado (⌘⏎)" : "Commit dos arquivos marcados (⌘⏎)")
            if let recusado = commitRecusado {
                SaidaDeErro(titulo: "O commit não passou.", texto: recusado.saida) {
                    HStack {
                        Button("Consertar com o agente") {
                            aoAgente("O commit desta worktree falhou com esta saída:\n```\n\(recusado.saida.prefix(6000))\n```\nCorrija o que for preciso, marque de novo e faça o commit\(recusado.mensagem.isEmpty ? "" : " com a mensagem \"\(recusado.mensagem)\"").")
                            commitRecusado = nil
                        }
                        .buttonStyle(BotaoMetis(papel: .normal))
                        Spacer(minLength: 0)
                        BotaoDeTexto(texto: "fechar", cor: "mut") { commitRecusado = nil }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 16)
    }

    private func fazerCommit(_ mensagem: String) {
        let corrigir = corrigir
        // O pre-commit (ou outro hook) recusou: a saída fica à vista, com o conserto pelo agente.
        fazer("commit", falhou: { commitRecusado = ($0, mensagem) }) { nucleo in
            try await nucleo.commit(raiz, mensagem, corrigir: corrigir)
            p.mensagens[raiz] = ""
            self.corrigir = false
            commitRecusado = nil
        }
    }

    private func pedirCommit(marcados n: Int) {
        let a = estado.ajustes
        aoAgente(n > 0
            ? a?.receita_commit_marcado?.nadaSeVazio ?? "Escreva a mensagem e faça o commit só das mudanças já marcadas nesta worktree (git diff --cached), no padrão das mensagens recentes (git log -5 --oneline). Não marque nem desmarque outros arquivos."
            : a?.receita_commit?.nadaSeVazio ?? "Veja as mudanças desta worktree (git status e git diff), marque o que faz parte do mesmo trabalho e faça o commit com uma mensagem no padrão das mensagens recentes (git log -5 --oneline). Se houver mais de um assunto, me pergunte antes.")
    }

    // MARK: - Arquivos

    private func conflitos(_ lista: [ArquivoDoGit]) -> some View {
        Group {
            CabecaDeSecao(titulo: "Em conflito", conta: lista.count)
            ForEach(lista) { f in
                LinhaDeArquivo(caminho: f.path, marca: f.marca(marcado: false), ajuda: "Resolver bloco a bloco", abrir: { estado.terminais.abrir(Documento(.conflito, raiz: raiz, caminho: f.path)) }, antes: { EmptyView() }) { _ in
                    BotaoDeTexto(texto: "nosso") { fazer("nosso") { try await $0.resolver(raiz, f.path, lado: "nosso") } }.help("Fica a versão deste branch inteira")
                    BotaoDeTexto(texto: "deles") { fazer("deles") { try await $0.resolver(raiz, f.path, lado: "deles") } }.help("Fica a versão que está entrando inteira")
                }
            }
        }
    }

    private func marcados(_ lista: [ArquivoDoGit]) -> some View {
        Group {
            CabecaDeSecao(titulo: "Marcados", conta: lista.count) { BotaoDeTexto(texto: "desmarcar todos") { p.fazer(raiz) { try await $0.marcar(raiz, lista.map(\.path), false) } } }
            ForEach(lista) { linha($0, marcado: true) }
        }
    }

    private func soltos(_ git: EstadoDoGit) -> some View {
        Group {
            if git.files.isEmpty {
                Text("Nada mudou desde o último commit.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 14).padding(.top, 18)
            } else if !git.soltos.isEmpty {
                CabecaDeSecao(titulo: "Não marcados", conta: git.soltos.count) { BotaoDeTexto(texto: "marcar todos") { p.fazer(raiz) { try await $0.marcar(raiz, git.soltos.map(\.path), true) } } }
                ForEach(git.soltos) { linha($0, marcado: false) }
            }
        }
    }

    private func linha(_ f: ArquivoDoGit, marcado: Bool) -> some View {
        LinhaDeArquivo(caminho: f.path, marca: f.marca(marcado: marcado), ajuda: "Ver o diff de \(f.path)", abrir: {
            estado.terminais.abrir(Documento(.diff, raiz: raiz, caminho: f.path, solto: f.untracked, modo: f.untracked ? .head : marcado ? .staged : .worktree))
        }, antes: {
            Button { p.fazer(raiz) { try await $0.marcar(raiz, [f.path], !marcado) } } label: {
                Image(systemName: marcado ? "checkmark.square.fill" : "square").font(.system(size: 14)).foregroundStyle(tema.cor(marcado ? "acc" : "fnt")).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(marcado ? "Desmarcar" : "Marcar para o commit").accessibilityLabel(marcado ? "Desmarcar \(f.path)" : "Marcar \(f.path)")
        }, depois: { sobre in
            if !marcado { Descartar(arquivo: f, sobre: sobre) { descartar(f) } }
        })
        .contextMenu {
            Button("Abrir o arquivo") { estado.terminais.abrir(Documento(.arquivo, raiz: raiz, caminho: f.path)) }
            Button("Copiar o caminho") { copiar(f.path) }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: raiz).appendingPathComponent(f.path)]) }
        }
    }

    private func descartar(_ f: ArquivoDoGit) {
        p.fazer(raiz) { nucleo in if try await !nucleo.descartar(raiz, [f.path]).isEmpty { estado.avisarAqui("\(f.nome) foi para a Lixeira.") } }
    }
}

/// A lixeira da linha: aparece com o mouse e pede um segundo clique.
private struct Descartar: View {
    let arquivo: ArquivoDoGit
    let sobre: Bool
    let acao: () -> Void
    @Environment(\.tema) private var tema
    @State private var armado = false

    var body: some View {
        Button { if armado { armado = false; acao() } else { armado = true } } label: {
            if armado { Text("descartar?").font(.metis(11.5, .medium)).foregroundStyle(tema.cor("err")) }
            else { Image(systemName: "trash").font(.system(size: 11.5)).foregroundStyle(tema.cor("mut")).frame(width: 18) }
        }
        .buttonStyle(.plain).opacity(sobre || armado ? 1 : 0).modifier(Desarma(armado: $armado))
        .help(armado ? "Clique de novo para descartar" : arquivo.untracked ? "Descartar: o arquivo vai para a Lixeira" : "Descartar as mudanças não marcadas (não dá para desfazer)")
        .accessibilityLabel("Descartar \(arquivo.path)")
    }
}

/// O que mudou desde que o branch saiu de outro, contando o que não foi commitado.
private struct Comparar: View {
    let estado: EstadoApp
    let raiz: String
    @Environment(\.tema) private var tema
    @State private var escolhendo = false
    @State private var resultado: ComparacaoDoGit?
    @State private var lendo = false

    var body: some View {
        CabecaDeSecao(titulo: resultado.map { "Contra \($0.ref)" } ?? "Comparar", conta: resultado?.files.count) {
            if lendo { ProgressView().controlSize(.mini) }
            if resultado != nil { BotaoDeTexto(texto: "fechar", cor: "mut") { resultado = nil } }
            BotaoDeTexto(texto: resultado == nil ? "com outro branch…" : "trocar…") { escolhendo = true }
                .popover(isPresented: $escolhendo, arrowEdge: .bottom) { EscolhaDeRef(estado: estado, raiz: raiz) { comparar($0) }.environment(\.tema, tema) }
        }
        if let r = resultado {
            Text("Desde que saiu de \(r.ref) (\(r.base.prefix(8))), contando o que não foi commitado.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 14).padding(.bottom, 4)
            ForEach(r.files) { f in
                LinhaDeArquivo(caminho: f.path, marca: f.marca, ajuda: "Diff de \(f.path) contra \(r.ref)", abrir: {
                    estado.terminais.abrir(Documento(.diff, raiz: raiz, caminho: f.path, modo: .ref, ref: r.ref))
                }, antes: { EmptyView() }) { _ in EmptyView() }
            }
        }
    }

    private func comparar(_ ref: String) {
        escolhendo = false
        lendo = true
        estado.pedir { nucleo in
            defer { lendo = false }
            resultado = try await nucleo.comparar(raiz, com: ref)
        }
    }
}
