import MetisNucleo
import SwiftUI

/// O quadro de projetos por estágio: arrastar muda o estágio no Brain; clicar abre o kanban do projeto.
struct QuadroDeProjetos: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var alvo: String?

    var body: some View {
        let vivas = estado.sessoesVivas.filter { $0.kind != "shell" }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                LinkDeSecao(titulo: "Projetos") { estado.kanban.abrir(modo: .projetos) }
                Text("arraste para mudar o estágio no Brain").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            }
            HStack(alignment: .top, spacing: 10) {
                ForEach(ProjetoDoQuadro.colunas(estado.inicio.projetos), id: \.chave) { coluna in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(coluna.rotulo).font(.metis(12, .medium)).foregroundStyle(tema.cor("mut"))
                            Spacer()
                            Text("\(coluna.projetos.count)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                        }
                        .padding(.horizontal, 4).padding(.bottom, 2)
                        ForEach(coluna.projetos.prefix(6)) { p in
                            CartaoDeProjeto(estado: estado, projeto: p, sessoes: p.sessoes(em: vivas))
                                .draggable(p.name) { Text(p.name).font(.metis(12.5, .medium)).padding(10).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 9)) }
                        }
                        if coluna.projetos.count > 6 {
                            Button("+\(coluna.projetos.count - 6) no kanban") { estado.kanban.abrir(modo: .projetos) }.buttonStyle(.plain).font(.metis(12)).foregroundStyle(tema.cor("acct")).padding(.horizontal, 4)
                        }
                    }
                    .padding(9).frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                    .background(tema.cor(alvo == coluna.chave ? "elev" : "bg").opacity(alvo == coluna.chave ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 13))
                    .dropDestination(for: String.self) { nomes, _ in
                        nomes.forEach { estado.inicio.mover($0, para: coluna.chave, estado) }
                        return !nomes.isEmpty
                    } isTargeted: { alvo = $0 ? coluna.chave : alvo == coluna.chave ? nil : alvo }
                }
            }
        }
    }
}

private struct CartaoDeProjeto: View {
    let estado: EstadoApp
    let projeto: ProjetoDoQuadro
    let sessoes: [Sessao]
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        let agentes = sessoes.compactMap { s in estado.agentes.first { $0.id == s.agent } }
        Button { estado.kanban.abrir(projeto: projeto.name) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(projeto.name).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                Text(Texto.plural(projeto.abertas, "ação", "ações") + (projeto.proxima.map { " · \($0)" } ?? "")).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                if !projeto.area.isEmpty || !sessoes.isEmpty {
                    HStack(spacing: 5) {
                        if !projeto.area.isEmpty { Text("#\(projeto.area.lowercased().replacingOccurrences(of: " ", with: "-"))").font(.metisMono(10)).foregroundStyle(tema.cor("fnt")).lineLimit(1) }
                        Spacer(minLength: 0)
                        ForEach(agentes.prefix(3)) { Busto(agente: $0, estado: estado, tamanho: 20) }
                        if let primeira = sessoes.first {
                            Text(primeira.kind + (sessoes.count > 1 ? " +\(sessoes.count - 1)" : "")).font(.metisMono(10)).foregroundStyle(tema.cor("run"))
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(tema.cor(sobre ? "sel" : "elev"), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { sobre = $0 }
    }
}

struct LinkDeSecao: View {
    let titulo: String
    let acao: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 5) {
                Text(titulo).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(tema.cor("fnt"))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// O Brain, as rotinas, o uso dos planos e os conectores.
struct Rodape: View {
    let estado: EstadoApp
    let largura: CGFloat
    let editar: (Rotina) -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        let estreita = largura < 1080
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 14) {
            if estreita {
                GridRow { brain; rotinas }
                GridRow { uso; conectores }
            } else {
                GridRow { brain; rotinas; uso; conectores }
            }
        }
        .padding(.top, 20)
    }

    private func caixa<C: View>(@ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10, content: conteudo)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(tema.cor("bg").opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
    }

    private var brain: some View {
        caixa {
            HStack {
                LinkDeSecao(titulo: "Brain") { estado.tela = .brain }
                Spacer()
                Text("\(estado.inicio.projetos.count) projetos · \(estado.inicio.notas) notas").font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            }
            GrafoView(grafo: estado.inicio.grafo) { estado.abrirNota($0) }.frame(height: 210)
            let n = estado.inicio.precedentes.count
            Button(n > 0 ? "\(Texto.plural(n, "precedente sugerido", "precedentes sugeridos")) na Entrada" : "Nenhum precedente esperando você") { estado.inicio.filtro = .brain }
                .buttonStyle(.plain).font(.metis(12)).foregroundStyle(tema.cor(n > 0 ? "acct" : "fnt")).disabled(n == 0)
        }
    }

    private var rotinas: some View {
        caixa {
            HStack {
                Text("Rotinas").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer()
                Button("+ nova") { editar(Rotina()) }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
            }
            let vagas = estado.inicio.hoje?.slots ?? []
            ForEach(vagas) { linha($0) }
            ForEach(estado.inicio.rotinas.filter { r in !vagas.contains { $0.routine.id == r.id } }.prefix(4)) { r in
                HStack(spacing: 9) {
                    Image(systemName: "circle.dashed").font(.system(size: 13)).foregroundStyle(tema.cor("fnt"))
                    Text(r.diasPorExtenso.prefix(3)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).frame(width: 38, alignment: .leading)
                    Button { editar(r) } label: {
                        Text("\(Text(r.name).foregroundStyle(tema.cor("mut"))) \(Text("· \(r.active ? Texto.quando(r.next) ?? "sem próxima" : "pausada")").foregroundStyle(tema.cor("fnt")))").font(.metis(12.5)).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
            if estado.inicio.rotinas.isEmpty { Text("Nenhuma rotina. \"+ nova\" agenda um agente.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
        }
    }

    private func linha(_ vaga: Hoje.Vaga) -> some View {
        let rodou = vaga.run?.rodou == true
        let agente = estado.agentes.first { $0.id == vaga.routine.agent }
        let detalhe = [agente?.name, rodou ? nil : vaga.run?.rotulo].compactMap { $0 }.map { " · \($0)" }.joined()
        return HStack(spacing: 9) {
            Image(systemName: rodou ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).foregroundStyle(tema.cor(rodou ? "ok" : "fnt")).accessibilityLabel(rodou ? "rodou" : "ainda não rodou")
            Text(Texto.data(vaga.slot).map(Texto.hora) ?? vaga.routine.time).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).frame(width: 38, alignment: .leading)
            Button { editar(vaga.routine) } label: {
                Text("\(Text(vaga.routine.name).foregroundStyle(tema.cor(rodou ? "mut" : "tx")))\(Text(detalhe).foregroundStyle(tema.cor("fnt")))").font(.metis(12.5)).lineLimit(1)
            }
            .buttonStyle(.plain).help(vaga.run?.detail ?? "")
            Spacer(minLength: 4)
            if let id = vaga.run?.session, estado.sessoes[id] != nil {
                Button("abrir") { estado.tela = .terminal(id) }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
            } else if !rodou {
                Button((Texto.data(vaga.slot) ?? .distantFuture) <= Date() ? "rodar" : "agora") { rodarRotina(vaga.routine, estado) }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
            }
        }
    }

    private var uso: some View {
        caixa {
            LinkDeSecao(titulo: "Uso dos planos") { estado.tela = .ajustes(.recursos) }
            ForEach(["claude", "codex"], id: \.self) { cli in
                let contas = estado.contas[cli]?.accounts ?? []
                ForEach(contas) { conta in
                    let limites = estado.uso[cli]?[conta.id]
                    janela(cli, "5h", limites?.five_hour, conta: contas.count > 1 ? conta.name : cli)
                    janela(cli, "7d", limites?.seven_day, conta: contas.count > 1 ? conta.name : cli)
                }
            }
            if let c = estado.inicio.uso?.gasto("claude"), c.tokens > 0 {
                Text("Hoje: \(Formato.dolar(c.custo)) se fosse pela API · \(Formato.tokens(c.tokens)) tokens do Claude").font(.metis(12)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true)
            }
            if let c = estado.inicio.uso?.gasto("codex"), c.tokens > 0 {
                Text("\(Formato.tokens(c.tokens)) tokens do Codex hoje").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            }
        }
    }

    private func janela(_ cli: String, _ rotulo: String, _ janela: JanelaDeUso?, conta: String) -> some View {
        let usado = janela?.used_pct
        let zera = janela?.resets_at.map { " · " + Formato.falta(ate: $0) } ?? ""
        let texto = usado.map { "\(Int($0.rounded()))%" + zera } ?? "–"
        return HStack(spacing: 9) {
            IconeDoTipo(tipo: cli)
            Text(rotulo).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            Regua(pct: usado ?? 0)
            Text(texto).font(.metisMono(11)).foregroundStyle(tema.cor((usado ?? 0) >= BarraDeStatus.alerta ? "warn" : "mut")).lineLimit(1).fixedSize()
        }
        .help(conta)
    }

    private var conectores: some View {
        caixa {
            LinkDeSecao(titulo: "Conectores") { estado.tela = .conectores }
            ForEach(estado.conectores.prefix(6)) { c in
                HStack(spacing: 9) {
                    Image(systemName: simbolo(c.kind)).font(.system(size: 12)).foregroundStyle(tema.cor("mut")).frame(width: 24, height: 24).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 7))
                    Text(c.name).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Spacer(minLength: 4)
                    Circle().fill(tema.cor("ok")).frame(width: 6, height: 6).help("conectado")
                }
            }
            if estado.conectores.isEmpty { Text("Nenhuma conta ligada à central.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
        }
    }

    private func simbolo(_ tipo: String) -> String {
        ["slack": "number", "clickup": "checkmark.circle", "notion": "doc.text", "github": "chevron.left.forwardslash.chevron.right", "google": "envelope"][tipo] ?? "powerplug"
    }
}

/// O mapa dos projetos num `Canvas` só (sem uma view por nó).
struct GrafoView: View {
    let grafo: GrafoDeProjetos?
    let abrir: (String) -> Void
    @Environment(\.tema) private var tema
    @State private var sobre: String?

    static func cor(_ grupo: String, claro: Bool) -> Color {
        let (escuro, claroHex) = [
            "carreira": ("#a9b87c", "#6b7a2c"), "trabalho": ("#6db3c2", "#1d7487"), "clientes": ("#b49ddc", "#6a4ab3"),
            "pessoal": ("#e39fc2", "#b0457a"), "brain": ("#7fc9a2", "#2b8556"),
        ][grupo] ?? ("#7c819c", "#8a8fa3")
        return Color(nsColor: Tema.ns(claro ? claroHex : escuro))
    }

    var body: some View {
        GeometryReader { g in
            let quadro = InicioEstado.quadro
            let escala = min(g.size.width / quadro.width, g.size.height / quadro.height)
            let dx = (g.size.width - quadro.width * escala) / 2, dy = (g.size.height - quadro.height * escala) / 2
            let ponto = { (n: GrafoDeProjetos.No) in CGPoint(x: dx + n.x * escala, y: dy + n.y * escala) }
            Canvas { c, _ in
                guard let grafo else { return }
                for l in grafo.lacos {
                    var linha = Path()
                    linha.move(to: ponto(grafo.nos[l.a]))
                    linha.addLine(to: ponto(grafo.nos[l.b]))
                    c.stroke(linha, with: .color(l.entre ? tema.cor("acc").opacity(0.45) : tema.cor("line2")), lineWidth: l.entre ? min(3, 0.9 + log2(1 + Double(l.peso)) * 0.5) : 0.8)
                }
                for n in grafo.nos {
                    let p = ponto(n), r = n.raio * (n.projeto == sobre ? 1.25 : 1)
                    c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(Self.cor(n.grupo, claro: tema.claro).opacity(n.ehProjeto ? 1 : 0.75)))
                }
                for n in grafo.nos where n.ehProjeto {
                    let p = ponto(n), aceso = n.projeto == sobre
                    c.draw(Text(n.nome.count > 24 ? n.nome.prefix(23) + "…" : n.nome).font(.metis(aceso ? 11 : 9.5, aceso ? .semibold : .regular)).foregroundStyle(tema.cor(aceso ? "tx" : "mut")), at: CGPoint(x: p.x, y: p.y + n.raio + 8))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { fase in
                if case .active(let p) = fase { sobre = perto(p, ponto)?.projeto } else { sobre = nil }
            }
            .onTapGesture { p in if let n = perto(p, ponto) { abrir(n.nome) } }
        }
        .accessibilityLabel("Grafo do Brain: \(grafo?.nos.count(where: \.ehProjeto) ?? 0) projetos")
    }

    private func perto(_ p: CGPoint, _ ponto: (GrafoDeProjetos.No) -> CGPoint) -> GrafoDeProjetos.No? {
        grafo?.nos.map { ($0, hypot(ponto($0).x - p.x, ponto($0).y - p.y)) }.filter { $0.1 < 16 }.min { $0.1 < $1.1 }?.0
    }
}
