import MetisNucleo
import SwiftUI

/// O passo aberto: os parâmetros, o que entrou e o que saiu na última execução. Preso à direita, uma coluna por vez;
/// expandido, as três lado a lado por cima do canvas.
struct PainelDoPasso: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    let id: String
    let desenho: DesenhoDaAutomacao
    @Environment(\.tema) private var tema
    @State private var titulo = ""
    @State private var erroDoTitulo: String?
    @State private var ajustes = false
    @FocusState private var noTitulo: Bool

    private var passo: PassoDaAutomacao? { desenho.passo(id) }
    private var tipo: TipoDePasso { passo?.tipo ?? .gatilho }
    private var rodou: PassoExecutado? { a.doPainel?.passos[id] }

    var body: some View {
        VStack(spacing: 0) {
            alto
            Rectangle().fill(tema.hair).frame(height: 1)
            if a.largo {
                HStack(spacing: 0) {
                    coluna("Entrada") { entrada }
                    Rectangle().fill(tema.hair).frame(width: 1)
                    parametros.frame(minWidth: 340, maxWidth: .infinity)
                    Rectangle().fill(tema.hair).frame(width: 1)
                    coluna("Saída") { saida }
                }
            } else {
                switch a.lado { case .passo: parametros; case .entrada: rolagem { entrada }; case .saida: rolagem { saida } }
                if a.lado != .saida, let r = rodou { resultado(r) }
            }
        }
        .background(tema.cor("side"))
        .onAppear { titulo = passo?.titulo ?? "" }
        .onChange(of: passo?.titulo) { _, t in if !noTitulo { titulo = t ?? "" } }
        .onChange(of: noTitulo) { _, foco in if !foco { trocarNome() } }
        .onDisappear { trocarNome() }
    }

    private func trocarNome() {
        guard let p = passo, titulo != p.titulo, a.mexe else { return }
        erroDoTitulo = a.renomear(id, titulo)
        if let e = erroDoTitulo { estado.avisarAqui(e); titulo = p.titulo; erroDoTitulo = nil }
    }

    // MARK: O alto

    private var alto: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                Group {
                    if tipo == .agente, let p = passo { RostoDoPasso(estado: estado, passo: p, tamanho: 38) }
                    else if tipo == .ferramenta, let f = passo?.texto("ferramenta").nadaSeVazio { MarcaView(marca: FerramentaDoCatalogo.marca(f), tamanho: 38) }
                    else { Image(systemName: passo == nil ? desenho.gatilho.tipo.simbolo : tipo.simbolo).font(.system(size: 17)).foregroundStyle(CorDoPasso.de(tipo, passo, tema)).frame(width: 38, height: 38).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 11)) }
                }
                VStack(alignment: .leading, spacing: 1) {
                    if passo != nil, a.mexe {
                        TextField("Nome do passo", text: $titulo).textFieldStyle(.plain).font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx")).focused($noTitulo).onSubmit { noTitulo = false }.help("O nome é usado nas expressões; precisa ser único")
                    } else { Text(passo?.titulo ?? desenho.blocos[0].titulo).font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1) }
                    Text(passo?.desligado == true ? "\(tipo.rotulo) · desligado" : tipo.rotulo).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                }
                Spacer(minLength: 0)
                if a.largo { testar }
                BotaoDeSimbolo(simbolo: a.largo ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", ajuda: a.largo ? "Prender à direita" : "Expandir: entrada, passo e saída lado a lado", tamanho: 26) { a.largo.toggle() }
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Voltar ao canvas (Esc)", tamanho: 26) { a.painel = nil }
            }
            if !a.largo {
                HStack(spacing: 8) {
                    Segmentado(opcoes: [(AutomacoesEstado.Lado.passo, "Passo"), (.entrada, "Entrada"), (.saida, "Saída")], escolhida: Binding(get: { a.lado }, set: { a.lado = $0 }))
                    Spacer(minLength: 0)
                    testar
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 11)
    }

    @ViewBuilder
    private var testar: some View {
        if passo != nil, a.mexe { Button { a.testar(passo: id) } label: { Label("Testar passo", systemImage: "play.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(a.ocupado != nil).help("Roda só este passo, com as entradas da última execução") }
    }

    private func coluna(_ nome: String, @ViewBuilder _ dentro: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(nome).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 16).padding(.top, 14)
            rolagem(dentro)
        }
        .frame(maxWidth: .infinity)
    }

    private func rolagem(@ViewBuilder _ dentro: () -> some View) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) { dentro() }.padding(16).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: .infinity)
    }

    // MARK: Parâmetros

    private var parametros: some View {
        rolagem {
            if rodou?.estado == .esperando {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Esperando você").font(.metis(13, .semibold)).foregroundStyle(tema.cor("wait"))
                    Text("Responda no cartão de aprovação, ou na DM do Slack. A automação segue assim que você responder.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
                }
                .padding(13).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("wait").opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            }
            if !a.editando { Text("O desenho desta execução, só para ler.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
            Group {
                if let p = passo {
                    FormularioDoPasso(estado: estado, a: a, passo: p, expressoes: expressoes)
                    maisAjustes(p)
                } else { FormularioDoGatilho(a: a, gatilho: desenho.gatilho) }
            }
            .disabled(!a.mexe)
        }
    }

    @ViewBuilder
    private func maisAjustes(_ p: PassoDaAutomacao) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.smooth(duration: 0.2)) { ajustes.toggle() } } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(ajustes ? 90 : 0)); Text("Mais ajustes").font(.metis(12.5, .medium)) }.foregroundStyle(tema.cor("mut")).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if ajustes {
                Toggle(p.desligado ? "Desligado: os dados passam direto, sem rodar" : "Ligado", isOn: Binding(get: { !p.desligado }, set: { _ in a.alternarLigado(p.id) })).toggleStyle(.switch).controlSize(.small).font(.metis(13)).foregroundStyle(tema.cor("tx"))
                if let f = p.fixado {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(PassoExecutado.rotulo(PassoExecutado.contar(f))) de dados fixados: no teste, valem no lugar da chamada.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        BotaoDeTexto(texto: "Desafixar") { a.mudar(passo: p.id, "fixado") { $0["fixado"] = nil } }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) { Text("Nas expressões:").font(.metis(12.5)).foregroundStyle(tema.cor("mut")); PecaDeExpressao(texto: "\(p.titulo).campo"); Text("ou").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")); PecaDeExpressao(texto: "\(p.id).campo") }
                BotaoConfirmado(rotulo: "Tirar o passo", confirmar: "Tirar mesmo") { a.tirar(p.id) }
            }
        }
        .padding(.top, 4)
    }

    /// O que dá para usar neste passo: o gatilho e a saída de quem vem antes, com os campos já vistos numa execução.
    private var expressoes: [(passo: String, campos: [String])] {
        desenho.antes(de: id).map { de in
            if de == DesenhoDaAutomacao.gatilho { return ("gatilho", ["hoje", "agora"] + (desenho.gatilho.tipo == .evento || desenho.gatilho.tipo == .sondagem ? ["entrada"] : [])) }
            let combinados = desenho.passo(de)?.saida.map(\.campo) ?? [], vistos = a.doPainel?.passos[de]?.saida?.campos?.chaves ?? []
            return (desenho.titulo(de), combinados + vistos.filter { !combinados.contains($0) })
        }
    }

    // MARK: Entrada e saída

    @ViewBuilder
    private var entrada: some View {
        if id == DesenhoDaAutomacao.gatilho { vazio("O gatilho é o começo: não recebe nada, só dispara.") }
        else if let e = rodou?.entrada { dados(e) }
        else {
            vazio(a.doPainel == nil ? "Nada chegou aqui ainda. Teste a automação para ver o que este passo recebe." : "Nada chegou neste passo nessa execução.")
            if a.mexe { Button { a.testar() } label: { Label("Testar a automação", systemImage: "play.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)) }
        }
        if !expressoes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Dá para usar aqui").font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("mut"))
                ForEach(expressoes, id: \.passo) { e in
                    FlowDeAnexos(espaco: 6) {
                        ForEach([e.passo] + e.campos.prefix(12).map { "\(e.passo).\($0)" }, id: \.self) { t in
                            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("{{\(t)}}", forType: .string); estado.avisarAqui("Copiado: {{\(t)}}") } label: { PecaDeExpressao(texto: t) }.buttonStyle(.plain).help("Copiar")
                        }
                    }
                }
            }
        }
        procedencia
    }

    @ViewBuilder
    private var saida: some View {
        if let r = rodou {
            HStack(spacing: 8) {
                Circle().fill(tema.cor(r.estado.cor)).frame(width: 8, height: 8)
                Text(([r.estado.rotulo] + (r.estado == .ok ? [PassoExecutado.rotulo(r.itens)] : []) + (r.durou.isEmpty ? [] : [r.durou])).joined(separator: " · ")).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                Spacer(minLength: 0)
                if a.mexe, let p = passo, p.fixado != nil || r.estado == .ok && r.saida != nil {
                    BotaoDeSimbolo(simbolo: p.fixado == nil ? "pin" : "pin.fill", ajuda: p.fixado == nil ? "Fixar: os próximos testes usam estes dados sem chamar o passo" : "Desafixar: os testes voltam a chamar o passo", ligado: p.fixado != nil, tamanho: 26) { a.mudar(passo: id, "fixado") { $0["fixado"] = p.fixado == nil ? r.saida : nil } }
                }
            }
            if let n = r.nota { Text(n).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            if let e = r.erro { CaixaDeErro(texto: e).textSelection(.enabled) }
            if let s = r.saida { dados(s) } else if r.estado == .ok { vazio("O passo não devolveu dados.") }
            acoes(r)
            procedencia
        } else if let f = passo?.fixado { Text("Dados fixados").font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")); dados(f) }
        else { vazio("Sem saída ainda. Teste o passo ou a automação.") }
    }

    @ViewBuilder
    private func acoes(_ r: PassoExecutado) -> some View {
        if let e = a.doPainel?.resumo {
            HStack(spacing: 8) {
                if r.estado == .erro, e.estado == .erro { Button("Pedir conserto") { a.pedirConserto(e.id) }.buttonStyle(BotaoMetis(papel: .normal)).help("Abre um Claude com o arquivo e o erro; a correção vai só para o rascunho") }
                if passo != nil, e.estado != .rodando, !a.editando || e.teste, [.erro, .ok, .recusado].contains(r.estado) { Button("Repetir daqui") { a.reexecutar(e.id, desde: id) }.buttonStyle(BotaoMetis(papel: .normal)).help("Roda de novo daqui, com as entradas guardadas") }
                if let s = r.sessao { Button("Abrir o terminal") { estado.tela = .terminal(s) }.buttonStyle(BotaoMetis(papel: .normal)) }
            }
        }
    }

    @ViewBuilder
    private var procedencia: some View {
        if rodou != nil, let e = a.doPainel?.resumo { Text(e.id == a.teste ? "Do teste de agora" : "Da execução #\(e.id), \(Relogio.quando(e.comecou))").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")) }
    }

    private func vazio(_ t: String) -> some View { Text(t).font(.metis(13)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder
    private func dados(_ v: JSONEmOrdem) -> some View {
        if TabelaDeDados.de(v) != nil { Segmentado(opcoes: [(false, "Tabela"), (true, "JSON")], escolhida: Binding(get: { a.emJson }, set: { a.emJson = $0 })) }
        DadosView(valor: v, emJson: a.emJson)
    }

    private func resultado(_ r: PassoExecutado) -> some View {
        Button { a.lado = .saida } label: {
            HStack(spacing: 8) {
                Circle().fill(tema.cor(r.estado.cor)).frame(width: 8, height: 8)
                Text(r.durou.isEmpty ? r.estado.rotulo : "\(r.estado.rotulo) · \(r.durou)").font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx"))
                Text(r.erro ?? (r.estado == .ok ? "saída: \(PassoExecutado.rotulo(r.itens))" : r.nota ?? "")).font(.metis(12.5)).foregroundStyle(tema.cor(r.erro == nil ? "mut" : "err")).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(tema.cor("fnt"))
            }
            .padding(.horizontal, 16).frame(height: 40).background(tema.cor("elev").opacity(0.6)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Ver a saída")
    }
}

/// `{{Passo.campo}}` como peça verde.
struct PecaDeExpressao: View {
    let texto: String
    @Environment(\.tema) private var tema
    var body: some View { Text(texto).font(.metisMono(11.5)).foregroundStyle(tema.cor("ok")).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 2).background(tema.cor("ok").opacity(0.13), in: RoundedRectangle(cornerRadius: 5)) }
}

/// Os dados de um passo: em tabela quando dá, em JSON quando não.
private struct DadosView: View {
    let valor: JSONEmOrdem
    let emJson: Bool
    @Environment(\.tema) private var tema
    private static let maximo = 100

    var body: some View {
        if !emJson, let tabelas = TabelaDeDados.de(valor) {
            ForEach(Array(tabelas.enumerated()), id: \.offset) { _, t in
                VStack(alignment: .leading, spacing: 6) {
                    if let nome = t.titulo { Text("\(nome) · \(t.linhas.count)").font(.metis(12, .medium)).foregroundStyle(tema.cor("mut")) }
                    tabela(t)
                    if t.linhas.count > Self.maximo { Text("As primeiras \(Self.maximo) de \(t.linhas.count). O resto está em JSON.").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")) }
                }
            }
        } else { json }
    }

    private var json: some View {
        let t = valor.texto ?? valor.escrever(identado: true)
        return Text(t.count > 60_000 ? t.prefix(60_000) + "\n…" : t).font(.metisMono(11.5)).foregroundStyle(tema.cor("tx")).textSelection(.enabled).lineSpacing(2)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10))
    }

    private func tabela(_ t: TabelaDeDados) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { ForEach(Array(t.colunas.enumerated()), id: \.offset) { i, c in celula(c, "mut", .medium, t.numericas.contains(i)) } }
                ForEach(Array(t.linhas.prefix(Self.maximo).enumerated()), id: \.offset) { _, l in
                    Rectangle().fill(tema.hair).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow { ForEach(Array(l.enumerated()), id: \.offset) { i, c in celula(c, "tx", .regular, t.numericas.contains(i)) } }
                }
            }
        }
        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10)).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func celula(_ c: String, _ cor: String, _ peso: Font.Weight, _ numero: Bool) -> some View {
        Text(c.count > 160 ? c.prefix(160) + "…" : c).font(.metis(12, peso)).monospacedDigit().foregroundStyle(tema.cor(cor)).lineLimit(1).textSelection(.enabled).frame(maxWidth: 240, alignment: numero ? .trailing : .leading)
            .padding(.horizontal, 10).padding(.vertical, 7).gridColumnAlignment(numero ? .trailing : .leading).help(c.count > 30 ? String(c.prefix(400)) : "")
    }
}
