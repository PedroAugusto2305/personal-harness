import MetisNucleo
import SwiftUI

/// A barra de status, no pé dos Terminais: o uso dos planos (5 h e semana) com o gasto de hoje, o
/// contexto e o custo da sessão em foco, e o núcleo.
struct BarraDeStatus: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var uso: UsoDosModelos?
    @State private var aberto = false

    /// A partir daqui a régua fica na cor de alerta.
    static let alerta = 80.0

    var body: some View {
        // Sem espaço, sai uma informação inteira por vez, a menos importante primeiro, em vez de cortar o texto de todas.
        ViewThatFits(in: .horizontal) {
            ForEach(Aperto.allCases, id: \.self) { linha($0) }
        }
        .frame(maxWidth: .infinity)
        .font(.metisMono(11)).foregroundStyle(tema.cor("mut")).lineLimit(1)
        .padding(.horizontal, 14).frame(height: 28)
        .background(tema.cor("bar"))
        .overlay(alignment: .top) { Rectangle().fill(tema.hair).frame(height: 1) }
        .task(id: estado.nucleo?.runtime.token) {
            while !Task.isCancelled {
                if let lido = try? await estado.nucleo?.usoDosModelos() { uso = lido }
                try? await Task.sleep(for: .seconds(120))
            }
        }
    }

    private enum Aperto: Int, CaseIterable {
        case nenhum, semGasto, semTokens, semCusto, minimo
        func ate(_ outro: Aperto) -> Bool { rawValue < outro.rawValue }
    }

    private func linha(_ aperto: Aperto) -> some View {
        let sessao = estado.terminais.focada.flatMap { estado.sessoes[$0] }
        return HStack(spacing: aperto.ate(.semTokens) ? 16 : 12) {
            Button { aberto.toggle() } label: {
                HStack(spacing: 16) { plano("claude", aperto); plano("codex", aperto) }.fixedSize().contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Uso dos planos: clique para ver tudo")
            .popover(isPresented: $aberto, arrowEdge: .top) { UsoDosPlanos(estado: estado, uso: uso).environment(\.tema, tema) }
            Spacer(minLength: 8)
            if let c = sessao?.statusline?.context { contexto(c, aperto) }
            if aperto.ate(.semCusto), let custo = sessao?.statusline?.cost_usd, custo > 0 {
                HStack(spacing: 5) { Text("sessão").foregroundStyle(tema.cor("fnt")); Text(Formato.dolar(custo)) }.fixedSize().help("Custo desta sessão no equivalente da API")
            }
            Button { estado.tela = .ajustes(.recursos) } label: { nucleo(aperto) }
                .buttonStyle(.plain).help("Memória e CPU do núcleo e das sessões")
        }
    }

    private func contexto(_ c: LinhaDeEstado.Contexto, _ aperto: Aperto) -> some View {
        let pct = c.used_pct.map { "\(Int($0.rounded()))%" }, tokens = "\(Formato.tokens(c.used_tokens)) / \(Formato.tokens(c.size))"
        return HStack(spacing: 7) {
            if aperto.ate(.semTokens) { Text("contexto").foregroundStyle(tema.cor("fnt")) }
            if let p = c.used_pct { Regua(pct: p, largura: aperto.ate(.semTokens) ? 56 : 34) }
            Text(aperto.ate(.semTokens) ? [tokens, pct].compactMap { $0 }.joined(separator: " · ") : pct ?? tokens)
        }
        .fixedSize().help("Janela de contexto do agente em foco: \(tokens)")
    }

    private func nucleo(_ aperto: Aperto) -> some View {
        let rotulo = estado.conexao == .noAr ? "núcleo no ar" : estado.conexao.rotulo
        return HStack(spacing: 6) {
            Circle().fill(tema.cor(estado.conexao == .noAr ? "run" : estado.conexao == .fora ? "err" : "fnt")).frame(width: 6, height: 6)
            // Fora do ar, o texto fica: é o aviso.
            if aperto.ate(.minimo) || estado.conexao != .noAr { Text(rotulo) }
        }
        .fixedSize().contentShape(Rectangle()).accessibilityLabel(rotulo)
    }

    @ViewBuilder
    private func plano(_ cli: String, _ aperto: Aperto) -> some View {
        let limites = estado.uso[cli]?[estado.contas[cli]?.active ?? ""]
        let hoje = uso?.gasto(cli)
        HStack(spacing: 7) {
            IconeDoTipo(tipo: cli)
            if limites?.five_hour != nil || limites?.seven_day != nil {
                janela("5h", limites?.five_hour)
                janela("7d", limites?.seven_day)
            }
            if !aperto.ate(.semGasto) { EmptyView() } else if let hoje, hoje.tokens > 0 {
                Text(cli == "claude" ? "hoje \(Formato.dolar(hoje.custo))" : "hoje \(Formato.tokens(hoje.tokens)) tok").foregroundStyle(tema.cor("fnt"))
            } else if limites?.five_hour == nil, limites?.seven_day == nil { Text("sem uso hoje").foregroundStyle(tema.cor("fnt")) }
        }
    }

    @ViewBuilder
    private func janela(_ rotulo: String, _ j: JanelaDeUso?) -> some View {
        if let p = j?.used_pct {
            Regua(pct: p, largura: 34)
            Text("\(rotulo) \(Int(p.rounded()))%").foregroundStyle(tema.cor(p >= Self.alerta ? "warn" : "mut"))
        }
    }
}

struct Regua: View {
    let pct: Double
    var largura: CGFloat?
    @Environment(\.tema) private var tema

    var body: some View {
        GeometryReader { g in
            Capsule().fill(tema.cor("line2")).overlay(alignment: .leading) {
                Capsule().fill(tema.cor(pct >= BarraDeStatus.alerta ? "warn" : "acc")).frame(width: g.size.width * min(1, max(0, pct / 100)))
            }
        }
        .frame(width: largura, height: 4)
    }
}

/// O uso em detalhe: cada conta com as duas janelas do plano e o gasto de hoje por modelo.
struct UsoDosPlanos: View {
    let estado: EstadoApp
    let uso: UsoDosModelos?
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Uso dos modelos").font(.metisTitulo(16)).foregroundStyle(tema.cor("tx"))
            ForEach(["claude", "codex"], id: \.self) { cli in
                let contas = estado.contas[cli]?.accounts ?? []
                ForEach(contas) { conta in
                    let limites = estado.uso[cli]?[conta.id]
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            IconeDoTipo(tipo: cli)
                            Text(cli == "claude" ? "Claude Code" : "Codex").font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                            if contas.count > 1 { Text(conta.name + (conta.id == estado.contas[cli]?.active ? " · em uso" : "")).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")) }
                            if let plano = limites?.plan {
                                Text(plano).font(.metis(10.5, .medium)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 6).padding(.vertical, 1).background(tema.cor("elev"), in: Capsule())
                            }
                            Spacer()
                            if let visto = limites?.updated_at { Text("visto \(Formato.ha(visto))").font(.metis(11)).foregroundStyle(tema.cor("fnt")) }
                        }
                        janela("5 horas", limites?.five_hour)
                        janela("Semana", limites?.seven_day)
                    }
                }
                if let g = uso?.gasto(cli), g.tokens > 0 {
                    Text("Hoje: \(Formato.tokens(g.tokens)) tokens" + (cli == "claude" ? " · \(Formato.dolar(g.custo)) se fosse pela API" : "")).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                }
            }
            if let modelos = uso?.por_modelo, !modelos.isEmpty {
                Rectangle().fill(tema.hair).frame(height: 1)
                Text("Hoje por modelo").font(.metis(12, .semibold)).foregroundStyle(tema.cor("mut"))
                let maior = Double(max(1, modelos.map(\.tokens).max() ?? 1))
                ForEach(modelos, id: \.modelo) { m in
                    HStack(spacing: 10) {
                        Text(m.nome).font(.metis(12)).foregroundStyle(tema.cor("tx")).lineLimit(1).frame(width: 130, alignment: .leading)
                        Regua(pct: min(BarraDeStatus.alerta - 1, Double(m.tokens) / maior * 79))
                        Text(m.provedor == "claude" ? Formato.dolar(m.custo) : "\(Formato.tokens(m.tokens)) tok").font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).frame(width: 80, alignment: .trailing)
                    }
                }
            }
        }
        .padding(18).frame(width: 400)
    }

    private func janela(_ rotulo: String, _ j: JanelaDeUso?) -> some View {
        HStack(spacing: 10) {
            Text(rotulo).font(.metis(12)).foregroundStyle(tema.cor("mut")).frame(width: 52, alignment: .leading)
            Regua(pct: j?.used_pct ?? 0)
            Text(j?.used_pct.map { "\(Int($0.rounded()))%" + (j?.resets_at.map { " · zera em \(Formato.falta(ate: $0))" } ?? "") } ?? "–")
                .font(.metisMono(11)).foregroundStyle(tema.cor((j?.used_pct ?? 0) >= BarraDeStatus.alerta ? "warn" : "mut")).frame(width: 140, alignment: .trailing)
        }
    }
}
