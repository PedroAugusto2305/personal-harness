import AppKit
import MetisNucleo
import SwiftUI

/// Os itens da conversa: a sua mensagem, a do agente, o pensamento, as ferramentas, o plano e os
/// marcos do turno. Cada um só se redesenha quando a versão dele muda.
struct ItemView: View, Equatable {
    let item: ItemDaConversa
    let planoCurto: Bool
    let fonte: String
    let nucleo: Nucleo?

    nonisolated static func == (a: Self, b: Self) -> Bool { a.item == b.item && a.planoCurto == b.planoCurto && a.fonte == b.fonte }

    var body: some View {
        switch item.tipo {
        case "voce": MensagemSua(item: item, fonte: fonte, nucleo: nucleo)
        case "agente": MensagemDoAgente(item: item, fonte: fonte, nucleo: nucleo)
        case "pensamento": Pensamento(item: item)
        case "plano": PlanoView(item: item, curto: planoCurto)
        case "evento": EventoView(item: item)
        default: FerramentaView(item: item, fonte: fonte, nucleo: nucleo)
        }
    }
}

private func hora(_ iso: String?) -> String {
    guard let iso else { return "" }
    let data = (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(iso, strategy: .iso8601))
    return data?.formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour().minute().locale(Locale(identifier: "pt_BR"))) ?? ""
}

/// A sua mensagem, num balão à direita. Os anexos aparecem como prévia e o caminho deles sai do texto.
struct MensagemSua: View {
    let item: ItemDaConversa
    let fonte: String
    let nucleo: Nucleo?
    @Environment(\.tema) private var tema
    @Environment(\.acoesDaConversa) private var acoes

    var body: some View {
        let anexos = item.anexos ?? []
        let texto = RegrasDaBarra.semCaminhos(item.texto ?? "", (item.imagens ?? []).compactMap(\.arquivo) + anexos.map(\.arquivo))
        HStack(spacing: 0) {
            Spacer(minLength: 60)
            VStack(alignment: .trailing, spacing: 5) {
                VStack(alignment: .leading, spacing: 8) {
                    if let imagens = item.imagens, !imagens.isEmpty { FaixaDeImagens(imagens: imagens, versao: item.v, fonte: fonte, nucleo: nucleo, altura: 150) }
                    if !anexos.isEmpty {
                        FlowDeAnexos {
                            ForEach(anexos, id: \.arquivo) { a in
                                CartaoDeAnexo(nome: a.nome, tipo: a.tipo, tamanho: a.tamanho, miniatura: nucleo?.miniatura(a.arquivo)) { acoes?.ver(.arquivo(a.arquivo)) }
                            }
                        }
                    }
                    if !texto.isEmpty {
                        TextoRico(texto: NSAttributedString(string: texto, attributes: atributos), justo: true, mensagem: texto)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(tema.cor("elev"), in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 5, topTrailingRadius: 16))
                if item.fila == true {
                    Text("entrou na fila enquanto o agente trabalhava").font(.metis(11)).foregroundStyle(tema.cor("fnt"))
                }
            }
        }
        .help(hora(item.hora))
        .padding(.top, 14).padding(.bottom, 6)
    }

    private var atributos: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3.5
        return [.font: Letras.fonte(14), .foregroundColor: tema.nsCor("tx"), .paragraphStyle: p]
    }
}

struct MensagemDoAgente: View {
    let item: ItemDaConversa
    let fonte: String
    let nucleo: Nucleo?
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            MarkdownView(texto: item.texto ?? "", chave: "\(fonte)|\(item.id)|\(item.v)")
            if let imagens = item.imagens, !imagens.isEmpty { FaixaDeImagens(imagens: imagens, versao: item.v, fonte: fonte, nucleo: nucleo, altura: 220) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Copiar e a hora aparecem no canto com o mouse em cima, sem abrir um vão entre as mensagens.
        .overlay(alignment: .topTrailing) {
            if sobre {
                HStack(spacing: 6) {
                    Text(hora(item.hora)).font(.metis(11)).foregroundStyle(tema.cor("fnt"))
                    BotaoCopiar(texto: item.texto ?? "")
                }
                .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 2)
                .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 8))
                .offset(y: -6)
            }
        }
        .contentShape(Rectangle())
        .onHover { sobre = $0 }
        .padding(.vertical, 5)
    }
}

/// Miniaturas lado a lado; clicar abre com zoom.
struct FaixaDeImagens: View {
    let imagens: [ImagemDaConversa]
    let versao: Int
    let fonte: String
    let nucleo: Nucleo?
    var altura: CGFloat = 120
    @Environment(\.tema) private var tema
    @Environment(\.acoesDaConversa) private var acoes

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(imagens, id: \.self) { i in
                    let url = nucleo?.imagem(i, fonte: fonte, versao: versao)
                    Button {
                        if let url { acoes?.ver(.remota(url, titulo: i.nome ?? i.arquivo.map { ($0 as NSString).lastPathComponent } ?? "Imagem")) }
                    } label: {
                        ImagemDoNucleo(url: url, maximo: altura * 3)
                            .frame(minWidth: 60, maxWidth: altura * 2.4, minHeight: altura * 0.5, maxHeight: altura)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(tema.hair, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(i.nome ?? i.arquivo ?? "Abrir a imagem")
                }
            }
            // A altura não depende de a imagem ter chegado: senão a conversa cresce com você lendo.
            .frame(height: altura, alignment: .topLeading)
        }
        .scrollIndicators(.never)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Uma linha que abre: ferramenta, pensamento, resumo.
struct LinhaQueAbre<Rotulo: View, Corpo: View>: View {
    var simbolo: String
    var rodando = false
    var temCorpo = true
    @Binding var aberta: Bool
    @ViewBuilder var rotulo: Rotulo
    @ViewBuilder var corpo: Corpo
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { if temCorpo { aberta.toggle() } } label: {
                HStack(spacing: 8) {
                    Group {
                        if rodando { ProgressView().controlSize(.mini) } else {
                            Image(systemName: simbolo).font(.system(size: 11.5)).foregroundStyle(tema.cor("fnt"))
                        }
                    }
                    .frame(width: 16)
                    rotulo
                    if temCorpo {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(tema.cor("fnt"))
                            .rotationEffect(.degrees(aberta ? 90 : 0)).opacity(sobre || aberta ? 1 : 0)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6).frame(minHeight: 26)
                .background(sobre && temCorpo ? tema.cor("elev").opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { sobre = $0 }
            if aberta, temCorpo { corpo.padding(.leading, 30).padding(.top, 4).padding(.bottom, 8) }
        }
    }
}

struct Pensamento: View {
    let item: ItemDaConversa
    @Environment(\.tema) private var tema
    @State private var aberto = false

    var body: some View {
        LinhaQueAbre(simbolo: "sparkle", aberta: $aberto) {
            Text("Pensou").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            if !aberto {
                Text((item.texto ?? "").split(separator: "\n").first.map { String($0.prefix(140)) } ?? "")
                    .font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            }
        } corpo: {
            MarkdownView(texto: item.texto ?? "", chave: "p\(item.id)|\(item.v)", tamanho: 13).opacity(0.85)
        }
    }
}

struct FerramentaView: View {
    let item: ItemDaConversa
    let fonte: String
    let nucleo: Nucleo?
    @Environment(\.tema) private var tema
    @Environment(\.acoesDaConversa) private var acoes
    @State private var aberta = false

    static let simbolos = [
        "comando": "terminal", "leitura": "doc.text", "edicao": "pencil", "busca": "magnifyingglass", "web": "globe", "mcp": "powerplug",
        "agente": "person.2", "skill": "sparkle", "pergunta": "questionmark.bubble", "plano": "checklist", "imagem": "photo", "outra": "wrench.and.screwdriver",
    ]

    var body: some View {
        let edicao = item.diff?.isEmpty == false || item.patch != nil
        let temCorpo = item.detalhe?.isEmpty == false || item.saida?.isEmpty == false || edicao || item.arquivo != nil
        VStack(alignment: .leading, spacing: 4) {
            LinhaQueAbre(simbolo: Self.simbolos[item.categoria ?? "outra"] ?? "wrench.and.screwdriver", rodando: item.estado == "rodando", temCorpo: temCorpo, aberta: $aberta) {
                if item.voce == true {
                    Text("você").font(.metis(10.5, .medium)).foregroundStyle(tema.cor("mut"))
                        .padding(.horizontal, 5).padding(.vertical, 1).background(tema.cor("elev"), in: Capsule())
                }
                let ehComando = item.categoria == "comando" && item.detalhe?.hasPrefix(item.rotulo ?? "\u{0}") == true
                Text(item.rotulo ?? item.nome ?? "Ferramenta").font(ehComando ? .metisMono(12) : .metis(12.5))
                    .foregroundStyle(tema.cor("mut")).lineLimit(1).truncationMode(.tail)
                if edicao { ContaDoDiff(item: item) }
                if item.estado == "erro" {
                    Text(item.codigo.flatMap { $0 == 0 ? nil : "código \($0)" } ?? "erro").font(.metis(11, .medium)).foregroundStyle(tema.cor("err"))
                }
            } corpo: {
                VStack(alignment: .leading, spacing: 8) {
                    if let arquivo = item.arquivo {
                        Button { acoes?.abrirArquivo(CaminhoDaConversa.resolver(arquivo, pasta: acoes?.pasta ?? "")) } label: {
                            Label("Ver \((arquivo as NSString).lastPathComponent)", systemImage: "doc").font(.metis(11.5, .medium)).foregroundStyle(tema.cor("acct"))
                        }
                        .buttonStyle(.plain).help(arquivo)
                    }
                    if edicao { DiffView(linhas: LinhaDoDiff.doItem(item) ?? [], arquivo: item.arquivo) } else if let d = item.detalhe, !d.isEmpty {
                        if item.lingua == "markdown" { MarkdownView(texto: d, chave: "d\(item.id)|\(item.v)", tamanho: 13) } else {
                            BlocoDeCodigo(lingua: item.lingua ?? "", texto: d, pequeno: true)
                        }
                    }
                    if let s = item.saida, !s.isEmpty {
                        if item.lingua == "markdown", item.categoria == "web" { MarkdownView(texto: s, chave: "s\(item.id)|\(item.v)", tamanho: 13) } else { SaidaView(texto: s) }
                    }
                }
            }
            if let imagens = item.imagens, !imagens.isEmpty {
                FaixaDeImagens(imagens: imagens, versao: item.v, fonte: fonte, nucleo: nucleo).padding(.leading, 30).padding(.bottom, 4)
            }
        }
    }
}

/// `+12 −3` de uma edição, contado uma vez por versão do item.
private struct ContaDoDiff: View {
    let item: ItemDaConversa
    @Environment(\.tema) private var tema
    @State private var conta: (Int, Int)?

    var body: some View {
        HStack(spacing: 4) {
            if let (mais, menos) = conta, mais + menos > 0 {
                Text("+\(mais)").foregroundStyle(tema.cor("ok"))
                Text("−\(menos)").foregroundStyle(tema.cor("err"))
            }
        }
        .font(.metisMono(11))
        .task(id: item.v) {
            let item = item
            conta = await Task.detached {
                let linhas = LinhaDoDiff.doItem(item) ?? []
                return (linhas.count { $0.tipo == .posta }, linhas.count { $0.tipo == .tirada })
            }.value
        }
    }
}

/// O antes e o depois de uma edição, com o fundo de cada linha na cor dela.
struct DiffView: View {
    let linhas: [LinhaDoDiff]
    var arquivo: String?
    @Environment(\.tema) private var tema
    @State private var inteiro = false

    var body: some View {
        let mostradas = inteiro ? linhas[...] : linhas.prefix(120)
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(mostradas.enumerated()), id: \.offset) { _, l in
                        HStack(spacing: 8) {
                            Text(l.tipo == .posta ? "+" : l.tipo == .tirada ? "−" : " ").foregroundStyle(tema.cor(l.tipo == .posta ? "ok" : l.tipo == .tirada ? "err" : "fnt"))
                            Text(l.texto.isEmpty ? " " : l.texto).foregroundStyle(tema.cor(l.tipo == .igual ? "mut" : "tx"))
                        }
                        .font(.metisMono(12)).padding(.horizontal, 10).padding(.vertical, 1.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(l.tipo == .posta ? tema.cor("ok").opacity(0.13) : l.tipo == .tirada ? tema.cor("err").opacity(0.13) : .clear)
                    }
                }
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.vertical, 6)
            }
            if mostradas.count < linhas.count {
                Button("Mostrar as \(linhas.count) linhas") { inteiro = true }
                    .buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct")).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
        }
        .background(tema.cor("term"), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tema.hair, lineWidth: 1))
    }
}

/// O resultado de uma ferramenta, em letra de terminal; o comprido abre aos poucos.
struct SaidaView: View {
    let texto: String
    @Environment(\.tema) private var tema
    @State private var inteira = false

    var body: some View {
        let linhas = texto.split(separator: "\n", omittingEmptySubsequences: false)
        let cortada = !inteira && linhas.count > 24
        VStack(alignment: .leading, spacing: 6) {
            TextoRico(texto: NSAttributedString(string: cortada ? linhas.prefix(20).joined(separator: "\n") : texto,
                                                attributes: [.font: Letras.mono(12), .foregroundColor: tema.nsCor("mut")]), mensagem: texto)
            if cortada {
                Button("Mostrar as \(linhas.count) linhas") { inteira = true }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("term"), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Ferramentas seguidas: a partir de três, um resumo que abre; no fim da conversa, com o agente
/// trabalhando, as três últimas ficam à vista.
struct GrupoDeFerramentas: View, Equatable {
    let chave: String
    let itens: [ItemDaConversa]
    let aoVivo: Bool
    let fonte: String
    let nucleo: Nucleo?
    let aberto: Bool
    let abrir: (Bool) -> Void
    @Environment(\.tema) private var tema

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.chave == b.chave && a.itens == b.itens && a.aoVivo == b.aoVivo && a.aberto == b.aberto && a.fonte == b.fonte
    }

    var body: some View {
        let ferramentas = itens.filter { $0.tipo == "ferramenta" }
        VStack(alignment: .leading, spacing: 1) {
            if ferramentas.count < 3 { linhas(itens[...]) } else {
                let erros = ferramentas.count { $0.estado == "erro" }
                LinhaQueAbre(simbolo: "list.bullet", rodando: aoVivo && ferramentas.contains { $0.estado == "rodando" },
                             aberta: Binding(get: { aberto }, set: { abrir($0) })) {
                    Text("\(ferramentas.count) ações").font(.metis(12.5, .medium)).foregroundStyle(tema.cor("mut"))
                    Text("· " + BlocoDaConversa.resumir(ferramentas)).font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    if erros > 0 { Text("\(erros) com erro").font(.metis(11, .medium)).foregroundStyle(tema.cor("err")) }
                } corpo: { EmptyView() }
                if aberto { linhas(itens[...]).padding(.leading, 14) } else if aoVivo { linhas(itens.suffix(3)).padding(.leading, 14) } else {
                    let imagens = itens.flatMap { i in (i.imagens ?? []).map { ($0, i.v) } }.suffix(8)
                    if !imagens.isEmpty {
                        FaixaDeImagens(imagens: imagens.map(\.0), versao: imagens.map(\.1).max() ?? 1, fonte: fonte, nucleo: nucleo, altura: 90).padding(.leading, 30)
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func linhas(_ lista: ArraySlice<ItemDaConversa>) -> some View {
        ForEach(lista) { item in
            if item.tipo == "pensamento" { Pensamento(item: item) } else { FerramentaView(item: item, fonte: fonte, nucleo: nucleo) }
        }
    }
}

struct PlanoView: View {
    let item: ItemDaConversa
    let curto: Bool
    @Environment(\.tema) private var tema

    var body: some View {
        let passos = item.passos ?? []
        let feitos = passos.count { $0.estado == "feito" }
        if curto {
            Label("Plano atualizado · \(feitos) de \(passos.count) feitos", systemImage: "checklist")
                .font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).padding(.leading, 7).frame(minHeight: 26)
        } else {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "checklist").foregroundStyle(tema.cor("acc"))
                    Text("Plano").font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx"))
                    Text("\(feitos) de \(passos.count) feitos").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                    Spacer()
                    if !passos.isEmpty {
                        ProgressView(value: Double(feitos), total: Double(passos.count)).progressViewStyle(.linear).tint(tema.cor("acc")).frame(width: 90)
                    }
                }
                if let nota = item.texto, !nota.isEmpty { Text(nota).font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
                ForEach(Array(passos.enumerated()), id: \.offset) { _, p in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Image(systemName: p.estado == "feito" ? "checkmark.circle.fill" : p.estado == "andamento" ? "circle.dotted.circle" : "circle")
                            .font(.system(size: 13)).foregroundStyle(tema.cor(p.estado == "feito" ? "ok" : p.estado == "andamento" ? "acc" : "fnt"))
                        Text(p.texto).font(.metis(13, p.estado == "andamento" ? .medium : .regular))
                            .foregroundStyle(tema.cor(p.estado == "feito" ? "fnt" : "tx")).textSelection(.enabled)
                    }
                }
            }
            .padding(14)
            .background(tema.cor("elev").opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            .padding(.vertical, 6)
        }
    }
}

struct EventoView: View {
    let item: ItemDaConversa
    @Environment(\.tema) private var tema
    @State private var aberto = false

    var body: some View {
        switch item.evento {
        case "duracao":
            Text(item.texto ?? "").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).padding(.leading, 7).padding(.vertical, 6)
        case "compactada":
            HStack(spacing: 10) {
                Rectangle().fill(tema.hair).frame(height: 1)
                Text(item.texto ?? "").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).fixedSize()
                Rectangle().fill(tema.hair).frame(height: 1)
            }
            .padding(.vertical, 10)
        case "interrompido":
            Label(item.texto ?? "", systemImage: "stop.circle").font(.metis(12.5)).foregroundStyle(tema.cor("warn")).padding(.leading, 7).padding(.vertical, 4)
        default:
            LinhaQueAbre(simbolo: item.evento == "resumo" ? "text.alignleft" : "chevron.right.square", temCorpo: item.detalhe?.isEmpty == false, aberta: $aberto) {
                Text(item.texto ?? "").font(item.evento == "comando" ? .metisMono(12) : .metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
            } corpo: {
                if item.evento == "resumo" { MarkdownView(texto: item.detalhe ?? "", chave: "e\(item.id)|\(item.v)", tamanho: 13) } else { SaidaView(texto: item.detalhe ?? "") }
            }
        }
    }
}
