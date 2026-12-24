import Charts
import MetisNucleo
import SwiftUI

/// Contas e uso: quanto os modelos gastaram no período, as contas do Claude e do Codex com os limites do plano, e o
/// gasto por modelo e por projeto (o `ModelUsagePanel.tsx` e a seção Contas da tela React).
struct ContasAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @AppStorage("uso.dias", store: Preferencias.casa) private var dias = 7
    @AppStorage("uso.medida", store: Preferencias.casa) private var medida = UsoDosModelos.Medida.custo
    @State private var uso: UsoDosModelos?
    @State private var erro: String?
    @State private var lendo = false

    var body: some View {
        Pagina {
            cabeca
            if let erro { CaixaDeErro(texto: "Não deu para ler o uso: \(erro)") }
            if uso == nil, erro == nil { Text("A primeira leitura de um mês de registros leva uns 10 segundos.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(.bottom, 16) }
            if let uso { numeros(uso) }
            if let uso, (uso.dias ?? 1) > 1 { grafico(uso) }
            Bloco(titulo: "Contas", texto: "Cada conta é uma pasta de configuração com o próprio login, e o Claude Code e o Codex rodam aqui como no seu terminal. A MÊTIS não lê nem guarda token: o login acontece na própria CLI, na primeira vez que você abre uma sessão da conta.") {
                HStack(alignment: .top, spacing: 14) {
                    CartaoDaCLI(estado: estado, cli: "claude")
                    CartaoDaCLI(estado: estado, cli: "codex")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let uso {
                if !uso.por_modelo.isEmpty { Bloco(titulo: "Por modelo") { TabelaDeModelos(modelos: uso.por_modelo, total: uso.total?.custo ?? 0) } }
                if let projetos = uso.por_projeto, !projetos.isEmpty { Bloco(titulo: "Por projeto") { TabelaDeProjetos(projetos: Array(projetos.prefix(8))) } }
                nota(uso)
            }
        }
        .task(id: "\(dias)|\(estado.nucleo == nil)") { await acompanhar() }
    }

    private func acompanhar() async {
        while !Task.isCancelled {
            guard let nucleo = estado.nucleo else { return }
            lendo = true
            do {
                let lido = try await nucleo.usoDosModelos(dias: dias)
                if Task.isCancelled { return }
                uso = lido
                erro = nil
            } catch { if !Task.isCancelled { erro = error.localizedDescription } }
            lendo = false
            try? await Task.sleep(for: .seconds(120))
        }
    }

    private var cabeca: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Uso dos modelos").font(.metisTitulo(26)).foregroundStyle(tema.cor("tx")).acende("Uso dos modelos")
                Text(quando).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            }
            Spacer()
            if lendo, uso != nil { ProgressView().controlSize(.small) }
            Segmentado(opcoes: [(1, "Hoje"), (7, "7 dias"), (30, "30 dias")], escolhida: $dias)
        }
        .padding(.bottom, 18)
    }

    private var quando: String {
        guard let uso else { return "Lendo os registros do Claude e do Codex…" }
        let periodo = [uso.desde, (uso.dias ?? 1) > 1 ? uso.ate : nil].compactMap { $0.map(Formato.diaCurto) }.joined(separator: " a ")
        return [periodo.nadaSeVazio, "atualizado \(Formato.ha(uso.atualizado))"].compactMap { $0 }.joined(separator: " · ")
    }

    private func numeros(_ u: UsoDosModelos) -> some View {
        let t = u.total, varios = (u.dias ?? 1) > 1
        return HStack(spacing: 12) {
            Ladrilho(rotulo: "Custo equivalente em API", valor: Formato.dolarCurto(t?.custo ?? 0),
                     rodape: varios ? "hoje \(Formato.dolarCurto(u.hoje?.custo ?? 0))" : Texto.plural(u.hoje?.respostas ?? 0, "resposta", "respostas"), mono: false)
            Ladrilho(rotulo: "Tokens", valor: Formato.tokens(t?.tokens ?? 0), rodape: "saída \(Formato.tokens(t?.saida ?? 0)) · cache \(Formato.tokens(t?.cache_lido ?? 0))", mono: false)
            Ladrilho(rotulo: "Respostas", valor: Formato.milhar(t?.respostas ?? 0), rodape: "em \(Texto.plural(t?.sessoes ?? 0, "sessão", "sessões"))", mono: false)
            Ladrilho(rotulo: "Modelo que mais gastou", valor: u.maisGastou?.modelo.nome ?? "nenhum", rodape: u.maisGastou.map { "\($0.parte)% · \(Formato.dolarCurto($0.modelo.custo))" } ?? "nada no período", mono: false)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 14)
    }

    private func grafico(_ u: UsoDosModelos) -> some View {
        Cartao {
            HStack(spacing: 14) {
                Text(medida == .custo ? "Custo equivalente em API, por dia (US$)" : "Tokens por dia").font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                Spacer()
                Segmentado(opcoes: [(.custo, "Custo"), (.tokens, "Tokens")], escolhida: $medida)
            }
            .padding(.top, 8).padding(.bottom, 10)
            GraficoPorDia(barras: u.barras(medida), medida: medida).padding(.bottom, 12)
        }
    }

    private func nota(_ u: UsoDosModelos) -> some View {
        let gravado = u.total?.gravado ?? 0, semPreco = u.sem_preco ?? []
        return Text("Custo equivalente em API: quanto essas respostas custariam pagando por token (entrada, saída, cache gravado e cache lido, pelo preço de cada modelo). O plano não cobra assim; o limite dele é o de 5 h e o de 7 dias das contas acima. Do Codex, a CLI registra só o total de tokens."
            + (gravado > 0 ? " Cache gravado no período: \(Formato.tokens(gravado))." : "") + (semPreco.isEmpty ? "" : " Sem preço conhecido: \(semPreco.joined(separator: ", "))."))
            .font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(2).frame(maxWidth: 760, alignment: .leading)
    }
}

// MARK: - O gráfico

/// Barras empilhadas por dia, uma cor por família de modelo. O mouse mostra o dia; a tabela por modelo traz os números.
private struct GraficoPorDia: View {
    let barras: [UsoDosModelos.Barra]
    let medida: UsoDosModelos.Medida
    @Environment(\.tema) private var tema
    @State private var dia: String?

    private typealias Familia = UsoDosModelos.Familia

    var body: some View {
        let familias = Familia.allCases.filter { f in barras.contains { ($0.partes[f] ?? 0) > 0 } }
        if familias.isEmpty {
            Text("Nada no período.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).frame(maxWidth: .infinity, minHeight: 120)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    ForEach(familias, id: \.self) { f in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2.5).fill(cor(f)).frame(width: 10, height: 10)
                            Text(f.rawValue).font(.metis(11.5)).foregroundStyle(tema.cor("mut"))
                        }
                    }
                }
                tela(familias).frame(height: 190)
            }
        }
    }

    private func cor(_ f: Familia) -> Color { Tema.ns(f.cor(claro: tema.claro)).swiftUI }

    private func tela(_ familias: [Familia]) -> some View {
        let eixo = UsoDosModelos.eixo(barras.map(\.total).max() ?? 0), passo = barras.count > 14 ? 5 : 1
        let rotulados = barras.enumerated().filter { $0.offset % passo == 0 }.map(\.element.dia)
        return Chart {
            ForEach(barras) { b in
                ForEach(familias.filter { (b.partes[$0] ?? 0) > 0 }, id: \.self) { f in
                    BarMark(x: .value("Dia", b.dia), y: .value(medida == .custo ? "Custo" : "Tokens", b.partes[f] ?? 0), width: .fixed(barras.count > 14 ? 14 : 24))
                        .foregroundStyle(cor(f)).opacity(dia == nil || dia == b.dia ? 1 : 0.45)
                }
            }
        }
        .chartYScale(domain: 0...(eixo.last ?? 1))
        .chartYAxis {
            AxisMarks(position: .leading, values: eixo) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(tema.cor("line"))
                AxisValueLabel { Text(noEixo(v.as(Double.self) ?? 0)).font(.metisMono(10)).foregroundStyle(tema.cor("fnt")) }
            }
        }
        .chartXAxis {
            AxisMarks(values: rotulados) { v in AxisValueLabel { Text(Formato.diaCurto(v.as(String.self) ?? "")).font(.metisMono(10)).foregroundStyle(tema.cor("fnt")) } }
        }
        .chartLegend(.hidden)
        .chartOverlay { grafico in
            GeometryReader { g in
                let area = grafico.plotFrame.map { g[$0] } ?? .zero, largura = g.size.width
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { fase in
                            if case .active(let p) = fase { dia = grafico.value(atX: p.x - area.minX, as: String.self) } else { dia = nil }
                        }
                    if let b = barras.first(where: { $0.dia == dia }), let x = grafico.position(forX: b.dia) {
                        balao(b, familias).fixedSize().alignmentGuide(.leading) { d in
                            let centro = area.minX + x
                            return -(centro + 20 + d.width > largura ? centro - 20 - d.width : centro + 20)
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .accessibilityLabel(medida == .custo ? "Custo por dia" : "Tokens por dia")
    }

    private func balao(_ b: UsoDosModelos.Barra, _ familias: [Familia]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 18) {
                Text(Formato.diaCurto(b.dia)).foregroundStyle(tema.cor("mut"))
                Spacer(minLength: 0)
                Text(valor(b.total)).font(.metisMono(12, .medium)).foregroundStyle(tema.cor("tx"))
            }
            ForEach(familias.reversed().filter { (b.partes[$0] ?? 0) > 0 }, id: \.self) { f in
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 2).fill(cor(f)).frame(width: 8, height: 8)
                    Text(f.rawValue).foregroundStyle(tema.cor("tx"))
                    Spacer(minLength: 14)
                    Text(valor(b.partes[f] ?? 0)).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut"))
                }
            }
        }
        .font(.metis(12)).padding(10)
        .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(tema.cor("line2"), lineWidth: 1))
    }

    private func valor(_ v: Double) -> String { medida == .custo ? Formato.dolarCurto(v) : Formato.tokens(Int(v)) }
    private func noEixo(_ v: Double) -> String { medida == .custo ? (v >= 10 ? Formato.milhar(Int(v.rounded())) : Formato.umaCasa(v)) : Formato.tokens(Int(v)) }
}

// MARK: - As contas

private struct CartaoDaCLI: View {
    let estado: EstadoApp
    let cli: String
    @Environment(\.tema) private var tema
    @State private var nova: String?
    @State private var lendo = false

    private var nome: String { cli == "codex" ? "Codex" : "Claude Code" }

    var body: some View {
        let grupo = estado.contas[cli], contas = grupo?.accounts ?? []
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                IconeDoTipo(tipo: cli)
                Text(nome).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer()
                Text(cli == "codex" ? "CODEX_HOME" : "CLAUDE_CONFIG_DIR").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).help("A variável que aponta a pasta da conta")
            }
            .padding(.bottom, 4)
            ForEach(contas) { conta in
                linha(conta, emUso: conta.id == grupo?.active)
                Rectangle().fill(tema.hair).frame(height: 1)
            }
            Spacer(minLength: 10)
            rodape
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func linha(_ c: ContaDaCLI, emUso: Bool) -> some View {
        let limites = estado.uso[cli]?[c.id]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(c.name).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                        if let plano = limites?.plan?.nadaSeVazio { Text(plano).font(.metis(11)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 7).padding(.vertical, 1).background(tema.realce, in: Capsule()) }
                    }
                    Text(c.dir?.nadaSeVazio.map(Formato.caminhoCurto) ?? "\(cli == "codex" ? "~/.codex" : "~/.claude") (pasta de sempre)").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 6)
                if emUso { Chip(texto: "em uso", ligado: true) } else {
                    Button("Usar esta") { estado.pedir { try await $0.usarConta(cli, c.id) } }.buttonStyle(BotaoMetis(papel: .fantasma)).help("Vale para as sessões novas")
                }
            }
            barra("5 h", limites?.five_hour)
            barra("7 dias", limites?.seven_day)
            HStack {
                Text(limites?.updated_at.map { "visto \(Formato.ha($0))" } ?? (cli == "claude" ? "aparece na primeira resposta de uma sessão da MÊTIS" : "Atualizar uso pergunta à CLI"))
                    .font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                Spacer(minLength: 6)
                BotaoDeTexto(texto: "Abrir sessão") { abrir(c.id, titulo: "\(nome) · \(c.name)") }.help("Abre um terminal desta conta (faz o login se for a primeira vez)")
            }
        }
        .padding(.vertical, 12)
    }

    private func barra(_ rotulo: String, _ janela: JanelaDeUso?) -> some View {
        let usado = janela?.used_pct, quente = (usado ?? 0) >= 80
        return HStack(spacing: 9) {
            Text(rotulo).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).frame(width: 42, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(tema.cor("line"))
                    Capsule().fill(tema.cor(quente ? "warn" : cli == "claude" ? "acc" : "run")).frame(width: g.size.width * min(1, max(0, (usado ?? 0) / 100)))
                }
            }
            .frame(height: 6)
            HStack(spacing: 3) {
                if quente { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)) }
                Text(usado.map { "\(Int($0.rounded()))%" } ?? "–").font(.metisMono(11))
            }
            .foregroundStyle(tema.cor(quente ? "warn" : "tx")).frame(width: 48, alignment: .trailing)
            Text(Formato.zera(janela?.resets_at)).font(.metis(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1).frame(width: 118, alignment: .leading)
        }
    }

    @ViewBuilder
    private var rodape: some View {
        if nova != nil {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    LinhaDeTexto(dica: "Nome da conta, ex.: Trabalho", texto: Binding(get: { nova ?? "" }, set: { nova = String($0.prefix(60)) }), aoEnviar: criar)
                    Button("Criar e entrar", action: criar).buttonStyle(BotaoMetis(papel: .primario)).disabled((nova ?? "").vazio)
                    Button("Cancelar") { nova = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
                Text("Abre um terminal com o login oficial do \(nome) para essa conta.").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
            }
        } else {
            HStack(spacing: 8) {
                Button { nova = "" } label: { Label("Adicionar conta", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal))
                if cli == "codex" {
                    Button(lendo ? "Lendo…" : "Atualizar uso") {
                        lendo = true
                        estado.pedir { nucleo in
                            defer { lendo = false }
                            estado.uso = try await nucleo.atualizarUso()
                        }
                    }
                    .buttonStyle(BotaoMetis(papel: .fantasma)).disabled(lendo)
                }
            }
        }
    }

    private func criar() {
        guard let digitado = nova?.trimmingCharacters(in: .whitespaces), !digitado.isEmpty else { return }
        estado.pedir { nucleo in
            let conta = try await nucleo.novaConta(cli, nome: digitado)
            nova = nil
            abrir(conta.id, titulo: "Login · \(conta.name)")
        }
    }

    private func abrir(_ conta: String, titulo: String) {
        let pasta = estado.terminais.pastaAqui
        estado.pedir { nucleo in
            let sessao = try await nucleo.criarSessao(NovaSessao(kind: cli, cwd: pasta, title: titulo, account: conta))
            estado.sessoes[sessao.id] = sessao
            estado.terminais.selecionar(sessao.id)
        }
    }
}

// MARK: - As tabelas

private struct TabelaDeModelos: View {
    let modelos: [UsoDosModelos.Modelo]
    let total: Double
    @Environment(\.tema) private var tema

    var body: some View {
        Cartao {
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 0) {
                GridRow {
                    Text("Modelo").gridColumnAlignment(.leading)
                    ForEach(["Respostas", "Entrada", "Saída", "Cache gravado", "Cache lido", "Tokens", "Custo", "Parte"], id: \.self) { Text($0) }
                }
                .font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).frame(height: 34)
                ForEach(modelos) { m in
                    Rectangle().fill(tema.hair).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2.5).fill(Tema.ns(m.familia.cor(claro: tema.claro)).swiftUI).frame(width: 9, height: 9)
                            Text(m.nome).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1).help(m.modelo)
                        }
                        numero(Formato.milhar(m.respostas ?? 0))
                        numero(m.soOTotal ? "–" : Formato.tokens(m.entrada ?? 0))
                        numero(m.soOTotal ? "–" : Formato.tokens(m.saida ?? 0))
                        numero(m.soOTotal ? "–" : Formato.tokens(m.gravado))
                        numero(m.soOTotal ? "–" : Formato.tokens(m.cache_lido ?? 0))
                        numero(Formato.tokens(m.tokens))
                        numero(m.custo > 0 ? Formato.dolarCurto(m.custo) : "–", forte: true)
                        numero(total > 0 ? "\(Int((m.custo / total * 100).rounded()))%" : "–")
                    }
                    .frame(height: 38)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func numero(_ texto: String, forte: Bool = false) -> some View {
        Text(texto).font(.metisMono(12, forte ? .medium : .regular)).foregroundStyle(tema.cor(forte ? "tx" : "mut")).lineLimit(1).fixedSize()
    }
}

private struct TabelaDeProjetos: View {
    let projetos: [UsoDosModelos.Projeto]
    @Environment(\.tema) private var tema

    var body: some View {
        let maior = projetos.first
        Cartao {
            ForEach(Array(projetos.enumerated()), id: \.offset) { i, p in
                let parte = (maior?.custo ?? 0) > 0 ? p.custo / maior!.custo : Double(p.tokens) / Double(max(1, maior?.tokens ?? 1))
                HStack(spacing: 16) {
                    Text(p.projeto).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle).frame(width: 220, alignment: .leading).help(p.projeto)
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 3).fill(tema.cor("acc")).frame(width: max(3, g.size.width * parte), height: 8).frame(maxHeight: .infinity)
                    }
                    .frame(height: 12).accessibilityHidden(true)
                    Text(Formato.dolarCurto(p.custo)).font(.metisMono(12, .medium)).foregroundStyle(tema.cor("tx")).frame(width: 92, alignment: .trailing)
                    Text(Formato.tokens(p.tokens)).font(.metisMono(12)).foregroundStyle(tema.cor("mut")).frame(width: 62, alignment: .trailing)
                    Text(p.principais).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1).frame(width: 170, alignment: .leading)
                }
                .frame(height: 38)
                .overlay(alignment: .bottom) { if i < projetos.count - 1 { Rectangle().fill(tema.hair).frame(height: 1) } }
            }
        }
    }
}
