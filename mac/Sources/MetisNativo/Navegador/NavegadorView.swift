import AppKit
import MetisNucleo
import SwiftUI
import WebKit

/// A tela com o painel do navegador à direita, quando ele está aberto (F2). É uma view normal do
/// layout: o que abre por cima (menus, seletores, folhas) fica por cima da página, sem truque.
struct ComNavegador<Conteudo: View>: View {
    @Bindable var estado: EstadoApp
    @ViewBuilder var conteudo: Conteudo
    @Environment(\.tema) private var tema
    @State private var arrasto: Double?

    var body: some View {
        let navegador = estado.navegador
        GeometryReader { caixa in
            HStack(spacing: 0) {
                conteudo.frame(maxWidth: .infinity, maxHeight: .infinity)
                if navegador.aberto && estado.nucleo != nil {
                    let maximo = max(360, caixa.size.width - 380)
                    let largura = min(max(arrasto ?? navegador.largura, 360), maximo)
                    DivisoriaDoNavegador(cor: tema.hair)
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { gesto in arrasto = min(max(largura - gesto.translation.width, 360), maximo) }
                            .onEnded { _ in
                                if let arrasto { navegador.largura = arrasto }
                                arrasto = nil
                            })
                    NavegadorPainel(estado: estado, raiz: estado.raizDoContexto)
                        .frame(width: arrasto ?? largura)
                }
            }
        }
    }
}

/// A divisória arrastável entre a tela e o painel.
struct DivisoriaDoNavegador: View {
    let cor: Color

    var body: some View {
        Rectangle().fill(cor).frame(width: 1)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
            .onHover { dentro in if dentro { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
    }
}

/// O painel: as abas da worktree em que você está, a barra (voltar, endereço, aparelho, perfil,
/// zoom, modo de design, inspetor) e a página.
struct NavegadorPainel: View {
    @Bindable var estado: EstadoApp
    /// A worktree da tela (a do terminal aberto, ou a do projeto); vazio: todas as abas.
    let raiz: String
    @Environment(\.tema) private var tema

    var body: some View {
        let navegador = estado.navegador
        let daqui = raiz.isEmpty ? navegador.abas : navegador.abas(em: raiz)
        let lista = daqui.isEmpty ? navegador.abas : daqui
        let aba = (raiz.isEmpty ? nil : navegador.ativa(em: raiz)) ?? lista.first { $0.id == navegador.ativa[$0.raiz] } ?? lista.last
        VStack(spacing: 0) {
            FaixaDeAbas(navegador: navegador, abas: lista, ativa: aba, raiz: raiz)
            if let aba {
                BarraDoNavegador(navegador: navegador, aba: aba)
                if aba.design {
                    Text("Modo de design: passe o mouse e clique num elemento para mandar ao agente. Esc sai.")
                        .font(.metis(12)).foregroundStyle(tema.cor("acct"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(tema.cor("acc").opacity(0.14))
                }
                ZStack(alignment: .bottom) {
                    PaginaWeb(navegador: navegador, aba: aba)
                        .id(aba.id + (aba.perfil.identificador ?? ""))
                    if aba.url == "about:blank" && !aba.carregando {
                        Text("Digite um endereço acima. Com a página aberta, o Modo de design manda o elemento clicado para o agente da worktree.")
                            .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center)
                            .frame(maxWidth: 360).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .allowsHitTesting(false)
                    }
                    if let aviso = navegador.aviso {
                        Text(aviso).font(.metis(12)).foregroundStyle(tema.cor("tx"))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(tema.cor("elev"), in: Capsule())
                            .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
                            .padding(.bottom, 14)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "globe").font(.system(size: 28)).foregroundStyle(tema.cor("fnt"))
                    Text("Nenhuma aba aberta").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx"))
                    Text(navegador.dono.map { RegraDoNavegador.nativaAtende($0) } == true
                         ? "Os agentes desta MÊTIS abrem páginas aqui pelo navegador_abrir."
                         : "Os comandos navegador_* dos agentes seguem na MÊTIS atual. Para trazê-los para cá: Ajustes → Navegador.")
                        .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 340)
                    Button("Nova aba") { navegador.abrir("about:blank", raiz: raiz); navegador.focarEndereco += 1 }
                        .buttonStyle(BotaoMetis(papel: .primario))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(tema.cor("bg"))
        .sheet(isPresented: Binding(get: { navegador.escolha != nil }, set: { if !$0 { navegador.escolha = nil } })) {
            if let escolha = navegador.escolha {
                CaixaDoDesign(estado: estado, aba: escolha.aba, texto: escolha.texto)
            }
        }
        .task { await navegador.lerDono() }
    }
}

/// As abas do painel, com o chip do agente e o botão de aba nova.
struct FaixaDeAbas: View {
    let navegador: Navegador
    let abas: [AbaWeb]
    let ativa: AbaWeb?
    let raiz: String
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(abas) { aba in
                        let ligada = aba.id == ativa?.id
                        HStack(spacing: 6) {
                            if aba.carregando {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: aba.anonima ? "eyeglasses" : "globe").font(.system(size: 10)).foregroundStyle(tema.cor("fnt"))
                            }
                            Text(aba.titulo ?? (aba.url == "about:blank" ? "Aba nova" : Endereco.curto(aba.url)))
                                .font(.metis(12, ligada ? .medium : .regular)).lineLimit(1)
                                .foregroundStyle(tema.cor(ligada ? "tx" : "mut"))
                                .frame(maxWidth: 150, alignment: .leading)
                            if let quando = aba.agenteEm, Date().timeIntervalSince(quando) < 8 {
                                Circle().fill(tema.cor("acc")).frame(width: 6, height: 6).help("O agente está usando esta aba")
                            }
                            Button { navegador.fechar(aba) } label: {
                                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(tema.cor("fnt"))
                            }
                            .buttonStyle(.plain).help("Fechar a aba")
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(ligada ? tema.cor("elev") : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                        .onTapGesture { navegador.escolher(aba) }
                        .help(aba.url)
                    }
                }
            }
            Button {
                navegador.abrir("about:blank", raiz: raiz.isEmpty ? (ativa?.raiz ?? "") : raiz)
                navegador.focarEndereco += 1
            } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).foregroundStyle(tema.cor("mut")).frame(width: 26, height: 26)
            }
            .buttonStyle(.plain).help("Aba nova (⌘⌥T)")
            Button { navegador.aberto = false } label: {
                Image(systemName: "sidebar.right").font(.system(size: 12)).foregroundStyle(tema.cor("mut")).frame(width: 26, height: 26)
            }
            .buttonStyle(.plain).help("Esconder o navegador (⌘⌥B)")
        }
        .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 6)
        .background(tema.cor("side"))
    }
}

/// A barra de uma aba: voltar, avançar, recarregar, endereço, aparelho, perfil, zoom, design, inspetor.
struct BarraDoNavegador: View {
    let navegador: Navegador
    @Bindable var aba: AbaWeb
    @Environment(\.tema) private var tema
    @State private var digitado: String?
    @FocusState private var focado: Bool

    var body: some View {
        HStack(spacing: 6) {
            botao("arrow.left", "Voltar (⌘[)", ativo: aba.podeVoltar) { aba.voltar() }
            botao("arrow.right", "Avançar (⌘])", ativo: aba.podeAvancar) { aba.avancar() }
            botao(aba.carregando ? "xmark" : "arrow.clockwise", aba.carregando ? "Parar" : "Recarregar (⌘R)") {
                if aba.carregando { aba.parar() } else { aba.recarregar() }
            }
            HStack(spacing: 6) {
                Image(systemName: aba.url.hasPrefix("https://") ? "lock.fill" : "globe").font(.system(size: 10)).foregroundStyle(tema.cor("fnt"))
                if aba.anonima { Chip(texto: "anônima", ligado: false) }
                if let quando = aba.agenteEm, Date().timeIntervalSince(quando) < 8 { Chip(texto: "agente", ligado: true) }
                TextField("Endereço ou busca (⌘L)", text: Binding(
                    get: { digitado ?? (aba.url == "about:blank" ? "" : aba.url) },
                    set: { digitado = $0 }))
                    .textFieldStyle(.plain).font(.metisMono(12)).foregroundStyle(tema.cor("tx"))
                    .focused($focado)
                    .onSubmit {
                        aba.carregar(digitado ?? aba.url)
                        digitado = nil
                        focado = false
                        aba.web.window?.makeFirstResponder(aba.web)
                    }
                    .onExitCommand { digitado = nil; focado = false }
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .bottom) {
                if aba.carregando {
                    GeometryReader { g in
                        Rectangle().fill(tema.cor("acc")).frame(width: g.size.width * max(0.05, aba.progresso), height: 2)
                    }
                    .frame(height: 2)
                }
            }
            Menu {
                Section("Aparelho") {
                    ForEach(Aparelho.lista) { a in
                        Button((aba.aparelho == a.id ? "✓ " : "") + (a.id.isEmpty ? a.nome : "\(a.nome) · \(Int(a.largura))×\(Int(a.altura))")) { aba.aparelho = a.id }
                    }
                }
                Section("Zoom da página") {
                    ForEach([0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 2.0], id: \.self) { z in
                        Button((abs(aba.zoom - z) < 0.001 ? "✓ " : "") + "\(Int((z * 100).rounded()))%") { aba.zoom = z }
                    }
                }
                if !aba.anonima && navegador.perfis.count > 1 {
                    Section("Perfil (cookies e logins)") {
                        ForEach(navegador.perfis) { p in
                            Button((aba.perfil.id == p.id ? "✓ " : "") + p.nome) { aba.trocarPerfil(p) }
                        }
                    }
                }
                Divider()
                Button("Abrir no navegador do Mac") { aba.abrirFora() }
                Button("Inspetor (devtools)") { aba.abrirInspetor() }
            } label: {
                Image(systemName: aba.aparelho.isEmpty ? "ellipsis.circle" : "iphone").font(.system(size: 13))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(tema.cor("mut"))
            .help("Aparelho, zoom, perfil e inspetor")
            Button { aba.ligarDesign(!aba.design) } label: {
                Image(systemName: "cursorarrow.rays").font(.system(size: 13))
                    .foregroundStyle(tema.cor(aba.design ? "acc" : "mut"))
                    .frame(width: 26, height: 26)
                    .background(aba.design ? tema.cor("acc").opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain).help("Modo de design: clique num elemento e ele vai para o agente (Esc sai)")
        }
        .padding(.horizontal, 8).padding(.bottom, 8)
        .background(tema.cor("side"))
        .onChange(of: navegador.focarEndereco) { focado = true }
    }

    private func botao(_ simbolo: String, _ dica: String, ativo: Bool = true, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo).font(.system(size: 12, weight: .medium))
                .foregroundStyle(tema.cor(ativo ? "mut" : "fnt")).frame(width: 24, height: 24)
        }
        .buttonStyle(.plain).disabled(!ativo).help(dica)
    }
}

/// A página: o `WKWebView` da aba dentro de uma moldura que o centra quando há aparelho emulado.
struct PaginaWeb: NSViewRepresentable {
    let navegador: Navegador
    let aba: AbaWeb

    func makeNSView(context: Context) -> Moldura {
        let moldura = Moldura()
        moldura.receber(aba)
        return moldura
    }

    func updateNSView(_ moldura: Moldura, context: Context) {
        if moldura.aba !== aba { moldura.receber(aba) }
        _ = aba.aparelho  // a moldura reposiciona quando o aparelho muda
        moldura.needsLayout = true
    }

    static func dismantleNSView(_ moldura: Moldura, coordinator: ()) {
        // A página não morre com o painel: volta ao estacionamento, viva para o agente.
        if let aba = moldura.aba, let navegador = aba.navegador, navegador.aba(aba.id) != nil { navegador.estacionar(aba) }
    }
}

/// Segura a página da aba: o painel todo, ou o aparelho emulado centrado no alto (encolhido com o
/// zoom da página quando não cabe, e a página acha que a tela tem a largura do aparelho).
final class Moldura: NSView {
    private(set) weak var aba: AbaWeb?

    func receber(_ nova: AbaWeb) {
        if let velha = aba, velha !== nova, velha.web.superview === self, let navegador = velha.navegador, navegador.aba(velha.id) != nil {
            navegador.estacionar(velha)
        }
        aba = nova
        nova.aoMudarGeometria = { [weak self] in self?.needsLayout = true }
        if nova.web.superview !== self {
            nova.web.removeFromSuperview()
            addSubview(nova.web)
        }
        needsLayout = true
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        guard let aba else { return }
        if aba.web.superview !== self {
            aba.web.removeFromSuperview()
            addSubview(aba.web)
        }
        let aparelho = Aparelho.com(aba.aparelho)
        let encaixe = aparelho.encaixe(em: bounds.size)
        let tamanho = aparelho.largura > 0 ? encaixe.tamanho : bounds.size
        aba.web.frame = NSRect(x: ((bounds.width - tamanho.width) / 2).rounded(), y: 0, width: tamanho.width, height: tamanho.height)
        if aba.zoomDoAparelho != encaixe.zoom { aba.zoomDoAparelho = encaixe.zoom }
    }
}

/// A caixa do modo de design: o elemento clicado (HTML, estilo, seletor, arquivo) e o que mudar,
/// para um agente da worktree. Faz o papel da barra de entrada, que chega ao app nativo na etapa 6.
struct CaixaDoDesign: View {
    @Bindable var estado: EstadoApp
    let aba: AbaWeb
    @State var texto: String
    @State private var sessao: String?
    @State private var mandando = false
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar

    var body: some View {
        let agentes = estado.sessoesVivas.filter { $0.kind != "shell" && Worktree.raiz(de: $0.cwd) == aba.raiz }
        VStack(alignment: .leading, spacing: 12) {
            Text("Mandar o elemento ao agente").font(.metisTitulo(18)).foregroundStyle(tema.cor("tx"))
            Text("Escreva no fim o que mudar. Vai como mensagem da barra de entrada, com Enter.")
                .font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            TextEditor(text: $texto)
                .font(.metisMono(12)).scrollContentBackground(.hidden)
                .padding(8).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10))
                .frame(minHeight: 260)
            HStack {
                if agentes.isEmpty {
                    Text("Nenhum agente aberto nesta worktree.").font(.metis(12.5)).foregroundStyle(tema.cor("warn"))
                    Button("Abrir um Claude aqui") {
                        Task {
                            if let nova = try? await estado.nucleo?.criarSessao(NovaSessao(kind: "claude", cwd: aba.raiz.isEmpty ? nil : aba.raiz)) {
                                estado.sessoes[nova.id] = nova
                                sessao = nova.id
                            }
                        }
                    }
                    .buttonStyle(BotaoMetis(papel: .fantasma))
                } else {
                    Picker("Para", selection: Binding(get: { sessao ?? agentes.last?.id ?? "" }, set: { sessao = $0 })) {
                        ForEach(agentes) { s in Text(s.title).tag(s.id) }
                    }
                    .frame(maxWidth: 320)
                }
                Spacer()
                Button("Cancelar") { estado.navegador.escolha = nil; fechar() }.buttonStyle(BotaoMetis(papel: .fantasma))
                    .keyboardShortcut(.cancelAction)
                Button(mandando ? "Mandando…" : "Mandar") {
                    guard let alvo = sessao ?? agentes.last?.id else { return }
                    mandando = true
                    Task {
                        if await estado.navegador.mandar(texto, para: alvo) { fechar() }
                        mandando = false
                    }
                }
                .buttonStyle(BotaoMetis(papel: .primario))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(mandando || (sessao ?? agentes.last?.id) == nil)
            }
        }
        .padding(22)
        .frame(width: 640)
        .background(tema.cor("side"))
    }
}

/// O menu Navegador (F2): mostrar o painel, aba nova, endereço, recarregar, voltar, avançar, zoom e
/// modo de design. Os atalhos de dentro da página voltam para cá (o browser.js os repassa).
struct NavegadorMenu: Commands {
    let estado: EstadoApp

    private var aba: AbaWeb? {
        let navegador = estado.navegador
        let raiz = estado.raizDoContexto
        return navegador.aberto ? ((raiz.isEmpty ? nil : navegador.ativa(em: raiz)) ?? navegador.abas.last) : nil
    }

    var body: some Commands {
        CommandMenu("Navegador") {
            let navegador = estado.navegador
            Button(navegador.aberto ? "Esconder o navegador" : "Mostrar o navegador") { navegador.aberto.toggle() }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(estado.nucleo == nil)
            Button("Aba nova") {
                navegador.abrir("about:blank", raiz: estado.raizDoContexto)
                navegador.aberto = true
                navegador.focarEndereco += 1
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            .disabled(estado.nucleo == nil)
            Button("Ir para o endereço") { navegador.focarEndereco += 1 }
                .keyboardShortcut("l", modifiers: .command).disabled(aba == nil)
            Divider()
            Button("Recarregar a página") { aba?.recarregar() }.keyboardShortcut("r", modifiers: .command).disabled(aba == nil)
            Button("Voltar") { aba?.voltar() }.keyboardShortcut("[", modifiers: .command).disabled(aba == nil)
            Button("Avançar") { aba?.avancar() }.keyboardShortcut("]", modifiers: .command).disabled(aba == nil)
            Divider()
            Button("Aumentar o zoom da página") { if let aba { aba.zoom = min(3, aba.zoom + 0.1) } }
                .keyboardShortcut("=", modifiers: [.command, .option]).disabled(aba == nil)
            Button("Diminuir o zoom da página") { if let aba { aba.zoom = max(0.3, aba.zoom - 0.1) } }
                .keyboardShortcut("-", modifiers: [.command, .option]).disabled(aba == nil)
            Button("Zoom da página em 100%") { aba?.zoom = 1 }
                .keyboardShortcut("0", modifiers: [.command, .option]).disabled(aba == nil)
            Divider()
            Button(aba?.design == true ? "Sair do modo de design" : "Modo de design") { if let aba { aba.ligarDesign(!aba.design) } }
                .keyboardShortcut("d", modifiers: [.command, .option]).disabled(aba == nil)
            Button("Inspetor da página") { aba?.abrirInspetor() }.disabled(aba == nil)
            Divider()
            Button("Ajustes do navegador…") { estado.tela = .ajustes(.navegador) }
        }
    }
}
