import MetisNucleo
import SwiftUI

/// A tela Conectores (etapa 7d, `ConnectorsView.tsx`): as contas ligadas à central de MCP, o catálogo, quem usa cada
/// uma e o que passou por lá; à direita, a conta escolhida ou o formulário de conexão.
struct ConectoresTela: View {
    enum Aba: String, CaseIterable { case contas, catalogo, permissoes, atividade }
    enum Escolha: Equatable { case conta(String), ligar(String), brain }

    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var aba = Aba.contas
    @State private var escolha: Escolha?
    @State private var chamadas: [ChamadaDaCentral] = []

    private var contas: [ContaDeConector] { estado.conectores }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                cabeca
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(estado.aprovacoes) { CartaoDeAprovacao(estado: estado, pedido: $0) }
                        switch aba {
                        case .contas: conectadas
                        case .catalogo: catalogo
                        case .permissoes: permissoes(nota: true)
                        case .atividade: AtividadeDosConectores(estado: estado, chamadas: chamadas)
                        }
                    }
                    .padding(.horizontal, 28).padding(.top, 4).padding(.bottom, 32).frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(estado.pedido.noFim ? .bottom : .top)
            }
            Rectangle().fill(tema.hair).frame(width: 1)
            lado.frame(width: 332).frame(maxHeight: .infinity, alignment: .top).background(tema.cor("bar").opacity(0.45))
        }
        .onAppear {
            if let a = estado.pedido.modo.flatMap(Aba.init(rawValue:)) { aba = a }
            if let d = estado.pedido.dialogo { escolha = d == "brain" ? .brain : .ligar(d) }
        }
        .task(id: "\(estado.nucleo?.runtime.token ?? "")|\(aba.rawValue)|\(estado.aprovacoes.count)") {
            if let lidas = try? await estado.nucleo?.chamadasDaCentral() { chamadas = lidas }
        }
    }

    private var cabeca: some View {
        HStack(spacing: 14) {
            Text("Conectores").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                .help("Cada ferramenta entra uma vez na MÊTIS. Os terminais recebem um único MCP (\"metis\"), só com o que cada agente pode usar.")
            Segmentado(opcoes: [(.contas, contas.isEmpty ? "Conectados" : "Conectados \(contas.count)"), (.catalogo, "Catálogo"), (.permissoes, "Permissões"),
                                (.atividade, estado.aprovacoes.isEmpty ? "Atividade" : "Atividade · \(estado.aprovacoes.count) aguardando")], escolhida: $aba)
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) {
                Button { escolha = .ligar("mcp") } label: { Label("Conector personalizado", systemImage: "plus").labelStyle(Junto()) }.fixedSize()
                Button { escolha = .ligar("mcp") } label: { Label("Outro MCP", systemImage: "plus").labelStyle(Junto()) }.fixedSize().help("Conector personalizado: qualquer servidor MCP, por endereço ou por comando")
            }
            .buttonStyle(BotaoMetis(papel: .normal))
        }
        .padding(.leading, 28).padding(.trailing, 20).padding(.top, 40).padding(.bottom, 16)
    }

    /// A conta escolhida; se ela saiu, a primeira.
    private var aberta: Escolha? {
        if case .conta(let id) = escolha, !contas.contains(where: { $0.id == id }) { return contas.first.map { .conta($0.id) } }
        return escolha ?? contas.first.map { .conta($0.id) }
    }

    @ViewBuilder
    private var lado: some View {
        ScrollView {
            Group {
                switch aberta {
                case .conta(let id):
                    if let conta = contas.first(where: { $0.id == id }) {
                        ContaAberta(estado: estado, conta: conta, chamadas: chamadas, abrir: { escolha = .conta($0) }, ligar: { escolha = .ligar($0) }).id(id)
                    }
                case .ligar(let tipo): LigarConta(estado: estado, tipo: tipo) { escolha = $0.map { .conta($0) } }.id(tipo)
                case .brain:
                    VStack(alignment: .leading, spacing: 16) {
                        CabecaDaConta(marca: "metis", nome: "Brain e kanban", como: "interno da MÊTIS")
                        Text("Todo agente aberto pela MÊTIS recebe pela central as ferramentas do Brain (precedentes, notas, registro), do kanban (tarefas do projeto), do navegador embutido e do estudo. Não passam por aprovação e não saem do Mac.")
                            .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
                    }
                case nil: ColunaVazia(simbolo: "powerplug", texto: "Escolha um conector para ver as contas e as ferramentas, ou conecte um pelo Catálogo.").padding(.top, 120)
                }
            }
            .padding(.horizontal, 20).padding(.top, 44).padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Conectados

    private let colunas = [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)]

    @ViewBuilder
    private var conectadas: some View {
        LazyVGrid(columns: colunas, alignment: .leading, spacing: 12) {
            ForEach(contas) { c in
                CartaoDeConector(marca: c.marca, nome: c.name, como: Conectores.servico(c.kind).como, situacao: "conectado", etiquetas: c.etiquetas, resumo: c.resumo, ligado: aberta == .conta(c.id)) { escolha = .conta(c.id) }
            }
            CartaoDeConector(marca: "metis", nome: "Brain e kanban", como: "interno da MÊTIS", situacao: "sempre", etiquetas: [], resumo: "precedentes, notas, tarefas, navegador e estudo", ligado: aberta == .brain) { escolha = .brain }
        }
        if contas.isEmpty {
            HStack(spacing: 12) {
                Text("Nenhuma conta ainda. Conecte o Slack, o ClickUp, o GitHub ou qualquer MCP pelo Catálogo.").font(.metis(13)).foregroundStyle(tema.cor("mut"))
                Button("Abrir o Catálogo") { aba = .catalogo }.buttonStyle(BotaoMetis(papel: .primario))
            }
        } else { permissoes(nota: false) }
    }

    // MARK: - Catálogo

    @ViewBuilder
    private var catalogo: some View {
        LazyVGrid(columns: colunas, alignment: .leading, spacing: 12) {
            ForEach(Conectores.servicos) { s in
                let minhas = contas.filter { $0.kind == s.id }.count
                CartaoDeConector(marca: Marcas.de(s.id), nome: s.nome, como: s.como, situacao: minhas == 0 ? nil : minhas == 1 ? "1 conta" : "\(minhas) contas", etiquetas: [], resumo: s.descricao,
                                 ligado: aberta == .ligar(s.id), acao: minhas == 0 ? "Conectar" : "Conectar outra conta") { escolha = .ligar(s.id) }
            }
        }
        McpsDasDuasCLIs(estado: estado)
    }

    // MARK: - Permissões

    @ViewBuilder
    private func permissoes(nota: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Permissões por agente").font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx"))
                Text("clique numa célula para trocar").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            }
            if contas.isEmpty { Text("Conecte uma conta primeiro: a tabela mostra o que cada agente pode usar dela.").font(.metis(13)).foregroundStyle(tema.cor("mut")) }
            else { TabelaDePermissoes(estado: estado) }
            if nota {
                Text("\"Pede aprovação\" para a escrita na central e espera você no Início ou no sino, mesmo com o agente sem confirmação. O modo de cada ferramenta fica no painel do conector.")
                    .font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(3).frame(maxWidth: 620, alignment: .leading)
            }
        }
    }
}

/// O cartão de um conector: a marca, o nome, a situação e o resumo. Com `acao`, vira o do catálogo, com o botão.
private struct CartaoDeConector: View {
    let marca: String
    let nome: String
    let como: String
    let situacao: String?
    let etiquetas: [String]
    let resumo: String
    let ligado: Bool
    var acao: String?
    let abrir: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        ComMouse { sobre in
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 11) {
                    MarcaView(marca: marca, tamanho: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nome).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        Text(como).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let situacao {
                        HStack(spacing: 5) { Circle().fill(tema.cor("ok")).frame(width: 6, height: 6); Text(situacao).font(.metis(11.5)).foregroundStyle(tema.cor("mut")) }.fixedSize()
                    }
                }
                if !etiquetas.isEmpty {
                    HStack(spacing: 5) { ForEach(etiquetas, id: \.self) { Text($0).font(.metisMono(11)).foregroundStyle(tema.cor("mut")).lineLimit(1).padding(.horizontal, 7).padding(.vertical, 2.5).background(tema.realce, in: Capsule()) } }
                }
                Text(resumo).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineSpacing(2).lineLimit(acao == nil ? 2 : 3).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let acao { Button(acao, action: abrir).buttonStyle(BotaoMetis(papel: situacao == nil ? .primario : .normal)) }
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: acao == nil ? 112 : 150, alignment: .topLeading)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ligado ? tema.cor("acc") : sobre && acao == nil ? tema.cor("line2") : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .onTapGesture { abrir() }
        .accessibilityElement(children: .combine).accessibilityAddTraits(ligado ? [.isButton, .isSelected] : .isButton).accessibilityAction { abrir() }
    }
}

/// Quem usa o quê: uma linha por agente, uma coluna por conta.
private struct TabelaDePermissoes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    /// A troca aparece na hora; o núcleo confirma pelo evento dos agentes.
    @State private var trocando: [String: String] = [:]

    /// Quanto da tabela passa da borda direita, para a sombra que diz que há mais.
    @State private var sobra: CGFloat = 0

    var body: some View {
        let contas = estado.conectores
        // A coluna dos agentes fica parada: com muitas contas, só as contas rolam.
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 38)
                ForEach(estado.agentes) { agente in
                    fio
                    HStack(spacing: 9) { Busto(agente: agente, estado: estado, tamanho: 26, apagado: agente.cli == "outra"); Text(agente.name).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1) }.frame(height: 42)
                }
                fio
                Text("Sessões sem agente").font(.metis(13)).foregroundStyle(tema.cor("mut")).lineLimit(1).frame(height: 42)
            }
            .frame(width: 146, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 0) {
                    GridRow {
                        ForEach(contas) { c in cabeca(c.marca, c.name) }
                        cabeca("metis", "Brain e kanban")
                    }
                    .frame(height: 38)
                    ForEach(estado.agentes) { original in
                        let agente = comTroca(original)
                        let deFora = agente.cli == "outra"
                        fio.gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            ForEach(contas) { c in
                                let usa = Conectores.permite(agente, c.id)
                                Button { trocar(agente, c.id) } label: { celula(usa ? c.escritaPedeAprovacao : nil) }
                                    .buttonStyle(.plain).disabled(deFora).help(deFora ? "Uma CLI de fora não recebe a central" : usa ? "Clique para tirar" : "Clique para liberar")
                                    .accessibilityLabel("\(agente.name) em \(c.name): \(usa ? "liberado" : "sem acesso")")
                            }
                            celula(deFora ? nil : false)
                        }
                        .frame(height: 42)
                    }
                    fio.gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(contas) { celula($0.escritaPedeAprovacao) }
                        celula(false)
                    }
                    .frame(height: 42)
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.width - $0.contentOffset.x - $0.containerSize.width } action: { _, novo in sobra = novo }
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(sobra > 2 ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 36)
                }
            }
        }
        .padding(.leading, 16).padding(.vertical, 6)
        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onChange(of: estado.agentes) { trocando = [:] }
    }

    private var fio: some View { Rectangle().fill(tema.hair).frame(height: 1) }

    private func cabeca(_ marca: String, _ nome: String) -> some View {
        HStack(spacing: 7) { MarcaView(marca: marca, tamanho: 18); Text(nome).font(.metis(12, .medium)).foregroundStyle(tema.cor("mut")).lineLimit(1) }.frame(minWidth: 118, alignment: .leading)
    }

    /// `true`: escreve com a sua aprovação. `false`: escreve sozinho. `nil`: não usa.
    private func celula(_ pede: Bool?) -> some View {
        let cor = pede == nil ? "fnt" : pede == true ? "wait" : "ok"
        return Text(pede == nil ? "não usa" : pede == true ? "pede aprovação" : "escreve").font(.metis(12)).foregroundStyle(tema.cor(cor))
            .padding(.horizontal, 9).frame(height: 25).background(pede == nil ? tema.realce.opacity(0.4) : tema.cor(cor).opacity(0.13), in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
    }

    private func comTroca(_ a: Agente) -> Agente {
        guard let novo = trocando[a.id] else { return a }
        var b = a
        b.connectors = novo
        return b
    }

    private func trocar(_ agente: Agente, _ conta: String) {
        let novo = Conectores.alternar(agente, conta, contas: estado.conectores)
        trocando[agente.id] = novo
        guard let nucleo = estado.nucleo else { return }
        Task {
            do { try await nucleo.conectoresDoAgente(agente.id, novo) } catch {
                trocando[agente.id] = nil
                estado.avisarAqui(error.localizedDescription)
            }
        }
    }
}

/// Os agentes abertos, o que eles fizeram e as chamadas da central.
private struct AtividadeDosConectores: View {
    let estado: EstadoApp
    let chamadas: [ChamadaDaCentral]
    @Environment(\.tema) private var tema
    @State private var abertos: [AgenteAberto] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            bloco("Central de MCP", vazio: chamadas.isEmpty ? "Nada ainda. Quando um agente usar a central (Brain, kanban, Slack, ClickUp), aparece aqui." : nil) {
                ForEach(chamadas) { c in
                    let agente = estado.agentes.first { $0.name == c.who }
                    HStack(spacing: 12) {
                        Text(Formato.momento(c.ts)).font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).frame(width: 76, alignment: .leading)
                        HStack(spacing: 7) { if let agente { Busto(agente: agente, estado: estado, tamanho: 20) }; Text(c.who ?? "").font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(1) }.frame(width: 118, alignment: .leading)
                        HStack(spacing: 7) { MarcaView(marca: estado.conectores.first { $0.id == c.account }?.marca ?? "metis", tamanho: 18); Text(c.tool).font(.metisMono(12)).foregroundStyle(tema.cor("tx")).lineLimit(1) }.frame(width: 210, alignment: .leading)
                        Text(c.argumentos).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).help(c.detail?.nadaSeVazio ?? c.argumentos)
                        SituacaoDaChamada(chamada: c)
                    }
                    .frame(height: 38)
                }
            }
            let total = abertos.reduce(0) { $0 + ($1.custo_usd ?? 0) }
            bloco("Agentes abertos · \(abertos.count)" + (total > 0 ? " · \(Formato.dolar(total)) nas sessões do Claude" : ""), vazio: abertos.isEmpty ? "Nenhum Claude ou Codex aberto agora." : nil) {
                ForEach(abertos) { a in
                    linha(a.id) {
                        IconeDoTipo(tipo: a.cli)
                        Text(a.titulo).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        Text(Formato.caminhoCurto(a.cwd)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 8)
                        Text(a.coluna == "precisa" ? "precisa de você" : a.coluna ?? "").font(.metis(12)).foregroundStyle(tema.cor(a.coluna == "precisa" ? "wait" : "mut"))
                        Text("\(Int(((a.duracao_s ?? 0) / 60).rounded())) min").font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).frame(width: 64, alignment: .trailing)
                        Text(a.custo_usd.map(Formato.dolar) ?? "–").font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).frame(width: 72, alignment: .trailing)
                    }
                }
            }
            bloco("O que os agentes fizeram", vazio: estado.atividade.isEmpty ? "Nada ainda. Cada turno que um agente termina, cada pergunta e cada saída aparecem aqui." : nil) {
                ForEach(estado.atividade.prefix(150)) { e in
                    let (rotulo, cor) = Self.eventos[e.kind] ?? (e.kind, "mut")
                    linha(e.session) {
                        Text(Formato.momento(e.ts)).font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).frame(width: 76, alignment: .leading)
                        Text(rotulo).font(.metis(12)).foregroundStyle(tema.cor(cor)).frame(width: 104, alignment: .leading)
                        Text(e.who).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1).fixedSize()
                        Text(e.preview.nadaSeVazio ?? (e.title == rotulo ? "" : e.title)).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        // O painel não tem evento próprio: relê enquanto a aba está aberta.
        .task(id: estado.nucleo?.runtime.token) {
            while !Task.isCancelled {
                if let lidos = try? await estado.nucleo?.agentesAbertos(), lidos != abertos { abertos = lidos }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private static let eventos = ["inicio": ("começou", "run"), "terminou": ("terminou", "ok"), "pergunta": ("precisa de você", "wait"), "saiu": ("saiu", "fnt"), "hibernou": ("hibernou", "fnt"), "acordou": ("acordou", "run")]

    private func linha<C: View>(_ sessao: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        Button { estado.tela = .terminal(sessao) } label: { HStack(spacing: 10) { conteudo() }.frame(height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(estado.sessoes[sessao] == nil).help(estado.sessoes[sessao] == nil ? "Este terminal já fechou" : "Abrir o terminal")
    }

    private func bloco<C: View>(_ titulo: String, vazio: String?, @ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo).font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx"))
            if let vazio { Text(vazio).font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
            else { LazyVStack(alignment: .leading, spacing: 0) { conteudo() }.padding(.horizontal, 16).padding(.vertical, 6).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
        }
    }
}

struct SituacaoDaChamada: View {
    let chamada: ChamadaDaCentral
    @Environment(\.tema) private var tema

    var body: some View {
        let cor = switch chamada.status {
        case "ok": "ok"
        case "erro", "recusado": "err"
        case "aguardando você": "wait"
        case "rodando": "run"
        default: "fnt"
        }
        Text(chamada.rotulo).font(.metis(12)).foregroundStyle(tema.cor(cor)).lineLimit(1).fixedSize()
    }
}

/// Os MCPs que o Claude e o Codex já têm por conta própria, e copiar de um para o outro.
private struct McpsDasDuasCLIs: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var listas: McpsDasCLIs?
    @State private var erro: String?
    @State private var copiando: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MCPs do Claude e do Codex").font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx"))
            Text("Os servidores configurados direto em cada CLI, fora da central. Copiar usa a própria CLI do outro lado; as chaves vão juntas e não aparecem aqui.")
                .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).frame(maxWidth: 620, alignment: .leading)
            if let erro { CaixaDeErro(texto: erro) }
            else if let listas { HStack(alignment: .top, spacing: 12) { coluna("claude", listas.claude, listas.codex); coluna("codex", listas.codex, listas.claude) } }
            else { Text("Lendo as configurações…").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
        }
        .padding(.top, 8)
        .task(id: estado.nucleo?.runtime.token) {
            do { listas = try await estado.nucleo?.mcpsDasCLIs() } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
    }

    private func coluna(_ cli: String, _ meus: [McpDaCLI], _ outros: [McpDaCLI]) -> some View {
        let (nome, outra, nomeDaOutra) = cli == "claude" ? ("Claude Code", "codex", "Codex") : ("Codex", "claude", "Claude")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) { IconeDoTipo(tipo: cli); Text(nome).font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")) }
            if meus.isEmpty { Text("Nenhum MCP próprio").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
            ForEach(meus) { m in
                HStack(spacing: 9) {
                    MarcaView(marca: m.marca, tamanho: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.nome).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        Text(m.onde + (m.escopo.flatMap { $0.hasPrefix("projeto:") ? " · projeto \(Formato.caminhoCurto(String($0.dropFirst(8))))" : nil } ?? "")).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).help(m.onde)
                    }
                    Spacer(minLength: 6)
                    if m.ehDoUsuario {
                        if outros.contains(where: { $0.nome == m.nome }) { Text("também no \(nomeDaOutra)").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).fixedSize() }
                        else { BotaoDeTexto(texto: copiando == cli + m.nome ? "copiando…" : "copiar para o \(nomeDaOutra)") { copiar(m.nome, cli, outra, nomeDaOutra) }.disabled(copiando != nil).fixedSize() }
                    }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .topLeading).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func copiar(_ nome: String, _ de: String, _ para: String, _ rotulo: String) {
        copiando = de + nome
        Task {
            defer { copiando = nil }
            guard let nucleo = estado.nucleo else { return }
            do {
                let novas = try await nucleo.copiarMcp(nome, de: de, para: para)
                listas = novas
                estado.avisarAqui((["\(nome) copiado para o \(rotulo). Vale para as sessões novas."] + (novas.avisos ?? [])).joined(separator: " "))
            } catch { estado.avisarAqui(error.localizedDescription) }
        }
    }
}
