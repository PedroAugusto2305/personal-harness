import AppKit
import MetisNucleo
import SwiftUI

/// O painel à direita dos terminais, com a largura que você arrasta.
struct PainelDaWorktree: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    private var p: PainelEstado { estado.painel }

    var body: some View {
        let raiz = p.raiz
        VStack(spacing: 0) {
            cabecalho(raiz)
            Group {
                switch (p.aba, raiz) {
                case (.contexto, _): ContextoView(estado: estado)
                case (.portas, _): PortasView(estado: estado)
                case (.mudancas, let raiz?): MudancasView(estado: estado, raiz: raiz).id(raiz)
                case (.arquivos, let raiz?): ArquivosView(estado: estado, raiz: raiz).id(raiz)
                case (.brain, let raiz?): BrainDaPasta(estado: estado, raiz: raiz).id(raiz)
                case (_, nil):
                    ColunaVazia(simbolo: "arrow.triangle.branch", texto: "Escolha uma worktree na coluna da esquerda para ver as mudanças, os arquivos e o Brain dela.").frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: p.largura).background(tema.cor("bg"))
        .overlay(alignment: .leading) { Rectangle().fill(tema.hair).frame(width: 1) }
        .overlay(alignment: .leading) { alca }
        .task(id: raiz) {
            guard let raiz else { return }
            while !Task.isCancelled {
                await p.ler(raiz)
                try? await Task.sleep(for: .seconds(NSApp.isActive ? 3 : 12))
            }
        }
    }

    private func cabecalho(_ raiz: String?) -> some View {
        HStack(spacing: 2) {
            ForEach(PainelEstado.Aba.allCases, id: \.self) { aba in
                let ligada = p.aba == aba, n = conta(aba, raiz)
                Button { p.aba = aba } label: {
                    HStack(spacing: 5) {
                        Image(systemName: aba.simbolo).font(.system(size: 13, weight: .medium))
                        if ligada { Text(aba.rotulo).font(.metis(12.5, .medium)) }
                        if n > 0 { Text(n > 99 ? "99+" : "\(n)").font(.metisMono(10.5)).foregroundStyle(tema.cor(ligada ? "acct" : "fnt")) }
                    }
                    .foregroundStyle(tema.cor(ligada ? "tx" : "mut")).padding(.horizontal, 8).frame(height: 28)
                    .background(ligada ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(aba.rotulo).accessibilityLabel(aba.rotulo).accessibilityAddTraits(ligada ? .isSelected : [])
            }
            Spacer(minLength: 0)
            BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar o painel\(teclas("painel"))", tamanho: 22) { p.aberto = false }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 8).frame(height: 40).padding(.top, 22).background(tema.cor("bar"))
        .overlay(alignment: .bottom) { Rectangle().fill(tema.hair).frame(height: 1) }
    }

    private func conta(_ aba: PainelEstado.Aba, _ raiz: String?) -> Int {
        switch aba {
        case .mudancas: raiz.flatMap { p.git[$0]?.files.count } ?? 0
        case .portas: PortasView.comPortas(estado).reduce(0) { $0 + ($1.ports?.count ?? 0) }
        default: 0
        }
    }

    private var alca: some View {
        Color.clear.frame(width: 8).contentShape(Rectangle()).offset(x: -4)
            .onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { g in
                guard let janela = NSApp.keyWindow?.contentView?.bounds.width else { return }
                p.largura = min(620, max(290, janela - g.location.x))
            })
            .onTapGesture(count: 2) { p.largura = 344 }
    }
}

// MARK: - Arquivos

/// Os arquivos que o git vê (sem os ignorados), em árvore ou filtrados, com a cor do estado.
private struct ArquivosView: View {
    let estado: EstadoApp
    let raiz: String
    @Environment(\.tema) private var tema
    @State private var caminhos: [String]?
    @State private var arvore: [NoDeArquivo] = []
    @State private var abertas: Set<String> = []
    @State private var filtro = ""
    @State private var marcado = 0
    @State private var erro: String?
    @FocusState private var foco: Bool

    var body: some View {
        let arquivos = estado.painel.git[raiz]?.files ?? []
        let cores = Dictionary(arquivos.map { ($0.path, $0.marca(marcado: $0.staged && !$0.unstaged).cor) }) { a, _ in a }
        let achados = NoDeArquivo.filtrar(caminhos ?? [], filtro)
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                TextField("Filtrar arquivos\(teclas("arquivo"))", text: $filtro).textFieldStyle(.plain).font(.metis(13)).focused($foco)
                    .onChange(of: filtro) { marcado = 0 }
                    .onSubmit { if achados.indices.contains(marcado) { abrir(achados[marcado]) } }
                    .onKeyPress(.downArrow) { marcado = min(achados.count - 1, marcado + 1); return .handled }
                    .onKeyPress(.upArrow) { marcado = max(0, marcado - 1); return .handled }
                    .onExitCommand { if filtro.isEmpty { foco = false } else { filtro = "" } }
            }
            .padding(.horizontal, 10).frame(height: 32).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 6)
            LinhaDoGrafo(estado: estado, raiz: raiz)
            if let erro { Text(erro).font(.metis(12.5)).foregroundStyle(tema.cor("err")).padding(14) }
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if filtro.trimmingCharacters(in: .whitespaces).isEmpty {
                            ForEach(NoDeArquivo.aVista(arvore, abertas: abertas), id: \.no.id) { item in linha(item.no, item.nivel, cores) }
                        } else {
                            ForEach(Array(achados.enumerated()), id: \.element) { i, caminho in achado(caminho, i == marcado, cores[caminho]) }
                            if achados.isEmpty, caminhos != nil { Text("Nenhum arquivo com esse nome.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 14).padding(.vertical, 8) }
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 16)
                }
                .onChange(of: marcado) { _, i in if achados.indices.contains(i) { rolagem.scrollTo(achados[i]) } }
            }
            if let n = caminhos?.count {
                Text("\(Texto.plural(n, "arquivo", "arquivos")), sem os ignorados pelo git").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
        // A lista muda quando nasce ou some um arquivo: o git de fora avisa pelos soltos e apagados.
        .task(id: arquivos.filter { $0.untracked || $0.y == "D" || $0.x == "D" || $0.x == "A" }.map(\.path)) {
            do {
                guard let lidos = try await estado.nucleo?.arquivos(raiz) else { return }
                let montada = await Task.detached { NoDeArquivo.arvore(lidos) }.value
                if lidos != caminhos { (caminhos, arvore) = (lidos, montada) }
                erro = nil
            } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
        .onChange(of: estado.painel.pedidosDeBusca, initial: true) { _, n in if n > 0 { foco = true } }
        .onAppear { if let b = estado.pedido.buscar { filtro = b } }
    }

    private func abrir(_ caminho: String) { estado.terminais.abrir(Documento(.arquivo, raiz: raiz, caminho: caminho)) }

    private func linha(_ no: NoDeArquivo, _ nivel: Int, _ cores: [String: String]) -> some View {
        let pasta = no.filhos != nil, aberta = abertas.contains(no.caminho)
        let mudou = pasta && cores.keys.contains { $0.hasPrefix(no.caminho + "/") }
        return Button { if pasta { if aberta { abertas.remove(no.caminho) } else { abertas.insert(no.caminho) } } else { abrir(no.caminho) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(tema.cor("fnt")).rotationEffect(.degrees(aberta ? 90 : 0)).opacity(pasta ? 1 : 0).frame(width: 11)
                Text(no.nome).font(.metis(13)).foregroundStyle(tema.cor(cores[no.caminho] ?? "tx")).lineLimit(1)
                Spacer(minLength: 0)
                if mudou { Circle().fill(tema.cor("wait")).frame(width: 5, height: 5).padding(.trailing, 6) }
            }
            .padding(.leading, 6 + CGFloat(nivel) * 13).frame(height: 25).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(no.caminho)
        .contextMenu {
            Button("Copiar o caminho") { copiar(no.caminho) }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: raiz).appendingPathComponent(no.caminho)]) }
        }
    }

    private func achado(_ caminho: String, _ aqui: Bool, _ cor: String?) -> some View {
        Button { abrir(caminho) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text((caminho as NSString).lastPathComponent).font(.metis(13)).foregroundStyle(tema.cor(cor ?? "tx")).lineLimit(1)
                Text((caminho as NSString).deletingLastPathComponent).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.head)
            }
            .padding(.horizontal, 9).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
            .background(aqui ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(caminho).id(caminho)
    }
}

/// O graphify desta worktree: com o grafo, os agentes daqui consultam o código pela central.
private struct LinhaDoGrafo: View {
    let estado: EstadoApp
    let raiz: String
    @Environment(\.tema) private var tema
    @State private var grafo: GrafoDoCodigo?
    @State private var atualizando = false
    @State private var falha: String?

    var body: some View {
        Group {
            if let grafo, grafo.graphify {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(grafo.existe ? "Grafo do código: \(grafo.nos.map(String.init) ?? "?") nós" + (grafo.atualizado.map { ", \(Formato.ha($0))" } ?? "") : "Sem grafo do código")
                            .font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                            .help(grafo.existe ? "Os agentes desta worktree consultam o grafo pela central" : "Com o grafo, os agentes desta worktree consultam o código pela central")
                        Spacer(minLength: 4)
                        if grafo.existe {
                            BotaoDeTexto(texto: atualizando ? "atualizando…" : "atualizar") { atualizar() }.disabled(atualizando).help("Reextrai o código que mudou, sem IA")
                        } else {
                            BotaoDeTexto(texto: "gerar com o agente") { estado.terminais.pedirAoAgente("/graphify .", em: raiz) }.help("O agente da worktree roda o /graphify (usa o seu plano)")
                        }
                    }
                    if let falha { Text("Não atualizou: \(falha)").font(.metis(12)).foregroundStyle(tema.cor("err")).lineLimit(3) }
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
            }
        }
        .task { grafo = try? await estado.nucleo?.grafoDoCodigo(raiz) }
        // O fim de verdade vem do núcleo: com erro, a data do grafo não muda.
        .onChange(of: estado.painel.grafo?.vez) {
            guard let aviso = estado.painel.grafo, aviso.raiz == raiz else { return }
            (atualizando, falha) = (false, aviso.erro)
            Task { grafo = try? await estado.nucleo?.grafoDoCodigo(raiz) }
        }
    }

    private func atualizar() {
        (atualizando, falha) = (true, nil)
        Task { do { try await estado.nucleo?.atualizarGrafo(raiz) } catch { (atualizando, falha) = (false, error.localizedDescription) } }
    }
}

// MARK: - Portas

/// As portas que os terminais desta worktree abriram.
private struct PortasView: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    static func comPortas(_ estado: EstadoApp) -> [Sessao] {
        let t = estado.terminais!
        return t.abas.filter { $0.ports?.isEmpty == false && t.lugarDaAba($0.id) == t.lugar }
    }

    var body: some View {
        let sessoes = Self.comPortas(estado)
        if sessoes.isEmpty {
            ColunaVazia(simbolo: "network", texto: "Nenhuma porta aberta pelos terminais daqui. Quando um agente subir um servidor (npm run dev, uvicorn), a porta aparece aqui.").frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sessoes) { s in
                        HStack(spacing: 6) { IconeDoTipo(tipo: s.kind); Text(s.title).font(.metis(12, .semibold)).foregroundStyle(tema.cor("mut")).lineLimit(1) }.padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
                        ForEach(s.ports ?? [], id: \.self) { porta in linha(porta) }
                    }
                }
            }
        }
    }

    private func linha(_ porta: Int) -> some View {
        let url = URL(string: "http://localhost:\(porta)")!
        return HStack(spacing: 6) {
            Text("localhost:\(String(porta))").font(.metisMono(12.5)).foregroundStyle(tema.cor("tx")).textSelection(.enabled)
            Spacer(minLength: 4)
            Button("Abrir") { estado.abrirNaMetis(url) }.buttonStyle(BotaoMetis(papel: .normal)).help("Abrir no navegador da MÊTIS")
            BotaoDeSimbolo(simbolo: "arrow.up.right", ajuda: "Abrir no navegador do Mac") { NSWorkspace.shared.open(url) }
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(height: 36)
    }
}

// MARK: - Contexto

/// O que ocupa a janela de contexto do Claude em foco.
private struct ContextoView: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var janela: JanelaDeContexto?
    @State private var erro: String?

    private static let cores = ["sistema": "fnt", "conversa": "acc", "respostas": "acct", "raciocinio": "wait", "leituras": "run", "comandos": "warn", "edicoes": "err", "mcp": "acc", "injetado": "wait"]

    /// O núcleo marca o tipo com um emoji na frente do nome; aqui ele vira um símbolo do sistema.
    private static func semEmoji(_ rotulo: String) -> (simbolo: String, nome: String) {
        let partes = rotulo.split(separator: " ", maxSplits: 1)
        guard partes.count == 2, let primeira = partes[0].unicodeScalars.first else { return ("circle.dotted", rotulo) }
        let simbolos: [Unicode.Scalar: String] = ["📄": "doc.text", "✏": "pencil", "⌘": "terminal", "🛠": "wrench"]
        return simbolos[primeira].map { ($0, String(partes[1])) } ?? ("circle.dotted", rotulo)
    }

    private struct Qual: Hashable { let sessao: String?; let usados: Int? }

    var body: some View {
        let t = estado.terminais!
        // Com um documento em foco, vale o agente usado por último nesta worktree.
        let id = t.focada.flatMap { estado.sessoes[$0]?.id } ?? t.recentes.first { estado.sessoes[$0]?.kind == "claude" && t.lugarDaAba($0) == t.lugar }
        let sessao = id.flatMap { estado.sessoes[$0] }
        Group {
            if sessao == nil { vazio("Foque um terminal do Claude para ver o que ocupa a janela de contexto dele.") }
            else if sessao?.kind != "claude" { vazio("A janela de contexto por enquanto é só das sessões do Claude.") }
            else if let erro { vazio("Não deu para ler o contexto: \(erro)") }
            else if let j = janela { if j.available { aberta(j, sessao!) } else { vazio("Sem dados ainda: \(j.reason ?? "o Claude não respondeu nada").") } }
            else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        // Os tokens mudam a cada resposta do Claude: é a hora de reler o transcript.
        .task(id: Qual(sessao: id, usados: sessao?.statusline?.context?.used_tokens)) {
            guard let id, sessao?.kind == "claude", let nucleo = estado.nucleo else { janela = nil; return }
            do { (janela, erro) = (try await nucleo.contexto(id), nil) } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
    }

    private func vazio(_ texto: String) -> some View { ColunaVazia(simbolo: "gauge.with.dots.needle.33percent", texto: texto).frame(maxHeight: .infinity, alignment: .top) }

    private func aberta(_ j: JanelaDeContexto, _ s: Sessao) -> some View {
        let tamanho = Double(max(1, j.size ?? 200_000)), partes = j.categories ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(s.title).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Formato.tokens(j.used ?? 0)).font(.metisTitulo(30)).foregroundStyle(tema.cor("tx"))
                    Text("de \(Formato.tokens(Int(tamanho))) · livre \(Formato.tokens(j.free ?? 0))").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                }
                .padding(.top, 4)
                GeometryReader { g in
                    HStack(spacing: 1) { ForEach(partes) { p in Rectangle().fill(cor(p.key)).frame(width: max(0, g.size.width * Double(p.tokens) / tamanho - 1)).help("\(p.label): \(Formato.tokens(p.tokens))") } }
                        .frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("line")).clipShape(Capsule())
                }
                .frame(height: 10).padding(.vertical, 14)
                ForEach(partes) { p in
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 3).fill(cor(p.key)).frame(width: 9, height: 9)
                        Text(p.label).font(.metis(13)).foregroundStyle(tema.cor("tx"))
                        Spacer(minLength: 6)
                        Text(Formato.tokens(p.tokens)).font(.metisMono(12)).foregroundStyle(tema.cor("mut"))
                    }
                    .frame(height: 26)
                }
                if let top = j.top, !top.isEmpty {
                    Text("O que mais pesa").font(.metis(12, .semibold)).foregroundStyle(tema.cor("mut")).padding(.top, 20).padding(.bottom, 4)
                    ForEach(Array(top.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 8) {
                            let (simbolo, nome) = Self.semEmoji(item.label)
                            Image(systemName: simbolo).font(.system(size: 11)).foregroundStyle(tema.cor("fnt")).frame(width: 16)
                            Text(nome).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 6)
                            Text((item.times > 1 ? "\(item.times)× " : "") + Formato.tokens(item.tokens)).font(.metisMono(12)).foregroundStyle(tema.cor("mut"))
                        }
                        .frame(height: 26).help(Self.semEmoji(item.label).nome)
                    }
                }
                Text("O total é o da última resposta do Claude. A divisão é estimada pelo tamanho do texto desde \(j.compacted == true ? "a última compactação" : "as primeiras mensagens"); o fixo inclui o prompt do Claude Code, as definições de ferramentas e o CLAUDE.md.")
                    .font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(3).padding(.top, 18)
            }
            .padding(16)
        }
    }

    private func cor(_ chave: String) -> Color { tema.cor(Self.cores[chave] ?? "mut") }
}
