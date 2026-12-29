import MetisNucleo
import SwiftUI
import UniformTypeIdentifiers

/// O estúdio da sprite ou do dot de pelúcia, conforme o visual: à esquerda o palco com os efeitos, as poses e os rascunhos; à direita a conversa
/// com o GPT, que desenha pelo Codex, com o seu plano.
struct EstudioView: View {
    let estado: EstadoApp
    let editor: EditorEstado
    @Bindable var estudio: EstudioEstado
    @Environment(\.tema) private var tema
    @State private var soltando = false

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Palco(estado: estado, editor: editor, estudio: estudio)
                    if !estudio.rascunhos.isEmpty { GaleriaDeRascunhos(estado: estado, editor: editor, estudio: estudio) }
                    if estudio.temSprite {
                        PosesDosEstados(estudio: estudio)
                        if estudio.visual == .arte { EfeitosNoEstudio(estudio: estudio, corDoAgente: editor.rascunho.color) }
                    }
                }
                .padding(24)
            }
            Rectangle().fill(tema.hair).frame(width: 1)
            ConversaDoEstudio(estado: estado, editor: editor, estudio: estudio).frame(minWidth: 330, idealWidth: 400, maxWidth: 440)
        }
        .overlay { if soltando { RoundedRectangle(cornerRadius: 14).stroke(tema.cor("acc"), style: StrokeStyle(lineWidth: 2, dash: [7])).background(tema.cor("acc").opacity(0.08)).padding(10).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            let imagens = urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }.compactMap { try? Data(contentsOf: $0) }
            estudio.anexar(imagens)
            return !imagens.isEmpty
        } isTargeted: { soltando = $0 }
        .onDisappear { estudio.tocando = false }
    }
}

private struct Titulo: View {
    let texto: String
    @Environment(\.tema) private var tema
    var body: some View { Text(texto).font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")) }
}

// MARK: - O palco

private struct Palco: View {
    let estado: EstadoApp
    let editor: EditorEstado
    @Bindable var estudio: EstudioEstado
    @Environment(\.tema) private var tema

    var body: some View {
        let mostrado = estudio.mostrado, comparar = estudio.comparando && mostrado != nil && estudio.temSprite
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                if comparar {
                    figura(atual, atual, "idle", "Atual")
                    Rectangle().fill(.white.opacity(0.15)).frame(width: 1)
                }
                if let mostrado {
                    let imagem = estado.nucleo?.imagem(doTrabalho: mostrado.id)
                    figura(imagem, imagem, "idle", comparar ? "Rascunho" : nil)
                } else {
                    figura(estudio.pose.flatMap(estudio.imagem(daPose:)) ?? atual, atual, estudio.pose ?? "idle", nil)
                }
            }
            .frame(height: 380)
            .background { fundo }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .topLeading) {
                Text(estudio.visual == .dots ? legendaDoDot : legenda).font(.metis(11.5, .medium)).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 4).background(.black.opacity(0.5), in: Capsule()).padding(12)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 2) {
                    if mostrado != nil, estudio.temSprite { botao("square.split.2x1", estudio.fala("Comparar com a atual", "Comparar com o atual"), estudio.comparando) { estudio.comparando.toggle() } }
                    botao("circle.lefthalf.filled", "Fundo liso", estudio.fundo == .escuro) { estudio.fundo = .escuro }
                    botao("sun.max", estudio.fala("No Templo, de dia", "Fundo claro"), estudio.fundo == .dia) { estudio.fundo = .dia }
                    if estudio.visual == .arte { botao("moon", "No Templo, de noite", estudio.fundo == .noite) { estudio.fundo = .noite } }
                }
                .padding(3).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 10)).padding(12)
            }
            HStack(spacing: 8) {
                if let t = mostrado {
                    let usada = estudio.emUso == t.id
                    Text(t.note?.nadaSeVazio ?? t.prompt).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(2).help(t.prompt).frame(maxWidth: .infinity, alignment: .leading)
                    Button(usada ? "Em uso" : estudio.fala("Usar esta", "Usar este")) { estudio.usar(t) }.buttonStyle(BotaoMetis(papel: usada ? .normal : .primario)).disabled(usada)
                    Button("Ajustar") { estudio.ajustar(t.id) }.buttonStyle(BotaoMetis(papel: .normal)).help("O próximo pedido parte deste desenho")
                    BotaoDeSimbolo(simbolo: "xmark", ajuda: estudio.fala("Voltar o palco para a sprite atual", "Voltar o palco para o dot atual"), tamanho: 26) { estudio.noPalco = nil }
                } else {
                    Text(aviso).font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).frame(maxWidth: .infinity, alignment: .leading)
                    if editor.id != nil {
                        Button("Enviar uma imagem…") { estudio.enviarImagem() }.buttonStyle(BotaoMetis(papel: .normal))
                        if estudio.temSprite { BotaoConfirmado(rotulo: estudio.fala("Tirar a sprite", "Tirar o dot"), confirmar: estudio.fala("Voltar ao busto?", "Voltar ao desenhado?")) { estudio.usarPadrao() } }
                    }
                }
            }
        }
    }

    private var atual: URL? {
        if editor.id == nil, let t = estudio.emUso { return estado.nucleo?.imagem(doTrabalho: t) }
        return estudio.agente.flatMap { estado.nucleo?.sprite(agente: $0, visual: estudio.visual) }
    }

    private var aviso: String {
        if estudio.visual == .dots {
            if editor.id == nil { return estudio.emUso == nil ? "Sem o de pelúcia, fica o dot desenhado." : "Dot escolhido: entra quando você criar o agente." }
            return estudio.temSprite ? "" : "Ainda é o desenhado: \(estudio.desenhado.porque)."
        }
        if editor.id == nil { return estudio.emUso == nil ? "Sem sprite escolhida, fica o busto na cor do agente." : "Sprite escolhida: entra quando você criar o agente." }
        return estudio.temSprite ? "" : "Este agente ainda usa o busto desenhado."
    }

    private var legenda: String {
        if let p = estudio.pose, estudio.mostrado == nil { return EstudioDaSprite.rotulo(p) + (estudio.proposta != nil && p != "idle" ? " · nova" : "") }
        if let t = estudio.mostrado { return estudio.emUso == t.id ? "Rascunho em uso" : "Rascunho" }
        return estudio.temSprite ? "Sprite atual" : editor.id == nil ? "Agente novo" : "Busto desenhado"
    }

    private var legendaDoDot: String {
        if let p = estudio.pose, estudio.mostrado == nil { return EstudioDaSprite.rotulo(p) + (estudio.proposta != nil && p != "idle" ? " · nova" : "") }
        if let t = estudio.mostrado { return estudio.emUso == t.id ? "Rascunho em uso" : "Rascunho" }
        return estudio.temSprite ? "Dot atual" : editor.id == nil ? "Agente novo" : "Dot desenhado"
    }

    /// `parada`: a imagem de que a pose saiu, que dá o tamanho do dot em todos os estados.
    private func figura(_ url: URL?, _ parada: URL?, _ pose: String, _ nome: String?) -> some View {
        ZStack(alignment: .bottom) {
            Ellipse().fill(.black.opacity(estudio.visual == .dots && estudio.fundo != .escuro ? 0.16 : 0.35)).frame(width: 170, height: 20).blur(radius: 8).padding(.bottom, 14)
            if estudio.visual == .dots {
                DotVivo(dot: estudio.desenhado, estado: pose, semente: estudio.agente?.id ?? editor.rascunho.name, corpo: 0.86, pelucia: url.flatMap { u in parada.map { EnderecoDaPelucia(pose: u, parada: $0) } })
                    .frame(width: 316, height: 316).padding(.bottom, 22)
            } else if let url {
                SpriteViva(url: url, estado: pose, efeitos: editor.id == nil ? EfeitosVivos() : estudio.efeitos, cor: editor.rascunho.color, semente: url.path).frame(width: 316, height: 316).padding(.bottom, 24)
            } else {
                BustoDesenhado(agente: Agente(id: estudio.agente?.id ?? "novo", name: editor.rascunho.name, color: editor.rascunho.color), lado: 192).padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .bottom) { if let nome { Text(nome).font(.metis(11.5, .medium)).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 3).background(.black.opacity(0.5), in: Capsule()).padding(.bottom, 8) } }
    }

    @ViewBuilder
    private var fundo: some View {
        if estudio.visual == .dots {
            let claro = estudio.fundo != .escuro
            RadialGradient(colors: [Tema.ns(estudio.cor).swiftUI.opacity(claro ? 0.22 : 0.4), Tema.ns(estudio.cor).swiftUI.opacity(0.06), .clear], center: UnitPoint(x: 0.5, y: 0.7), startRadius: 10, endRadius: 360)
                .background(claro ? Color(red: 0.96, green: 0.96, blue: 0.97) : Color(red: 0.09, green: 0.09, blue: 0.13))
        } else if estudio.fundo != .escuro, let cena = CenaDoTemplo.imagem(dia: estudio.fundo == .dia) {
            Image(decorative: cena, scale: 1).resizable().scaledToFill().scaleEffect(1.9, anchor: UnitPoint(x: 0.5, y: 0.98))
        } else {
            let cor = tema.corDe(hex: editor.rascunho.color)
            RadialGradient(colors: [cor.opacity(0.4), cor.opacity(0.08), .clear], center: UnitPoint(x: 0.5, y: 0.7), startRadius: 10, endRadius: 360).background(Color(red: 0.09, green: 0.09, blue: 0.13))
        }
    }

    private func botao(_ simbolo: String, _ ajuda: String, _ ligado: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(ligado ? 1 : 0.65)).frame(width: 28, height: 24)
                .background(ligado ? .white.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(ajuda).accessibilityLabel(ajuda).accessibilityAddTraits(ligado ? .isSelected : [])
    }
}

/// Uma miniatura com a imagem e o rótulo embaixo.
private struct Miniatura: View {
    let url: URL?
    let rotulo: String
    let ligada: Bool
    let acao: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        Button(action: acao) {
            VStack(spacing: 5) {
                Group { if let url { ImagemDaSprite(url: url, lado: 72) } else { Text("sem pose").font(.metis(11)).foregroundStyle(tema.cor("fnt")).frame(width: 72, height: 72) } }
                    .padding(4).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 11))
                    .overlay { RoundedRectangle(cornerRadius: 11).stroke(ligada ? tema.cor("acc") : .clear, lineWidth: 2) }
                Text(rotulo).font(.metis(11)).foregroundStyle(tema.cor(ligada ? "tx" : "mut")).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(url == nil).accessibilityLabel(rotulo).accessibilityAddTraits(ligada ? .isSelected : [])
    }
}

private struct GaleriaDeRascunhos: View {
    let estado: EstadoApp
    let editor: EditorEstado
    let estudio: EstudioEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Titulo(texto: "Rascunhos guardados")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if estudio.temSprite, let a = estudio.agente { Miniatura(url: estado.nucleo?.sprite(agente: a, visual: estudio.visual), rotulo: "atual", ligada: estudio.noPalco == nil && estudio.pose == nil) { estudio.noPalco = nil; estudio.pose = nil } }
                    ForEach(estudio.rascunhos) { t in
                        Miniatura(url: estado.nucleo?.imagem(doTrabalho: t.id), rotulo: estudio.emUso == t.id ? "em uso" : Date(timeIntervalSince1970: t.created_at).formatted(.dateTime.day().month(.twoDigits).locale(Locale(identifier: "pt_BR"))),
                                  ligada: estudio.noPalco == t.id) { estudio.noPalco = t.id }
                            .help("\(t.prompt)\nClique para ver no palco · dois cliques usam \(estudio.fala("esta", "este"))")
                            .simultaneousGesture(TapGesture(count: 2).onEnded { estudio.usar(t) })
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.never)
        }
    }
}

// MARK: - Poses

private struct PosesDosEstados: View {
    @Bindable var estudio: EstudioEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Titulo(texto: estudio.proposta == nil ? "Poses dos estados" : "Poses novas, para conferir")
                Spacer()
                if EstudioDaSprite.estados.count(where: { estudio.imagem(daPose: $0.id) != nil }) > 1 {
                    Button { estudio.tocando.toggle() } label: { Label(estudio.tocando ? "Parar" : "Tocar em sequência", systemImage: estudio.tocando ? "stop.fill" : "play.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
            }
            FlowDeAnexos {
                ForEach(EstudioDaSprite.estados, id: \.id) { e in
                    Miniatura(url: estudio.imagem(daPose: e.id), rotulo: e.rotulo, ligada: estudio.pose == e.id && estudio.noPalco == nil) {
                        estudio.tocando = false
                        estudio.noPalco = nil
                        estudio.pose = estudio.pose == e.id ? nil : e.id
                    }
                }
            }
            if let f = estudio.folha, f.rodando {
                Andamento(trabalho: f) { estudio.cancelar(f.id) }
            } else if estudio.proposta != nil {
                HStack(spacing: 8) {
                    Text("Confira cada estado antes de usar.").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                    Spacer()
                    Button("Descartar") { estudio.descartarPoses() }.buttonStyle(BotaoMetis(papel: .normal))
                    Button("Usar estas poses") { estudio.usarPoses() }.buttonStyle(BotaoMetis(papel: .primario))
                }
            } else {
                HStack(spacing: 8) {
                    LinhaDeTexto(dica: estudio.fala("Algo a mais? Ex.: dormindo sentado no escudo", "Algo a mais? Ex.: dormindo com touca"), texto: $estudio.desejoDasPoses) { estudio.pintarPoses() }
                    Button(estudio.temPoses ? estudio.fala("Pintar de novo", "Fazer de novo") : estudio.fala("Pintar as poses", "Fazer as poses")) { estudio.pintarPoses() }.buttonStyle(BotaoMetis(papel: estudio.temPoses ? .normal : .primario))
                    if estudio.temPoses { BotaoConfirmado(rotulo: "Tirar", confirmar: "Tirar as poses?") { estudio.tirarPoses() } }
                }
                if let f = estudio.folha, f.status == "error" { Text(f.problema).font(.metis(12)).foregroundStyle(tema.cor("err")) }
                Text("Gasta 1 desenho do seu plano: o GPT \(estudio.fala("pinta as cinco poses numa folha só, a partir da sprite atual. Trocar a sprite tira as poses.", "faz as cinco poses numa folha só, a partir do dot atual. Trocar o dot tira as poses."))").font(.metis(12)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// O desenho em andamento, com o tempo correndo e o Cancelar.
private struct Andamento: View {
    let trabalho: TrabalhoDeSprite
    let cancelar: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            TimelineView(.periodic(from: .now, by: 1)) { Text(trabalho.andamento(agora: $0.date)).font(.metis(12.5)).monospacedDigit().foregroundStyle(tema.cor("mut")) }
            Spacer(minLength: 0)
            BotaoDeTexto(texto: "Cancelar", cor: "mut", acao: cancelar)
        }
    }
}

// MARK: - Efeitos

private struct EfeitosNoEstudio: View {
    let estudio: EstudioEstado
    let corDoAgente: String
    @Environment(\.tema) private var tema

    private static let cores = [("#7fd8ff", "Azul elétrico"), ("#ffd166", "Ouro"), ("#b98cff", "Violeta arcano"), ("#ff7a3d", "Fogo"), ("#6dffb0", "Verde"), ("#ff5d8f", "Rosa")]

    var body: some View {
        let e = estudio.efeitos
        VStack(alignment: .leading, spacing: 10) {
            Titulo(texto: "Efeitos vivos")
            FlowDeAnexos {
                ForEach(Efeito.allCases, id: \.self) { f in
                    PilulaDeEscolha(rotulo: f.rotulo, ligada: e.quais.contains(f), dica: f.dica) { estudio.mudar { $0.quais.formSymmetricDifference([f]) } } marca: {
                        Image(systemName: f.simbolo).font(.system(size: 11, weight: .medium)).foregroundStyle(tema.cor(e.quais.contains(f) ? "acct" : "mut"))
                    }
                }
            }
            if !e.quais.isEmpty {
                HStack(spacing: 10) {
                    PilulaDeEscolha(rotulo: "Cor da pintura", ligada: e.cor.isEmpty, dica: "A cor da magia pintada na sprite; sem ela, a do agente") { estudio.mudar { $0.cor = "" } } marca: { EmptyView() }
                    ForEach([(corDoAgente.lowercased(), "Cor do agente")] + Self.cores, id: \.1) { hex, nome in
                        let ligada = e.cor.lowercased() == hex
                        Button { estudio.mudar { $0.cor = hex } } label: {
                            Circle().fill(Tema.ns(hex).swiftUI).frame(width: 18, height: 18).overlay { if ligada { Circle().stroke(tema.cor("tx"), lineWidth: 2).padding(-3) } }
                        }
                        .buttonStyle(.plain).help(nome).accessibilityLabel(nome).accessibilityAddTraits(ligada ? .isSelected : [])
                    }
                    EscolherCor(cor: Binding(get: { e.cor.nadaSeVazio ?? corDoAgente }, set: { nova in estudio.mudar { $0.cor = nova } }))
                    Spacer(minLength: 8)
                    Segmentado(opcoes: EfeitosVivos.Forca.allCases.map { ($0, $0.rotulo) }, escolhida: Binding(get: { e.forca }, set: { nova in estudio.mudar { $0.forca = nova } }))
                }
            }
            Text(estudio.notaDosEfeitos ?? "A própria tela anima em volta da sprite, sem gastar desenho. Trabalhando estala mais; dormindo quase apaga.")
                .font(.metis(12)).foregroundStyle(tema.cor(estudio.notaDosEfeitos == nil ? "fnt" : "acct")).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - A conversa

private struct ConversaDoEstudio: View {
    let estado: EstadoApp
    let editor: EditorEstado
    @Bindable var estudio: EstudioEstado
    @Environment(\.tema) private var tema
    @FocusState private var escrevendo: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if estudio.mensagens.isEmpty { boasVindas }
                    ForEach(estudio.mensagens) { mensagem($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            .defaultScrollAnchor(estudio.mensagens.isEmpty ? .top : .bottom)
            Rectangle().fill(tema.hair).frame(height: 1)
            compositor.padding(14)
        }
    }

    private var boasVindas: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let modelo = estado.nucleo?.modeloDaSprite(estudio.visual) { ImagemDaSprite(url: modelo, lado: 120).frame(maxWidth: .infinity) }
            Text(estudio.temSprite ? estudio.fala("O próximo pedido ajusta a sprite atual", "O próximo pedido ajusta o dot atual") : estudio.fala("Descreva o personagem", "Faça o dot de pelúcia dele")).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
            Text(estudio.temSprite ? "Diga só o que mudar. Para \(estudio.fala("outro personagem", "outro dot")), escolha “Do zero” embaixo."
                 : estudio.fala("Cabelo, roupa, armadura, cores e o objeto que ele segura. Dá para anexar imagens de referência.", "Descreva a forma, a cor e o acessório, ou parta do que ele já tem. Dá para anexar imagens de referência."))
                .font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(2)
            if estudio.visual == .dots, !estudio.temSprite {
                Button("Fazer com a forma e a cor dele") { estudio.pelucia() }.buttonStyle(BotaoMetis(papel: .primario)).disabled(editor.rascunho.name.vazio).help("Gasta \(custo)")
            }
            Text(estudio.fala("Toda sprite sai neste modelo: corpo inteiro, greco-romana, arte pintada.", "Todo dot sai nesta textura: pelúcia em 3D, olhos pretos brilhantes, sem boca nem mãos.") + " O GPT desenha pelo Codex, com o seu plano.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(2)
        }
    }

    @ViewBuilder
    private func mensagem(_ m: EstudioEstado.Mensagem) -> some View {
        if let texto = m.minha {
            VStack(alignment: .trailing, spacing: 5) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(texto).font(.metis(13)).foregroundStyle(tema.cor("tx")).textSelection(.enabled)
                    if !m.referencias.isEmpty { HStack(spacing: 6) { ForEach(m.referencias, id: \.self) { Referencia(url: $0) } } }
                }
                .padding(.horizontal, 13).padding(.vertical, 9).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 14))
                Text(m.etiqueta).font(.metis(11)).foregroundStyle(tema.cor("fnt"))
            }
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 30)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(m.trabalhos.compactMap { estudio.trabalhos[$0] }) { t in
                    if t.rodando {
                        Andamento(trabalho: t) { estudio.cancelar(t.id) }
                    } else if t.pronto {
                        resposta(t, m)
                    } else {
                        Text(t.problema).font(.metis(12.5)).foregroundStyle(tema.cor(t.error == "cancelado" ? "mut" : "err")).textSelection(.enabled)
                    }
                }
                if let erro = m.erro { CaixaDeErro(texto: erro) }
            }
        }
    }

    private func resposta(_ t: TrabalhoDeSprite, _ m: EstudioEstado.Mensagem) -> some View {
        let usada = estudio.emUso == t.id
        return HStack(alignment: .top, spacing: 12) {
            if let url = estado.nucleo?.imagem(doTrabalho: t.id) {
                Button { estudio.noPalco = t.id } label: {
                    ImagemDaSprite(url: url, lado: 104).padding(5).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(estudio.noPalco == t.id ? tema.cor("acc") : .clear, lineWidth: 2) }
                }
                .buttonStyle(.plain).help("Ver no palco").accessibilityLabel(estudio.fala("Ver a sprite no palco", "Ver o dot no palco"))
            }
            VStack(alignment: .leading, spacing: 8) {
                if let nota = t.note?.nadaSeVazio { Text(nota).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true) }
                Button(usada ? "Em uso" : estudio.fala("Usar esta", "Usar este")) { estudio.usar(t) }.buttonStyle(BotaoMetis(papel: usada ? .normal : .primario)).disabled(usada)
                HStack(spacing: 12) {
                    BotaoDeTexto(texto: "Ajustar") { estudio.ajustar(t.id); escrevendo = true }
                    BotaoDeTexto(texto: "Outra versão") { estudio.outraVersao(m) }
                }
            }
        }
    }

    private var compositor: some View {
        let ideias = EstudioDaSprite.ideias(estudio.visual)
        return VStack(alignment: .leading, spacing: 10) {
            FlowDeAnexos(espaco: 5) {
                ForEach(ideias, id: \.tema) { i in
                    Button { estudio.tema = estudio.tema == i.tema ? nil : i.tema } label: { Chip(texto: i.tema, ligado: estudio.tema == i.tema) }.buttonStyle(.plain)
                }
            }
            if let frases = ideias.first(where: { $0.tema == estudio.tema })?.frases {
                FlowDeAnexos(espaco: 5) {
                    ForEach(frases, id: \.self) { f in
                        PilulaDeEscolha(rotulo: f, ligada: false) { estudio.texto = EstudioDaSprite.juntar(f, a: estudio.texto, cor: estudio.cor); escrevendo = true } marca: { Image(systemName: "plus").font(.system(size: 9, weight: .semibold)).foregroundStyle(tema.cor("fnt")) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if !estudio.referencias.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(estudio.referencias.enumerated()), id: \.offset) { i, url in
                            Referencia(url: url).overlay(alignment: .topTrailing) {
                                Button { estudio.referencias.remove(at: i) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7)) }
                                    .buttonStyle(.plain).offset(x: 5, y: -5).accessibilityLabel("Tirar a referência")
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                TextField(dica, text: $estudio.texto, axis: .vertical).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1...6).focused($escrevendo).onSubmit { estudio.mandar() }
                    .onPasteCommand(of: [.png, .tiff, .jpeg]) { itens in
                        for i in itens { _ = i.loadDataRepresentation(for: .image) { d, _ in if let d { Task { @MainActor in estudio.anexar([d]) } } } }
                    }
                HStack(spacing: 8) {
                    BotaoDeSimbolo(simbolo: "photo.badge.plus", ajuda: "Imagem de referência (também dá para colar ou arrastar)", tamanho: 26) { estudio.escolherArquivos { estudio.anexar($0) } }.disabled(estudio.referencias.count >= EstudioDaSprite.maxReferencias)
                    Segmentado(opcoes: PartidaDaSprite.allCases.filter { ($0 != .atual || estudio.temSprite) && ($0 != .rascunho || !estudio.rascunhos.isEmpty) }.map { ($0, $0 == .atual ? "Atual" : $0.rotulo) }, escolhida: Binding(get: { estudio.partida }, set: { nova in
                        estudio.partida = nova
                        if nova == .rascunho, estudio.base == nil { estudio.base = estudio.noPalco ?? estudio.rascunhos.first?.id }
                    })).help("De onde o desenho parte")
                    Spacer(minLength: 0)
                    BotaoDeEnviar(ligado: !estudio.texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ajuda: "Desenhar (\(custo))") { estudio.mandar() }
                }
            }
            .padding(11).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(tema.cor(escrevendo ? "acc" : "line2"), lineWidth: 1) }
            HStack(spacing: 8) {
                Text(estudio.problema ?? (estudio.desenhando > 0 ? "\(Texto.plural(estudio.desenhando, "desenho", "desenhos")) em andamento, um de cada vez." : "Gasta \(custo)."))
                    .font(.metis(11.5)).foregroundStyle(tema.cor(estudio.problema == nil ? "fnt" : "err"))
                Spacer(minLength: 0)
                Text("Versões").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                Segmentado(opcoes: [(1, "1"), (2, "2"), (3, "3")], escolhida: $estudio.versoes)
            }
        }
    }

    private var custo: String { estudio.versoes == 1 ? "1 desenho do seu plano" : "\(estudio.versoes) desenhos do seu plano" }
    private var dica: String {
        switch estudio.pedido.partida {
        case .atual: estudio.fala("O que mudar na sprite atual?", "O que mudar no dot atual?")
        case .rascunho: "O que mudar no rascunho?"
        case .zero: estudio.fala("Cabelo, roupa, cores e o objeto que segura", "Forma, cor, acessório e jeito")
        }
    }
}

/// Uma imagem anexada (`data:`), pequena.
private struct Referencia: View {
    let url: String
    var body: some View {
        if let dados = url.split(separator: ",").last.flatMap({ Data(base64Encoded: String($0)) }), let imagem = NSImage(data: dados) {
            Image(nsImage: imagem).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Imagem de referência")
        }
    }
}
