import MetisNucleo
import SwiftUI

/// O Início (etapa 7a, o `TodayView.tsx`): a ágora com quem está em ação, a Entrada com o que pede você e a
/// resposta à mão, e o panorama (projetos por estágio, Brain, rotinas, uso dos planos e conectores).
struct InicioTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var editando: Rotina?

    var body: some View {
        let inicio = estado.inicio
        let mesas = estado.agentes.map { MesaDoAgente.de($0, sessoes: Array(estado.sessoes.values), eventos: estado.atividade, rotinas: inicio.rotinas) }
        let todos = Entrada.montar(aprovacoes: estado.aprovacoes, sessoes: Array(estado.sessoes.values), agentes: estado.agentes,
                                   eventos: estado.atividade, hoje: inicio.hoje, precedentes: inicio.precedentes)
        let itens = todos.filter { !inicio.adiados.contains($0.id) }
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Agora(estado: estado, mesas: mesas, itens: itens)
                    EntradaView(estado: estado, itens: itens, editar: { editando = $0 })
                        .frame(height: itens.isEmpty ? 190 : min(560, max(350, CGFloat(itens.count) * 80 + 50)))
                        .padding(.top, 18)
                    Text("Panorama").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).padding(.top, 26).padding(.bottom, 12)
                    QuadroDeProjetos(estado: estado)
                    Rodape(estado: estado, largura: g.size.width - 56, editar: { editando = $0 })
                }
                .padding(.horizontal, 28).padding(.top, 42).padding(.bottom, 28)
            }
            .defaultScrollAnchor(estado.pedido.noFim ? .bottom : .top)
        }
        .onAppear { inicio.adiados = [] }
        .task(id: Chave(estado, .rotinas)) {
            while !Task.isCancelled {
                await inicio.lerRotinas(estado.nucleo)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: Chave(estado, .brain)) { await inicio.lerProjetos(estado.nucleo) }
        .task(id: Chave(estado, .precedentes)) { await inicio.lerPrecedentes(estado.nucleo) }
        .sheet(item: $editando) { EditorDeRotina(estado: estado, rotina: $0).environment(\.tema, tema) }
    }
}

/// Relê quando o núcleo troca ou quando o assunto muda nele.
struct Chave: Hashable {
    let nucleo: String?
    let vez: Int

    @MainActor init(_ estado: EstadoApp, _ assunto: Evento.Assunto) {
        nucleo = estado.nucleo?.runtime.token
        vez = estado.mudancas[assunto] ?? 0
    }
}

extension ItemDaEntrada.Tipo {
    /// O estado da sprite de quem pede.
    var pose: String {
        switch self {
        case .aprovacao, .pergunta: "waiting"
        case .erro: "error"
        case .entrega: "done"
        case .rotina, .precedente: "idle"
        }
    }

    var simbolo: String { self == .precedente ? "brain" : self == .rotina ? "clock" : "terminal" }
}

// MARK: - A ágora

private struct Agora: View {
    let estado: EstadoApp
    let mesas: [MesaDoAgente]
    let itens: [ItemDaEntrada]
    @Environment(\.tema) private var tema
    @State private var captura = ""
    @State private var mandando = false

    var body: some View {
        let (noPalco, descansando) = MesaDoAgente.palco(mesas)
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.everyMinute) { t in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Texto.dia(t.date)) · \(Texto.hora(t.date))").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                        Text("\(Texto.saudacao(t.date)), Pedro.").font(.metisTitulo(30, .bold)).foregroundStyle(tema.cor("tx"))
                    }
                }
                Text(Entrada.resumo(trabalhando: mesas.count { $0.estado == "working" }, itens: itens,
                                    conversas: estado.sessoesVivas.count { $0.kind != "shell" }, acoes: estado.inicio.projetos.reduce(0) { $0 + $1.abertas }))
                    .font(.metis(14)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                if let e = estado.inicio.hoje?.study, !e.rest_day {
                    Label("\(Int(e.today.rounded())) min de estudo hoje (piso \(Int(e.floor)))" + (e.risk ? " · ontem ficou abaixo do piso" : ""), systemImage: "graduationcap")
                        .font(.metis(12)).foregroundStyle(tema.cor(e.risk ? "warn" : "fnt")).padding(.top, 10)
                }
                Spacer(minLength: 14)
                HStack(spacing: 8) {
                    TextField("Mande para o Hermes: vira tarefa, lembrete ou nota", text: $captura).textFieldStyle(.plain).font(.metis(13)).onSubmit(mandar)
                    Text("⌥ espaço").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).help("Atalho global da captura rápida")
                    BotaoDeEnviar(ligado: !captura.isEmpty && !mandando, ajuda: "Enviar para o Hermes", acao: mandar)
                }
                .padding(.leading, 14).padding(.trailing, 5).frame(height: 40)
                .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
            }
            .frame(maxWidth: 440, alignment: .leading).padding(.leading, 26).padding(.vertical, 24)
            .layoutPriority(1)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 14) {
                    if !descansando.isEmpty {
                        Button { estado.tela = .agentes } label: {
                            Label(Texto.lista(descansando.prefix(3).map(\.agente.name) + (descansando.count > 3 ? ["mais \(descansando.count - 3)"] : [])) + (descansando.count == 1 ? " descansa" : " descansam"), systemImage: "moon")
                                .lineLimit(1)
                        }
                        .help("Abrir a Casa dos agentes")
                    }
                    Button("HOME") { estado.abrirNota("HOME") }.help("Abrir a nota HOME do Brain")
                }
                .buttonStyle(.plain).font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.top, 18).padding(.trailing, 22)
                Spacer(minLength: 10)
                if mesas.isEmpty {
                    Button("Nenhum agente ainda. Crie o primeiro na Casa dos agentes.") { estado.tela = .agentes }
                        .buttonStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("mut")).padding(26)
                } else {
                    HStack(alignment: .bottom, spacing: 4) { ForEach(noPalco) { Ator(estado: estado, mesa: $0) } }.padding(.trailing, 18)
                }
            }
        }
        .frame(minHeight: 252)
        .background(alignment: .bottom) {
            // O chão em que os agentes pisam: some à esquerda, antes do texto.
            LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: tema.cor("elev").opacity(0.6), location: 0.62)], startPoint: .leading, endPoint: .trailing).frame(height: 44)
        }
        .background(tema.cor("bar"))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func mandar() {
        let texto = captura.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty, !mandando else { return }
        mandando = true
        estado.pedir { nucleo in
            defer { mandando = false }
            let resposta = try await nucleo.capturar(texto)
            captura = ""
            estado.avisarAqui(resposta.isEmpty ? "Mandado para o Hermes." : resposta)
        }
    }
}

private struct Ator: View {
    let estado: EstadoApp
    let mesa: MesaDoAgente
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        Button {
            if let s = mesa.sessao, s.viva { estado.tela = .terminal(s.id) } else { estado.tela = .agentes }
        } label: {
            VStack(spacing: 6) {
                Text(mesa.balao).font(.metis(11)).foregroundStyle(tema.cor(mesa.estado == "waiting" ? "onacc" : "tx")).lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(tema.cor(mesa.estado == "waiting" ? "wait" : mesa.estado == "error" ? "err" : "elev"), in: RoundedRectangle(cornerRadius: 9))
                SpriteDoAgente(agente: mesa.agente, estado: estado, pose: mesa.estado, tamanho: 104)
                    .scaleEffect(sobre ? 1.04 : 1, anchor: .bottom).animation(.easeOut(duration: 0.15), value: sobre)
                HStack(spacing: 6) {
                    Circle().fill(tema.cor(corDaPose(mesa.estado))).frame(width: 7, height: 7)
                    Text(mesa.agente.name).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                }
                .frame(height: 34)
            }
            .frame(width: 128).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { sobre = $0 }
        .help("\(mesa.agente.name), \(mesa.situacao)\n\(mesa.mensagem)")
        .accessibilityLabel("\(mesa.agente.name), \(mesa.situacao)")
    }
}

func corDaPose(_ estado: String) -> String { ["waiting": "wait", "working": "run", "done": "ok", "error": "err"][estado] ?? "fnt" }

/// O agente de corpo inteiro na pose do estado (v1.12.0). Os efeitos vivos em volta chegam com a tela de
/// Agentes (etapa 9). Sem sprite, o busto.
struct SpriteDoAgente: View {
    let agente: Agente
    let estado: EstadoApp
    let pose: String
    let tamanho: CGFloat

    var body: some View {
        if let url = estado.nucleo?.sprite(agente: agente, estado: pose) {
            AsyncImage(url: url) { $0.resizable().interpolation(.high).scaledToFit() } placeholder: { Color.clear }
                .frame(width: tamanho, height: tamanho, alignment: .bottom)
        } else {
            Busto(agente: agente, estado: estado, tamanho: tamanho * 0.72).frame(width: tamanho, height: tamanho, alignment: .bottom)
        }
    }
}

struct BotaoDeEnviar: View {
    let ligado: Bool
    let ajuda: String
    let acao: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        Button(action: acao) {
            Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(tema.cor(ligado ? "onacc" : "fnt"))
                .frame(width: 30, height: 30).background(tema.cor(ligado ? "acc" : "elev"), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain).disabled(!ligado).help(ajuda).accessibilityLabel(ajuda)
    }
}
