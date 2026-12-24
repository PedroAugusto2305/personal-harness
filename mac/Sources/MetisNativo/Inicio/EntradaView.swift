import MetisNucleo
import SwiftUI

/// A Entrada: a lista do que pede você (J e K andam, dois cliques abrem) e, ao lado, o item aberto com a
/// resposta à mão.
struct EntradaView: View {
    let estado: EstadoApp
    let itens: [ItemDaEntrada]
    let editar: (Rotina) -> Void
    @Environment(\.tema) private var tema
    @FocusState private var naLista: Bool

    var body: some View {
        let inicio = estado.inicio
        let mostrados = itens.filter(inicio.filtro.passa)
        let atual = mostrados.first { $0.id == inicio.escolhido } ?? mostrados.first
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Entrada").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx")).lineLimit(1).fixedSize().padding(.trailing, 6)
                    ScrollView(.horizontal) { HStack(spacing: 6) {
                    ForEach(FiltroDaEntrada.allCases, id: \.self) { f in
                        let ligado = inicio.filtro == f
                        Button { inicio.filtro = f } label: {
                            HStack(spacing: 5) {
                                Text(f.rotulo)
                                Text("\(itens.count(where: f.passa))").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt"))
                            }
                            .font(.metis(12, ligado ? .medium : .regular)).foregroundStyle(tema.cor(ligado ? "tx" : "mut")).lineLimit(1).fixedSize()
                            .padding(.horizontal, 9).frame(height: 26).background(ligado ? tema.realce : .clear, in: Capsule()).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    } }
                    .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                }
                if mostrados.isEmpty { vazio } else {
                    ScrollViewReader { rolar in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(mostrados) { item in
                                    LinhaDaEntrada(estado: estado, item: item, aberta: item.id == atual?.id).id(item.id)
                                        .onTapGesture(count: 2) { if let s = item.sessao { estado.tela = .terminal(s.id) } }
                                        .simultaneousGesture(TapGesture().onEnded { inicio.escolhido = item.id; naLista = true })
                                }
                            }
                        }
                        .scrollIndicators(.automatic)
                        .focusable().focusEffectDisabled().focused($naLista)
                        .onKeyPress(characters: .init(charactersIn: "jkJK")) { tecla in
                            andar(tecla.characters.lowercased() == "j" ? 1 : -1, mostrados, atual, rolar)
                        }
                        .onKeyPress(.downArrow) { andar(1, mostrados, atual, rolar) }
                        .onKeyPress(.upArrow) { andar(-1, mostrados, atual, rolar) }
                        .onKeyPress(.return) {
                            guard let s = atual?.sessao else { return .ignored }
                            estado.tela = .terminal(s.id)
                            return .handled
                        }
                        .onAppear { naLista = true }
                    }
                }
            }
            .frame(width: 420, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
            Group {
                if let atual {
                    ItemAberto(estado: estado, item: atual, editar: editar) { inicio.adiar(atual, visiveis: mostrados) }.id(atual.id)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("tudo em dia").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                        Text("Quando um agente pedir você, o pedido abre aqui com a resposta à mão.").font(.metis(14)).foregroundStyle(tema.cor("mut"))
                    }
                    .padding(.top, 44)
                }
            }
            .padding(.leading, 34).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var vazio: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(itens.isEmpty ? "Nada esperando você. Pedidos de aprovação, perguntas dos agentes, entregas e precedentes do Brain aparecem aqui." : "Nada neste filtro.")
                .font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if !estado.inicio.adiados.isEmpty {
                Button("Mostrar os \(estado.inicio.adiados.count) deixados para depois") { estado.inicio.adiados = [] }
                    .buttonStyle(.plain).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("acct"))
            }
        }
        .padding(.top, 6)
    }

    private func andar(_ passo: Int, _ lista: [ItemDaEntrada], _ atual: ItemDaEntrada?, _ rolar: ScrollViewProxy) -> KeyPress.Result {
        guard !lista.isEmpty else { return .ignored }
        let i = lista.firstIndex { $0.id == atual?.id } ?? 0
        let novo = lista[min(lista.count - 1, max(0, i + passo))].id
        estado.inicio.escolhido = novo
        rolar.scrollTo(novo)
        return .handled
    }
}

private struct LinhaDaEntrada: View {
    let estado: EstadoApp
    let item: ItemDaEntrada
    let aberta: Bool
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let agente = item.agente { Busto(agente: agente, estado: estado, tamanho: 42) } else {
                Image(systemName: item.tipo.simbolo).font(.system(size: 16)).foregroundStyle(tema.cor("mut"))
                    .frame(width: 42, height: 42).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(item.quem).font(.metis(12, .medium)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                    Etiqueta(texto: item.tipo.rotulo, cor: tema.cor(item.tipo.cor))
                    Spacer(minLength: 4)
                    Text(Texto.faz(item.ts)).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt"))
                }
                Text(item.titulo).font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                Text(item.trecho).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(aberta ? tema.realce : sobre ? tema.realce.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 13))
        .contentShape(Rectangle()).onHover { sobre = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(aberta ? [.isButton, .isSelected] : .isButton)
    }
}

struct Etiqueta: View {
    let texto: String
    let cor: Color

    var body: some View {
        Text(texto).font(.metis(10.5, .medium)).foregroundStyle(cor).lineLimit(1).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2).background(cor.opacity(0.15), in: Capsule())
    }
}

// MARK: - O item aberto

private struct ItemAberto: View {
    let estado: EstadoApp
    let item: ItemDaEntrada
    let editar: (Rotina) -> Void
    let depois: () -> Void
    @Environment(\.tema) private var tema
    @State private var olhar: OlharDaSessao?
    @State private var resposta = ""

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 26) {
                if let agente = item.agente {
                    SpriteDoAgente(agente: agente, estado: estado, pose: item.tipo.pose, tamanho: 132)
                } else {
                    Image(systemName: item.tipo.simbolo).font(.system(size: 38)).foregroundStyle(tema.cor("acct"))
                        .frame(width: 108, height: 108).background(tema.cor("elev").opacity(0.6), in: RoundedRectangle(cornerRadius: 24))
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(item.quem) · \(item.tipo.rotulo) · \(Texto.faz(item.ts) == "agora" ? "agora" : "há " + Texto.faz(item.ts))").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                    Text(item.titulo).font(.metisTitulo(21)).foregroundStyle(tema.cor("tx")).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if let a = item.aprovacao { aprovacao(a) } else if let p = item.precedente { CartaoDePrecedente(estado: estado, item: p) } else if let r = item.rotina { rotina(r) } else if let s = item.sessao { conversa(s) }
                }
                .frame(maxWidth: 640, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(.top, 12).padding(.trailing, 6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task(id: item.sessao?.status_desde) {
            guard item.aprovacao == nil, let s = item.sessao else { return }
            olhar = try? await estado.nucleo?.olhar(s.id)
        }
    }

    @ViewBuilder
    private func aprovacao(_ a: Aprovacao) -> some View {
        Text("**\(item.quem)** quer agir em **\(a.account ?? "?")**: \(a.summary ?? "")").font(.metis(14)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        Text(a.tool ?? "").font(.metisMono(12)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 10).padding(.vertical, 5).background(tema.realce, in: RoundedRectangle(cornerRadius: 8))
        HStack(spacing: 8) {
            Button("Aprovar") { estado.decidir(a, aprovar: true) }.buttonStyle(BotaoMetis(papel: .primario))
            Button("Recusar") { estado.decidir(a, aprovar: false) }.buttonStyle(BotaoMetis(papel: .normal))
            if let s = item.sessao { Button("Ver a conversa") { estado.tela = .terminal(s.id) }.buttonStyle(BotaoMetis(papel: .fantasma)) }
        }
    }

    @ViewBuilder
    private func rotina(_ r: Rotina) -> some View {
        Text(item.trecho).font(.metis(14)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
        HStack(spacing: 8) {
            Button("Rodar agora") { rodarRotina(r, estado) }.buttonStyle(BotaoMetis(papel: .primario))
            Button("Editar a rotina") { editar(r) }.buttonStyle(BotaoMetis(papel: .normal))
            Button("Depois", action: depois).buttonStyle(BotaoMetis(papel: .fantasma))
        }
    }

    @ViewBuilder
    private func conversa(_ s: Sessao) -> some View {
        if let olhar, !olhar.ultimas.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(olhar.ultimas.suffix(3).enumerated()), id: \.offset) { _, fala in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fala.role == "voce" ? "você" : item.quem).font(.metisMono(10.5)).foregroundStyle(tema.cor(fala.role == "voce" ? "acct" : "fnt"))
                        Text(Texto.corrido(fala.text, 420)).font(.metis(13.5)).foregroundStyle(tema.cor(fala.role == "voce" ? "mut" : "tx")).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
            }
        } else if let olhar, !olhar.linhas.isEmpty {
            Text(olhar.linhas.suffix(10).joined(separator: "\n")).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("term"), in: RoundedRectangle(cornerRadius: 10))
        } else {
            Text(item.trecho).font(.metis(14)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
        }
        HStack(spacing: 8) {
            Button(item.tipo == .entrega ? "Revisar a entrega" : item.tipo == .erro ? "Ver o terminal" : "Abrir a conversa") { estado.tela = .terminal(s.id) }.buttonStyle(BotaoMetis(papel: .primario)).fixedSize()
            Button("Depois", action: depois).buttonStyle(BotaoMetis(papel: .fantasma)).fixedSize()
            Spacer(minLength: 0)
            // Com pouca largura sai a dica mais curta, e não uma cortada no meio.
            ViewThatFits(in: .horizontal) {
                Text("J K navega · dois cliques abrem").fixedSize()
                Text("J K navega").fixedSize()
                Color.clear.frame(width: 0, height: 1)
            }
            .font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt"))
        }
        if s.viva {
            HStack(spacing: 8) {
                TextField("Responder a \(item.quem)…", text: $resposta, axis: .vertical).textFieldStyle(.plain).font(.metis(13)).lineLimit(1...5).onSubmit { responder(s) }
                BotaoDeEnviar(ligado: !resposta.isEmpty, ajuda: "Enviar a resposta") { responder(s) }
            }
            .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func responder(_ s: Sessao) {
        let texto = resposta.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty else { return }
        estado.pedir { nucleo in
            try await nucleo.mensagem(s.id, texto)
            resposta = ""
            estado.avisarAqui("Mandado para \(item.quem).")
        }
    }
}

@MainActor
func rodarRotina(_ rotina: Rotina, _ estado: EstadoApp) {
    estado.pedir { nucleo in
        let run = try await nucleo.rodarRotina(rotina.id)
        estado.avisarAqui(run.status == "erro" ? "Erro: \(run.detail)" : "\(rotina.name) abriu num terminal.")
    }
}

/// Um precedente de outro projeto: aceitar vira decisão no projeto alvo; dá para editar antes (`SuggestionCard.tsx`).
struct CartaoDePrecedente: View {
    let estado: EstadoApp
    let item: Precedente
    @Environment(\.tema) private var tema
    @State private var editando = false
    @State private var titulo: String
    @State private var resumo: String
    @State private var fazendo = false

    init(estado: EstadoApp, item: Precedente) {
        self.estado = estado
        self.item = item
        _titulo = State(initialValue: item.title)
        _resumo = State(initialValue: item.resumo)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Text("para \(item.target_project) · de").foregroundStyle(tema.cor("fnt"))
                Button(item.source_project) { estado.abrirNota(item.source_title) }.buttonStyle(.plain).foregroundStyle(tema.cor("acct")).help("Abrir a nota de origem: \(item.source_title)")
            }
            .font(.metisMono(11.5))
            if editando {
                TextField("Título da decisão", text: $titulo, axis: .vertical).textFieldStyle(.plain).font(.metis(13.5, .medium)).campo(tema)
                TextField("Resumo da decisão", text: $resumo, axis: .vertical).textFieldStyle(.plain).font(.metis(13)).lineLimit(3...8).campo(tema)
            } else {
                Text(resumo).font(.metis(13.5)).foregroundStyle(tema.cor("tx")).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Text("**Por quê:** \(item.motivo)").font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Aceitar como decisão") {
                    fazer { nucleo in
                        let feito = try await nucleo.aceitar(item.id, titulo: titulo.trimmingCharacters(in: .whitespacesAndNewlines), resumo: resumo.trimmingCharacters(in: .whitespacesAndNewlines))
                        estado.avisarAqui("Virou decisão em \(feito.target_project): \(feito.title)")
                    }
                }
                .buttonStyle(BotaoMetis(papel: .primario)).disabled(fazendo || titulo.isEmpty || resumo.isEmpty)
                Button(editando ? "Pronto" : "Editar") { editando.toggle() }.buttonStyle(BotaoMetis(papel: .normal))
                Button("Recusar") { fazer { _ = try await $0.recusar(item.id) } }.buttonStyle(BotaoMetis(papel: .fantasma)).disabled(fazendo)
            }
        }
    }

    private func fazer(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        fazendo = true
        estado.pedir { nucleo in
            defer { fazendo = false }
            try await acao(nucleo)
            estado.inicio.precedentes.removeAll { $0.id == item.id }
        }
    }
}

extension View {
    /// O fundo de um campo de texto da casa.
    func campo(_ tema: Tema) -> some View {
        padding(.horizontal, 11).padding(.vertical, 8).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(tema.cor("line2"), lineWidth: 1))
    }
}

/// O pedido de aprovação que flutua sobre as outras telas (`ApprovalCard.tsx`).
struct CartaoDeAprovacao: View {
    let estado: EstadoApp
    let pedido: Aprovacao
    @Environment(\.tema) private var tema

    var body: some View {
        let sessao = pedido.session.flatMap { estado.sessoes[$0] }
        let agente = sessao?.agent.flatMap { id in estado.agentes.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let agente { Busto(agente: agente, estado: estado, tamanho: 34) }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(pedido.who ?? "Um agente") pede aprovação").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                    Text([pedido.account, pedido.tool].compactMap { $0?.nadaSeVazio }.joined(separator: " · ")).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                }
            }
            if let resumo = pedido.summary, !resumo.isEmpty { Text(resumo).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineLimit(5).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Button("Aprovar") { estado.decidir(pedido, aprovar: true) }.buttonStyle(BotaoMetis(papel: .primario))
                Button("Recusar") { estado.decidir(pedido, aprovar: false) }.buttonStyle(BotaoMetis(papel: .normal))
                if let sessao { Button("Ver a conversa") { estado.tela = .terminal(sessao.id) }.buttonStyle(BotaoMetis(papel: .fantasma)) }
                Spacer(minLength: 0)
                if estado.aprovacoes.count > 1 { Text("mais \(estado.aprovacoes.count - 1)").font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
            }
        }
        .padding(16).frame(width: 380, alignment: .leading)
        .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tema.cor("wait").opacity(0.5), lineWidth: 1))
        .compositingGroup().shadow(color: .black.opacity(0.35), radius: 22, y: 8)
    }
}
