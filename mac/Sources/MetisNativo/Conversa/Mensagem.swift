import AppKit
import MetisNucleo
import SwiftUI

/// O Markdown do agente desenhado: texto corrido selecionável, código com cores, tabela, diagrama.
struct MarkdownView: View {
    let texto: String
    /// Muda quando o texto muda (id e versão do item): é a chave do que já foi montado.
    let chave: String
    var tamanho: CGFloat = 14
    @Environment(\.tema) private var tema

    var body: some View {
        Segmentos(itens: Compositor.compor(texto, chave: chave, tema: tema, tamanho: tamanho), mensagem: texto, tamanho: tamanho)
    }
}

struct Segmentos: View {
    let itens: [SegmentoNoLugar]
    var mensagem: String?
    var tamanho: CGFloat = 14
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(itens) { item in
                Group {
                    switch item.segmento {
                    case .texto(let t): TextoRico(texto: t, mensagem: mensagem)
                    case .codigo(let lingua, let t): BlocoDeCodigo(lingua: lingua, texto: t)
                    case .diagrama(let t): DiagramaView(fonte: t)
                    case .tabela(let c, let l): TabelaView(cabecalho: c, linhas: l, tamanho: tamanho)
                    case .citacao(let dentro):
                        AnyView(Segmentos(itens: dentro, mensagem: mensagem, tamanho: tamanho))
                            .padding(.leading, 14)
                            .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(tema.cor("line2")).frame(width: 3) }
                    case .regua: Rectangle().fill(tema.cor("line")).frame(height: 1).padding(.vertical, 4)
                    }
                }
                .padding(.leading, item.recuo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Bloco de código: linguagem, copiar, cores e rolagem para o lado. O comprido abre aos poucos.
struct BlocoDeCodigo: View {
    let lingua: String
    let texto: String
    var pequeno = false
    @Environment(\.tema) private var tema
    @State private var inteiro = false
    @State private var copiado = false

    private static let maximo = 40

    var body: some View {
        let linhas = texto.components(separatedBy: "\n")
        let cortado = !inteiro && linhas.count > Self.maximo + 8
        let mostrado = cortado ? linhas.prefix(Self.maximo).joined(separator: "\n") : texto
        VStack(alignment: .leading, spacing: 0) {
            if !pequeno {
                HStack {
                    Text(lingua.isEmpty ? "texto" : lingua).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt"))
                    Spacer()
                    BotaoCopiar(texto: texto)
                }
                .padding(.leading, 12).padding(.trailing, 6).frame(height: 28)
                .overlay(alignment: .bottom) { Rectangle().fill(tema.hair).frame(height: 1) }
            }
            ScrollView(.horizontal) {
                TextoRico(texto: CodigoPintado.pintar(mostrado, lingua: lingua, tema: tema), semQuebra: true, mensagem: texto)
                    .padding(.horizontal, 12).padding(.vertical, pequeno ? 8 : 10)
            }
            .scrollIndicators(.automatic)
            if cortado {
                Button("Mostrar as \(linhas.count) linhas") { inteiro = true }
                    .buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
                    .frame(maxWidth: .infinity).padding(.vertical, 7)
                    .overlay(alignment: .top) { Rectangle().fill(tema.hair).frame(height: 1) }
            }
        }
        .background(tema.cor("term"), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tema.hair, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

@MainActor
enum CodigoPintado {
    private static let cache: NSCache<NSString, NSAttributedString> = {
        let c = NSCache<NSString, NSAttributedString>()
        c.countLimit = 400
        return c
    }()

    static func pintar(_ codigo: String, lingua: String, tema: Tema, tamanho: CGFloat = 12.5) -> NSAttributedString {
        let chave = "\(tema.id)|\(tema["tx"])|\(lingua)|\(tamanho)|\(codigo.count)|\(codigo.hashValue)" as NSString
        if let pronto = cache.object(forKey: chave) { return pronto }
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        let fonte = Letras.mono(tamanho)
        let saida = NSMutableAttributedString()
        for pedaco in RealceDeCodigo.pedacos(codigo, lingua: lingua) {
            saida.append(NSAttributedString(string: pedaco.texto, attributes: [.font: fonte, .foregroundColor: cor(pedaco.tipo, tema), .paragraphStyle: p]))
        }
        cache.setObject(saida, forKey: chave)
        return saida
    }

    static func cor(_ tipo: RealceDeCodigo.Tipo, _ tema: Tema) -> NSColor {
        let ansi = tema.ansi
        return switch tipo {
        case .normal: tema.nsCor("tx")
        case .comentario: tema.nsCor("fnt")
        case .texto, .marca: Tema.ns(ansi[3])
        case .numero: Tema.ns(ansi[4])
        case .palavra: Tema.ns(ansi[5])
        case .tipo: Tema.ns(ansi[6])
        case .funcao: Tema.ns(ansi[2])
        }
    }

    private final class Linha { let valor: AttributedString; init(_ v: AttributedString) { valor = v } }
    private static let linhas: NSCache<NSString, Linha> = { let c = NSCache<NSString, Linha>(); c.countLimit = 6000; return c }()

    /// Uma linha (ou um trecho curto) para um `Text`: o diff e o conflito.
    static func linha(_ codigo: String, lingua: String, tema: Tema, tamanho: CGFloat = 12) -> AttributedString {
        let chave = "\(tema.id)|\(tema["tx"])|\(lingua)|\(tamanho)|\(codigo)" as NSString
        if let pronta = linhas.object(forKey: chave) { return pronta.valor }
        var saida = AttributedString()
        for pedaco in RealceDeCodigo.pedacos(codigo.isEmpty ? " " : codigo, lingua: lingua) {
            var parte = AttributedString(pedaco.texto)
            parte.font = .metisMono(tamanho)
            parte.foregroundColor = Color(nsColor: cor(pedaco.tipo, tema))
            saida += parte
        }
        linhas.setObject(Linha(saida), forKey: chave)
        return saida
    }
}

struct BotaoCopiar: View {
    let texto: String
    @Environment(\.tema) private var tema
    @State private var copiado = false

    var body: some View {
        Button {
            copiar(texto)
            copiado = true
            Task {
                try? await Task.sleep(for: .seconds(1.4))
                copiado = false
            }
        } label: {
            Label(copiado ? "Copiado" : "Copiar", systemImage: copiado ? "checkmark" : "doc.on.doc")
                .font(.metis(11, .medium)).foregroundStyle(tema.cor(copiado ? "ok" : "mut"))
                .padding(.horizontal, 7).padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct TabelaView: View {
    let cabecalho: [AttributedString]
    let linhas: [[AttributedString]]
    let tamanho: CGFloat
    @Environment(\.tema) private var tema

    var body: some View {
        // Poucas colunas cabem na largura, quebrando a linha; muitas rolam para o lado.
        if cabecalho.count > 6 {
            ScrollView(.horizontal) { grade.fixedSize(horizontal: true, vertical: false) }
        } else { grade }
    }

    private var grade: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow { ForEach(cabecalho.indices, id: \.self) { celula(cabecalho[$0], forte: true) } }
                .background(tema.cor("elev").opacity(0.6))
            ForEach(linhas.indices, id: \.self) { i in
                Rectangle().fill(tema.hair).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                GridRow { ForEach(linhas[i].indices, id: \.self) { celula(linhas[i][$0], forte: false) } }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tema.hair, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func celula(_ t: AttributedString, forte: Bool) -> some View {
        Text(Letras.swiftUI(t, tema: tema, tamanho: tamanho - 1, forte: forte))
            .foregroundStyle(tema.cor(forte ? "mut" : "tx")).lineSpacing(2.5)
            .textSelection(.enabled)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
