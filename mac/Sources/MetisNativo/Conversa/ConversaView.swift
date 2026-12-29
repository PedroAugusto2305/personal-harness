import AppKit
import MetisNucleo
import SwiftUI

/// A conversa do agente (etapa 6), em Swift: suas mensagens em balões à direita, a resposta em
/// Markdown, as ferramentas em linhas que abrem com o resultado, o plano, os marcos do turno, as
/// imagens e os fluxogramas. Tudo vem do transcript que a CLI grava; o terminal de verdade continua
/// logo atrás, no mesmo painel (⌘⇧T), e é por ele que passam os menus do agente.
struct ConversaView: View {
    let estado: EstadoApp
    let sessao: Sessao
    let conversa: ConversaDaSessao
    let acoes: AcoesDaConversa
    @Environment(\.tema) private var tema
    @State private var mexendo = false
    @State private var pertoDoTopo = false
    @State private var rolagemDoMac = RolagemDoMac()

    private struct Leitura: Hashable {
        var sessao: String, status: String, atencao: String?, transcript: String?, nucleo: String?, pedidos: Int
    }

    /// A conversa inteira, para ir ao fim dela.
    private static let tudo = "conversa.tudo"

    var body: some View {
        // Rolagem por comando: o `scrollPosition` guarda uma posição, e ao trocar mensagens de lista ele voltava a ela a cada atualização.
        ScrollViewReader { rolagem in tela(rolagem) }
    }

    private func tela(_ rolagem: ScrollViewProxy) -> some View {
        let blocos = conversa.blocos
        let trabalhando = sessao.status == "working"
        return ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if conversa.janela.inicio > 0 || conversa.corte > 0 {
                    Button { anteriores() } label: {
                        Text(conversa.lendoAnteriores || conversa.corte > 0 ? "Carregando…" : "Carregar \(min(ConversaDaSessao.pagina, conversa.janela.inicio)) anteriores")
                            .font(.metis(12, .medium)).foregroundStyle(tema.cor("mut")).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(blocos.dropFirst(conversa.corte)) { linha($0, aoVivo: trabalhando && $0.id == blocos.last?.id) }
                if let e = conversa.enviada {
                    MensagemSua(item: ItemDaConversa(id: "enviada", n: -1, tipo: "voce", texto: e.texto), fonte: "", nucleo: nil).opacity(0.55)
                }
                PeDaConversa(sessao: sessao, agente: estado.agentes.first { $0.id == sessao.agent }, estado: estado,
                             fazendo: trabalhando ? fazendoAgora : nil, mostrarTerminal: acoes.mostrarTerminal)
                if let erro = conversa.erro {
                    Text("Não deu para ler a conversa: \(erro)").font(.metis(12)).foregroundStyle(tema.cor("err")).padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 18)
            .frame(maxWidth: 880)
            .frame(maxWidth: .infinity)
            .background { Color.clear.contentShape(Rectangle()).onTapGesture { acoes.focarBarra() } }
            .background { AchaRolagem(rolagem: rolagemDoMac) }
            .id(Self.tudo)
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(conversa.noFim ? .bottom : .top, for: .sizeChanges)
        .defaultScrollAnchor(.top, for: .alignment)
        .onScrollPhaseChange { antes, fase, contexto in
            mexendo = fase == .interacting || fase == .decelerating || fase == .tracking
            // Vindo de uma rolagem sua, e não de uma por comando (a busca).
            if fase == .idle, antes == .interacting || antes == .decelerating || antes == .tracking {
                acompanhar(FimDaConversa.aoParar(Self.medida(contexto.geometry), noFim: conversa.noFim), rolagem)
            }
        }
        .onScrollGeometryChange(for: MedidaDaRolagem.self, of: Self.medida) { antes, m in
            acompanhar(FimDaConversa.decidir(antes: antes, agora: m, noFim: conversa.noFim, mao: mexendo || Self.pelaTeclaOuBarra, subiu: &conversa.subiu), rolagem)
            if pertoDoTopo != (m.topo < 900) { pertoDoTopo = m.topo < 900 }
        }
        // A rolagem nasce de novo quando a conversa chega: a medida de quando estava vazia não serve mais.
        .id(blocos.isEmpty)
        .overlay { if blocos.isEmpty { vazia } }
        .overlay(alignment: .bottom) {
            if !conversa.noFim {
                Button { conversa.noFim = true; rolagem.scrollTo(Self.tudo, anchor: .bottom) } label: {
                    Image(systemName: "arrow.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(tema.cor("tx"))
                        .frame(width: 30, height: 30).background(tema.cor("elev"), in: Circle())
                        .overlay(Circle().stroke(tema.cor("line2"), lineWidth: 1)).shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                }
                .buttonStyle(.plain).padding(.bottom, 10).help("Ir para o fim da conversa")
            }
        }
        .background(tema.cor("bg"))
        .onDisappear { conversa.recolher() }
        .task(id: Completar(corte: conversa.corte, inicio: conversa.janela.inicio, mexendo: mexendo, pertoDoTopo: pertoDoTopo, noFim: conversa.noFim, vazia: blocos.isEmpty)) {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, !mexendo, !blocos.isEmpty else { return }
            if conversa.corte > 0 { completar() } else if pertoDoTopo, !conversa.noFim { anteriores() }
        }
        .environment(\.acoesDaConversa, acoes)
        .environment(\.buscaDaConversa, conversa.buscaAberta ? conversa.busca : "")
        .task(id: Leitura(sessao: sessao.id, status: sessao.status, atencao: sessao.atencao, transcript: sessao.statusline?.transcript,
                          nucleo: estado.nucleo?.runtime.token, pedidos: conversa.pedidos)) {
            guard let nucleo = estado.nucleo else { return }
            await conversa.acompanhar(sessao.id, nucleo: nucleo, trabalhando: trabalhando)
        }
        .onChange(of: conversa.pedidos) { rolagem.scrollTo(Self.tudo, anchor: .bottom) }
        .onChange(of: AlvoDaBusca(busca: conversa.busca, atual: conversa.atual)) { irAoAchado(rolagem) }
        .onChange(of: conversa.janela.cwd, initial: true) { acoes.pasta = conversa.janela.cwd.isEmpty ? sessao.cwd : conversa.janela.cwd }
    }

    /// O que falta montar ou ler para cima, sempre com a rolagem parada: no meio dela o macOS não segura a tela no lugar.
    private struct Completar: Equatable { var corte: Int, inicio: Int, mexendo: Bool, pertoDoTopo: Bool, noFim: Bool, vazia: Bool }

    private struct AlvoDaBusca: Equatable { var busca: String, atual: Int }

    private func linha(_ bloco: BlocoDaConversa, aoVivo: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            blocoView(bloco, aoVivo: aoVivo)
            ForEach(conversa.artefatos[bloco.id] ?? []) { a in
                CartaoDeArtefato(artefato: a) { fora in if let u = URL(string: a.url) { acoes.abrirLink(u, fora) } }
            }
        }
        .id(bloco.id)
    }

    @ViewBuilder
    private func blocoView(_ bloco: BlocoDaConversa, aoVivo: Bool) -> some View {
        let fonte = conversa.janela.fonte
        switch bloco {
        case .item(let i):
            ItemView(item: i, planoCurto: i.tipo == "plano" && i.id != conversa.ultimoPlano, fonte: fonte, nucleo: estado.nucleo).equatable()
        case .ferramentas(let chave, let itens):
            GrupoDeFerramentas(chave: chave, itens: itens, aoVivo: aoVivo, fonte: fonte, nucleo: estado.nucleo,
                               aberto: conversa.gruposAbertos.contains(chave)) { abrir in
                if abrir { conversa.gruposAbertos.insert(chave) } else { conversa.gruposAbertos.remove(chave) }
            }
            .equatable()
        }
    }

    private var fazendoAgora: String? {
        conversa.janela.itens.last { $0.tipo == "ferramenta" && $0.estado == "rodando" }.flatMap { $0.rotulo ?? $0.nome }
    }

    nonisolated private static func medida(_ g: ScrollGeometry) -> MedidaDaRolagem {
        MedidaDaRolagem(topo: g.visibleRect.minY.rounded(), altura: (g.contentSize.height + g.contentInsets.bottom).rounded(), janela: g.visibleRect.height.rounded())
    }

    /// Subir pelo teclado ou arrastando a barra pode não ter fase de rolagem: vale o evento de agora há pouco.
    private static var pelaTeclaOuBarra: Bool {
        guard let e = NSApp.currentEvent, ProcessInfo.processInfo.systemUptime - e.timestamp < 0.4 else { return false }
        // Home, Page Up e seta para cima.
        return e.type == .leftMouseDragged || (e.type == .keyDown && [115, 116, 126].contains(e.keyCode))
    }

    private func acompanhar(_ passo: FimDaConversa.Passo, _ rolagem: ScrollViewProxy) {
        switch passo {
        case .nada: break
        case .prende: conversa.noFim = true
        case .solta: conversa.noFim = false
        case .desce: rolagem.scrollTo(Self.tudo, anchor: .bottom)
        }
    }

    private func completar() {
        // Acompanhando o fim, quem segura a tela é a âncora de baixo.
        if !conversa.noFim { rolagemDoMac.segurar() }
        guard conversa.completar(pertoDoTopo: pertoDoTopo && !conversa.noFim) else { return rolagemDoMac.soltar() }
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            rolagemDoMac.soltar()
        }
    }

    /// As antigas chegam sem montar; `Completar` as põe na tela aos pedaços, sem o que você lia sair do lugar.
    private func anteriores() {
        guard let nucleo = estado.nucleo, !conversa.lendoAnteriores, conversa.janela.inicio > 0 else { return }
        Task { _ = await conversa.lerAnteriores(sessao.id, nucleo) }
    }

    private func irAoAchado(_ rolagem: ScrollViewProxy) {
        guard conversa.achados.indices.contains(conversa.atual) else { return }
        let id = conversa.achados[conversa.atual]
        if id.hasPrefix("g:") { conversa.gruposAbertos.insert(String(id.dropFirst(2))) }
        conversa.noFim = false
        conversa.montarAte(id)
        // Depois de montar: o achado pode ter acabado de entrar na tela.
        DispatchQueue.main.async { rolagem.scrollTo(id, anchor: .center) }
    }

    @ViewBuilder
    private var vazia: some View {
        let nome = sessao.kind == "codex" ? "Codex" : "Claude"
        if conversa.janela.disponivel == false {
            VStack(spacing: 10) {
                Image(systemName: "bubble.left.and.text.bubble.right").font(.system(size: 28, weight: .light)).foregroundStyle(tema.cor("fnt"))
                Text("Conversa com o \(nome)").font(.metisTitulo(18)).foregroundStyle(tema.cor("tx"))
                Text("Escreva ou dite na barra abaixo. O \(nome) roda no terminal de sempre, logo atrás desta tela\(AtalhosEstado.casa.rotulo("conversa.alternar").nadaSeVazio.map { ": \($0) alterna" } ?? "").")
                    .font(.metis(13)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 380)
            }
            .allowsHitTesting(false)
        } else if conversa.erro == nil {
            ProgressView().controlSize(.small)
        }
    }
}

/// O pé da conversa: o que o agente está fazendo agora, há quanto tempo, ou se ele espera você.
struct PeDaConversa: View {
    let sessao: Sessao
    let agente: Agente?
    let estado: EstadoApp
    let fazendo: String?
    let mostrarTerminal: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        Group {
            if sessao.hibernando == true {
                Text("Hibernando · acorda quando você escrever").foregroundStyle(tema.cor("fnt"))
            } else if sessao.status == "starting" {
                rodando { Text("Abrindo o \(sessao.kind == "codex" ? "Codex" : "Claude")…") }
            } else if sessao.status == "working" {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    rodando {
                        if let fazendo { Text(fazendo).font(.metisMono(12)).lineLimit(1).truncationMode(.middle) } else { Text("Trabalhando") }
                        if let desde = sessao.status_desde { Text(duracao(desde)).font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")) }
                    }
                }
            } else if sessao.atencao == "pergunta" {
                HStack(spacing: 10) {
                    Circle().fill(tema.cor("wait")).frame(width: 7, height: 7)
                    Text("O agente espera uma resposta sua").foregroundStyle(tema.cor("wait"))
                    Button("Ver no terminal", action: mostrarTerminal).buttonStyle(BotaoMetis(papel: .fantasma))
                }
            }
        }
        .font(.metis(12.5))
        .padding(.leading, 6).padding(.vertical, 8)
    }

    private func rodando(@ViewBuilder _ conteudo: () -> some View) -> some View {
        HStack(spacing: 9) {
            if let agente { Busto(agente: agente, estado: estado, tamanho: 24) } else { ProgressView().controlSize(.small) }
            Circle().fill(tema.cor("run")).frame(width: 6, height: 6)
            conteudo()
        }
        .foregroundStyle(tema.cor("mut"))
    }

    private func duracao(_ desde: Double) -> String {
        let s = max(0, Int(Date().timeIntervalSince1970 - desde))
        return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60)m \(s % 60)s" : "\(s / 3600)h \(s % 3600 / 60)m"
    }
}

struct CartaoDeArtefato: View {
    let artefato: ArtefatoCitado
    let abrir: (_ fora: Bool) -> Void
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        Button { abrir(NSEvent.modifierFlags.contains(.shift)) } label: {
            HStack(spacing: 11) {
                Image(systemName: "doc.richtext").font(.system(size: 17)).foregroundStyle(tema.cor("acc"))
                    .frame(width: 38, height: 38).background(tema.cor("acc").opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(artefato.titulo ?? "Artefato").font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Text("Artefato · \(URL(string: artefato.url)?.host() ?? "claude.ai")").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                }
                Spacer(minLength: 12)
                Image(systemName: "arrow.right").font(.system(size: 12)).foregroundStyle(tema.cor(sobre ? "acct" : "fnt"))
            }
            .padding(8).padding(.trailing, 6).frame(maxWidth: 400)
            .background(tema.cor("elev").opacity(sobre ? 0.9 : 0.55), in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain).onHover { sobre = $0 }
        .help("\(artefato.url)\n⇧clique abre no navegador do Mac")
    }
}

/// A caixa de busca da MÊTIS, uma só para o terminal e para a conversa (⌘F).
struct CaixaDeBusca: View {
    @Binding var texto: String
    /// nil: quem busca não tem essa opção (a conversa).
    var maiusculas: Binding<Bool>?
    var regex: Binding<Bool>?
    /// O achado em que se está (a partir de 1) e quantos são.
    let atual: Int
    let total: Int
    let andar: (Int) -> Void
    let fechar: () -> Void
    @Environment(\.tema) private var tema
    @FocusState private var foco: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt")).padding(.leading, 4)
            TextField("Buscar", text: $texto).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).frame(width: 190).focused($foco)
                .onKeyPress(keys: [.return], phases: .down) { t in
                    andar(t.modifiers.contains(.shift) ? -1 : 1)
                    return .handled
                }
                .onKeyPress(.escape) { fechar(); return .handled }
            Text(texto.isEmpty ? "" : total == 0 ? "nada" : "\(atual) de \(total)").font(.metisMono(11)).foregroundStyle(tema.cor(total == 0 ? "err" : "fnt"))
                .frame(minWidth: 52, alignment: .trailing).padding(.trailing, 4)
            if let maiusculas { chave("Aa", "Diferenciar maiúsculas", maiusculas) }
            if let regex { chave(".*", "Expressão regular", regex) }
            BotaoIcone(simbolo: "chevron.up", ajuda: "Anterior (⇧⏎)") { andar(-1) }
            BotaoIcone(simbolo: "chevron.down", ajuda: "Próximo (⏎)") { andar(1) }
            BotaoIcone(simbolo: "xmark", ajuda: "Fechar (Esc)", acao: fechar)
        }
        .padding(.horizontal, 6).frame(height: 38)
        .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tema.cor("line2"), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 5)
        .onAppear { foco = true }
    }

    private func chave(_ rotulo: String, _ ajuda: String, _ ligada: Binding<Bool>) -> some View {
        Button { ligada.wrappedValue.toggle() } label: {
            Text(rotulo).font(.metisMono(11.5, .medium)).foregroundStyle(tema.cor(ligada.wrappedValue ? "onacc" : "mut"))
                .frame(width: 26, height: 22).background(ligada.wrappedValue ? tema.cor("acc") : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(ajuda)
    }
}
