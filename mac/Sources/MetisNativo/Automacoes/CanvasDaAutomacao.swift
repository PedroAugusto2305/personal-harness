import MetisNucleo
import SwiftUI

/// O desenho: blocos ligados por curvas, com "+" nas saídas livres. Arrastar o fundo ou dois dedos andam, a pinça
/// aproxima, puxar da saída de um bloco liga em outro, dois cliques abrem o passo.
struct CanvasDaAutomacao: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    let desenho: DesenhoDaAutomacao
    @Environment(\.tema) private var tema
    @State private var andando: Camera?
    @State private var arrasto: (id: String, de: CGPoint)?
    @State private var sobreLigacao: String?
    @FocusState private var focado: Bool

    var body: some View {
        let blocos = desenho.blocos, acesos = a.acesos, k = a.camera.escala
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                PontosDeFundo(camera: a.camera)
                SensorDeTela(passou: { sobreLigacao = $0.flatMap { ligacao(em: $0, blocos) } }, gesto: gestoNoFundo, andar: { a.camera.andar($0) }, aproximar: { a.aproximar($0, em: $1) }, sobreCartoes: true)
                ForEach(desenho.notas) { nota($0, k) }
                Fios(a: a, desenho: desenho, blocos: blocos, acesos: acesos, sobre: sobreLigacao).allowsHitTesting(false)
                ForEach(blocos) { bloco($0, acesos[$0.id], k) }
                if a.mexe {
                    ForEach(desenho.pontas, id: \.id) { mais($0.bloco, $0.ramo, k) }
                    ForEach(desenho.ligacoes.filter { $0.id == sobreLigacao || $0.id == a.escolhido }) { ferramentas(da: $0, blocos) }
                }
            }
            .coordinateSpace(.named("automacao"))
            .onChange(of: g.size, initial: true) { velho, novo in a.tela = novo; if velho == novo || abs(velho.width - novo.width) > 200 && a.painel == nil { a.enquadrar() } }
        }
        .clipped()
        .focusable().focusEffectDisabled().focused($focado)
        .onDeleteCommand { if a.mexe, a.editandoNota == nil, let e = a.escolhido { a.tirar(e) } }
        .onExitCommand { sair() }
        .onAppear { focado = true }
    }

    /// Esc fecha o que estiver por cima, um de cada vez.
    private func sair() {
        if a.editandoNota != nil { a.editandoNota = nil } else if a.painel != nil { a.painel = nil } else if a.gaveta != nil { a.gaveta = nil } else if a.detalhes { a.detalhes = false } else { a.escolhido = nil }
    }

    // MARK: Blocos

    /// Quanto a letra cresce no desenho afastado, para continuar legível na tela.
    static func letras(_ k: Double) -> Double { max(1, min(1.7, 0.8 / k)) }
    private func cor(_ b: BlocoDaAutomacao) -> Color { CorDoPasso.de(b.tipo, b.passo, tema) }

    private func bloco(_ b: BlocoDaAutomacao, _ rodou: PassoExecutado?, _ k: Double) -> some View {
        let p = a.camera.naTela(b.x, b.y), ligado = a.escolhido == b.id
        return BlocoView(estado: estado, a: a, bloco: b, rodou: rodou, escolhido: ligado, alvo: a.ligando?.alvo == b.id, cor: cor(b), letras: Self.letras(k), perto: k >= 0.6)
            .frame(width: b.largura, height: BlocoDaAutomacao.lado)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: b.largura * k, height: BlocoDaAutomacao.lado * k, alignment: .topLeading)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) { if a.mexe { saidas(b, k) } }
            .contextMenu { if a.mexe { menu(b) } }
            .offset(x: p.x, y: p.y)
            .gesture(mover(b.id, b.x, b.y))
            .simultaneousGesture(TapGesture(count: 2).onEnded { a.abrirPasso(b.id) })
            .simultaneousGesture(TapGesture().onEnded { focado = true; a.escolhido = b.id; if a.painel != nil { a.abrirPasso(b.id) } })
            .accessibilityElement(children: .combine).accessibilityLabel("\(b.tipo.rotulo): \(b.titulo)").accessibilityAction { a.abrirPasso(b.id) }
    }

    @ViewBuilder
    private func menu(_ b: BlocoDaAutomacao) -> some View {
        Button("Abrir") { a.abrirPasso(b.id) }
        if let p = b.passo {
            Button("Testar só este passo") { a.testar(passo: b.id) }
            Button(p.desligado ? "Ligar o passo" : "Desligar o passo") { a.alternarLigado(b.id) }
            Divider()
            Button("Tirar o passo", role: .destructive) { a.tirar(b.id) }
        } else { Button("Trocar o gatilho…") { a.abrirGaveta(.gatilho) } }
    }

    private func mover(_ id: String, _ x: Double, _ y: Double) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("automacao"))
            .onChanged { g in
                guard a.mexe else { a.camera = andar(g); return }
                if arrasto?.id != id { arrasto = (id, CGPoint(x: x, y: y)); a.escolhido = id }
                guard let de = arrasto?.de else { return }
                a.mudar("mover.\(id)") { $0.mover(id, de.x + g.translation.width / a.camera.escala, de.y + g.translation.height / a.camera.escala) }
            }
            .onEnded { _ in (arrasto, andando) = (nil, nil) }
    }
    /// Em Execuções, arrastar um bloco anda pela tela.
    private func andar(_ g: DragGesture.Value) -> Camera {
        let de = andando ?? a.camera
        if andando == nil { andando = de }
        return Camera(escala: de.escala, x: de.x + g.translation.width, y: de.y + g.translation.height)
    }

    /// Os pontos de onde se puxa uma ligação.
    private func saidas(_ b: BlocoDaAutomacao, _ k: Double) -> some View {
        ForEach(b.ramos, id: \.self) { r in
            let s = b.saida(r)
            Circle().fill(.clear).frame(width: 22, height: 22).contentShape(Circle())
                .position(x: (s.x - b.x) * k, y: (s.y - b.y) * k)
                .help("Puxe até outro passo para ligar")
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("automacao"))
                    .onChanged { g in let m = a.camera.noMundo(g.location), p = PontoDaCena(m.x, m.y); a.ligando = (b.id, r, p, a.bloco(em: p, menos: b.id)?.id) }
                    .onEnded { g in
                        let m = a.camera.noMundo(g.location)
                        if let alvo = a.bloco(em: PontoDaCena(m.x, m.y), menos: b.id) { a.ligar(b.id, alvo.id, r) }
                        a.ligando = nil
                    })
        }
    }

    private func mais(_ b: BlocoDaAutomacao, _ r: Ramo?, _ k: Double) -> some View {
        let s = b.saida(r), p = a.camera.naTela(s.x + 46, s.y)
        return Button { a.abrirGaveta(.depois(b.id, r)) } label: {
            Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(tema.cor("mut")).frame(width: 24, height: 24).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).stroke(tema.cor("line2"), lineWidth: 1) }
        }
        .buttonStyle(.plain).scaleEffect(max(0.6, min(1.1, k))).position(x: p.x, y: p.y)
        .help(r.map { "Próximo passo no ramo \($0.rawValue)" } ?? "Próximo passo")
    }

    // MARK: Ligações

    private func ferramentas(da l: LigacaoDaAutomacao, _ blocos: [BlocoDaAutomacao]) -> some View {
        let m = Fios.curva(l, blocos)?.meio ?? PontoDaCena(0, 0), p = a.camera.naTela(m.x, m.y)
        return HStack(spacing: 2) {
            BotaoDeSimbolo(simbolo: "plus", ajuda: "Pôr um passo aqui no meio", tamanho: 24) { a.abrirGaveta(.entre(l)) }
            BotaoDeSimbolo(simbolo: "trash", ajuda: "Tirar a ligação", tamanho: 24) { a.tirar(l.id) }
        }
        .padding(2).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 9)).shadow(color: .black.opacity(0.2), radius: 6, y: 2).fixedSize().position(x: p.x, y: p.y)
    }

    private func ligacao(em p: CGPoint, _ blocos: [BlocoDaAutomacao]) -> String? {
        let m = a.camera.noMundo(p), q = PontoDaCena(m.x, m.y), k = a.camera.escala
        // Com as ferramentas à mostra, a folga cobre os botões.
        if let s = sobreLigacao, let l = desenho.ligacoes.first(where: { $0.id == s }), let c = Fios.curva(l, blocos)?.meio, hypot(c.x - q.x, c.y - q.y) * k < 36 { return s }
        guard !blocos.contains(where: { $0.lugar.tem(q) }) else { return nil }
        return desenho.ligacoes.compactMap { l in Fios.curva(l, blocos).map { (l.id, $0.distancia(q) * k) } }.filter { $0.1 < 9 }.min { $0.1 < $1.1 }?.0
    }

    // MARK: Notas

    private func nota(_ n: NotaDaAutomacao, _ k: Double) -> some View {
        let p = a.camera.naTela(n.x, n.y), edita = a.editandoNota == n.id, tinta = tema.cor("wait")
        return VStack(alignment: .leading, spacing: 6) {
            if edita {
                TextField("Título", text: Binding(get: { n.texto("titulo") }, set: { v in a.mudar("\(n.id).titulo") { $0.mudar(nota: n.id) { $0["titulo"] = .texto(v) } } })).textFieldStyle(.plain).font(.metis(12, .semibold)).foregroundStyle(tinta)
                TextField("O porquê do fluxo, para você daqui a três meses.", text: Binding(get: { n.texto("texto") }, set: { v in a.mudar("\(n.id).texto") { $0.mudar(nota: n.id) { $0["texto"] = .texto(v) } } }), axis: .vertical).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(3...14)
            } else {
                Text(n.texto("titulo").nadaSeVazio ?? "Nota").font(.metis(12 * Self.letras(k), .semibold)).foregroundStyle(tinta)
                if let t = n.texto("texto").nadaSeVazio { Text(t).font(.metis(13 * Self.letras(k))).foregroundStyle(tema.cor("tx")).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .padding(13).frame(width: n.largura, alignment: .leading)
        .background(tinta.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay { if a.escolhido == n.id { RoundedRectangle(cornerRadius: 12).stroke(tinta, lineWidth: 1.5) } }
        .contentShape(Rectangle())
        .gesture(mover(n.id, n.x, n.y), including: edita ? .subviews : .all)
        .simultaneousGesture(TapGesture(count: 2).onEnded { if a.mexe { a.editandoNota = n.id } })
        .simultaneousGesture(TapGesture().onEnded { if !edita { focado = true; (a.escolhido, a.editandoNota) = (n.id, nil) } })
        .contextMenu { if a.mexe { Button("Escrever") { (a.escolhido, a.editandoNota) = (n.id, n.id) }; Button("Tirar a nota", role: .destructive) { a.tirar(n.id) } } }
        .fixedSize().scaleEffect(k, anchor: .topLeading).frame(width: 0, height: 0, alignment: .topLeading).offset(x: p.x, y: p.y)
    }

    // MARK: Fundo

    private func gestoNoFundo(_ g: SensorDeTela.Gesto) {
        focado = true
        switch g.fase {
        case .comecou: andando = a.camera
        case .andou: if g.arrastou, let de = andando { a.camera = Camera(escala: de.escala, x: de.x + g.andado.width, y: de.y + g.andado.height) }
        case .acabou:
            andando = nil
            guard !g.arrastou else { return }
            a.editandoNota = nil
            a.escolhido = ligacao(em: g.ponto, desenho.blocos)
            // Clicar fora fecha a gaveta e os detalhes; o painel do passo fica.
            (a.gaveta, a.detalhes) = (nil, false)
            if g.cliques == 2, a.escolhido == nil, a.mexe { a.abrirGaveta(.solto) }
        }
    }
}

/// A cor de cada tipo de passo.
@MainActor
enum CorDoPasso {
    static func de(_ t: TipoDePasso, _ p: PassoDaAutomacao?, _ tema: Tema) -> Color {
        switch t {
        case .gatilho: tema.cor("wait")
        case .ferramenta: tema.cor("run")
        case .agente: tema.cor(p?.cli == "codex" ? "run" : "warn")
        case .condicao: tema.cor("acct")
        case .aprovacao: tema.cor("warn")
        case .brain: GrafoView.cor("brain", claro: tema.claro)
        case .esperar, .codigo: tema.cor("mut")
        }
    }
}

// MARK: - Fios

/// As ligações, as pontas soltas e o que fica pendurado no agente.
private struct Fios: View {
    let a: AutomacoesEstado
    let desenho: DesenhoDaAutomacao
    let blocos: [BlocoDaAutomacao]
    let acesos: [String: PassoExecutado]
    let sobre: String?
    @Environment(\.tema) private var tema

    static func curva(_ l: LigacaoDaAutomacao, _ blocos: [BlocoDaAutomacao]) -> CurvaDaLigacao? {
        guard let a = blocos.first(where: { $0.id == l.de }), let b = blocos.first(where: { $0.id == l.para }) else { return nil }
        return CurvaDaLigacao(a.saida(l.ramo), .right, b.entrada, .left)
    }

    var body: some View {
        let cam = a.camera, proposta = a.proposta != nil && a.editando
        Canvas { tela, _ in
            let c = tela
            let na = { (p: PontoDaCena) in cam.naTela(p.x, p.y) }
            let k = cam.escala
            let fio = { (v: CurvaDaLigacao, cor: Color, grosso: Double, tracos: [CGFloat]) in
                let fim = na(v.b), antes = na(v.ponto(0.95)), ang = atan2(fim.y - antes.y, fim.x - antes.x), t = max(5, 9 * k)
                c.stroke(Path { $0.move(to: na(v.a)); $0.addCurve(to: fim, control1: na(v.c1), control2: na(v.c2)) }, with: .color(cor), style: StrokeStyle(lineWidth: grosso, dash: tracos))
                c.fill(Path { $0.move(to: fim); for s in [2.6, -2.6] { $0.addLine(to: CGPoint(x: fim.x + cos(ang + s) * t, y: fim.y + sin(ang + s) * t)) }; $0.closeSubpath() }, with: .color(cor))
            }
            for l in desenho.ligacoes {
                guard let v = Self.curva(l, blocos) else { continue }
                let acesa = desenho.acesa(l, acesos), forte = l.id == sobre || l.id == a.escolhido
                fio(v, tema.cor(forte ? "acct" : acesa ? "ok" : "fnt").opacity(acesa || forte ? 1 : 0.75), max(1, (acesa || forte ? 2.4 : 1.8) * k), proposta ? [6, 5] : [])
                // Na condição o ramo já diz o que passou.
                if acesa, !forte, l.ramo == nil, let n = acesos[l.de]?.itens {
                    let t = c.resolve(Text(PassoExecutado.rotulo(n)).font(.metisMono(11 * max(0.8, min(1.1, k)))).foregroundStyle(tema.cor("ok"))), s = t.measure(in: CGSize(width: 200, height: 30)), m = na(v.meio)
                    c.fill(Path(roundedRect: CGRect(x: m.x - s.width / 2 - 5, y: m.y - s.height / 2 - 2, width: s.width + 10, height: s.height + 4), cornerRadius: 6), with: .color(tema.cor("bg")))
                    c.draw(t, at: m)
                }
            }
            if a.mexe {
                for p in desenho.pontas { let s = p.bloco.saida(p.ramo); c.stroke(Path { $0.move(to: na(s)); $0.addLine(to: na(PontoDaCena(s.x + 36, s.y))) }, with: .color(tema.cor("line2")), lineWidth: max(1, 1.8 * k)) }
            }
            for b in blocos where b.tipo == .agente {
                for x in PenduradosDoAgente.lugares {
                    let de = PontoDaCena(b.x + b.largura * x, b.y + BlocoDaAutomacao.lado), ate = PontoDaCena(de.x, de.y + PenduradosDoAgente.queda)
                    c.stroke(Path { $0.move(to: na(de)); $0.addLine(to: na(ate)) }, with: .color(tema.cor("line2")), style: StrokeStyle(lineWidth: max(1, 1.5 * k), dash: [4, 4]))
                }
            }
            if let l = a.ligando, let de = blocos.first(where: { $0.id == l.de }) { fio(CurvaDaLigacao(de.saida(l.ramo), .right, l.ate, nil), tema.cor("acc"), 2, []) }
        }
    }
}

/// Modelo, ferramentas e saída, pendurados embaixo do agente.
private struct PenduradosDoAgente: View {
    static let lugares = [0.15, 0.5, 0.85], queda = 26.0
    let passo: PassoDaAutomacao
    let largura: Double
    let nomes: Bool
    @Environment(\.tema) private var tema

    var body: some View {
        let f = passo.nomes("ferramentas"), todas = f.contains("*"), n = passo.saida.count
        ZStack(alignment: .topLeading) {
            item(0, passo.texto("modelo").nadaSeVazio ?? "padrão") { IconeDoTipo(tipo: passo.cli).scaleEffect(0.95) }
            item(1, todas ? "todas" : f.isEmpty ? "nenhuma" : f.count == 1 ? FerramentaDoCatalogo.titulo(f[0]).lowercased() : "\(f.count) ferramentas") {
                if todas || f.isEmpty { Image(systemName: todas ? "square.grid.2x2" : "powerplug").font(.system(size: 13)).foregroundStyle(tema.cor(todas ? "tx" : "fnt")) } else { MarcaView(marca: FerramentaDoCatalogo.marca(f[0]), tamanho: 30) }
            }
            item(2, n == 0 ? "saída livre" : "\(n) \(n == 1 ? "campo" : "campos")") { Text("{ }").font(.metisMono(12, .bold)).foregroundStyle(tema.cor(n == 0 ? "fnt" : "tx")) }
        }
        .frame(width: largura, height: 60, alignment: .topLeading)
    }

    private func item(_ i: Int, _ nome: String, @ViewBuilder _ icone: () -> some View) -> some View {
        VStack(spacing: 4) {
            icone().frame(width: 34, height: 34).background(tema.cor("elev"), in: Circle())
            Text(nome).font(.metis(10.5)).foregroundStyle(tema.cor("mut")).lineLimit(1).frame(width: 78).opacity(nomes ? 1 : 0)
        }
        .position(x: largura * Self.lugares[i], y: 27)
    }
}

// MARK: - Um bloco

private struct BlocoView: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    let bloco: BlocoDaAutomacao
    let rodou: PassoExecutado?
    let escolhido: Bool
    let alvo: Bool
    let cor: Color
    let letras: Double
    /// De longe ficam só os nomes: a segunda linha de cada bloco some.
    let perto: Bool
    @Environment(\.tema) private var tema
    @State private var sobre = false

    private var passo: PassoDaAutomacao? { bloco.passo }
    private var ferramenta: FerramentaDoCatalogo? { passo.flatMap { a.catalogo?.ferramenta($0.texto("ferramenta")) } }
    private var perdida: Bool { bloco.tipo == .ferramenta && a.catalogo != nil && passo?.texto("ferramenta").nadaSeVazio != nil && ferramenta == nil }

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: bloco.tipo == .gatilho ? 28 : 18)
        ZStack {
            forma.fill(tema.cor("elev")).shadow(color: .black.opacity(tema.claro ? 0.1 : 0.22), radius: 7, y: 3)
            conteudo
            forma.stroke(borda, style: StrokeStyle(lineWidth: escolhido || alvo || rodou != nil ? 2.2 : 1.2, dash: a.proposta != nil && a.editando ? [6, 4] : []))
        }
        .opacity(passo?.desligado == true ? 0.45 : 1)
        .overlay(alignment: .topTrailing) { selo.offset(x: 7, y: -7) }
        .overlay(alignment: .topLeading) { avisos.offset(x: -7, y: -7) }
        .overlay { portas }
        .overlay(alignment: .top) { embaixo.offset(y: BlocoDaAutomacao.lado + 8).allowsHitTesting(false) }
        .overlay(alignment: .top) { if sobre, a.mexe, passo != nil { botoes.offset(y: -34) } }
        .onHover { sobre = $0 }
    }

    private var borda: Color {
        if alvo || escolhido { return tema.cor("acc") }
        if let r = rodou, r.estado != .pulado { return tema.cor(r.estado.cor) }
        return perdida ? tema.cor("warn") : cor.opacity(0.4)
    }

    @ViewBuilder
    private var conteudo: some View {
        if bloco.tipo == .agente, let p = passo {
            HStack(spacing: 12) {
                RostoDoPasso(estado: estado, passo: p, tamanho: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(bloco.titulo).font(.metis(14 * letras, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(2).minimumScaleFactor(0.8)
                    if perto { Text(quem(p)).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        } else if bloco.tipo == .ferramenta, let f = passo?.texto("ferramenta").nadaSeVazio { MarcaView(marca: FerramentaDoCatalogo.marca(f), tamanho: 50) }
        else { Image(systemName: bloco.tipo == .gatilho ? a.desenho?.gatilho.tipo.simbolo ?? "bolt" : bloco.tipo.simbolo).font(.system(size: 29, weight: .regular)).foregroundStyle(cor) }
    }

    private func quem(_ p: PassoDaAutomacao) -> String {
        let nome = p.texto("agente").nadaSeVazio.map { id in estado.agentes.first { $0.id == id }?.name ?? id } ?? (p.cli == "codex" ? "Codex" : "Claude Code")
        return p.texto("onde") == "visivel" ? "\(nome), numa aba" : nome
    }

    @ViewBuilder
    private var embaixo: some View {
        if bloco.tipo == .agente, let p = passo { PenduradosDoAgente(passo: p, largura: bloco.largura, nomes: perto).offset(y: PenduradosDoAgente.queda - 8) }
        else {
            VStack(spacing: 2) {
                Text(bloco.titulo).font(.metis(13 * letras, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.center)
                if perdida { Text("ferramenta não encontrada").font(.metis(11 * letras)).foregroundStyle(tema.cor("warn")) }
                else if perto, let p = passo { Text(p.embaixo).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1) }
            }
            .frame(width: min(206, 176 * letras)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Como este passo foi na execução.
    @ViewBuilder
    private var selo: some View {
        if let r = rodou, r.estado != .pulado {
            Group {
                if r.estado == .rodando { ProgressView().controlSize(.mini) }
                else { Image(systemName: r.estado == .ok ? "checkmark" : r.estado == .erro ? "exclamationmark" : r.estado == .esperando ? "pause.fill" : "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(tema.cor("onacc")) }
            }
            .frame(width: 22, height: 22).background(r.estado == .rodando ? tema.cor("bg") : tema.cor(r.estado.cor), in: Circle()).help(r.estado.rotulo)
        }
    }

    @ViewBuilder
    private var avisos: some View {
        HStack(spacing: 3) {
            if ferramenta?.pessoas == true { sinal("lock.fill", "Fala com outras pessoas: pede aprovação, e no teste vira ensaio") }
            if passo?.fixado != nil { sinal("pin.fill", "Dados fixados: no teste, valem no lugar da chamada") }
        }
    }
    private func sinal(_ s: String, _ ajuda: String) -> some View { Image(systemName: s).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(tema.cor("warn")).frame(width: 21, height: 21).background(tema.cor("bg"), in: Circle()).help(ajuda) }

    private var portas: some View {
        GeometryReader { g in
            if bloco.tipo != .gatilho { porta.position(x: 0, y: g.size.height / 2) }
            ForEach(bloco.ramos, id: \.self) { r in
                let s = bloco.saida(r)
                porta.position(x: s.x - bloco.x, y: s.y - bloco.y)
                if let r { Text(r.rawValue).font(.metis(11 * letras, .medium)).foregroundStyle(tema.cor(r == .sim ? "ok" : "mut")).fixedSize().position(x: s.x - bloco.x + 20 * letras, y: s.y - bloco.y - 11 * letras) }
            }
        }
        .allowsHitTesting(false)
    }
    private var porta: some View { Circle().fill(tema.cor("fnt")).frame(width: 9, height: 9).overlay { Circle().stroke(tema.cor("bg"), lineWidth: 2) } }

    private var botoes: some View {
        HStack(spacing: 1) {
            BotaoDeSimbolo(simbolo: "play.fill", ajuda: "Testar só este passo", tamanho: 24) { a.testar(passo: bloco.id) }
            BotaoDeSimbolo(simbolo: "power", ajuda: passo?.desligado == true ? "Ligar o passo" : "Desligar o passo (os dados passam direto)", tamanho: 24) { a.alternarLigado(bloco.id) }
            BotaoDeSimbolo(simbolo: "trash", ajuda: "Tirar o passo (Delete)", tamanho: 24) { a.tirar(bloco.id) }
        }
        .padding(2).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 9)).shadow(color: .black.opacity(0.2), radius: 5, y: 2).fixedSize()
        .padding(.bottom, 8).contentShape(Rectangle())
    }
}

/// O busto do agente da galeria, ou o sinal da CLI.
struct RostoDoPasso: View {
    let estado: EstadoApp
    let passo: PassoDaAutomacao
    var tamanho: CGFloat = 40
    @Environment(\.tema) private var tema

    var body: some View {
        if let id = passo.texto("agente").nadaSeVazio, let agente = estado.agentes.first(where: { $0.id == id }) { Busto(agente: agente, estado: estado, tamanho: tamanho) }
        else {
            Image(systemName: passo.cli == "codex" ? "hexagon" : "sparkle").font(.system(size: tamanho * 0.46, weight: .semibold)).foregroundStyle(tema.cor(passo.cli == "codex" ? "run" : "warn"))
                .frame(width: tamanho, height: tamanho).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: tamanho * 0.3))
        }
    }
}
