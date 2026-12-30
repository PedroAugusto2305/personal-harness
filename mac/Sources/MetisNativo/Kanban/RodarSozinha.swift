import MetisNucleo
import SwiftUI

/// Quem roda, com que modelo e força, com que permissão e onde. O jeito escolhido fica para as próximas.
struct PainelDeRodar: View {
    let estado: EstadoApp
    @Binding var jeito: JeitoDeRodar
    /// No lote, cada tarefa roda sempre numa worktree.
    var escolheOnde = true
    @Environment(\.tema) private var tema

    var body: some View {
        let agente = estado.agentes.first { $0.id == jeito.agente }
        let conta = agente?.account ?? "", modelos = estado.modelos(jeito.cli, conta: conta)
        VStack(alignment: .leading, spacing: 14) {
            FlowDeAnexos(espaco: 6) {
                ForEach(["claude", "codex"], id: \.self) { cli in
                    opcao(JeitoDeRodar(cli: cli), cli == "claude" ? "Claude Code" : "Codex", ligada: jeito.agente.isEmpty && jeito.cli == cli) { jeito.cli = cli; jeito.agente = ""; jeito.modelo = "" }
                }
                ForEach(estado.agentes.filter { $0.cli == "claude" || $0.cli == "codex" }) { a in
                    opcao(JeitoDeRodar(cli: a.cli!, agente: a.id), a.name, ligada: jeito.agente == a.id) { jeito.agente = a.id; jeito.cli = a.cli!; jeito.modelo = "" }.help(a.description ?? "")
                }
            }
            HStack(alignment: .top, spacing: 14) {
                escolha("Modelo", $jeito.modelo, jeito.opcoesDeModelo(modelos, agente: agente))
                escolha("Raciocínio", $jeito.esforco, jeito.opcoesDeForca(modelos, agente: agente))
            }
            if modelos?.foraDaLista(jeito.modelo) == true { AvisoDeModelo(modelo: jeito.modelo) }
            escolha("Permissões", $jeito.permissao, JeitoDeRodar.permissoes.map { ($0.valor, $0.rotulo) })
            if escolheOnde {
                HStack(spacing: 8) {
                    lugar("worktree", "Worktree git", "cópia de trabalho separada")
                    lugar("pasta", "Pasta do projeto", "usa a pasta que já existe")
                }
            }
        }
        .font(.metis(13)).foregroundStyle(tema.cor("tx"))
        .task(id: "\(jeito.cli)/\(conta)") { await estado.lerModelos(jeito.cli, conta: conta) }
        .onChange(of: "\(jeito.cli)/\(jeito.agente)/\(jeito.modelo)/\(modelos == nil)") { jeito = jeito.comForcaAceita(modelos, agente: agente) }
    }

    private func opcao(_ quem: JeitoDeRodar, _ nome: String, ligada: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 7) {
                QuemRoda(estado: estado, jeito: quem, tamanho: 20)
                Text(nome).font(.metis(12.5, .medium)).foregroundStyle(tema.cor(ligada ? "tx" : "mut"))
            }
            .padding(.leading, 6).padding(.trailing, 11).frame(height: 32)
            .background(ligada ? tema.cor("acc").opacity(0.18) : tema.realce, in: RoundedRectangle(cornerRadius: 9))
            .overlay { if ligada { RoundedRectangle(cornerRadius: 9).stroke(tema.cor("acc"), lineWidth: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
    }

    private func escolha(_ nome: String, _ valor: Binding<String>, _ opcoes: [(valor: String, rotulo: String)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(nome).font(.metis(12)).foregroundStyle(tema.cor("mut"))
            Picker(nome, selection: valor) { ForEach(opcoes, id: \.valor) { Text($0.rotulo).tag($0.valor) } }.labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lugar(_ valor: String, _ nome: String, _ detalhe: String) -> some View {
        let ligado = jeito.onde == valor
        return Button { jeito.onde = valor } label: {
            HStack(spacing: 10) {
                Image(systemName: ligado ? "largecircle.fill.circle" : "circle").foregroundStyle(tema.cor(ligado ? "acc" : "fnt"))
                VStack(alignment: .leading, spacing: 1) {
                    Text(nome).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx"))
                    Text(detalhe).font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                }
                Spacer(minLength: 0)
            }
            .padding(10).background(ligado ? tema.cor("acc").opacity(0.1) : tema.realce.opacity(0.6), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligado ? .isSelected : [])
    }
}

/// A linha com o projeto, o número e o texto da tarefa, nos diálogos.
private struct LinhaDaTarefa: View {
    let tarefa: Tarefa
    var ordem: Int?
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 9) {
            if let ordem { Text("\(ordem).").font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")) }
            PontoDoProjeto(nome: tarefa.projeto).font(.metis(12)).foregroundStyle(tema.cor("mut")).fixedSize()
            Text("#\(tarefa.n)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            Text(Texto.limpo(tarefa.titulo)).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

/// "Rodar sozinha": escolhe quem roda e põe na fila do Auto.
struct RodarSozinha: View {
    let estado: EstadoApp
    let tarefa: Tarefa
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar

    var body: some View {
        @Bindable var kanban = estado.kanban!
        VStack(alignment: .leading, spacing: 16) {
            Label("Rodar sozinha", systemImage: "bolt.fill").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
            LinhaDaTarefa(tarefa: tarefa).padding(11).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 10))
            PainelDeRodar(estado: estado, jeito: $kanban.jeito)
            Text("Ela entra na fila e vai para Em teste quando o agente terminar. O jeito escolhido fica guardado para as próximas.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button("Pôr na fila") { kanban.porNaFila(tarefa); fechar() }.buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 540).background(tema.cor("bg")).tint(tema.cor("acc"))
        .onAppear { kanban.jeito = kanban.jeito.valido(estado.agentes) }
    }
}

/// "Rodar em lote": as tarefas escolhidas ao mesmo tempo e um orquestrador que junta tudo.
struct RodarEmLote: View {
    let estado: EstadoApp
    let tarefas: [Tarefa]
    @State private var pedido: PedidoDeLote
    @State private var comecando = false
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar

    init(estado: EstadoApp, tarefas: [Tarefa]) {
        self.estado = estado
        self.tarefas = tarefas
        _pedido = State(initialValue: PedidoDeLote(projeto: tarefas.first?.projeto ?? "", tarefas: tarefas.map(\.id), jeito: estado.kanban.jeito.valido(estado.agentes)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Rodar em lote", systemImage: "arrow.triangle.merge").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
            Text("As \(tarefas.count) tarefas rodam ao mesmo tempo, cada uma na sua worktree. Um orquestrador junta o trabalho conforme terminam e só no fim leva tudo ao main, depois de rodar a suíte. Conflito que ele não resolve espera a sua decisão, e nada vai para o GitHub.")
                .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) { ForEach(Array(tarefas.enumerated()), id: \.element.chave) { i, t in LinhaDaTarefa(tarefa: t, ordem: i + 1) } }
                .padding(12).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 10))
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 9) {
                linha("Integração") {
                    Picker("Integração", selection: $pedido.estrategia) {
                        Text("À medida que cada uma termina").tag("ao-terminar")
                        Text("Só quando todas terminarem, na ordem acima").tag("no-fim")
                    }
                }
                linha("Ao mesmo tempo") {
                    Picker("Ao mesmo tempo", selection: $pedido.paralelo) { ForEach(1...min(4, max(1, tarefas.count)), id: \.self) { Text("\($0) por vez").tag($0) } }
                }
                linha("Orquestrador") {
                    HStack(spacing: 8) {
                        Picker("Orquestrador", selection: orquestrador) {
                            Text("Claude Code").tag("claude")
                            Text("Codex").tag("codex")
                            ForEach(estado.agentes.filter { $0.cli == "claude" || $0.cli == "codex" }) { Text($0.name).tag("a:\($0.id)") }
                        }
                        let agente = estado.agentes.first { $0.id == pedido.orquestrador.agente }, conta = agente?.account ?? ""
                        Picker("Modelo do orquestrador", selection: $pedido.orquestrador.modelo) {
                            ForEach(pedido.orquestrador.opcoesDeModelo(estado.modelos(pedido.orquestrador.cli, conta: conta), agente: agente), id: \.valor) { Text($0.rotulo).tag($0.valor) }
                        }
                        .task(id: "\(pedido.orquestrador.cli)/\(conta)") { await estado.lerModelos(pedido.orquestrador.cli, conta: conta) }
                    }
                }
            }
            DisclosureGroup("Agente das tarefas: \(pedido.jeito.resumo(estado.agentes))") { PainelDeRodar(estado: estado, jeito: $pedido.jeito, escolheOnde: false).padding(.top, 10) }
                .font(.metis(13)).foregroundStyle(tema.cor("tx"))
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(comecando ? "Começando…" : "Começar o lote (\(tarefas.count))") {
                    comecando = true
                    estado.kanban.jeito = pedido.jeito
                    estado.kanban.comecar(pedido) { foi in
                        comecando = false
                        if foi { fechar() }
                    }
                }
                .buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.defaultAction)
            }
            .disabled(comecando)
        }
        .padding(24).frame(width: 600).background(tema.cor("bg")).tint(tema.cor("acc"))
        .onAppear { pedido.jeito.onde = "worktree" }
    }

    private func linha<C: View>(_ nome: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        GridRow {
            Text(nome).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            conteudo().labelsHidden()
        }
    }

    private var orquestrador: Binding<String> {
        Binding { pedido.orquestrador.agente.isEmpty ? pedido.orquestrador.cli : "a:\(pedido.orquestrador.agente)" } set: { valor in
            let agente = valor.hasPrefix("a:") ? String(valor.dropFirst(2)) : ""
            pedido.orquestrador = JeitoDeRodar(cli: agente.isEmpty ? valor : estado.agentes.first { $0.id == agente }?.cli ?? "claude", agente: agente)
        }
    }
}

/// O andamento de um lote, no alto da coluna Auto.
struct PainelDoLote: View {
    let estado: EstadoApp
    let lote: Lote
    @State private var aberto = true
    @Environment(\.tema) private var tema

    var body: some View {
        let cor = tema.cor(lote.status.cor)
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { aberto.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.merge").font(.system(size: 12, weight: .medium)).foregroundStyle(cor)
                    Text("Lote · \(lote.projeto)").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(lote.integradas)/\(lote.tarefas.count)").font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt"))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                PontoVivo(cor: cor, vivo: lote.status == .rodando || lote.status == .verificando)
                Text(lote.status.rotulo).font(.metisMono(11)).foregroundStyle(cor)
            }
            GeometryReader { g in
                let parte = { (n: Int) in g.size.width * CGFloat(n) / CGFloat(max(1, lote.tarefas.count)) }
                Capsule().fill(tema.cor("line"))
                Capsule().fill(tema.cor("fnt")).frame(width: parte(lote.resolvidas))
                Capsule().fill(tema.cor("ok")).frame(width: parte(lote.integradas))
            }
            .frame(height: 4)
            if !lote.aviso.isEmpty { Text(lote.aviso).font(.metis(12)).foregroundStyle(tema.cor("warn")).fixedSize(horizontal: false, vertical: true) }
            if aberto {
                ForEach(lote.tarefas) { linha($0) }
                HStack {
                    Text("\(lote.branch) → \(lote.base)").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle).help(lote.pasta)
                    Spacer(minLength: 6)
                    if !lote.sessao.isEmpty { link("orquestrador") { estado.verTerminal(lote.sessao) } }
                }
                FlowDeAnexos(espaco: 6) {
                    if lote.status == .esperando {
                        Button("Retomar") { estado.kanban.noLote(lote, "retomar") }.buttonStyle(BotaoMetis(papel: .primario)).help("Os conflitos voltam ao orquestrador (aberto de novo, se fechou)")
                    }
                    if lote.podeLevar {
                        Button("Levar ao \(lote.base) sem as de fora") { estado.kanban.noLote(lote, "levar") }.buttonStyle(BotaoMetis(papel: .normal)).help("O que falhou ou deu conflito fica de fora; o orquestrador roda a suíte e leva o resto")
                    }
                    Button("Encerrar") { estado.kanban.noLote(lote, "encerrar") }.buttonStyle(BotaoMetis(papel: .fantasma)).help("Para de integrar; o \(lote.base) fica como está e as worktrees ficam")
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(cor.opacity(0.45), lineWidth: 1) }
    }

    private func link(_ texto: String, _ acao: @escaping () -> Void) -> some View {
        Button(texto, action: acao).buttonStyle(.plain).font(.metis(11.5, .medium)).foregroundStyle(tema.cor("acct")).fixedSize()
    }

    private func linha(_ p: Lote.Parte) -> some View {
        let tarefa = estado.kanban.tarefas.first { $0.projeto == lote.projeto && $0.id == p.tarefa }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            PontoVivo(cor: tema.cor(p.estado.cor), vivo: p.estado == .rodando || p.estado == .integrando).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
            VStack(alignment: .leading, spacing: 2) {
                Button { if let tarefa { estado.kanban.aberta = tarefa.chave } } label: {
                    Text("\(tarefa.map { "#\($0.n) " } ?? "")\(Texto.limpo(tarefa?.titulo ?? p.texto))").font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain).help(p.branch)
                HStack(spacing: 8) {
                    Text(p.estado.rotulo).font(.metisMono(10.5)).foregroundStyle(tema.cor(p.estado.cor))
                    if !p.sessao.isEmpty { link("terminal") { estado.verTerminal(p.sessao) } }
                }
                if !p.nota.isEmpty { Text(p.nota).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}
