import MetisNucleo
import SwiftUI

/// "O que acontece depois?": agentes da galeria, as ferramentas de cada conta e a lógica, com busca. No gatilho, os jeitos
/// de começar.
struct GavetaDePassos: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    let onde: OndeEntra
    let desenho: DesenhoDaAutomacao
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var aberta: String?
    @FocusState private var naBusca: Bool

    private var alvo: String { Kanban.dobrar(busca.trimmingCharacters(in: .whitespaces)) }
    private var buscando: Bool { !alvo.isEmpty }
    private func serve(_ t: String) -> Bool { !buscando || Kanban.dobrar(t).contains(alvo) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(onde == .gatilho ? "Quando ela começa?" : "O que acontece depois?").font(.metis(16, .semibold)).foregroundStyle(tema.cor("tx"))
                    Text(lugar).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(2)
                }
                Spacer(minLength: 0)
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar (Esc)", tamanho: 26) { a.gaveta = nil }
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.top, 16)
            if onde != .gatilho {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                    TextField("Buscar passo, conector ou agente", text: $busca).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).focused($naBusca).onSubmit(primeiro).onExitCommand { if busca.isEmpty { a.gaveta = nil } else { busca = "" } }
                }
                .padding(.horizontal, 11).frame(height: 34).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).stroke(tema.cor("line2"), lineWidth: 1) }
                .padding(.horizontal, 16).padding(.top, 14)
            }
            ScrollView { LazyVStack(alignment: .leading, spacing: 20) { if onde == .gatilho { gatilhos } else { passos } }.padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 24) }
        }
        .onAppear { naBusca = onde != .gatilho }
    }

    private var lugar: String {
        func nome(_ id: String) -> String { id == DesenhoDaAutomacao.gatilho ? "do gatilho" : "de «\(desenho.passo(id)?.titulo ?? id)»" }
        switch onde {
        case .gatilho: return "Trocar o jeito de começar não mexe nos passos."
        case .entre: return "Entra no meio da ligação."
        case .depois(let id, let r): return "Depois \(nome(id))\(r.map { ", no ramo \($0.rawValue)" } ?? "")."
        case .solto: return "Entra solto no canvas; ligue depois."
        }
    }

    private func secao(_ nome: String, @ViewBuilder _ dentro: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(nome).font(.metis(12, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.bottom, 3); dentro() }
    }

    private func linha(_ nome: String, _ texto: String, recuo: Bool = false, @ViewBuilder icone: @escaping () -> some View, @ViewBuilder ponta: @escaping () -> some View = { EmptyView() }, acao: @escaping () -> Void) -> some View {
        ComMouse { sobre in
            Button(action: acao) {
                HStack(spacing: 11) {
                    icone().frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nome).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        if !texto.isEmpty { Text(texto).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 0)
                    ponta()
                }
                .padding(.leading, recuo ? 14 : 8).padding(.trailing, 8).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func simbolo(_ s: String, _ cor: Color) -> some View {
        Image(systemName: s).font(.system(size: 14)).foregroundStyle(cor).frame(width: 30, height: 30).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 9))
    }

    private var gatilhos: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(GatilhoDaAutomacao.Tipo.allCases, id: \.self) { t in
                linha(t.rotulo, t.dica) { simbolo(t.simbolo, CorDoPasso.de(.gatilho, nil, tema)) } ponta: {
                    if desenho.gatilho.tipo == t { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(tema.cor("acct")) }
                } acao: { a.trocarGatilho(t) }
            }
        }
    }

    // MARK: Passos

    private var agentes: [(passo: PassoDaAutomacao, nome: String, sub: String)] {
        var r: [(PassoDaAutomacao, String, String)] = [(PassoDaAutomacao(.agente, titulo: "Pedido ao Claude", ["cli": .texto("claude")]), "Claude Code", "sem papel"), (PassoDaAutomacao(.agente, titulo: "Pedido ao Codex", ["cli": .texto("codex")]), "Codex", "sem papel")]
        r += (a.catalogo?.agentes ?? []).map { g in (PassoDaAutomacao(.agente, titulo: "Pedido para \(g.nome)", ["agente": .texto(g.id), "cli": .texto(g.cli)]), g.nome, g.cli == "codex" ? "Codex" : "Claude") }
        return r.filter { serve("\($0.1) \($0.2) agente") }
    }
    private var ferramentas: [FerramentaDoCatalogo] { (a.catalogo?.ferramentas ?? []).filter { serve("\($0.grupo.nome) \($0.titulo) \($0.nome) \($0.descricao)") } }
    private var logica: [TipoDePasso] { TipoDePasso.logica.filter { serve("\($0.rotulo) \($0.dica)") } }

    private func por(_ f: FerramentaDoCatalogo) { a.adicionar(PassoDaAutomacao(.ferramenta, titulo: f.titulo, ["ferramenta": .texto(f.nome), "argumentos": .objeto([:])])) }

    /// Enter na busca escolhe o primeiro da lista.
    private func primeiro() {
        guard buscando else { return }
        if let g = agentes.first { a.adicionar(g.passo) } else if let f = ferramentas.first { por(f) } else if let t = logica.first { a.adicionar(PassoDaAutomacao(t)) }
    }

    @ViewBuilder
    private var passos: some View {
        let g = agentes, f = ferramentas, l = logica
        if !g.isEmpty {
            secao("Agentes") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(Array(g.enumerated()), id: \.offset) { _, x in
                        ComMouse { sobre in
                            Button { a.adicionar(x.passo) } label: {
                                VStack(spacing: 5) {
                                    RostoDoPasso(estado: estado, passo: x.passo, tamanho: 38)
                                    Text(x.nome).font(.metis(12, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                                    Text(x.sub).font(.metis(11)).foregroundStyle(tema.cor("fnt"))
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 9).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        if !l.isEmpty {
            secao("Lógica e dados") { ForEach(l, id: \.self) { t in linha(t.rotulo, t.dica) { simbolo(t.simbolo, CorDoPasso.de(t, nil, tema)) } acao: { a.adicionar(PassoDaAutomacao(t)) } } }
        }
        if !f.isEmpty || !buscando {
            secao("Conectores") {
                if a.catalogo == nil {
                    if let e = a.erroDoCatalogo {
                        VStack(alignment: .leading, spacing: 8) { Text("Não deu para ler as ferramentas: \(e)").font(.metis(12.5)).foregroundStyle(tema.cor("err")); Button("Tentar de novo") { Task { await a.lerCatalogo() } }.buttonStyle(BotaoMetis(papel: .normal)) }.padding(8)
                    } else { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Lendo as ferramentas de cada conta…").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }.padding(8) }
                }
                if buscando { ForEach(f) { x in ferramenta(x, comMarca: true) } } else {
                    ForEach(FerramentaDoCatalogo.porConta(f), id: \.id) { c in
                        linha(c.nome, "\(c.ferramentas.count) \(c.ferramentas.count == 1 ? "ferramenta" : "ferramentas")") { MarcaView(marca: FerramentaDoCatalogo.marca(c.ferramentas[0].nome), tamanho: 30) } ponta: {
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(tema.cor("fnt")).rotationEffect(.degrees(aberta == c.id ? 90 : 0))
                        } acao: { withAnimation(.smooth(duration: 0.2)) { aberta = aberta == c.id ? nil : c.id } }
                        if aberta == c.id { ForEach(c.ferramentas) { ferramenta($0, comMarca: false) } }
                    }
                    Text("Cada conta ligada em Conectores aparece aqui com as ferramentas dela.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.top, 8)
                }
            }
        }
        if buscando, g.isEmpty, f.isEmpty, l.isEmpty { Text("Nada com «\(busca)». Tente o nome do conector ou o que o passo faz.").font(.metis(13)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 8) }
    }

    private func ferramenta(_ f: FerramentaDoCatalogo, comMarca: Bool) -> some View {
        linha(f.titulo, f.descricao, recuo: !comMarca) { if comMarca { MarcaView(marca: FerramentaDoCatalogo.marca(f.nome), tamanho: 30) } else { Circle().fill(tema.cor("line2")).frame(width: 5, height: 5) } } ponta: {
            if f.pessoas { Image(systemName: "lock").font(.system(size: 11)).foregroundStyle(tema.cor("wait")).help("Fala com outras pessoas: pede aprovação, e no teste vira ensaio") }
        } acao: { por(f) }
    }
}

// MARK: - Detalhes

/// O que roda, as versões, a diferença para a publicada e o arquivo.
struct DetalhesView: View {
    let a: AutomacoesEstado
    let detalhe: DetalheDaAutomacao
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Detalhes e versões").font(.metis(16, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer(minLength: 0)
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Fechar (Esc)", tamanho: 26) { a.detalhes = false }
            }
            .padding(.leading, 20).padding(.trailing, 12).padding(.top, 16).padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    secao("O que roda") {
                        Text(oQueRoda).font(.metis(13.5)).foregroundStyle(tema.cor("tx")).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    }
                    secao("Versões") {
                        if detalhe.versoes.isEmpty { nota("Nenhuma ainda. Publicar grava a primeira.") }
                        ForEach(Array(detalhe.versoes.enumerated()), id: \.element.id) { i, v in
                            HStack(spacing: 10) {
                                Text("v\(v.numero)").font(.metis(13.5, .semibold)).monospacedDigit().foregroundStyle(tema.cor("tx")).frame(width: 36, alignment: .leading)
                                Text(Relogio.quando(v.quando)).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                                Spacer(minLength: 0)
                                if i == 0 { Etiqueta(texto: "no ar", cor: tema.cor("ok")) } else { BotaoConfirmado(rotulo: "Publicar de novo", confirmar: "Publicar a v\(v.numero)") { a.publicar(versao: v) }.disabled(a.ocupado != nil) }
                            }
                            .frame(minHeight: 32)
                        }
                    }
                    secao(a.publicada.map { "Diferença da v\($0) para o rascunho" } ?? "Diferença") {
                        if a.publicada == nil { nota("Ainda não publicada: tudo no rascunho é novo.") } else if detalhe.diferenca.isEmpty { nota("O rascunho é igual à publicada.") } else { diferenca }
                        if a.gravacao == .esperando || a.gravacao == .salvando { nota("Há mudanças ainda salvando; a diferença atualiza em seguida.") }
                    }
                    secao("Arquivo") {
                        nota("Um YAML legível, com histórico num git local. Editar à mão também vale, e só mexe no rascunho.")
                        HStack(spacing: 8) {
                            Text(Formato.caminhoCurto(detalhe.arquivo)).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(detalhe.arquivo)
                            Spacer(minLength: 0)
                            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: detalhe.arquivo)]) }.buttonStyle(BotaoMetis(papel: .normal))
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var oQueRoda: String {
        guard let v = a.publicada else { return "Nada ainda: ela só roda depois de publicada. Testar roda o rascunho em ensaio." }
        let g = detalhe.publicada?.gatilho ?? detalhe.rascunho.gatilho
        return detalhe.resumo.ativa ? g.tipo == .manual ? "Sempre a v\(v), quando você mandar." : "Sempre a v\(v), sozinha: \(g.quando)." : "A v\(v), só quando você mandar. Está pausada (\(g.quando))."
    }

    private func secao(_ nome: String, @ViewBuilder _ dentro: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(nome).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("mut")); dentro() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func nota(_ t: String) -> some View { Text(t).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }

    private var diferenca: some View {
        // As duas linhas de nome do arquivo (--- e +++) repetem o título da seção.
        let linhas = detalhe.diferenca.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.hasPrefix("---") && !$0.hasPrefix("+++") }
        return ScrollView(.horizontal) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(linhas.enumerated()), id: \.offset) { _, l in
                    let cor = l.hasPrefix("+") ? "ok" : l.hasPrefix("-") ? "err" : nil
                    Text(l.isEmpty ? " " : String(l)).font(.metisMono(11.5)).foregroundStyle(tema.cor(l.hasPrefix("@@") ? "acct" : cor == nil ? "mut" : "tx")).fixedSize().padding(.horizontal, 10).padding(.vertical, 1.5).frame(minWidth: 360, alignment: .leading).background { if let cor { Rectangle().fill(tema.cor(cor).opacity(0.13)) } }
                }
            }
            .padding(.vertical, 8)
        }
        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 10))
    }
}
