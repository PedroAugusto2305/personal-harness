import MetisNucleo
import SwiftUI

/// Uma tarefa no quadro: o projeto, a prioridade, o que o agente está fazendo, as subtarefas e quem está nela.
struct CartaoDeTarefa: View {
    let estado: EstadoApp
    let tarefa: Tarefa
    let item: ItemDoAuto?
    /// O estado dela no lote, se ela está num.
    var parte: Lote.Parte.Estado?
    @Environment(\.tema) private var tema
    @State private var sobre = false
    @State private var aberto = false
    @State private var rotulos: String?
    @State private var subtarefa = ""

    private var kanban: KanbanEstado { estado.kanban }
    private var concluida: Bool { tarefa.state == .concluida }

    var body: some View {
        let motivo = kanban.escolhendo ? kanban.porQueNao(tarefa, item) : nil
        let escolhida = kanban.escolhidas.contains(tarefa.chave)
        VStack(alignment: .leading, spacing: 10) {
            topo(escolhida: escolhida, motivo: motivo)
            Text(EmLinha.ler(tarefa.titulo)).font(.metis(13.5, .medium)).lineSpacing(2).foregroundStyle(tema.cor(concluida ? "mut" : "tx")).tint(tema.cor("acct"))
                .strikethrough(tarefa.cancelled).lineLimit(aberto ? nil : 3).fixedSize(horizontal: false, vertical: true)
            detalhes
            etiquetas
            aoVivo
            subtarefas
            pe
        }
        .overlay(alignment: .topTrailing) { if sobre && !kanban.escolhendo { ferramentas } }
        .modifier(FundoDeCartao(marcado: escolhida || kanban.cursor == tarefa.chave, aviso: item?.status == .erro))
        .opacity(motivo != nil && !escolhida ? 0.5 : 1)
        .onHover { sobre = $0 }
        .onTapGesture {
            kanban.cursor = tarefa.chave
            if !kanban.escolhendo { kanban.aberta = tarefa.chave } else if escolhida || motivo == nil { kanban.alternarEscolha(tarefa.chave) }
        }
        .contextMenu { MenuDoCartao(estado: estado, tarefa: tarefa, item: item, subtarefasAbertas: $aberto) { rotulos = tarefa.etiquetas.joined(separator: " ") } }
        .draggable(tarefa.chave) {
            Text(Texto.limpo(tarefa.titulo)).font(.metis(12.5, .medium)).lineLimit(1).frame(maxWidth: 260).padding(10).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 9))
        }
        .id(tarefa.chave)
        .accessibilityElement(children: .contain).accessibilityLabel(Texto.limpo(tarefa.titulo))
    }

    private func topo(escolhida: Bool, motivo: String?) -> some View {
        HStack(spacing: 7) {
            if kanban.escolhendo {
                Image(systemName: escolhida ? "checkmark.square.fill" : "square").font(.system(size: 14)).foregroundStyle(tema.cor(escolhida ? "acc" : "fnt")).help(motivo ?? "Entra no lote")
            }
            PontoDoProjeto(nome: tarefa.projeto).foregroundStyle(tema.cor("mut"))
            Spacer(minLength: 4)
            if let p = tarefa.prioridade, p != .normal {
                Label(p.rotulo.lowercased(), systemImage: "flag.fill").labelStyle(.titleAndIcon).font(.metis(12, .semibold)).foregroundStyle(tema.cor(p.cor)).fixedSize().help("Prioridade \(p.rotulo.lowercased())")
            }
            Text("#\(tarefa.n)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).help("id \(tarefa.id)")
        }
        .font(.metis(12)).frame(minHeight: 18)
    }

    /// As ações do cartão, por cima da prioridade e do número, com o mouse em cima.
    private var ferramentas: some View {
        HStack(spacing: 2) {
            if !concluida {
                let pode = kanban.temPasta(tarefa)
                BotaoDeSimbolo(simbolo: "bolt", ajuda: pode ? "Rodar sozinha (coluna Auto)" : "O projeto não tem diretorio: na nota") { kanban.pedirParaRodar(tarefa) }.disabled(!pode)
                BotaoDeSimbolo(simbolo: "play", ajuda: pode ? "Executar agora com \(kanban.jeito.valido(estado.agentes).resumo(estado.agentes)): o pedido vai para a barra" : "O projeto não tem diretorio: na nota") { kanban.executar(tarefa) }.disabled(!pode)
            }
            MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais ações") {
                MenuDoCartao(estado: estado, tarefa: tarefa, item: item, subtarefasAbertas: $aberto) { rotulos = tarefa.etiquetas.joined(separator: " ") }
            }
        }
        .padding(2).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9))
        .background { LinearGradient(colors: [.clear, tema.cor("bg")], startPoint: .leading, endPoint: .trailing).frame(width: 24).offset(x: -50) }
        .offset(x: 4, y: -5)
    }

    @ViewBuilder
    private var detalhes: some View {
        let entrega = tarefa.entrega ?? "", comentarios = tarefa.comentarios ?? 0, anexos = tarefa.anexos ?? 0
        if !entrega.isEmpty || !(tarefa.descricao ?? "").isEmpty || comentarios + anexos > 0 {
            HStack(spacing: 11) {
                if !entrega.isEmpty { Label(Kanban.diaMes(entrega), systemImage: "calendar").foregroundStyle(tema.cor(tarefa.atrasada() ? "err" : "fnt")).help(tarefa.atrasada() ? "Entrega atrasada" : "Entrega") }
                if !(tarefa.descricao ?? "").isEmpty { Image(systemName: "text.alignleft").help("Tem descrição") }
                if anexos > 0 { Label("\(anexos)", systemImage: "paperclip").help(Texto.plural(anexos, "anexo", "anexos")) }
                if comentarios > 0 { Label("\(comentarios)", systemImage: "bubble.left").help(Texto.plural(comentarios, "comentário", "comentários")) }
            }
            .labelStyle(Junto()).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
        }
    }

    @ViewBuilder
    private var etiquetas: some View {
        if let texto = rotulos {
            CampoCurto(dica: "rótulos separados por espaço (ex.: bug front)", texto: Binding { texto } set: { rotulos = $0 }) {
                rotulos = nil
                let novos = Kanban.rotulosDe(texto)
                if novos != tarefa.etiquetas { kanban.mudar { try await $0.rotular(tarefa, novos) } }
            } desistir: { rotulos = nil }
        } else if !tarefa.etiquetas.isEmpty {
            FlowDeAnexos(espaco: 5) {
                ForEach(tarefa.etiquetas, id: \.self) { r in
                    Rotulo(nome: r, ligado: kanban.rotulos.contains(r)) { kanban.rotulos = kanban.rotulos.contains(r) ? kanban.rotulos.filter { $0 != r } : kanban.rotulos + [r] }
                }
            }
        }
    }

    @ViewBuilder
    private var aoVivo: some View {
        if let v = Kanban.aoVivo(tarefa, item: item, noLote: parte) {
            let linha = HStack(spacing: 7) {
                PontoVivo(cor: tema.cor(v.cor), vivo: v.vivo)
                Text(v.texto).font(.metisMono(11)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(tema.cor(v.cor)).padding(.horizontal, 9).frame(height: 28).background(tema.cor("bar"), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            if let id = item?.sessao, !id.isEmpty {
                Button { estado.verTerminal(id) } label: { linha }.buttonStyle(.plain).help("Ver o terminal")
            } else {
                linha.help(item?.erro ?? "")
            }
        }
    }

    @ViewBuilder
    private var subtarefas: some View {
        if tarefa.subtasks_total > 0 {
            Button { withAnimation(.easeOut(duration: 0.15)) { aberto.toggle() } } label: {
                Segmentacao(feitas: tarefa.subtasks_done, total: tarefa.subtasks_total, cor: tema.cor(["em-andamento": "run", "em-teste": "ok", "concluida": "fnt"][tarefa.state.rawValue] ?? "acc")).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(aberto ? "Esconder as subtarefas" : "Ver as subtarefas")
        }
        if aberto {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(tarefa.subtarefas ?? []) { s in
                    Button { kanban.mudar { try await $0.marcar(tarefa, s.indice, !s.feita) } } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Image(systemName: s.feita ? "checkmark.circle.fill" : "circle").font(.system(size: 12)).foregroundStyle(tema.cor(s.feita ? "ok" : "fnt"))
                            Text(EmLinha.ler(s.texto)).font(.metis(12.5)).foregroundStyle(tema.cor(s.feita ? "fnt" : "tx")).strikethrough(s.feita).multilineTextAlignment(.leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(s.texto), \(s.feita ? "feita" : "por fazer")")
                }
                CampoCurto(dica: "+ subtarefa", texto: $subtarefa, focar: tarefa.subtasks_total == 0) {
                    let texto = subtarefa.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !texto.isEmpty else { return }
                    subtarefa = ""
                    kanban.mudar { try await $0.novaSubtarefa(tarefa, texto) }
                } desistir: { aberto = false }
            }
        }
    }

    private var pe: some View {
        HStack(spacing: 8) {
            if let item, item.status != .cancelado {
                QuemRoda(estado: estado, jeito: item.jeito)
                Text(item.jeito.quem(estado.agentes)).foregroundStyle(tema.cor("mut")).lineLimit(1)
            } else {
                RoundedRectangle(cornerRadius: 8).strokeBorder(tema.cor("line2"), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(width: 24, height: 24)
                Text("sem agente").foregroundStyle(tema.cor("fnt"))
            }
            Spacer(minLength: 0)
            if tarefa.state == .emTeste {
                Button("Revisar") { kanban.aberta = tarefa.chave }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
                    .padding(.horizontal, 10).frame(height: 25).overlay { RoundedRectangle(cornerRadius: 8).stroke(tema.cor("acc").opacity(0.5), lineWidth: 1) }.help("Abrir o cartão para revisar")
            }
            if let item, item.status == .rodando, item.inicio > 0 {
                TimelineView(.everyMinute) { t in Text(Kanban.desde(item.inicio, agora: t.date)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")) }
            } else if concluida, !tarefa.done_on.isEmpty {
                Text(Kanban.diaCurto(tarefa.done_on)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            }
        }
        .font(.metis(12)).frame(minHeight: 26)
    }
}

/// O ícone colado no texto (o `Label` do sistema deixa um vão largo).
struct Junto: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon; configuration.title } }
}

/// O mesmo menu no clique direito e no "…" do cartão.
struct MenuDoCartao: View {
    let estado: EstadoApp
    let tarefa: Tarefa
    let item: ItemDoAuto?
    @Binding var subtarefasAbertas: Bool
    let editarRotulos: () -> Void

    var body: some View {
        let kanban = estado.kanban!, rodando = item?.status == .rodando, pode = kanban.temPasta(tarefa)
        Button("Abrir o cartão") { kanban.aberta = tarefa.chave }
        if tarefa.state != .concluida {
            Button("Executar agora") { kanban.executar(tarefa) }.disabled(!pode)
            Button("Rodar sozinha (Auto)…") { kanban.pedirParaRodar(tarefa) }.disabled(!pode || item?.vivo == true)
        }
        if let id = item?.sessao, !id.isEmpty { Button("Ver o terminal") { estado.verTerminal(id) } }
        Divider()
        Button("Rótulos…", action: editarRotulos)
        Button(subtarefasAbertas ? "Esconder as subtarefas" : tarefa.subtasks_total > 0 ? "Ver as subtarefas" : "Adicionar subtarefa") { subtarefasAbertas.toggle() }
        Divider()
        ForEach(EstadoDaTarefa.allCases.filter { $0 != tarefa.state }) { e in Button("Mover para \(e.rotulo)") { kanban.mover(tarefa, para: e) }.disabled(rodando) }
        Divider()
        Button("Abrir a nota do projeto") { estado.abrirNota(tarefa.projeto) }
        Divider()
        Button("Excluir…", role: .destructive) { kanban.excluindo = tarefa }.disabled(rodando)
    }
}

/// O cartão na fila do Auto: quem vai rodar, com o quê, e tirar da fila.
struct CartaoNaFila: View {
    let estado: EstadoApp
    let tarefa: Tarefa
    let item: ItemDoAuto
    @Environment(\.tema) private var tema

    var body: some View {
        let kanban = estado.kanban!
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                PontoDoProjeto(nome: tarefa.projeto).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                Spacer(minLength: 4)
                Text("#\(tarefa.n)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            }
            Text(EmLinha.ler(tarefa.titulo)).font(.metis(13.5, .medium)).lineSpacing(2).foregroundStyle(tema.cor("tx")).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                QuemRoda(estado: estado, jeito: item.jeito)
                Text(item.jeito.resumo(estado.agentes)).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1).help(item.jeito.resumo(estado.agentes))
                Spacer(minLength: 0)
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Tirar da fila") { kanban.tirarDaFila(item) }
            }
        }
        .modifier(FundoDeCartao(marcado: kanban.cursor == tarefa.chave))
        .onTapGesture { kanban.aberta = tarefa.chave }
        .contextMenu {
            Button("Abrir o cartão") { kanban.aberta = tarefa.chave }
            Button("Tirar da fila") { kanban.tirarDaFila(item) }
        }
        .id(tarefa.chave)
    }
}
