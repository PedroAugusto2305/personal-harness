import MetisNucleo
import SwiftUI

/// O Estudo (etapa 9b): no alto, o plano em foco, as abas e o Pomodoro. No Hoje, o cronograma, a aula com o
/// agente de estudo e o que você sabe; nas outras abas, a conversa continua ao lado.
struct EstudoTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        let e = estado.estudo!
        VStack(spacing: 0) {
            CabecaDoEstudo(estado: estado, estudo: e)
            Rectangle().fill(tema.hair).frame(height: 1)
            GeometryReader { g in
                let largo = g.size.width >= 1000
                HStack(spacing: 0) {
                    if e.aba == .hoje || ehNota(e.aba), g.size.width >= 820 {
                        ColunaDoPlano(estado: estado, estudo: e).frame(width: largo ? 264 : 232)
                        Rectangle().fill(tema.hair).frame(width: 1)
                    }
                    centro(e).frame(maxWidth: .infinity, maxHeight: .infinity)
                    if e.aba == .hoje {
                        if largo {
                            Rectangle().fill(tema.hair).frame(width: 1)
                            OQueVoceSabe(estado: estado, estudo: e).frame(width: 276)
                        }
                    } else if g.size.width >= 900, comConversa(e) {
                        Rectangle().fill(tema.hair).frame(width: 1)
                        ConversaDeEstudo(estado: estado, estudo: e, aoLado: true).frame(width: min(420, g.size.width * 0.36))
                    }
                }
            }
        }
        .task(id: estado.mudancas[.estudo]) { await e.ler() }
        .task(id: estado.mudancas[.notebook]) { await e.lerNotebook() }
        .onAppear { e.atender(estado.pedido) }
    }

    /// No mapa e nos planos, a conversa só divide a tela quando há uma aberta.
    private func comConversa(_ e: EstudoEstado) -> Bool { e.aba != .mapa && e.aba != .planos || e.conversa != nil }

    private func ehNota(_ aba: EstudoEstado.Aba) -> Bool { if case .nota = aba { true } else { false } }

    @ViewBuilder
    private func centro(_ e: EstudoEstado) -> some View {
        switch e.aba {
        case .hoje: AulaDeHoje(estado: estado, estudo: e)
        case .mapa: MapaView(estado: estado, estudo: e)
        case .planos: PlanosDeEstudo(estado: estado, estudo: e)
        case .cadernos: CadernosView(estado: estado, estudo: e)
        case .nota(let caminho): NotaDeEstudo(estado: estado, estudo: e, caminho: caminho).id(caminho)
        }
    }
}

// MARK: - O alto

private struct CabecaDoEstudo: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text("Estudo").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                plano
                Spacer(minLength: 0)
                RelogioDoFoco(estudo: estudo)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    aba(.hoje, "Hoje")
                    aba(.mapa, "O que eu sei", conta: estudo.resumo?.vencidos ?? 0)
                    aba(.planos, "Planos")
                    aba(.cadernos, "NotebookLM")
                    ForEach(estudo.notas, id: \.self) { nota($0) }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 10)
    }

    @ViewBuilder
    private var plano: some View {
        let ativos = estudo.resumo?.planos ?? [], foco = estudo.resumo?.foco ?? ""
        if ativos.isEmpty {
            if estudo.resumo != nil { BotaoDeTexto(texto: "Criar um plano de estudos") { estudo.aba = .planos; estudo.novoPlano = true } }
        } else {
            Menu {
                ForEach(ativos, id: \.nome) { p in Button { estudo.focar(p.nome) } label: { if p.nome == foco { Label(p.nome, systemImage: "checkmark") } else { Text(p.nome) } } }
                Divider()
                Button("Novo plano…") { estudo.aba = .planos; estudo.novoPlano = true }
            } label: { Text.comSeta(foco.nadaSeVazio ?? "Escolha um plano").font(.metis(13, .medium)) }
                .menuStyle(.button).buttonStyle(.plain).foregroundStyle(tema.cor("mut")).lineLimit(1).fixedSize().help("O plano em foco: o Pomodoro, o mapa e as conversas usam este")
        }
    }

    private func aba(_ a: EstudoEstado.Aba, _ rotulo: String, conta: Int = 0) -> some View {
        let ligada = estudo.aba == a
        return Button { estudo.aba = a } label: {
            HStack(spacing: 6) {
                Text(rotulo).font(.metis(13, ligada ? .medium : .regular)).foregroundStyle(tema.cor(ligada ? "tx" : "mut"))
                if conta > 0 { Text("\(conta)").font(.metisMono(10.5, .medium)).foregroundStyle(tema.cor("wait")).padding(.horizontal, 5).background(tema.cor("wait").opacity(0.16), in: Capsule()).help("\(Texto.plural(conta, "conceito", "conceitos")) para revisar hoje") }
            }
            .padding(.horizontal, 11).frame(height: 28).background(ligada ? tema.cor(tema.claro ? "bg" : "elev") : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
    }

    private func nota(_ caminho: String) -> some View {
        let ligada = estudo.aba == .nota(caminho)
        return HStack(spacing: 4) {
            Button { estudo.aba = .nota(caminho) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text").font(.system(size: 11))
                    Text((caminho as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: "")).font(.metis(13, ligada ? .medium : .regular)).lineLimit(1).frame(maxWidth: 180)
                }
                .foregroundStyle(tema.cor(ligada ? "tx" : "mut")).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(caminho)
            BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar a nota", tamanho: 18) { estudo.fechar(nota: caminho) }
        }
        .padding(.leading, 11).padding(.trailing, 5).frame(height: 28).background(ligada ? tema.cor(tema.claro ? "bg" : "elev") : .clear, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// O Pomodoro no alto: o que vai estudar, a duração e o relógio correndo.
private struct RelogioDoFoco: View {
    @Bindable var estudo: EstudoEstado
    @Environment(\.tema) private var tema

    var body: some View {
        let p = estudo.pomodoro
        HStack(spacing: 10) {
            if p.correndo {
                Circle().fill(tema.cor(p.fase == .foco ? "acc" : "ok")).frame(width: 7, height: 7)
                TimelineView(.periodic(from: .now, by: 1)) { Text(p.rotulo($0.date)).font(.metisMono(15, .semibold)).foregroundStyle(tema.cor("tx")) }
                Text(p.fase == .pausa ? "pausa" : p.assunto.nadaSeVazio ?? "foco").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(1).frame(maxWidth: 160, alignment: .leading)
                Button(p.fase == .foco ? "Parar" : "Pular a pausa") { estudo.pararFoco() }.buttonStyle(BotaoMetis(papel: .fantasma)).help(p.fase == .foco ? "Com 5 minutos ou mais, o tempo feito conta" : "")
            } else {
                TextField("O que vai estudar?", text: $estudo.pomodoro.assunto).textFieldStyle(.plain).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).frame(width: 150).onSubmit { estudo.comecarFoco() }
                Menu { ForEach(Pomodoro.duracoes, id: \.0) { foco, pausa in Button("\(foco) min de foco, \(pausa) de pausa") { (estudo.pomodoro.foco, estudo.pomodoro.pausa) = (foco, pausa) } } } label: { Text.comSeta("\(p.foco)/\(p.pausa)").font(.metisMono(12)) }
                    .menuStyle(.button).buttonStyle(.plain).foregroundStyle(tema.cor("mut")).fixedSize().help("Minutos de foco e de pausa")
                Button("Começar") { estudo.comecarFoco() }.buttonStyle(BotaoMetis(papel: .primario)).help("Cada foco terminado vira uma linha em Estudo na nota do dia do Brain")
            }
        }
        .padding(.leading, 13).padding(.trailing, 5).frame(height: 36).background(tema.cor("bg"), in: Capsule())
    }
}

// MARK: - A coluna do plano

private struct ColunaDoPlano: View {
    let estado: EstadoApp
    @Bindable var estudo: EstudoEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Segmentado(opcoes: [(false, "Cronograma"), (true, "Arquivos")], escolhida: $estudo.arquivos).padding(.horizontal, 16).padding(.top, 14)
            if estudo.arquivos {
                let projeto = estudo.resumo?.foco?.nadaSeVazio
                ArvoreDoVault(estado: estado, chave: "estudo.pastas", comeca: projeto.map { ["01-PROJETOS", "01-PROJETOS/\($0)", "01-PROJETOS/\($0)/conceitos"] } ?? ["01-PROJETOS"],
                              atual: { if case .nota(let c) = estudo.aba { c } else { nil } }()) { estudo.abrir(caminho: $0.caminho) }
            } else {
                ScrollView { cronograma.padding(.horizontal, 16).padding(.bottom, 20) }.scrollIndicators(.never)
            }
        }
    }

    @ViewBuilder
    private var cronograma: some View {
        if let p = estudo.plano {
            let semanas = p.cronograma ?? [], hoje = DiaIso.hoje(), proposta = estudo.proposta?.pronta
            let trocadas = proposta?.semanas.filter { !$0.igual } ?? []
            VStack(alignment: .leading, spacing: 4) {
                if semanas.isEmpty {
                    Text("O cronograma está vazio.").font(.metis(13)).foregroundStyle(tema.cor("mut"))
                    BotaoDeTexto(texto: "Montar em Planos") { estudo.aba = .planos }
                }
                ForEach(semanas) { s in
                    let nova = trocadas.contains { $0.inicio <= (s.fim ?? "") && $0.fim >= (s.inicio ?? "") }
                    semana(s, passou: s.atual != true && (s.fim ?? "") < hoje, proposta: nova, meta: p.metaDaSemana)
                }
                if let s = estudo.proposta { avisoDaProposta(s) }
            }
        } else if estudo.resumo == nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 20)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Nenhum plano em foco").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                Text("Um plano vira um projeto no Brain, com o cronograma do período.").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                Button("Novo plano") { estudo.aba = .planos; estudo.novoPlano = true }.buttonStyle(BotaoMetis(papel: .primario))
            }
        }
    }

    private func semana(_ s: SemanaDoPlano, passou: Bool, proposta: Bool, meta: Double?) -> some View {
        let agora = s.atual == true, minutos = estudo.resumo?.por_plano?[estudo.plano?.nome ?? ""] ?? 0
        return HStack(alignment: .top, spacing: 10) {
            Group {
                if passou { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) } else { Text("\(s.numero)").font(.metisMono(11, .medium)) }
            }
            .foregroundStyle(tema.cor(agora ? "onacc" : "mut")).frame(width: 22, height: 22).background(agora ? tema.cor("acc") : tema.realce, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(s.foco.nadaSeVazio ?? "sem foco escrito").font(.metis(13, agora ? .semibold : .regular)).foregroundStyle(tema.cor(passou || s.foco.isEmpty ? "mut" : "tx")).fixedSize(horizontal: false, vertical: true)
                Text(agora ? "\(Estudo.minutos(minutos))\(meta.map { " de \(Estudo.minutos($0))" } ?? " nesta semana")" : "\(DiaIso.curto(s.inicio)) a \(DiaIso.curto(s.fim))" + (proposta ? " · com proposta" : ""))
                    .font(.metis(11.5)).foregroundStyle(tema.cor(proposta ? "acct" : "fnt"))
                if agora, let meta { Medidor(parte: minutos / meta, cor: tema.cor("acc")).padding(.vertical, 3) }
                if agora, let e = s.entrega?.nadaSeVazio { Text("Entrega: \(e)").font(.metis(12)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .padding(9).frame(maxWidth: .infinity, alignment: .leading)
        .background(agora ? tema.cor(tema.claro ? "bg" : "elev") : .clear, in: RoundedRectangle(cornerRadius: 11))
        .help(s.entrega?.nadaSeVazio.map { "Entrega: \($0)" } ?? "")
    }

    @ViewBuilder
    private func avisoDaProposta(_ s: SituacaoDaProposta) -> some View {
        let autor = s.proposta?.autor.nadaSeVazio ?? estudo.tutor?.name ?? "O agente de estudo"
        if s.estado != "nenhuma" {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 9) {
                    if let a = estado.agentes.first(where: { $0.name == autor }) { Busto(agente: a, estado: estado, tamanho: 26) }
                    Text(s.estado == "gerando" ? "\(autor) está montando uma proposta. Ela aparece aqui sozinha." : s.estado == "erro" ? "A proposta não veio: \(s.erro ?? "sem detalhe")" : "\(autor) propôs mudar \(Texto.plural(s.proposta?.mudancas ?? 0, "semana", "semanas")). Nada muda até você aceitar.")
                        .font(.metis(12.5)).foregroundStyle(tema.cor(s.estado == "erro" ? "err" : "tx")).fixedSize(horizontal: false, vertical: true)
                }
                if s.estado != "gerando" { Button(s.estado == "erro" ? "Ver em Planos" : "Revisar a proposta") { estudo.aba = .planos }.buttonStyle(BotaoMetis(papel: .normal)) }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("acc").opacity(0.1), in: RoundedRectangle(cornerRadius: 12)).padding(.top, 8)
        }
    }
}

extension Text {
    /// O rótulo de um menu sem moldura, com a setinha que diz que ele abre.
    static func comSeta(_ rotulo: String) -> Text { Text("\(rotulo) \(Text(Image(systemName: "chevron.down")).font(.system(size: 9, weight: .semibold)))") }
}

/// Uma barra fina de andamento.
struct Medidor: View {
    let parte: Double
    let cor: Color
    var altura: CGFloat = 5
    @Environment(\.tema) private var tema

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(tema.cor("line"))
                Capsule().fill(cor).frame(width: max(parte > 0 ? altura : 0, g.size.width * min(1, max(0, parte))))
            }
        }
        .frame(height: altura)
    }
}

// MARK: - A aula

private struct AulaDeHoje: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    @Environment(\.tema) private var tema

    var body: some View {
        let r = estudo.resumo, quem = estudo.quemFala, semana = estudo.plano?.semana_atual
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 18) {
                if let quem {
                    SpriteDoAgente(agente: quem, estado: estado, pose: pose, tamanho: 104)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(semana.map { "Semana \($0.numero) de \(estudo.plano?.nome ?? "")" } ?? r?.foco?.nadaSeVazio.map { "\($0), fora do cronograma hoje" } ?? "Estudo livre").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                    Text(semana?.foco.nadaSeVazio ?? r?.foco?.nadaSeVazio ?? "O que vamos estudar hoje?").font(.metisTitulo(21)).foregroundStyle(tema.cor("tx")).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let e = semana?.entrega?.nadaSeVazio { Text("Entrega: \(e)").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(2) }
                    if estudo.tutor != nil {
                        FlowDeAnexos(espaco: 7) {
                            etapa(.medir, "Prever", "Você prevê a resposta e diz a confiança antes da explicação")
                            etapa(.aprender, "Aprender", "O conceito mais fraco da semana: pergunta primeiro, explicação curta depois")
                            etapa(.praticar, "Praticar", "Um exercício do foco da semana, no repositório do projeto")
                            if let n = r?.vencidos, n > 0 { etapa(.revisar, "Revisar \(n)", "Só os conceitos que vencem hoje, uma pergunta por conceito") }
                        }
                        .padding(.top, 6)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 14)
            Rectangle().fill(tema.hair).frame(height: 1)
            ConversaDeEstudo(estado: estado, estudo: estudo, aoLado: false)
        }
    }

    private var pose: String { ["working": "working", "waiting": "waiting"][estudo.conversa?.status ?? ""] ?? "idle" }

    private func etapa(_ tipo: SessaoDeEstudo, _ rotulo: String, _ dica: String) -> some View {
        Button(estudo.abrindo == tipo ? "Abrindo…" : rotulo) { estudo.estudar(tipo) }.buttonStyle(BotaoMetis(papel: tipo == .revisar ? .primario : .normal)).disabled(estudo.abrindo != nil).help(dica)
    }
}

/// A conversa com o agente de estudo: no meio do Hoje e ao lado das outras abas.
struct ConversaDeEstudo: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    let aoLado: Bool
    @Environment(\.tema) private var tema
    @State private var escolha = ""

    var body: some View {
        let lista = estudo.conversas
        VStack(spacing: 0) {
            if aoLado || lista.count > 1 || estudo.conversa != nil { faixa(lista); Rectangle().fill(tema.hair).frame(height: 1) }
            if let s = estudo.conversa {
                ConversaComBarra(estado: estado, sessao: s).id(s.id)
            } else {
                ScrollView { comecar.padding(24).frame(maxWidth: 460, alignment: .leading).frame(maxWidth: .infinity) }.defaultScrollAnchor(.center)
            }
        }
    }

    private func faixa(_ lista: [Sessao]) -> some View {
        HStack(spacing: 6) {
            if lista.isEmpty { Text(estudo.tutor?.name ?? "Agente de estudo").font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")) }
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(lista) { s in
                        let ligada = s.id == estudo.conversa?.id
                        Button { estudo.escolhida = s.id } label: {
                            HStack(spacing: 7) {
                                if let a = estudo.agente(de: s) { Busto(agente: a, estado: estado, tamanho: 20) }
                                Text(s.title.replacing(/^Estudo\s*·?\s*/, with: "").nadaSeVazio ?? "conversa").font(.metis(12.5, ligada ? .medium : .regular)).foregroundStyle(tema.cor(ligada ? "tx" : "mut")).lineLimit(1).frame(maxWidth: 170)
                                PontoVivo(cor: tema.cor(EstadoSessao.token(s.status)), vivo: s.status == "working")
                            }
                            .padding(.horizontal, 8).frame(height: 28).background(ligada ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help([estudo.agente(de: s)?.name, s.title].compactMap { $0 }.joined(separator: " · ")).accessibilityAddTraits(ligada ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.never)
            Spacer(minLength: 0)
            if let s = estudo.conversa { ContadorDaConversa(estado: estado, sessao: s) }
            if estudo.quemFala != nil { BotaoDeSimbolo(simbolo: "plus", ajuda: "Nova conversa de estudo", tamanho: 26) { estudo.estudar(.conversa) }.disabled(estudo.abrindo != nil) }
            MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais", tamanho: 26) {
                if let s = estudo.conversa {
                    Button("Abrir nos Terminais") { estado.tela = .terminal(s.id) }
                    Button("Encerrar a conversa") { estado.terminais.fechar(s.id) }
                    Divider()
                }
                if let t = estudo.tutor { Button("Desconectar \(t.name) do Estudo") { estudo.conectar("") } }
                Menu("Conectar um agente") { ForEach(estudo.elegiveis) { a in Button(a.name) { estudo.conectar(a.id) } } }
            }
        }
        .padding(.horizontal, 14).frame(height: 44)
    }

    @ViewBuilder
    private var comecar: some View {
        VStack(alignment: .leading, spacing: 14) {
            if estudo.resumo == nil {
                ProgressView().controlSize(.small)
            } else if let t = estudo.tutor {
                Text("Converse com \(t.name)").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
                Text("Ele explica em passos, com diagramas, tabelas e imagens, e faz perguntas de fixação." + (estudo.notebook?.caderno?.id.nadaSeVazio == nil ? "" : " Responde com base em “\(estudo.notebook?.caderno?.titulo ?? "")”.")).font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
                HStack(spacing: 8) {
                    Button(estudo.abrindo == .conversa ? "Abrindo…" : "Conversar") { estudo.estudar(.conversa) }.buttonStyle(BotaoMetis(papel: .primario)).disabled(estudo.abrindo != nil)
                    if case .nota(let c) = estudo.aba {
                        let titulo = (c as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: "")
                        Button("Aprender “\(titulo)”") { estudo.estudar(.aprender, conceito: titulo) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(estudo.abrindo != nil)
                    }
                }
            } else {
                Text("Conecte o seu agente de estudo").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
                Text("Ele explica em passos, com diagramas e imagens, e registra o que você acertou no mapa do que você sabe.").font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
                let lista = estudo.elegiveis
                if !lista.isEmpty {
                    FlowDeAnexos {
                        ForEach(lista.sorted { ($0.tipoDele == .estudo ? 0 : 1) < ($1.tipoDele == .estudo ? 0 : 1) }) { a in
                            PilulaDeEscolha(rotulo: a.name, ligada: false, dica: a.description ?? "") { estudo.conectar(a.id) } marca: { Busto(agente: a, estado: estado, tamanho: 18) }
                        }
                    }
                }
                Button(lista.isEmpty ? "Criar o agente de estudo" : "Criar outro agente") {
                    estado.tela = .agentes
                    estado.casa.editar(nil)
                    estado.casa.editor?.rascunho.tipo = "estudo"
                }
                .buttonStyle(BotaoMetis(papel: lista.isEmpty ? .primario : .fantasma))
            }
        }
    }
}

/// Uma conversa com a barra de entrada, fora dos Terminais: lê o transcript e escreve pelo núcleo, sem tomar o
/// terminal de quem o tem aberto.
struct ConversaComBarra: View {
    let estado: EstadoApp
    let sessao: Sessao
    @State private var acoes = AcoesDaConversa()
    @State private var visto: Visto?

    var body: some View {
        let t = estado.terminais!, conversa = t.conversa(sessao.id), barra = t.barra(sessao.id)
        VStack(spacing: 0) {
            ConversaView(estado: estado, sessao: sessao, conversa: conversa, acoes: acoes)
                .overlay(alignment: .topTrailing) {
                    if conversa.buscaAberta {
                        CaixaDeBusca(texto: Binding(get: { conversa.busca }, set: { conversa.busca = $0 }), atual: conversa.achados.isEmpty ? 0 : conversa.atual + 1, total: conversa.achados.count,
                                     andar: { conversa.andar($0) }, fechar: { conversa.fecharBusca(); barra.focar() }).padding(12)
                    }
                }
            if sessao.viva { BarraView(estado: estado, sessao: sessao, barra: barra, ver: { visto = $0 }, aoFocar: {}).id(ObjectIdentifier(barra)) }
        }
        .overlay { if let visto { Visor(visto: visto) { self.visto = nil } } }
        .onAppear {
            acoes.pasta = sessao.cwd
            acoes.abrirLink = { [estado] url, fora in if let titulo = Texto.nota(url), estado.tela == .estudo { estado.estudo.abrir(titulo: titulo) } else { estado.abrirLink(url, fora: fora) } }
            acoes.abrirArquivo = { visto = .arquivo(($0 as NSString).expandingTildeInPath) }
            acoes.focarBarra = { barra.focar() }
            acoes.digitar = { barra.focar(); barra.campo?.keyDown(with: $0) }
            acoes.buscar = { conversa.buscaAberta = true }
            acoes.mostrarTerminal = { [estado, id = sessao.id] in estado.tela = .terminal(id) }
            acoes.ver = { visto = $0 }
        }
    }
}

// MARK: - O que você sabe

/// A barra de um conceito: o medido em cor e um traço no que você achava que sabia.
struct BarraDoConceito: View {
    let conceito: Conceito
    let abrir: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        let c = conceito
        Button(action: abrir) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(c.titulo).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Spacer(minLength: 0)
                    if let r = c.recado { Text(r).font(.metis(11.5)).foregroundStyle(tema.cor(c.vencido ? "wait" : "warn")).lineLimit(1).fixedSize() }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(tema.cor("line"))
                        Capsule().fill(tema.cor(c.medido >= 0.7 ? "ok" : c.medido >= 0.4 ? "acc" : "warn")).frame(width: max(6, g.size.width * c.medido))
                        if let a = c.achava { RoundedRectangle(cornerRadius: 1).fill(tema.cor("tx")).frame(width: 2, height: 12).offset(x: min(g.size.width - 2, g.size.width * a)) }
                    }
                }
                .frame(height: 6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(c.detalhe).accessibilityLabel("\(c.titulo): \(c.detalhe)")
    }
}

struct LegendaDoSaber: View {
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) { Capsule().fill(tema.cor("acc")).frame(width: 16, height: 6); Text("medido") }
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 1).fill(tema.cor("tx")).frame(width: 2, height: 12); Text("o que você achava") }
        }
        .font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
    }
}

private struct OQueVoceSabe: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    @Environment(\.tema) private var tema

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let r = estudo.resumo { semana(r) }
                conceitos
                cadernos
            }
            .padding(18)
        }
        .scrollIndicators(.never)
    }

    private func semana(_ r: ResumoDoEstudo) -> some View {
        let maior = max(60, r.week.map(\.minutes).max() ?? 0)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Estudo.minutos(r.today)).font(.metisTitulo(24)).foregroundStyle(tema.cor("tx"))
                Text(r.rest_day ? "hoje, dia de descanso" : "hoje, de \(Int(r.floor)) min").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            }
            if !r.rest_day { Medidor(parte: r.parteDoPiso, cor: tema.cor(r.parteDoPiso >= 1 ? "ok" : "acc"), altura: 6) }
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(Array(r.week.enumerated()), id: \.offset) { i, d in
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3).fill(d.minutes >= r.floor ? tema.cor("ok") : d.minutes > 0 ? tema.cor("acc") : tema.cor("line")).frame(height: max(3, 46 * d.minutes / maior))
                        Text(["S", "T", "Q", "Q", "S", "S", "D"][i % 7]).font(.metis(10.5)).foregroundStyle(tema.cor("fnt"))
                    }
                    .frame(maxWidth: .infinity).help("\(DiaIso.curto(d.day)): \(Int(d.minutes.rounded())) min")
                }
            }
            .frame(height: 64, alignment: .bottom)
            Text("\(Estudo.minutos(r.week_total)) na semana" + (r.streak > 1 ? ", \(r.streak) dias seguidos" : "")).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            if r.risk { Text("Ontem ficou abaixo do piso: hoje não pode passar em branco.").font(.metis(12.5)).foregroundStyle(tema.cor("warn")).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder
    private var conceitos: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("O que você sabe").font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer()
                if let m = estudo.mapa, m.conceitos.count > 7 { BotaoDeTexto(texto: "Ver os \(m.conceitos.count)") { estudo.aba = .mapa } }
            }
            if let m = estudo.mapa, !m.conceitos.isEmpty {
                ForEach(m.destaques(semana: estudo.plano?.semana_atual?.numero)) { c in BarraDoConceito(conceito: c) { estudo.abrir(caminho: c.caminho) } }
                LegendaDoSaber()
            } else {
                Text("Nenhum conceito ainda. Cada resposta ao agente de estudo vira um, com o que você acertou contra o que achava que sabia.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).lineSpacing(2)
            }
        }
    }

    private var cadernos: some View {
        let n = estudo.notebook
        return VStack(alignment: .leading, spacing: 8) {
            Text("Caderno do NotebookLM").font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx"))
            Button { estudo.aba = .cadernos } label: {
                HStack(spacing: 10) {
                    Image(systemName: "book.closed").font(.system(size: 14)).foregroundStyle(tema.cor("acct"))
                    Text(n?.caderno?.id.nadaSeVazio == nil ? (n?.logado == true ? "Nenhum escolhido" : "Abrir os cadernos") : n?.caderno?.titulo.nadaSeVazio ?? "Escolhido").font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(tema.cor("fnt"))
                }
                .padding(12).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 11)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Todos os conceitos do plano em foco, do que você ensina ao que não viu.
private struct MapaView: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    @Environment(\.tema) private var tema
    @State private var novo = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("O que eu sei").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                        if let m = estudo.mapa { Text("\(Texto.plural(m.resumo.total, "conceito", "conceitos")) em \(m.projeto), \(m.resumo.vencidos) para revisar hoje. Sua confiança está \(m.calibracao).").font(.metis(13)).foregroundStyle(tema.cor("mut")) }
                    }
                    Spacer(minLength: 0)
                    if estudo.mapa != nil {
                        LinhaDeTexto(dica: "Conceito novo", texto: $novo, aoEnviar: criar).frame(width: 180)
                        Button("Criar", action: criar).buttonStyle(BotaoMetis(papel: .normal)).disabled(novo.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if let erro = estudo.semMapa {
                    Text(erro.prefix(1).uppercased() + erro.dropFirst() + ".").font(.metis(13.5)).foregroundStyle(tema.cor("mut"))
                    Button("Ir para Planos") { estudo.aba = .planos }.buttonStyle(BotaoMetis(papel: .primario))
                } else if let m = estudo.mapa {
                    if m.conceitos.isEmpty {
                        Text("Nenhum conceito ainda").font(.metis(14.5, .semibold)).foregroundStyle(tema.cor("tx"))
                        Text("O agente de estudo pergunta os conceitos da semana, e cada resposta vira uma nota ligada às outras no Brain.").font(.metis(13.5)).foregroundStyle(tema.cor("mut")).frame(maxWidth: 460, alignment: .leading)
                        Button("Medir o que eu sei") { estudo.estudar(.medir) }.buttonStyle(BotaoMetis(papel: .primario)).disabled(estudo.tutor == nil || estudo.abrindo != nil)
                    } else {
                        LegendaDoSaber()
                        ForEach(m.porDominio, id: \.nivel) { nivel, lista in
                            VStack(alignment: .leading, spacing: 14) {
                                Text(Conceito.dominios[nivel].prefix(1).uppercased() + Conceito.dominios[nivel].dropFirst()).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 28, alignment: .top)], alignment: .leading, spacing: 18) { ForEach(lista) { cartao($0) } }
                            }
                        }
                    }
                }
            }
            .padding(28)
        }
    }

    private func criar() {
        let nome = novo.trimmingCharacters(in: .whitespaces)
        guard !nome.isEmpty else { return }
        estado.pedir { nucleo in _ = try await nucleo.criarConceito(nome); novo = ""; await estudo.ler() }
    }

    private func cartao(_ c: Conceito) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            BarraDoConceito(conceito: c) { estudo.abrir(caminho: c.caminho) }
            HStack {
                Text(c.respostas > 0 ? "\(c.acertos) de \(c.respostas) certas" : "sem resposta").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                Spacer(minLength: 0)
                BotaoDeTexto(texto: "Aprender") { estudo.estudar(.aprender, conceito: c.titulo) }.disabled(estudo.tutor == nil || estudo.abrindo != nil)
            }
        }
    }
}

/// Uma nota do plano, com as perguntas do agente para responder.
private struct NotaDeEstudo: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    let caminho: String
    @Environment(\.tema) private var tema
    @State private var nota: NotaDoBrain?
    @State private var vez = 0
    @State private var erro: String?

    var body: some View {
        Group {
            if let nota {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Text(nota.pastas.dropFirst().joined(separator: " / ")).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                            Spacer()
                            BotaoDeSimbolo(simbolo: "arrow.up.right.square", ajuda: "Abrir no Obsidian", tamanho: 26) { estado.pedir { try await $0.abrirNoObsidian(caminho) } }
                        }
                        NotaView(estado: estado, nota: nota, vez: vez, abrir: { estudo.abrir(titulo: $0) }, responder: estudo.conversa == nil ? nil : { p, opcao, confianca, razao in
                            await estudo.responder(p, na: nota, opcao: opcao, confianca: confianca, raciocinio: razao)
                            await ler()
                        }, ajudaParaResponder: "Abra uma conversa com o agente de estudo para a resposta chegar a ele.")
                    }
                    .frame(maxWidth: 760).padding(.horizontal, 32).padding(.vertical, 22).frame(maxWidth: .infinity)
                }
            } else if let erro {
                VStack(spacing: 12) { Text(erro).font(.metis(13.5)).foregroundStyle(tema.cor("mut")); Button("Fechar a aba") { estudo.fechar(nota: caminho) }.buttonStyle(BotaoMetis(papel: .normal)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: [estado.mudancas[.estudo], estado.mudancas[.brain]]) { await ler() }
    }

    private func ler() async {
        do {
            let lida = try await estado.nucleo?.nota(caminho: caminho)
            if let lida, lida != nota { nota = lida; vez += 1 }
            erro = nil
        } catch { if !Task.isCancelled, nota == nil { erro = error.localizedDescription } }
    }
}
