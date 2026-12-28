import AppKit
import MetisNucleo
import SwiftUI
import UniformTypeIdentifiers

/// A tela de Terminais (F2), a mais usada da MÊTIS: à esquerda os projetos como cartões de worktree
/// com as sessões dentro; à direita as abas e os painéis da divisão da worktree escolhida, com o
/// terminal flutuante por cima. Etapa 6: o painel do agente mostra a conversa (o terminal fica atrás,
/// ⌘⇧T) com a barra de entrada embaixo, e o pé da tela é a barra de status.
struct TerminaisTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var monitor: Any?
    @State private var cliques: Any?
    @State private var largura: CGFloat = 1400

    private var t: TerminaisEstado { estado.terminais }

    /// Janela estreita com o painel aberto: a coluna das worktrees dá lugar aos terminais e volta quando couber.
    private var cabeAColuna: Bool { !estado.painel.aberto || largura - 283 - estado.painel.largura >= 420 }

    var body: some View {
        HStack(spacing: 0) {
            if cabeAColuna {
                ColunaDeWorktrees(estado: estado)
                    .frame(width: 282)
                    .background(tema.cor("side"))
                Rectangle().fill(tema.hair).frame(width: 1)
            }
            VStack(spacing: 0) {
                BarraDeAbas(estado: estado, comColuna: cabeAColuna)
                AreaDePaineis(estado: estado)
                BarraDeStatus(estado: estado)
            }
            .background(tema.cor("bg"))
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomTrailing) {
                if t.flutuanteAberto, let f = t.flutuante { PainelFlutuante(estado: estado, sessao: f) }
            }
            if estado.painel.aberto { PainelDaWorktree(estado: estado) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { largura = $0 }
        .overlay(alignment: .top) { if t.historicoAberto, t.paleta == nil { PainelDoHistorico(estado: estado).padding(.top, 70) } }
        .overlay(alignment: .bottom) {
            if let aviso = t.aviso {
                HStack(spacing: 10) {
                    Text(aviso).font(.metis(12.5)).foregroundStyle(tema.cor("err"))
                    Button("Fechar") { t.aviso = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(tema.cor("elev"), in: Capsule())
                .padding(.bottom, 18)
            }
        }
        .onAppear { olharTeclas() }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let cliques { NSEvent.removeMonitor(cliques) }
            monitor = nil
            cliques = nil
        }
        .task { t.comecarLeitura() }
    }

    /// ⌘1 a ⌘9 são das abas aqui (como na MÊTIS atual); fora dos Terminais, seguem sendo das telas.
    private func olharTeclas() {
        guard monitor == nil else { return }
        let t = self.t
        cliques = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { evento in
            t.clique(evento)
            return evento
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { evento in
            let mods = evento.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == .command, t.paleta == nil, !t.historicoAberto,
                  let letra = evento.charactersIgnoringModifiers, let n = Int(letra), (1...9).contains(n) else { return evento }
            t.irParaAba(n)
            return nil
        }
    }
}

struct BotaoCriar: View {
    @Environment(\.tema) private var tema
    let tipo: String
    let rotulo: String
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 4) {
                IconeDoTipo(tipo: tipo)
                Text(rotulo).font(.metis(11.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help("Abrir \(rotulo) aqui")
    }
}

/// O menu de uma sessão (na coluna, na aba e no painel).
struct MenuDaSessao: View {
    let estado: EstadoApp
    let sessao: Sessao
    var renomear: (() -> Void)?

    var body: some View {
        let t = estado.terminais!
        Button("Mostrar") { t.selecionar(sessao.id) }
        if t.lugarDaAba(sessao.id) == t.lugar, t.focada != sessao.id {
            Button("Abrir à direita") { t.soltar(sessao.id, em: t.atual.foco, lado: .direita) }
            Button("Abrir embaixo") { t.soltar(sessao.id, em: t.atual.foco, lado: .baixo) }
        }
        if let renomear { Button("Renomear…", action: renomear) }
        if let para = Passagem.outra(sessao.kind) {
            Button("Passar para o \(Passagem.nome(para))…") { t.selecionar(sessao.id); t.passando = sessao.id }
        }
        Divider()
        Button("Copiar o caminho da pasta") { copiar(sessao.cwd) }
        if Passagem.outra(sessao.kind) != nil {
            ForEach(ConversaParaCopiar.Parte.allCases, id: \.self) { parte in Button(parte.rotulo) { t.copiar(parte, de: sessao.id) } }
        } else { Button("Copiar o id da sessão") { copiar(sessao.id) } }
        Divider()
        if t.hospedes[sessao.id] != nil {
            Button("Devolver à MÊTIS atual") { t.devolver(sessao.id) }
        }
        if sessao.kind != "shell", !sessao.viva {
            Button("Reiniciar o agente") { t.reiniciar(sessao.id, continuar: false) }
            Button("Continuar a conversa") { t.reiniciar(sessao.id, continuar: true) }
        }
        Divider()
        Button("Fechar", role: .destructive) { t.fechar(sessao.id) }
    }
}

func copiar(_ texto: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(texto, forType: .string)
}

// MARK: - Abas

struct BarraDeAbas: View {
    let estado: EstadoApp
    /// A coluna das worktrees está à vista.
    var comColuna = true
    @Environment(\.tema) private var tema
    @State private var largura: CGFloat = 1200

    private var curta: Bool { comColuna && largura < 820 }

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        let visiveis = Set(Divisao.abasVisiveis(t.atual.raiz))
        let daqui = t.abas.filter { t.lugarDaAba($0.id) == t.lugar }
        let outras = t.abas.filter { t.lugarDaAba($0.id) != t.lugar }
        HStack(spacing: 0) {
            // Com a barra curta, o nome do lugar sai: a coluna ao lado já diz onde você está.
            if !curta {
                Text(t.rotuloDoLugar).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    .padding(.leading, 16).padding(.trailing, 10)
            }
            ScrollViewReader { rolagem in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(daqui.enumerated()), id: \.element.id) { i, s in
                        aba(s, numero: i + 1, visivel: visiveis.contains(s.id), longe: false)
                    }
                    ForEach(Array(t.documentosDaqui.enumerated()), id: \.element.id) { i, d in abaDeDocumento(d, numero: daqui.count + i + 1, visivel: visiveis.contains(d.id)) }
                    if !outras.isEmpty {
                        Rectangle().fill(tema.hair).frame(width: 1, height: 16).padding(.horizontal, 6)
                        ForEach(outras) { s in aba(s, numero: nil, visivel: false, longe: true) }
                    }
                }
                .padding(.vertical, 6)
                .padding(.leading, curta ? 10 : 0)
            }
            // A aba em uso fica sempre à vista, mesmo com a barra estreita.
            .task(id: "\(t.focada ?? "")|\(daqui.count)|\(t.documentosDaqui.count)|\(outras.count)|\(visiveis.count)|\(Int(largura / 40))") {
                guard let f = t.focada else { return }
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(.easeOut(duration: 0.15)) { rolagem.scrollTo(f) }
            }
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Menu {
                    Button("Claude") { t.criar("claude") }
                    Button("Codex") { t.criar("codex") }
                    Button("Terminal") { t.criar("shell") }
                    Divider()
                    Button("Retomar uma conversa…") { t.historicoAberto = true }
                } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .medium))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26).help("Abrir um terminal aqui")
                BotaoIcone(simbolo: "rectangle.split.2x1", ajuda: "Dividir à direita\(teclas("dividir.direita"))") { t.dividir(.direita) }
                BotaoIcone(simbolo: "rectangle.split.1x2", ajuda: "Dividir para baixo\(teclas("dividir.baixo"))") { t.dividir(.baixo) }
                BotaoIcone(simbolo: t.flutuanteAberto ? "macwindow.badge.plus" : "macwindow", ajuda: "Terminal flutuante\(teclas("flutuante"))") { t.alternarFlutuante() }
                BotaoIcone(simbolo: "command", ajuda: "Salto rápido\(teclas("paleta"))") { t.paleta = .tudo }
                BotaoIcone(simbolo: "sidebar.right", ajuda: "Painel da worktree: mudanças, arquivos, portas, Brain e contexto\(teclas("painel"))") { estado.painel.aberto.toggle() }
            }
            .padding(.trailing, 10)
        }
        .frame(height: Aparencia.altura(40))
        .padding(.top, 22)
        .background(tema.cor("bar"))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { largura = $0 }
        .overlay(alignment: .bottom) { Rectangle().fill(tema.hair).frame(height: 1) }
    }

    private func aba(_ s: Sessao, numero: Int?, visivel: Bool, longe: Bool) -> some View {
        let focada = t.focada == s.id
        let cor = s.hibernando == true ? "fnt" : EstadoSessao.token(s.status)
        return HStack(spacing: 6) {
            IconeDoTipo(tipo: s.kind)
            Text(s.title).font(.metis(12.5, focada ? .medium : .regular)).lineLimit(1)
                .foregroundStyle(tema.cor(longe ? "fnt" : focada || visivel ? "tx" : "mut"))
            Circle().fill(tema.cor(cor)).frame(width: 6, height: 6)
            Button { t.fechar(s.id) } label: {
                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(tema.cor("fnt"))
            }
            .buttonStyle(.plain).help("Fechar")
        }
        .padding(.horizontal, 10).padding(.vertical, Aparencia.respiro(5))
        .background(focada ? tema.cor("elev") : .clear, in: RoundedRectangle(cornerRadius: 7))
        .overlay(alignment: .bottom) {
            if visivel { Rectangle().fill(tema.cor(focada ? "acc" : "line2")).frame(height: 2).padding(.horizontal, 8) }
        }
        .contentShape(Rectangle())
        .onTapGesture { t.selecionar(s.id) }
        .help((longe ? "Em outra worktree · " : "") + Formato.caminhoCurto(s.cwd) + (numero.map { $0 <= 9 ? " · ⌘\($0)" : "" } ?? ""))
        .draggable(s.id)
        .contextMenu { MenuDaSessao(estado: estado, sessao: s) }
    }
}

extension BarraDeAbas {
    fileprivate func abaDeDocumento(_ d: Documento, numero: Int, visivel: Bool) -> some View {
        let focada = t.focada == d.id
        return HStack(spacing: 6) {
            Image(systemName: d.simbolo).font(.system(size: 11)).foregroundStyle(tema.cor(focada ? "acc" : "fnt"))
            Text(t.tituloDoDocumento(d)).font(.metis(12.5, focada ? .medium : .regular)).lineLimit(1).foregroundStyle(tema.cor(focada || visivel ? "tx" : "mut")).frame(maxWidth: 220)
            if t.sujos.contains(d.id) { Circle().fill(tema.cor("wait")).frame(width: 6, height: 6).help("Mudanças por salvar") }
            Button { t.fechar(d.id) } label: { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(tema.cor("fnt")) }.buttonStyle(.plain).help("Fechar")
        }
        .fixedSize()
        .padding(.horizontal, 10).padding(.vertical, Aparencia.respiro(5))
        .background(focada ? tema.cor("elev") : .clear, in: RoundedRectangle(cornerRadius: 7))
        .overlay(alignment: .bottom) { if visivel { Rectangle().fill(tema.cor(focada ? "acc" : "line2")).frame(height: 2).padding(.horizontal, 8) } }
        .contentShape(Rectangle())
        .onTapGesture { t.selecionar(d.id) }
        .help(d.caminho + (numero <= 9 ? " · ⌘\(numero)" : ""))
        .draggable(d.id)
        .contextMenu {
            Button("Fechar") { t.fechar(d.id) }
            Button("Fechar os outros documentos") { for outro in t.documentosDaqui where outro.id != d.id { t.fechar(outro.id) } }
            if d.tipo != .artefato {
                Divider()
                Button("Copiar o caminho") { copiar(d.completo) }
                Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: d.completo)]) }
            }
        }
    }
}

// MARK: - Painéis

struct AreaDePaineis: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        let d = t.atual
        let (caixas, divisorias) = Divisao.medir(d.raiz)
        let folhas = Divisao.folhas(d.raiz)
        let dividida = folhas.count > 1
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            ZStack(alignment: .topLeading) {
                ForEach(folhas, id: \.id) { folha in
                    let c = caixas[folha.id] ?? CaixaDoPainel(x: 0, y: 0, w: 1, h: 1)
                    Painel(estado: estado, folha: folha.id, aba: folha.aba, focado: d.foco == folha.id && !t.flutuanteFocado,
                           dividida: dividida, tamanho: CGSize(width: c.w * W, height: c.h * H))
                        .frame(width: max(0, c.w * W - (dividida ? 6 : 0)), height: max(0, c.h * H - (dividida ? 6 : 0)))
                        .offset(x: c.x * W + (dividida ? 3 : 0), y: c.y * H + (dividida ? 3 : 0))
                }
                ForEach(divisorias, id: \.id) { div in
                    Divisor(divisoria: div, area: g.size) { razao in t.mudarRazao(div.id, razao) }
                }
            }
            .coordinateSpace(.named("paineis"))
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { t.medirArea($0) }
        .padding(dividida ? 3 : 0)
        .background(tema.cor(dividida ? "bar" : "term"))
    }
}

/// A divisória entre dois painéis: arrastar muda a proporção; dois cliques voltam ao meio.
struct Divisor: View {
    let divisoria: Divisoria
    let area: CGSize
    let mudar: (Double) -> Void
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        let c = divisoria.caixa
        let linha = divisoria.sentido == .row
        let x = linha ? (c.x + c.w * divisoria.razao) * area.width - 3 : c.x * area.width
        let y = linha ? c.y * area.height : (c.y + c.h * divisoria.razao) * area.height - 3
        Rectangle()
            .fill(sobre ? tema.cor("acc").opacity(0.5) : Color.clear)
            .frame(width: linha ? 6 : c.w * area.width, height: linha ? c.h * area.height : 6)
            .contentShape(Rectangle())
            .offset(x: x, y: y)
            .onHover { dentro in
                sobre = dentro
                if dentro { (linha ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("paineis")).onChanged { g in
                let razao = linha ? (g.location.x / area.width - c.x) / c.w : (g.location.y / area.height - c.y) / c.h
                mudar(razao)
            })
            .onTapGesture(count: 2) { mudar(0.5) }
    }
}

/// Um painel da divisão: o cabeçalho da sessão e o terminal (ou os botões de abrir, se vazio).
struct Painel: View {
    let estado: EstadoApp
    let folha: String
    let aba: String?
    let focado: Bool
    let dividida: Bool
    let tamanho: CGSize
    @Environment(\.tema) private var tema
    @State private var alvo: Lado??
    /// O que o visor mostra por cima do painel (imagem, diagrama, arquivo).
    @State private var visto: Visto?
    @State private var acoes = AcoesDaConversa()

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        VStack(spacing: 0) {
            if let aba, let sessao = estado.sessoes[aba] {
                cabecalho(sessao)
                corpo(sessao)
            } else if let aba, let documento = t.documento(aba) {
                DocumentoView(estado: estado, documento: documento, tirar: dividida ? { t.tirarPainel(folha) } : nil).id(aba)
            } else {
                vazio
            }
        }
        // O painel tem sempre o tamanho dele: o que não couber é cortado aqui, e não desenhado por cima do vizinho.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(tema.cor("term"))
        .clipShape(RoundedRectangle(cornerRadius: dividida ? 8 : 0))
        .overlay {
            if dividida { RoundedRectangle(cornerRadius: 8).stroke(tema.cor(focado ? "acc" : "line"), lineWidth: focado ? 1.5 : 1) }
        }
        .overlay { if let lado = alvo { realce(lado) } }
        .dropDestination(for: String.self) { itens, ponto in
            defer { alvo = nil }
            guard let id = itens.first, estado.sessoes[id] != nil || t.documento(id) != nil else { return false }
            t.soltar(id, em: folha, lado: Divisao.zonaDeSoltar(largura: tamanho.width, altura: tamanho.height, x: ponto.x, y: ponto.y))
            return true
        } isTargeted: { dentro in
            alvo = dentro ? .some(nil) : nil
        }
        .simultaneousGesture(TapGesture().onEnded { if !focado { t.focarFolha(folha) } })
    }

    @ViewBuilder
    private func realce(_ lado: Lado?) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let r: CGRect = switch lado {
            case .esquerda?: CGRect(x: 0, y: 0, width: w / 2, height: h)
            case .direita?: CGRect(x: w / 2, y: 0, width: w / 2, height: h)
            case .cima?: CGRect(x: 0, y: 0, width: w, height: h / 2)
            case .baixo?: CGRect(x: 0, y: h / 2, width: w, height: h / 2)
            case nil: CGRect(x: 0, y: 0, width: w, height: h)
            }
            RoundedRectangle(cornerRadius: 8).fill(tema.cor("acc").opacity(0.14))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(tema.cor("acc"), lineWidth: 1.5))
                .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        }
        .allowsHitTesting(false)
    }

    /// A worktree da sessão e as portas que ela abriu.
    @ViewBuilder
    private func ondeFica(_ s: Sessao, _ largura: CGFloat) -> some View {
        let lugar = t.lugarDe(s.cwd)
        Text(lugar.map { "\($0.projeto.name) · \(estado.barra.nomes[$0.worktree.path] ?? $0.worktree.rotulo)" } ?? Formato.caminhoCurto(s.cwd))
            .font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tema.cor("bg"), in: Capsule())
            .help(s.cwd)
        ForEach((s.ports ?? []).prefix(largura >= 720 ? 3 : 1), id: \.self) { porta in
            Button { if let u = URL(string: "http://localhost:\(porta)") { estado.abrirNaMetis(u) } } label: { Text(verbatim: ":\(porta)").font(.metisMono(10.5)).foregroundStyle(tema.cor("acct")).fixedSize() }
                .buttonStyle(.plain).help("Abrir localhost:\(porta) no navegador da MÊTIS")
        }
    }

    private func cabecalho(_ s: Sessao) -> some View {
        // Num painel estreito sai primeiro o que se lê em outro lugar: a pasta, as portas, o estado por extenso e a busca (⌘F).
        let largura = tamanho.width, situacao = EstadoSessao.token(s.status)
        return HStack(spacing: largura < 420 ? 5 : 8) {
            if let agente = estado.agentes.first(where: { $0.id == s.agent }) { Busto(agente: agente, estado: estado, tamanho: 20) } else { IconeDoTipo(tipo: s.kind) }
            Text(s.title).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).help(s.title)
            if largura >= 620 { ondeFica(s, largura) }
            Spacer(minLength: 4)
            if s.hibernando == true {
                Group { if largura >= 500 { Text("hibernando").font(.metis(11)).fixedSize() } else { Image(systemName: "moon.zzz").font(.system(size: 11)) } }.foregroundStyle(tema.cor("fnt"))
                    .help("Pausado por estar parado há muito tempo (Ajustes → Agentes e avisos). Acorda ao focar ou escrever.")
            } else {
                HStack(spacing: 5) {
                    Circle().fill(tema.cor(situacao)).frame(width: 6, height: 6)
                    if largura >= 500 { Text(EstadoSessao.rotulo(s.status)).font(.metis(11)).foregroundStyle(tema.cor(situacao)).lineLimit(1).fixedSize() }
                }
                .help(EstadoSessao.rotulo(s.status)).accessibilityElement(children: .ignore).accessibilityLabel(EstadoSessao.rotulo(s.status))
            }
            if s.kind != "shell" { AlternaVista(conversa: t.mostraConversa(s.id)) { t.mostrar($0, em: s.id) } }
            if largura >= 360 || t.passando == s.id { BotaoDePassar(estado: estado, sessao: s, curto: largura < 560) }
            if largura >= 360 { BotaoIcone(simbolo: "magnifyingglass", ajuda: t.mostraConversa(s.id) ? "Buscar na conversa\(teclas("buscar"))" : "Buscar no terminal\(teclas("buscar"))") { t.buscar(s.id) } }
            Menu { MenuDaSessao(estado: estado, sessao: s) } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
            if dividida {
                BotaoIcone(simbolo: "xmark", ajuda: "Tirar da divisão\(teclas("dividir.fechar"))") { t.tirarPainel(folha) }
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(tema.cor(focado && dividida ? "elev" : "bar").opacity(dividida ? 1 : 0.6))
    }

    @ViewBuilder
    private func corpo(_ s: Sessao) -> some View {
        let agente = s.kind != "shell"
        let conversa = t.mostraConversa(s.id)
        let barra = t.barra(s.id)
        VStack(spacing: 0) {
            area(s, conversa: conversa)
                .overlay(alignment: .topTrailing) { busca(s, conversa: conversa).padding(12) }
                .overlay(alignment: .bottom) {
                    if agente, t.menuTrouxeOTerminal(s.id) {
                        HStack(spacing: 10) {
                            Text("O agente pede uma escolha aqui: ↑↓ e ⏎").font(.metis(12)).foregroundStyle(tema.cor("tx"))
                            Button("Voltar à conversa") { t.mostrar(.conversa, em: s.id) }.buttonStyle(BotaoMetis(papel: .fantasma))
                        }
                        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 5)
                        .background(tema.cor("elev"), in: Capsule()).shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                        .padding(.bottom, 12)
                    }
                }
            if agente, s.viva { BarraView(estado: estado, sessao: s, barra: barra, apertada: tamanho.width < 340, ver: { visto = $0 }, aoFocar: { t.focouTerminal(s.id) }).id(ObjectIdentifier(barra)) }
        }
        .overlay { if let visto { Visor(visto: visto) { self.visto = nil } } }
        .onChange(of: aba) { visto = nil }
        .onChange(of: t.hospedes[s.id]?.menuAberto) { _, aberto in
            if aberto != true { t.menuFechou(s.id) }
            if focado { t.focarDepois(s.id) }
        }
        .onAppear { ligarAcoes(s) }
        .onChange(of: s.id) { ligarAcoes(s) }
    }

    private func ligarAcoes(_ s: Sessao) {
        let t = self.t, id = s.id
        acoes.pasta = s.cwd
        acoes.abrirLink = { t.abrirLink($0, fora: $1) }
        // Texto abre numa aba, para ler e editar; imagem, PDF e o resto, no visor por cima do painel.
        acoes.abrirArquivo = { if TipoDeArquivo.de($0).temTexto { t.abrirArquivo($0) } else { visto = .arquivo(($0 as NSString).expandingTildeInPath) } }
        acoes.focarBarra = { t.barra(id).focar() }
        acoes.digitar = { evento in
            let barra = t.barra(id)
            barra.focar()
            barra.campo?.keyDown(with: evento)
        }
        acoes.buscar = { t.buscar(id) }
        acoes.mostrarTerminal = { t.mostrar(.terminal, em: id) }
        acoes.ver = { visto = $0 }
    }

    @ViewBuilder
    private func busca(_ s: Sessao, conversa: Bool) -> some View {
        if conversa {
            let c = t.conversa(s.id)
            if c.buscaAberta {
                CaixaDeBusca(texto: Binding(get: { c.busca }, set: { c.busca = $0 }), atual: c.achados.isEmpty ? 0 : c.atual + 1, total: c.achados.count,
                             andar: { c.andar($0) }, fechar: { c.fecharBusca(); t.barra(s.id).focar() })
            }
        } else if let h = t.hospedes[s.id], let b = h.busca {
            @Bindable var b = b
            CaixaDeBusca(texto: $b.texto, maiusculas: $b.maiusculas, regex: $b.regex, atual: b.atual, total: b.total, andar: { b.andar($0) }, fechar: { h.fecharBusca() })
                .id(b.pedidos)
        }
    }

    @ViewBuilder
    private func area(_ s: Sessao, conversa: Bool) -> some View {
        let h = t.hospede(s.id)
        ZStack {
            TerminalPTY(hospede: h, escondido: conversa)
                .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 6)
                .background(Tema.ns(t.aparencia.fundo).swiftUI)
            if conversa {
                ConversaView(estado: estado, sessao: s, conversa: t.conversa(s.id), acoes: acoes)
                    .id(ObjectIdentifier(t.conversa(s.id)))
                    .dropDestination(for: URL.self) { urls, _ in
                        let arquivos = urls.filter(\.isFileURL).map(\.path)
                        t.barra(s.id).anexar(arquivos)
                        return !arquivos.isEmpty
                    }
            }
            switch h.situacao {
            case .noOutroApp(let dono):
                Veu(titulo: dono == "janela" ? "Aberto na MÊTIS atual" : "Aberto em outro app",
                    texto: "Um terminal fica aberto num app por vez, para os dois não brigarem pelo tamanho. Volta sozinho quando o outro app largar a sessão.") {
                    Button("Trazer para cá") { t.trazer(s.id) }.buttonStyle(BotaoMetis(papel: .primario))
                }
            case .ligando where !s.viva:
                EmptyView()
            case .encerrado(let codigo) where s.kind != "shell":
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Text("O agente saiu" + (codigo.map { " · código \($0)" } ?? "")).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                        Button("Continuar a conversa") { t.reiniciar(s.id, continuar: true) }.buttonStyle(BotaoMetis(papel: .primario))
                        Button("Reiniciar") { t.reiniciar(s.id, continuar: false) }.buttonStyle(BotaoMetis(papel: .normal))
                        Button("Fechar") { t.fechar(s.id) }.buttonStyle(BotaoMetis(papel: .fantasma))
                    }
                    .padding(10)
                    .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.bottom, 14)
                }
            case .religando:
                VStack {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("religando ao terminal…").font(.metis(11.5)).foregroundStyle(tema.cor("mut"))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(tema.cor("elev"), in: Capsule())
                    .padding(.top, 8)
                    Spacer()
                }
                .allowsHitTesting(false)
            default:
                EmptyView()
            }
        }
    }

    private var vazio: some View {
        VStack(spacing: 12) {
            Text("Painel vazio").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx"))
            Text("Arraste uma aba para cá, ou abra um terminal em \(t.rotuloDoLugar).").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            HStack(spacing: 8) {
                BotaoCriar(tipo: "claude", rotulo: "Claude") { t.focarFolha(folha); t.criar("claude") }
                BotaoCriar(tipo: "codex", rotulo: "Codex") { t.focarFolha(folha); t.criar("codex") }
                BotaoCriar(tipo: "shell", rotulo: "Terminal") { t.focarFolha(folha); t.criar("shell") }
            }
            Button("Retomar uma conversa…") { t.focarFolha(folha); t.historicoAberto = true }.buttonStyle(BotaoMetis(papel: .fantasma))
            if dividida {
                Button("Tirar da divisão") { t.tirarPainel(folha) }.buttonStyle(BotaoMetis(papel: .fantasma))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tema.cor("bg"))
    }
}

/// Conversa ou terminal, no cabeçalho do painel do agente (⌘⇧T).
struct AlternaVista: View {
    let conversa: Bool
    let mudar: (VistaDoAgente) -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 1) {
            lado("bubble.left.and.text.bubble.right", "Conversa\(teclas("conversa.alternar"))", conversa) { mudar(.conversa) }
            lado("terminal", "Terminal\(teclas("conversa.alternar"))", !conversa) { mudar(.terminal) }
        }
        .padding(2).background(tema.cor("bg"), in: Capsule())
    }

    private func lado(_ simbolo: String, _ ajuda: String, _ ligado: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo).font(.system(size: 11)).foregroundStyle(tema.cor(ligado ? "tx" : "fnt"))
                .frame(width: 28, height: 18).background(ligado ? tema.cor("elev") : .clear, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).help(ajuda)
    }
}

/// O véu sobre o terminal (aberto no outro app).
struct Veu<Acoes: View>: View {
    @Environment(\.tema) private var tema
    let titulo: String
    let texto: String
    @ViewBuilder var acoes: Acoes

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "macwindow.on.rectangle").font(.system(size: 26)).foregroundStyle(tema.cor("acc"))
            Text(titulo).font(.metisTitulo(17)).foregroundStyle(tema.cor("tx"))
            Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 420)
            acoes.padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tema.cor("term"))
    }
}

/// O terminal flutuante, por cima dos painéis (⌃`).
struct PainelFlutuante: View {
    let estado: EstadoApp
    let sessao: Sessao
    @Environment(\.tema) private var tema

    var body: some View {
        let t = estado.terminais!
        let h = t.hospede(sessao.id)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "macwindow").font(.system(size: 11)).foregroundStyle(tema.cor("mut"))
                Text("Flutuante").font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx"))
                Text(Formato.caminhoCurto(sessao.cwd)).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                Spacer()
                BotaoIcone(simbolo: "magnifyingglass", ajuda: "Buscar\(teclas("buscar"))") { h.buscar() }
                BotaoIcone(simbolo: "minus", ajuda: "Esconder\(teclas("flutuante"))") { t.alternarFlutuante() }
                BotaoIcone(simbolo: "xmark", ajuda: "Fechar o terminal flutuante") { t.fechar(sessao.id) }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(tema.cor("elev"))
            ZStack(alignment: .topTrailing) {
                TerminalPTY(hospede: h).padding(8)
                if let b = h.busca {
                    @Bindable var b = b
                    CaixaDeBusca(texto: $b.texto, maiusculas: $b.maiusculas, regex: $b.regex, atual: b.atual, total: b.total, andar: { b.andar($0) }, fechar: { h.fecharBusca() })
                        .id(b.pedidos).padding(10)
                }
                if case .noOutroApp = h.situacao {
                    Veu(titulo: "Aberto na MÊTIS atual", texto: "O flutuante está aberto lá agora.") {
                        Button("Trazer para cá") { t.trazer(sessao.id) }.buttonStyle(BotaoMetis(papel: .primario))
                    }
                }
            }
            .background(Tema.ns(t.aparencia.fundo).swiftUI)
        }
        .frame(width: 640, height: 380)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tema.cor(t.flutuanteFocado ? "acc" : "line2"), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 22, y: 8)
        .padding(18)
        .simultaneousGesture(TapGesture().onEnded { t.flutuanteFocado = true })
    }
}
