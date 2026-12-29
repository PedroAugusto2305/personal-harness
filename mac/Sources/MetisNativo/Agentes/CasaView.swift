import MetisNucleo
import SwiftUI

/// A Casa dos agentes (etapa 9a): o Templo de Métis com cada um no seu posto, ou a lista; à direita, a
/// ficha de quem você escolheu. Editar e Novo agente abrem o editor com o estúdio da sprite.
struct AgentesTela: View {
    let estado: EstadoApp

    var body: some View {
        let casa = estado.casa!
        Group {
            if let editor = casa.editor { EditorDoAgente(estado: estado, editor: editor).id(ObjectIdentifier(editor)) } else { Casa(estado: estado, casa: casa) }
        }
        .task(id: estado.mudancas[.rotinas]) { if let lidas = try? await estado.nucleo?.rotinas() { estado.inicio.rotinas = lidas } }
        .sheet(item: Binding(get: { casa.apagando }, set: { casa.apagando = $0 })) { ApagarAgente(estado: estado, agente: $0) }
    }
}

private struct Casa: View {
    let estado: EstadoApp
    let casa: CasaEstado
    @Environment(\.tema) private var tema

    var body: some View {
        // Os minutos de "trabalhando" e o dia e a noite andam sozinhos.
        TimelineView(.everyMinute) { hora in
            let mesas = casa.mesas
            VStack(spacing: 0) {
                cabeca(mesas, dia: casa.eDia(hora.date))
                if mesas.isEmpty {
                    vazia
                } else if Dots.ligados, casa.vista != .lista {
                    CasaDosDots(nucleo: estado.nucleo, mesas: mesas, chao: casa.vista == .chao, escolhido: casa.escolhido, escolher: { casa.escolhido = $0 }, abrir: { casa.abrir($0) })
                        .overlay(alignment: .topTrailing) {
                            if let mesa = mesas.first(where: { $0.id == casa.escolhido }) {
                                FichaDoAgente(estado: estado, casa: casa, mesa: mesa, lugar: casa.vista == .chao ? "O chão" : "O monte") { casa.escolhido = nil }
                                    .frame(width: 330).frame(maxHeight: .infinity, alignment: .top)
                                    .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .shadow(color: .black.opacity(0.3), radius: 24, y: 8).padding(16).id(mesa.id)
                            }
                        }
                } else if casa.vista != .lista {
                    TemploView(estado: estado, casa: casa, mesas: mesas, dia: casa.eDia(hora.date))
                } else {
                    ListaDeAgentes(estado: estado, casa: casa, mesas: mesas)
                }
            }
        }
        .onChange(of: estado.agentes.map(\.id), initial: true) {
            casa.atender(estado.pedido)
            casa.firmarLugares()
            if let e = casa.escolhido, !estado.agentes.isEmpty, !estado.agentes.contains(where: { $0.id == e }) { casa.escolhido = nil }
        }
    }

    private func cabeca(_ mesas: [MesaDoAgente], dia: Bool) -> some View {
        let conta = { (estados: [String]) in mesas.count { estados.contains($0.estado) } }
        let resumo: [(n: Int, rotulo: String, cor: String, vivo: Bool)] = [
            (conta(["working"]), "trabalhando", "run", true),
            (conta(["waiting"]), conta(["waiting"]) == 1 ? "espera você" : "esperam você", "wait", true),
            (conta(["done"]), conta(["done"]) == 1 ? "concluiu" : "concluíram", "ok", false),
            (conta(["error"]), "com erro", "err", false),
            (conta(["idle", "sleeping"]), "descansando", "fnt", false),
        ].filter { $0.0 > 0 }
        return HStack(spacing: 14) {
            Text("Casa dos agentes").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(2)
            Segmentado(opcoes: Dots.ligados ? [(CasaEstado.Vista.chao, "O chão"), (.casa, "O monte"), (.lista, "Lista")] : [(.casa, "O Templo"), (.lista, "Lista")],
                       escolhida: Binding(get: { !Dots.ligados && casa.vista == .chao ? .casa : casa.vista }, set: { casa.vista = $0 }))
            // Sem espaço, o resumo sai antes dos botões: a cena e a barra lateral já dizem o mesmo.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    ForEach(resumo, id: \.cor) { r in
                        HStack(spacing: 6) {
                            PontoVivo(cor: tema.cor(r.cor), vivo: r.vivo)
                            Text("\(Text("\(r.n)").font(.metis(12, .semibold)).foregroundStyle(tema.cor("tx"))) \(r.rotulo)")
                        }
                    }
                }
                .font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if casa.vista != .lista, !Dots.ligados {
                HStack(spacing: 2) {
                    BotaoDeSimbolo(simbolo: dia ? "sun.max.fill" : "sun.max", ajuda: casa.periodo == nil && dia ? "De dia (pela hora agora)" : "De dia", ligado: dia, tamanho: 28) { casa.escolher(dia: true) }
                    BotaoDeSimbolo(simbolo: dia ? "moon" : "moon.fill", ajuda: casa.periodo == nil && !dia ? "De noite (pela hora agora)" : "De noite", ligado: !dia, tamanho: 28) { casa.escolher(dia: false) }
                }
            }
            Button { casa.editar(nil) } label: { Label("Novo agente", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario)).fixedSize()
        }
        .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 12)
    }

    private var vazia: some View {
        VStack(spacing: 14) {
            Image(systemName: "building.columns").font(.system(size: 34, weight: .light)).foregroundStyle(tema.cor("fnt"))
            Text("A Casa está vazia").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
            Text("Um agente é um papel com prompt próprio: abre o Claude Code ou o Codex já sabendo o que fazer.").font(.metis(13)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 400)
            Button("Criar o primeiro agente") { casa.editar(nil) }.buttonStyle(BotaoMetis(papel: .primario))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - O Templo

private struct TemploView: View {
    let estado: EstadoApp
    let casa: CasaEstado
    let mesas: [MesaDoAgente]
    let dia: Bool
    @Environment(\.tema) private var tema
    @Environment(\.accessibilityReduceMotion) private var semMovimento
    /// Quem está sendo arrastado e onde (em % do desenho).
    @State private var arrasto: (id: String, ponto: PontoDaCena)?

    static let ficha: CGFloat = 330

    var body: some View {
        let lugares = casa.lugares
        let escolhida = mesas.first { $0.id == casa.escolhido }
        VStack(spacing: 0) {
            cena(lugares, escolhida)
            faixa
        }
        .animation(semMovimento ? nil : .smooth(duration: 0.35), value: casa.escolhido)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14))
    }

    private func cena(_ lugares: [String: LugarNoTemplo], _ escolhida: MesaDoAgente?) -> some View {
        GeometryReader { g in
            let (lw, lh) = (g.size.width, g.size.height)
            let quadro = Templo.quadro(largura: lw, altura: lh, escolhido: escolhida.flatMap { lugares[$0.id] }.map(Templo.ponto), reservaDireita: escolhida == nil ? 0 : Self.ficha + 32)
            ZStack(alignment: .topLeading) {
                fundo(quadro, g.size)
                ForEach(Array(Templo.luzes.enumerated()), id: \.offset) { i, luz in
                    let lado = luz.raio / 50 * quadro.w, p = quadro.naTela(PontoDaCena(luz.x, luz.y))
                    LuzViva(agua: luz.agua, atraso: Double(i) * 0.7).frame(width: lado, height: lado * (luz.agua ? 0.45 : 1)).position(x: p.x, y: p.y).allowsHitTesting(false)
                }
                ForEach(mesas) { mesa in
                    morador(mesa, lugares[mesa.id] ?? .posto(0), quadro, g.size)
                }
            }
            .frame(width: lw, height: lh)
            .coordinateSpace(.named("templo"))
            .animation(semMovimento ? nil : .smooth(duration: 0.55), value: casa.escolhido)
        }
        .clipped()
        .background(Color.black)
        .overlay(alignment: .topTrailing) {
            if let mesa = escolhida {
                FichaDoAgente(estado: estado, casa: casa, mesa: mesa, lugar: Templo.nome(lugares[mesa.id])) { casa.escolhido = nil }
                    .frame(width: Self.ficha).frame(maxHeight: .infinity, alignment: .top)
                    .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
                    .padding(16)
                    .id(mesa.id)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    /// O desenho e, em janela muito larga, ele mesmo desfocado atrás para completar.
    @ViewBuilder
    private func fundo(_ q: Templo.Quadro, _ sala: CGSize) -> some View {
        if let imagem = CenaDoTemplo.imagem(dia: dia) {
            if q.w < sala.width * q.zoom - 1 {
                Image(decorative: imagem, scale: 1).resizable().scaledToFill().frame(width: sala.width, height: sala.height).clipped().blur(radius: 40, opaque: true).opacity(0.7)
            }
            Image(decorative: imagem, scale: 1).resizable().interpolation(.high).frame(width: q.w, height: q.h).position(x: q.x + q.w / 2, y: q.y + q.h / 2)
                .contentShape(Rectangle()).onTapGesture { casa.escolhido = nil }
        }
    }

    private func morador(_ mesa: MesaDoAgente, _ lugar: LugarNoTemplo, _ q: Templo.Quadro, _ sala: CGSize) -> some View {
        // De corpo inteiro na escala dos móveis; o busto de quem não tem sprite é menor.
        let lado = max(56, q.h * 0.15), arrastado = arrasto?.id == mesa.id
        let ponto = arrastado ? arrasto!.ponto : Templo.ponto(lugar)
        // Fora da câmera, todo mundo cabe inteiro à vista.
        let onde = q.naTela(q.zoom == 1 ? Templo.aVista(ponto, sprite: lado, quadro: q, largura: sala.width, altura: sala.height) : ponto)
        return Morador(estado: estado, mesa: mesa, lado: lado, escolhido: casa.escolhido == mesa.id, arrastado: arrastado,
                       escolher: { casa.escolhido = casa.escolhido == mesa.id ? nil : mesa.id }, abrir: { casa.abrir(mesa) })
            .position(x: onde.x, y: onde.y - lado / 2)
            .zIndex(arrastado ? 999 : onde.y / 10 + (casa.escolhido == mesa.id ? 500 : 0))
            .gesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named("templo"))
                    .onChanged { arrasto = (mesa.id, q.naCena(PontoDaCena($0.location.x, $0.location.y + lado * 0.4))) }
                    .onEnded { fim in
                        let p = Templo.aVista(q.naCena(PontoDaCena(fim.location.x, fim.location.y + lado * 0.4)), sprite: lado, quadro: q, largura: sala.width, altura: sala.height)
                        withAnimation(semMovimento ? nil : .snappy(duration: 0.25)) {
                            casa.soltar(mesa.id, em: p)
                            arrasto = nil
                        }
                    }
            )
    }

    /// Todos à mão, embaixo da cena: por cima dela, a fila esconderia quem está na frente.
    private var faixa: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(mesas) { mesa in
                    let ligado = casa.escolhido == mesa.id
                    Button { casa.escolhido = ligado ? nil : mesa.id } label: {
                        Busto(agente: mesa.agente, estado: estado, tamanho: 34, apagado: !mesa.emAcao && !ligado)
                            .overlay { if ligado { RoundedRectangle(cornerRadius: 34 * 0.3).stroke(tema.corDe(mesa.agente), lineWidth: 2) } }
                            .overlay(alignment: .bottomTrailing) { PontoVivo(cor: tema.cor(corDaPose(mesa.estado)), vivo: mesa.estado == "working" || mesa.estado == "waiting").padding(1).background(tema.cor("bar"), in: Circle()).offset(x: 2, y: 2) }
                    }
                    .buttonStyle(.plain).help("\(mesa.agente.name) · \(mesa.situacao)").accessibilityLabel("\(mesa.agente.name), \(mesa.situacao)")
                    .simultaneousGesture(TapGesture(count: 2).onEnded { casa.abrir(mesa) })
                }
            }
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                Text("Arraste para mudar de posto · dois cliques abrem a conversa").fixedSize()
                Text("Dois cliques abrem a conversa").fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            .font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
        }
        .padding(.horizontal, 20).frame(height: 56).background(tema.cor("side"))
    }
}

/// O agente de pé no Templo: a sprite no estado, o balão do que está fazendo e o nome embaixo.
private struct Morador: View {
    let estado: EstadoApp
    let mesa: MesaDoAgente
    let lado: CGFloat
    let escolhido: Bool
    let arrastado: Bool
    let escolher: () -> Void
    let abrir: () -> Void
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        let dorme = mesa.estado == "sleeping"
        let fala = !dorme && !arrastado && (escolhido || sobre || ["waiting", "error", "working", "done"].contains(mesa.estado)) && !mesa.balao.isEmpty
        let cor = tema.corDe(mesa.agente)
        SpriteDoAgente(agente: mesa.agente, estado: estado, pose: mesa.estado, tamanho: lado)
            .scaleEffect(sobre && !arrastado ? 1.04 : 1, anchor: .bottom).animation(.easeOut(duration: 0.15), value: sobre)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            .contentShape(Rectangle())
            .onHover { sobre = $0 }
            .onTapGesture(count: 2, perform: abrir)
            .simultaneousGesture(TapGesture().onEnded { if NSApp.currentEvent?.clickCount ?? 1 < 2 { escolher() } })
            .overlay(alignment: .top) {
                VStack(spacing: 4) {
                    if fala { Balao(texto: mesa.balao, cor: mesa.estado == "waiting" ? "wait" : mesa.estado == "error" ? "err" : nil) }
                    if dorme { Text("z z z").font(.metisMono(11, .medium)).foregroundStyle(.white.opacity(0.85)).shadow(color: .black.opacity(0.7), radius: 2) }
                }
                .fixedSize().alignmentGuide(.top) { $0[.bottom] - 2 }
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 5) {
                    PontoVivo(cor: tema.cor(corDaPose(mesa.estado)), vivo: mesa.estado == "working" || mesa.estado == "waiting")
                    Text(mesa.agente.name).font(.metis(11.5, .medium)).foregroundStyle(.white)
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.62), in: Capsule())
                .overlay { Capsule().stroke(escolhido ? cor : mesa.estado == "waiting" ? tema.cor("wait") : .clear, lineWidth: 1.5) }
                .fixedSize().alignmentGuide(.bottom) { $0[.top] - 3 }
                .allowsHitTesting(false)
            }
            .help("\(mesa.agente.name) · \(mesa.situacao)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(mesa.agente.name), \(mesa.situacao)").accessibilityAddTraits(escolhido ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, escolher).accessibilityAction(named: "Abrir a conversa", abrir)
    }
}

struct Balao: View {
    let texto: String
    let cor: String?
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: -1) {
            Text(texto).font(.metis(11.5, cor == nil ? .regular : .medium)).foregroundStyle(cor == nil ? tema.cor("tx") : tema.cor("onacc")).lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: 190).fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(tema.cor(cor ?? "elev"), in: RoundedRectangle(cornerRadius: 9))
            Triangulo().fill(tema.cor(cor ?? "elev")).frame(width: 10, height: 6)
        }
        .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
    }

    private struct Triangulo: Shape {
        func path(in r: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: r.minX, y: r.minY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.minY)); $0.addLine(to: CGPoint(x: r.midX, y: r.maxY)); $0.closeSubpath() }
        }
    }
}

/// Os dois desenhos do Templo, lidos uma vez cada.
@MainActor
enum CenaDoTemplo {
    private static var lidas: [String: CGImage] = [:]
    static func imagem(dia: Bool) -> CGImage? {
        let nome = dia ? "templo-dia" : "templo-noite"
        if let i = lidas[nome] { return i }
        guard let url = Bundle.main.url(forResource: nome, withExtension: "jpg"), let fonte = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(fonte, 0, nil) else { return nil }
        // Só o que está à vista fica na memória: trocar do dia para a noite solta o outro.
        lidas = [nome: i]
        return i
    }
}

// MARK: - A lista

private struct ListaDeAgentes: View {
    let estado: EstadoApp
    let casa: CasaEstado
    let mesas: [MesaDoAgente]
    @Environment(\.tema) private var tema

    var body: some View {
        // Na lista há sempre alguém na ficha: o escolhido, senão o primeiro.
        let aberta = mesas.first { $0.id == casa.escolhido } ?? mesas[0]
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 2) { ForEach(mesas) { linha($0, ligada: $0.id == aberta.id) } }.padding(.horizontal, 16).padding(.bottom, 24)
            }
            Rectangle().fill(tema.hair).frame(width: 1)
            FichaDoAgente(estado: estado, casa: casa, mesa: aberta, lugar: Templo.nome(casa.lugares[aberta.id]), fechar: nil).frame(width: 340).id(aberta.id)
        }
    }

    private func linha(_ mesa: MesaDoAgente, ligada: Bool) -> some View {
        let a = mesa.agente
        return ComMouse { sobre in
            Button { casa.escolhido = a.id } label: {
                HStack(spacing: 14) {
                    Busto(agente: a, estado: estado, tamanho: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(a.name).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                            if a.tipoDele == .estudo { Etiqueta(texto: "Estudo", cor: tema.cor("acct")) }
                        }
                        Text(a.description?.nadaSeVazio ?? "\(a.id).md").font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 6) {
                            PontoVivo(cor: tema.cor(corDaPose(mesa.estado)), vivo: mesa.estado == "working" || mesa.estado == "waiting")
                            Text(mesa.situacao).font(.metis(12, .medium)).foregroundStyle(tema.cor(mesa.emAcao ? corDaPose(mesa.estado) : "mut"))
                        }
                        let rotina = estado.inicio.rotinas.first { $0.active && ($0.agent == a.id || $0.agent == a.name) }
                        Text([a.cliEModelo, rotina.map { "\($0.time) \($0.diasPorExtenso)" }].compactMap { $0 }.joined(separator: " · ")).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                    }
                    .lineLimit(1).fixedSize()
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(ligada ? tema.cor(tema.claro ? "bg" : "elev") : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { casa.abrir(mesa) })
            .contextMenu {
                Button("Abrir a conversa") { casa.abrir(mesa) }
                Button("Editar…") { casa.editar(a) }
                Divider()
                Button("Apagar…", role: .destructive) { casa.apagando = a }
            }
        }
    }
}

// MARK: - A ficha

struct FichaDoAgente: View {
    let estado: EstadoApp
    let casa: CasaEstado
    let mesa: MesaDoAgente
    let lugar: String
    /// Nil na lista, que tem sempre uma ficha aberta.
    let fechar: (() -> Void)?
    @Environment(\.tema) private var tema

    var body: some View {
        let a = mesa.agente
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heroi
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(a.name).font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
                            if a.tipoDele == .estudo { Etiqueta(texto: "Estudo", cor: tema.cor("acct")) }
                        }
                        Text(a.description?.nadaSeVazio ?? "\(a.id).md").font(.metis(13)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
                    }
                    acoes
                    bloco("Agora", mesa.mensagem)
                    propriedades
                    if let dor = a.pain?.nadaSeVazio { bloco("Dor que resolve", dor) }
                    bloco("Missão", a.missao)
                    HStack(spacing: 10) {
                        Text(Dots.ligados ? a.dot == true ? "Dot de pelúcia feito pelo GPT." : "Dot desenhado: \(Dot.de(a).porque)." : a.sprite == true ? "Sprite pintada pelo GPT no modelo da MÊTIS." : "Sem sprite própria: o busto greco-romano.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                        Spacer(minLength: 0)
                        BotaoDeTexto(texto: Dots.ligados ? a.dot == true ? "Estúdio" : "Fazer o de pelúcia" : a.sprite == true ? "Estúdio" : "Criar a sprite", cor: "acct") {
                            casa.editar(a)
                            if Dots.ligados { casa.editor?.aba = .sprite }
                        }
                    }
                }
                .padding(18)
            }
        }
        .scrollIndicators(.never)
        .background { if let fechar { Button("Fechar a ficha", action: fechar).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    private var heroi: some View {
        let cor = Dots.ligados ? Tema.ns(Dot.de(mesa.agente).cor ?? tema["mut"]).swiftUI : tema.corDe(mesa.agente)
        return ZStack(alignment: .bottom) {
            LinearGradient(colors: [cor.opacity(0.28), cor.opacity(0.06)], startPoint: .bottom, endPoint: .top)
            Ellipse().fill(.black.opacity(0.3)).frame(width: 96, height: 12).blur(radius: 5).padding(.bottom, 8)
            SpriteDoAgente(agente: mesa.agente, estado: estado, pose: mesa.estado, tamanho: 140).padding(.bottom, 12)
        }
        .frame(height: 176).clipped()
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                PontoVivo(cor: tema.cor(corDaPose(mesa.estado)), vivo: mesa.estado == "working" || mesa.estado == "waiting")
                Text(mesa.situacao).font(.metis(12, .medium)).foregroundStyle(tema.cor(mesa.emAcao ? corDaPose(mesa.estado) : "mut")).lineLimit(1)
            }
            .padding(.horizontal, 9).padding(.vertical, 4).background(tema.cor("bar").opacity(0.8), in: Capsule()).padding(12)
        }
        .overlay(alignment: .topTrailing) { if let fechar { BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar (Esc)", tamanho: 26, acao: fechar).padding(10) } }
    }

    private var acoes: some View {
        let viva = mesa.sessao?.viva == true, estudo = casa.noEstudo(mesa)
        return HStack(spacing: 8) {
            Button(viva ? (mesa.estado == "waiting" ? "Responder agora" : "Ir para a conversa") : estudo ? "Conversar no Estudo" : "Abrir a conversa") {
                if viva, let s = mesa.sessao { casa.ir(s) } else { casa.chamar(mesa.agente) }
            }
            .buttonStyle(BotaoMetis(papel: .primario))
            Button("Editar") { casa.editar(mesa.agente) }.buttonStyle(BotaoMetis(papel: .normal))
            Spacer(minLength: 0)
            BotaoDeSimbolo(simbolo: "trash", ajuda: "Apagar \(mesa.agente.name)", tamanho: 26) { casa.apagando = mesa.agente }
        }
    }

    private var propriedades: some View {
        let a = mesa.agente
        let conta = a.outraCLI ? nil : a.account?.nadaSeVazio.map { id in estado.contas[a.cli ?? "claude"]?.accounts?.first { $0.id == id }?.name ?? id } ?? "a conta em uso"
        let rotina = estado.inicio.rotinas.first { $0.active && ($0.agent == a.id || $0.agent == a.name) }
        let linhas: [(String, String)] = [
            ("CLI", a.nomeDaCLI), conta.map { ("Conta", $0) }, ("Modelo", a.model?.nadaSeVazio ?? "padrão da CLI"),
            ("Rotina", rotina.map { "\($0.time) · \($0.diasPorExtenso)" } ?? "nenhuma"),
            ("Conectores", a.conectoresPorExtenso(estado.conectores.map { ($0.id, $0.name) })), lugar.nadaSeVazio.map { ("Lugar", $0) },
        ].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                chave("Abre em")
                Segmentado(opcoes: a.outraCLI ? [(.trabalho, "Terminais")] : [(TipoDeAgente.trabalho, "Terminais"), (.estudo, "Estudo")], escolhida: Binding(get: { a.tipoDele }, set: { casa.mudar(a, para: $0) }))
                    .help("Onde a conversa aberta pela Casa aparece")
            }
            ForEach(linhas, id: \.0) { nome, valor in
                HStack(alignment: .firstTextBaseline) {
                    chave(nome)
                    Text(valor).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func chave(_ t: String) -> some View { Text(t).font(.metis(12)).foregroundStyle(tema.cor("fnt")).frame(width: 82, alignment: .leading) }

    private func bloco(_ titulo: String, _ texto: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            Text(texto).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }
}

private struct ApagarAgente: View {
    let estado: EstadoApp
    let agente: Agente
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar

    var body: some View {
        let abertas = estado.sessoes.values.count { $0.agent == agente.id && $0.viva }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Busto(agente: agente, estado: estado, tamanho: 44)
                Text("Apagar \(agente.name)?").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
            }
            Text("O arquivo e a sprite vão para ~/.harness/agentes/.lixeira: dá para recuperar de lá." + (abertas == 0 ? "" : abertas == 1 ? " A conversa aberta dele continua até você fechar." : " As \(abertas) conversas abertas dele continuam até você fechar."))
                .font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button("Apagar") { estado.casa.apagar(agente); fechar() }.buttonStyle(BotaoMetis(papel: .perigo))
            }
        }
        .padding(26).frame(width: 440).background(tema.cor("side"))
    }
}
