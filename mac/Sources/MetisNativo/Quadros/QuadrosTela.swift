import MetisNucleo
import SwiftUI

/// Os quadros (etapa 9d): um espaço livre por projeto, com notas do Brain, conversas vivas, tarefas, links e notas suas,
/// ligados por setas. É o mesmo arquivo do Canvas do Obsidian.
struct QuadrosTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        let q = estado.quadros!
        HStack(spacing: 0) {
            ListaDeQuadros(estado: estado, q: q).frame(width: 236)
            Rectangle().fill(tema.hair).frame(width: 1)
            if q.lista?.isEmpty == true { boasVindas(q) } else { QuadroView(estado: estado, q: q) }
        }
        .task {
            // O Obsidian também grava os quadros: confere enquanto a tela está aberta.
            while !Task.isCancelled { await q.ler(); q.atender(estado.pedido); try? await Task.sleep(for: .seconds(5)) }
        }
        .task(id: estado.mudancas[.brain]) {
            guard let nucleo = estado.nucleo else { return }
            await estado.inicio.lerQuadro(nucleo)
            await estado.kanban.ler()
        }
        .onDisappear { Task { await q.gravarAgora() } }
        .sheet(isPresented: Binding(get: { q.criando }, set: { q.criando = $0 })) { NovoQuadro(estado: estado, q: q) }
    }

    private func boasVindas(_ q: QuadrosEstado) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "square.on.square.dashed").font(.system(size: 34, weight: .light)).foregroundStyle(tema.cor("fnt"))
            Text("Um quadro para pensar o projeto").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
            Text("Junte notas do Brain, conversas vivas, tarefas e links num espaço livre, ligados por setas. Solte uma nota em cima de uma conversa e o agente a recebe como contexto. O quadro mora na pasta do projeto e abre no Obsidian também.")
                .font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(4)
            Button("Criar o primeiro quadro") { q.criando = true }.buttonStyle(BotaoMetis(papel: .primario)).padding(.top, 4)
        }
        .frame(maxWidth: 440, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ListaDeQuadros: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    @Environment(\.tema) private var tema
    @State private var abertos: Set<CartaoDoQuadro.Tipo> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Quadros").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                Spacer()
                BotaoDeSimbolo(simbolo: "plus", ajuda: "Novo quadro", tamanho: 28) { q.criando = true }
            }
            .padding(.horizontal, 16).padding(.top, 40).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let e = q.erro, q.info == nil { Text(e).font(.metis(12.5)).foregroundStyle(tema.cor("err")).padding(.horizontal, 8) }
                    ForEach(grupos, id: \.0) { projeto, quadros in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(projeto).font(.metis(12, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.bottom, 2)
                            ForEach(quadros) { item($0) }
                        }
                    }
                    if q.info != nil, !q.quadro.cartoes.isEmpty { nesteQuadro }
                }
                .padding(.horizontal, 8).padding(.bottom, 20)
            }
        }
    }

    private var grupos: [(String, [ResumoDoQuadro])] {
        var ordem: [String] = [], por: [String: [ResumoDoQuadro]] = [:]
        for b in q.lista ?? [] { let p = b.projeto ?? "Sem projeto"; if por[p] == nil { ordem.append(p) }; por[p, default: []].append(b) }
        return ordem.map { ($0, por[$0]!) }
    }

    private func item(_ b: ResumoDoQuadro) -> some View {
        let ligado = b.path == q.aberto
        return ComMouse { sobre in
            Button { Task { await q.abrir(b.path) } } label: {
                HStack(spacing: 8) {
                    Text(b.nome).font(.metis(13, ligado ? .medium : .regular)).foregroundStyle(tema.cor(ligado ? "tx" : "mut")).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(ligado && q.info != nil ? q.quadro.cartoes.count : b.itens)").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                }
                .padding(.horizontal, 10).frame(height: 30).background(ligado ? tema.cor(tema.claro ? "bg" : "elev") : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(b.path).accessibilityAddTraits(ligado ? .isSelected : [])
        }
    }

    /// O que há no quadro aberto, por tipo: clicar leva até o cartão.
    private var nesteQuadro: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Neste quadro").font(.metis(12, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.bottom, 2)
            ForEach(CartaoDoQuadro.Tipo.allCases, id: \.self) { t in
                let dele = q.quadro.cartoes.filter { $0.tipo == t }, aberto = abertos.contains(t)
                if !dele.isEmpty {
                    Button { abertos.formSymmetricDifference([t]) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(tema.cor("fnt")).rotationEffect(.degrees(aberto ? 90 : 0)).frame(width: 10)
                            Text(t.rotulo).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                            Spacer(minLength: 0)
                            Text("\(dele.count)").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                        }
                        .padding(.horizontal, 10).frame(height: 27).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if aberto {
                        ForEach(dele) { c in
                            ComMouse { sobre in
                                Button { q.ir(a: c.id) } label: {
                                    Text(q.info?.notas[c.arquivo].flatMap { $0 }?.title ?? c.resumo).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.leading, 28).padding(.trailing, 10).frame(height: 26).background(q.escolhido == c.id ? tema.cor("acc").opacity(0.16) : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct NovoQuadro: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    @Environment(\.dismiss) private var fechar
    @Environment(\.tema) private var tema
    @State private var projeto = ""
    @State private var nome = ""
    @State private var ocupado = false
    @State private var erro: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Novo quadro").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
            Rotulado(rotulo: "Nome") { LinhaDeTexto(dica: "Ex.: go-live, arquitetura, ideias", texto: $nome, aoEnviar: criar) }
            Rotulado(rotulo: "Projeto", texto: "O arquivo fica na pasta dele, no Brain.") {
                Picker("Projeto", selection: $projeto) { ForEach(estado.inicio.projetos.map(\.name).sorted(), id: \.self) { Text($0).tag($0) } }.labelsHidden()
            }
            if let erro { CaixaDeErro(texto: erro) }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(ocupado ? "Criando…" : "Criar", action: criar).buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado || projeto.isEmpty || nome.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(26).frame(width: 420).background(tema.cor("side"))
        .onAppear { projeto = q.info?.projeto ?? estado.inicio.projetos.map(\.name).sorted().first ?? "" }
    }

    private func criar() {
        let n = nome.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !projeto.isEmpty, !ocupado else { return }
        ocupado = true
        Task {
            defer { ocupado = false }
            do { try await q.criar(projeto, n); fechar() } catch { erro = error.localizedDescription }
        }
    }
}

// MARK: - O quadro

private struct QuadroView: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    @Environment(\.tema) private var tema
    @State private var arrasto: (id: String, lugares: [String: Retangulo], de: Retangulo)?
    @State private var andando: Camera?
    @FocusState private var focado: Bool

    var body: some View {
        VStack(spacing: 0) {
            alto
            Rectangle().fill(tema.hair).frame(height: 1)
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    PontosDeFundo(camera: q.camera)
                    SensorDeTela(gesto: gestoNoFundo, andar: { q.camera.andar($0) }, aproximar: { q.aproximar($0, em: $1) }, sobreCartoes: true)
                    if q.info != nil {
                        mundo.allowsHitTesting(true)
                        barraDoEscolhido(g.size)
                    } else if let e = q.erro {
                        VStack(spacing: 10) { Text(e).font(.metis(13.5)).foregroundStyle(tema.cor("mut")); Button("Tentar de novo") { Task { await q.ler() } }.buttonStyle(BotaoMetis(papel: .normal)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    if q.info != nil, q.quadro.cartoes.isEmpty {
                        VStack(spacing: 8) {
                            Text("Quadro vazio").font(.metisTitulo(18)).foregroundStyle(tema.cor("tx"))
                            Text("Dois cliques escrevem uma nota aqui. Em Adicionar estão as notas do Brain, as conversas e as tarefas.").font(.metis(13)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 340)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
                    }
                }
                .coordinateSpace(.named("quadro"))
                .onChange(of: g.size, initial: true) { velho, novo in q.tela = novo; if velho == .zero || velho == novo, q.info != nil, q.camera == Camera() { q.enquadrar() } }
            }
            .clipped()
            .dropDestination(for: String.self) { textos, p in
                let m = q.camera.noMundo(p)
                textos.first.map { q.porTexto($0, em: PontoDaCena(m.x, m.y)) }
                return !textos.isEmpty
            }
            .overlay(alignment: .bottomTrailing) { zoom.padding(14) }
            .focusable().focusEffectDisabled().focused($focado)
            .onDeleteCommand { if q.editando == nil { q.tirarEscolhido() } }
            .onExitCommand { (q.escolhido, q.editando) = (nil, nil) }
            .onAppear { focado = true }
        }
        .background(tema.cor("bg"))
    }

    // MARK: O alto

    private var alto: some View {
        HStack(spacing: 10) {
            if let i = q.info {
                Text(i.nome).font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                gravacao
            }
            Spacer(minLength: 0)
            if q.info != nil {
                BotaoDeSimbolo(simbolo: "arrow.uturn.backward", ajuda: "Desfazer (⌘Z)", tamanho: 27) { if !desfazerNoTexto() { q.desfazer() } }.disabled(!q.podeDesfazer).keyboardShortcut("z", modifiers: .command)
                BotaoDeSimbolo(simbolo: "arrow.uturn.forward", ajuda: "Refazer (⇧⌘Z)", tamanho: 27) { if !desfazerNoTexto(refazer: true) { q.refazer() } }.disabled(!q.podeRefazer).keyboardShortcut("z", modifiers: [.command, .shift])
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais", tamanho: 27) {
                    Button("Abrir no Obsidian") { if let p = q.aberto { estado.pedir { try await $0.abrirNoObsidian(p) } } }
                    Button("Enquadrar tudo") { withAnimation(.smooth(duration: 0.35)) { q.enquadrar() } }
                }
                Button { q.adicionando.toggle() } label: { Label("Adicionar", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario))
                    .popover(isPresented: Binding(get: { q.adicionando }, set: { q.adicionando = $0 }), arrowEdge: .bottom) { AdicionarAoQuadro(estado: estado, q: q).environment(\.tema, tema) }
            }
        }
        .padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 9)
    }

    @ViewBuilder
    private var gravacao: some View {
        if case .erro(let e) = q.gravacao {
            Text("Não salvou").font(.metis(12)).foregroundStyle(tema.cor("err")).help(e)
            BotaoDeTexto(texto: "Tentar de novo") { q.tentarDeNovo() }
        } else if q.gravacao != .salvo { Text("Salvando…").font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
    }

    private var zoom: some View {
        HStack(spacing: 2) {
            BotaoDeSimbolo(simbolo: "minus", ajuda: "Afastar", tamanho: 26) { q.aproximar(1 / 1.2) }
            Text("\(Int((q.camera.escala * 100).rounded()))%").font(.metis(12)).monospacedDigit().foregroundStyle(tema.cor("mut")).frame(width: 42)
            BotaoDeSimbolo(simbolo: "plus", ajuda: "Aproximar", tamanho: 26) { q.aproximar(1.2) }
            BotaoDeSimbolo(simbolo: "arrow.up.left.and.arrow.down.right", ajuda: "Enquadrar tudo", tamanho: 26) { withAnimation(.smooth(duration: 0.35)) { q.enquadrar() } }
        }
        .padding(4).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 11))
    }

    // MARK: O mundo

    private var mundo: some View {
        let k = q.camera.escala, cartoes = q.quadro.cartoes
        return ZStack(alignment: .topLeading) {
            ForEach(cartoes.filter { $0.tipo == .grupo }) { cartao($0, k) }
            LigacoesDoQuadro(q: q).allowsHitTesting(false)
            ForEach(cartoes.filter { $0.tipo != .grupo }) { cartao($0, k) }
        }
    }

    /// Só o que está à vista tem conteúdo: um cartão de conversa fora da tela não pergunta nada ao núcleo.
    private func aVista(_ r: Retangulo) -> Bool {
        let p = q.camera.naTela(r.x, r.y), k = q.camera.escala
        return CGRect(x: p.x, y: p.y, width: r.largura * k, height: r.altura * k).intersects(CGRect(origin: .zero, size: q.tela).insetBy(dx: -60, dy: -60))
    }

    @ViewBuilder
    private func cartao(_ c: CartaoDoQuadro, _ k: Double) -> some View {
        let r = c.lugar, p = q.camera.naTela(r.x, r.y), ligado = q.escolhido == c.id
        if aVista(r) {
            CartaoView(estado: estado, q: q, cartao: c, escolhido: ligado, alvo: q.alvoDaNota == c.id || q.ligando?.alvo == c.id)
                .frame(width: r.largura, height: r.altura)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: r.largura * k, height: r.altura * k, alignment: .topLeading)
                .overlay { if ligado, q.editando != c.id { alcas(c, k) } }
                .offset(x: p.x, y: p.y)
                .opacity(q.alvoDaNota != nil && arrasto?.id == c.id ? 0.55 : 1)
                .gesture(mover(c), including: q.editando == c.id ? .subviews : .all)
        }
    }

    private func mover(_ c: CartaoDoQuadro) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("quadro"))
            .onChanged { g in
                if arrasto?.id != c.id {
                    let junto = q.quadro.juntoCom(c.id)
                    arrasto = (c.id, Dictionary(uniqueKeysWithValues: junto.compactMap { id in q.quadro.cartao(id).map { (id, $0.lugar) } }), c.lugar)
                    q.marcar()
                    (q.escolhido, q.editando) = (c.id, nil)
                }
                guard let a = arrasto else { return }
                let dx = g.translation.width / q.camera.escala, dy = g.translation.height / q.camera.escala
                q.mudar(continua: true) { quadro in for (id, r) in a.lugares { quadro.mudar(id) { $0.lugar = Retangulo(x: r.x + dx, y: r.y + dy, largura: r.largura, altura: r.altura) } } }
                if c.tipo == .nota {
                    let m = q.camera.noMundo(g.location), alvo = q.cartao(em: PontoDaCena(m.x, m.y), menos: c.id)
                    q.alvoDaNota = alvo?.tipo == .sessao ? alvo?.id : nil
                }
            }
            .onEnded { _ in
                if let alvo = q.alvoDaNota, let a = arrasto {
                    // A nota volta para onde estava e fica ligada à conversa.
                    q.mudar(continua: true) { $0.mudar(c.id) { $0.lugar = a.de } }
                    q.darContexto(nota: c.id, sessao: alvo)
                }
                (arrasto, q.alvoDaNota) = (nil, nil)
            }
    }

    /// Os quatro pontos de onde sai uma ligação e o canto de redimensionar.
    private func alcas(_ c: CartaoDoQuadro, _ k: Double) -> some View {
        GeometryReader { g in
            RoundedRectangle(cornerRadius: 13 * k).stroke(tema.cor("acc"), lineWidth: 1.5).allowsHitTesting(false)
            ForEach(LadoDoCartao.allCases, id: \.self) { lado in
                let a = Quadro.ancora(Retangulo(x: 0, y: 0, largura: g.size.width, altura: g.size.height), lado)
                Circle().fill(tema.cor("acc")).frame(width: 10, height: 10).overlay { Circle().stroke(tema.cor("bg"), lineWidth: 2) }.padding(7).contentShape(Circle()).position(x: a.x, y: a.y)
                    .help("Arraste até outro cartão para ligar")
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("quadro"))
                        .onChanged { d in let m = q.camera.noMundo(d.location), p = PontoDaCena(m.x, m.y); q.ligando = (c.id, lado, p, q.cartao(em: p, menos: c.id)?.id) }
                        .onEnded { d in
                            let m = q.camera.noMundo(d.location), p = PontoDaCena(m.x, m.y)
                            if let alvo = q.cartao(em: p, menos: c.id) { q.ligar(c.id, lado, alvo.id, Quadro.ladoPerto(alvo.lugar, p)) }
                            q.ligando = nil
                        })
            }
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 8, weight: .bold)).foregroundStyle(tema.cor("onacc")).frame(width: 16, height: 16).background(tema.cor("acc"), in: RoundedRectangle(cornerRadius: 4)).padding(4).contentShape(Rectangle())
                .position(x: g.size.width - 2, y: g.size.height - 2)
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("quadro"))
                    .onChanged { d in
                        if arrasto?.id != c.id { arrasto = (c.id, [:], c.lugar); q.marcar() }
                        guard let de = arrasto?.de else { return }
                        q.mudar(continua: true) { $0.mudar(c.id) { $0.lugar = Retangulo(x: de.x, y: de.y, largura: max(140, de.largura + d.translation.width / k), altura: max(70, de.altura + d.translation.height / k)) } }
                    }
                    .onEnded { _ in arrasto = nil })
        }
    }

    // MARK: O fundo

    private func gestoNoFundo(_ g: SensorDeTela.Gesto) {
        focado = true
        switch g.fase {
        case .comecou: andando = q.camera
        case .andou: if g.arrastou, let de = andando { q.camera = Camera(escala: de.escala, x: de.x + g.andado.width, y: de.y + g.andado.height) }
        case .acabou:
            guard !g.arrastou else { return }
            let m = q.camera.noMundo(g.ponto), p = PontoDaCena(m.x, m.y)
            q.editando = nil
            if let l = ligacao(em: p) { q.escolhido = l } else if g.cliques == 2 { q.porSolta(em: p) } else { q.escolhido = nil }
        }
    }

    private func ligacao(em p: PontoDaCena) -> String? {
        let por = Dictionary(q.quadro.cartoes.map { ($0.id, $0.lugar) }) { a, _ in a }
        return q.quadro.ligacoes.compactMap { l in por[l.de].flatMap { a in por[l.para].map { (l.id, CurvaDaLigacao(l, a, $0).distancia(p)) } } }.filter { $0.1 < 10 / q.camera.escala }.min { $0.1 < $1.1 }?.0
    }

    // MARK: O escolhido

    @ViewBuilder
    private func barraDoEscolhido(_ tela: CGSize) -> some View {
        if let id = q.escolhido, arrasto == nil, q.ligando == nil {
            if let c = q.quadro.cartao(id), q.editando != id {
                let p = q.camera.naTela(c.lugar.x, c.lugar.y)
                HStack(spacing: 7) {
                    cor(nil, c)
                    ForEach(CoresDoQuadro.todas, id: \.self) { cor($0, c) }
                    if c.tipo == .solta || c.tipo == .grupo { Rectangle().fill(tema.hair).frame(width: 1, height: 16); BotaoDeTexto(texto: c.tipo == .grupo ? "Renomear" : "Escrever", cor: "tx") { q.editando = id } }
                    Rectangle().fill(tema.hair).frame(width: 1, height: 16)
                    BotaoDeSimbolo(simbolo: "trash", ajuda: "Tirar do quadro (Delete)", tamanho: 22) { q.tirarEscolhido() }
                }
                .padding(.horizontal, 10).frame(height: 34).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 10)).shadow(color: .black.opacity(0.2), radius: 9, y: 3)
                .fixedSize().offset(x: min(max(8, p.x), max(8, tela.width - 330)), y: p.y > 54 ? p.y - 46 : min(tela.height - 44, p.y + c.lugar.altura * q.camera.escala + 12))
            } else if let l = q.quadro.ligacoes.first(where: { $0.id == id }), let a = q.quadro.cartao(l.de), let b = q.quadro.cartao(l.para) {
                let m = CurvaDaLigacao(l, a.lugar, b.lugar).meio, p = q.camera.naTela(m.x, m.y)
                HStack(spacing: 6) {
                    TextField("Rótulo", text: Binding(get: { l.rotulo ?? "" }, set: { novo in q.mudar { $0.mudar(ligacao: id) { $0.rotulo = novo } } })).textFieldStyle(.plain).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).frame(width: 130).onSubmit { q.escolhido = nil }
                    BotaoDeSimbolo(simbolo: "trash", ajuda: "Tirar a ligação (Delete)", tamanho: 22) { q.tirarEscolhido() }
                }
                .padding(.leading, 11).padding(.trailing, 6).frame(height: 34).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 10)).shadow(color: .black.opacity(0.2), radius: 9, y: 3)
                .fixedSize().position(x: p.x, y: p.y)
            }
        }
    }

    private func cor(_ c: String?, _ cartao: CartaoDoQuadro) -> some View {
        let ligada = cartao.cor == c
        return Button { q.mudar { $0.mudar(cartao.id) { $0.cor = c } } } label: {
            Circle().fill(c.map { CoresDoQuadro.cor($0, tema) } ?? tema.cor("line2")).frame(width: 14, height: 14).overlay { if ligada { Circle().stroke(tema.cor("tx"), lineWidth: 1.5).padding(-3) } }
        }
        .buttonStyle(.plain).help(c == nil ? "Sem cor" : "Cor").accessibilityLabel(c == nil ? "Sem cor" : "Cor \(c!)").accessibilityAddTraits(ligada ? .isSelected : [])
    }
}

/// As seis cores do Obsidian nas cores do tema.
@MainActor
enum CoresDoQuadro {
    static let todas = ["1", "2", "3", "4", "5", "6"]
    static func cor(_ c: String, _ tema: Tema) -> Color {
        switch c {
        case "1": tema.cor("err")
        case "2": Tema.ns(tema.claro ? "#b3541e" : "#ffb86c").swiftUI
        case "3": GrafoView.cor("carreira", claro: tema.claro)
        case "4": tema.cor("ok")
        case "5": tema.cor("run")
        case "6": tema.cor("wait")
        default: Tema.rgb(c) == nil ? tema.cor("line2") : Tema.ns(c).swiftUI
        }
    }
}

struct PontosDeFundo: View {
    let camera: Camera
    @Environment(\.tema) private var tema

    var body: some View {
        Canvas { c, tela in
            let passo = 24 * camera.escala * (camera.escala < 0.45 ? 2 : 1)
            var p = Path(), x = camera.x.truncatingRemainder(dividingBy: passo)
            while x < tela.width { var y = camera.y.truncatingRemainder(dividingBy: passo); while y < tela.height { p.addRect(CGRect(x: x, y: y, width: 1.5, height: 1.5)); y += passo }; x += passo }
            c.fill(p, with: .color(tema.cor("line2").opacity(0.55)))
        }
        .allowsHitTesting(false)
    }
}

private struct LigacoesDoQuadro: View {
    let q: QuadrosEstado
    @Environment(\.tema) private var tema

    var body: some View {
        let por = Dictionary(q.quadro.cartoes.map { ($0.id, $0.lugar) }) { a, _ in a }, contextos = q.quadro.contextos, cam = q.camera
        Canvas { tela, _ in
            let c = tela // desenhar não muda o contexto, e as funções de baixo o usam
            let na = { (p: PontoDaCena) in cam.naTela(p.x, p.y) }
            let traco = { (v: CurvaDaLigacao) in Path { $0.move(to: na(v.a)); $0.addCurve(to: na(v.b), control1: na(v.c1), control2: na(v.c2)) } }
            let seta = { (ponta: CGPoint, de: CGPoint, cor: Color) in
                let a = atan2(ponta.y - de.y, ponta.x - de.x), t = max(6, 11 * cam.escala)
                c.fill(Path { $0.move(to: ponta); for s in [2.65, -2.65] { $0.addLine(to: CGPoint(x: ponta.x + cos(a + s) * t, y: ponta.y + sin(a + s) * t)) }; $0.closeSubpath() }, with: .color(cor))
            }
            let grossura = max(1, 2 * cam.escala)
            for l in q.quadro.ligacoes {
                guard let a = por[l.de], let b = por[l.para] else { continue }
                let v = CurvaDaLigacao(l, a, b), ligada = q.escolhido == l.id
                let cor = ligada ? tema.cor("acct") : l.cor.map { CoresDoQuadro.cor($0, tema) } ?? (contextos.contains(l.id) ? tema.cor("acc") : tema.cor("fnt"))
                c.stroke(traco(v), with: .color(cor), lineWidth: ligada ? grossura + 1 : grossura)
                if l.setaNoFim { seta(na(v.b), na(v.ponto(0.94)), cor) }
                if l.setaNoComeco { seta(na(v.a), na(v.ponto(0.06)), cor) }
                if let r = l.rotulo, !ligada, cam.escala > 0.25 {
                    let t = c.resolve(Text(r).font(.metis(13 * min(1.1, cam.escala))).foregroundStyle(tema.cor(contextos.contains(l.id) ? "acct" : "mut"))), s = t.measure(in: CGSize(width: 260, height: 40)), m = na(v.meio)
                    let f = min(1, cam.escala)
                    c.fill(Path(roundedRect: CGRect(x: m.x - s.width / 2 - 6 * f, y: m.y - s.height / 2 - 3 * f, width: s.width + 12 * f, height: s.height + 6 * f), cornerRadius: 6 * f), with: .color(tema.cor("bg")))
                    c.draw(t, at: m)
                }
            }
            if let l = q.ligando, let de = por[l.de] {
                let v = CurvaDaLigacao(Quadro.ancora(de, l.lado), l.lado, l.ate, nil)
                c.stroke(traco(v), with: .color(tema.cor("acc")), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                seta(na(v.b), na(v.ponto(0.94)), tema.cor("acc"))
            }
        }
    }
}

// MARK: - Adicionar

private struct AdicionarAoQuadro: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var notas: [AchadoDoBrain] = []
    @FocusState private var focado: Bool

    var body: some View {
        let alvo = Kanban.dobrar(busca).trimmingCharacters(in: .whitespaces)
        let presentes = Set(q.quadro.cartoes.compactMap { $0.sessao?.id } + q.quadro.cartoes.compactMap { $0.tarefa?.id } + q.quadro.cartoes.map(\.arquivo))
        let sessoes = estado.sessoes.values.filter { $0.viva && !presentes.contains($0.id) && (alvo.isEmpty || Kanban.dobrar($0.title).contains(alvo)) }.sorted { ($0.created_at ?? 0) > ($1.created_at ?? 0) }
        let tarefas = estado.kanban.tarefas.filter { $0.projeto == q.info?.projeto && $0.state != .concluida && !presentes.contains($0.id) && (alvo.isEmpty || Kanban.dobrar($0.text).contains(alvo)) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                TextField("Nota, conversa, tarefa, ou cole um link", text: $busca).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).focused($focado)
                    .onSubmit { if EnderecoDoCartao.parece(busca) { q.porTexto(busca) } else if let n = notas.first(where: { !presentes.contains($0.path) }) { q.porNota(n) } }
            }
            .padding(.horizontal, 10).frame(height: 32).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 6) {
                Button("Nota sua") { q.porSolta() }.buttonStyle(BotaoMetis(papel: .normal))
                Button("Grupo") { q.editando = q.por("group", .grupo, nome: "Grupo") }.buttonStyle(BotaoMetis(papel: .normal))
                Menu("Conversa nova") {
                    Button("Claude") { q.novaConversa("claude"); q.adicionando = false }
                    Button("Codex") { q.novaConversa("codex"); q.adicionando = false }
                    if !estado.agentes.isEmpty { Divider(); ForEach(estado.agentes.filter { !$0.outraCLI }) { a in Button(a.name) { q.novaConversa(agente: a); q.adicionando = false } } }
                }
                .menuStyle(.button).buttonStyle(BotaoMetis(papel: .normal)).fixedSize()
            }
            if EnderecoDoCartao.parece(busca) { linha("globe", "Link para \(EnderecoDoCartao(Endereco.normalizar(busca)).rotulo)", "Enter adiciona") { q.porTexto(busca) } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if !sessoes.isEmpty { titulo("Conversas abertas"); ForEach(sessoes.prefix(6)) { s in linha(s.kind == "shell" ? "terminal" : "bubble.left", s.title, Formato.caminhoCurto(s.cwd)) { q.porSessao(s) } } }
                    if !tarefas.isEmpty { titulo("Tarefas do projeto"); ForEach(tarefas.prefix(8), id: \.chave) { t in linha("checklist", Texto.semRotulos(t.text), t.state.rotulo) { q.porTarefa(t) } } }
                    let novas = notas.filter { !presentes.contains($0.path) }
                    if !novas.isEmpty { titulo(alvo.isEmpty ? "Notas recentes" : "Notas do Brain"); ForEach(novas.prefix(20)) { n in linha(n.simbolo, n.title, n.projeto) { q.porNota(n) } } }
                }
            }
            .frame(height: 320)
        }
        .padding(14).frame(width: 370).background(tema.cor("side"))
        .task(id: busca) {
            if !busca.isEmpty { try? await Task.sleep(for: .milliseconds(160)) }
            guard !Task.isCancelled, let nucleo = estado.nucleo else { return }
            // Sem palavra, as do projeto do quadro primeiro.
            if let r = try? await nucleo.buscarNoBrain(busca, tipos: busca.isEmpty ? ["decisao", "aprendizado", "entrega", "incidente"] : [], projeto: busca.isEmpty ? q.info?.projeto ?? "" : "", limite: 24), !Task.isCancelled { notas = r }
        }
        .onAppear { focado = true }
    }

    private func titulo(_ t: String) -> some View { Text(t).font(.metis(12, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 4) }

    private func linha(_ simbolo: String, _ nome: String, _ lado: String, _ acao: @escaping () -> Void) -> some View {
        ComMouse { sobre in
            Button(action: acao) {
                HStack(spacing: 9) {
                    Image(systemName: simbolo).font(.system(size: 12)).foregroundStyle(tema.cor("mut")).frame(width: 18)
                    Text(nome).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(lado).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).frame(maxWidth: 110, alignment: .trailing)
                }
                .padding(.horizontal, 8).frame(height: 30).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
