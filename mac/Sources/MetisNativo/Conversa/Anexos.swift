import AppKit
import MetisNucleo
import SwiftUI

/// O cartão de um anexo, igual na barra e na conversa: miniatura (imagem, vídeo, PDF) ou o ícone do tipo.
struct CartaoDeAnexo: View {
    enum Estado: Equatable { case pronto, enviando, erro(String) }
    let nome: String
    let tipo: String
    let tamanho: Int?
    var miniatura: URL?
    /// Imagem que ainda está subindo: a prévia sai do que você colou.
    var local: NSImage?
    var estado: Estado = .pronto
    var tirar: (() -> Void)?
    let abrir: () -> Void
    @Environment(\.tema) private var tema
    @State private var sobre = false

    static let simbolos = ["imagem": "photo", "video": "film", "audio": "waveform", "pdf": "doc.richtext", "planilha": "tablecells",
                           "apresentacao": "play.rectangle", "documento": "doc.text", "compactado": "archivebox", "codigo": "chevron.left.forwardslash.chevron.right"]

    var body: some View {
        Button(action: abrir) {
            HStack(spacing: 9) {
                ZStack {
                    tema.cor("bg")
                    if let local { Image(nsImage: local).resizable().scaledToFill() } else if ["imagem", "video", "pdf"].contains(tipo), let miniatura {
                        ImagemDoNucleo(url: miniatura, maximo: 192, preencher: true)
                    } else {
                        Image(systemName: Self.simbolos[tipo] ?? "doc").font(.system(size: 15)).foregroundStyle(tema.cor("mut"))
                    }
                    if estado == .enviando { tema.cor("bg").opacity(0.6); ProgressView().controlSize(.small) }
                }
                .frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 2) {
                    Text(nome).font(.metis(12, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                    Text(detalhe).font(.metis(10.5)).foregroundStyle(tema.cor(ehErro ? "err" : "fnt")).lineLimit(ehErro ? 2 : 1)
                }
                .frame(maxWidth: 170, alignment: .leading)
            }
            .padding(5).padding(.trailing, 8)
            .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(ehErro ? tema.cor("err").opacity(0.6) : tema.cor("line2").opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if let tirar, sobre || ehErro {
                Button(action: tirar) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette).foregroundStyle(tema.cor("tx"), tema.cor("line2"))
                }
                .buttonStyle(.plain).offset(x: 6, y: -6).help("Tirar o anexo")
            }
        }
        .onHover { sobre = $0 }
        .help(ehErro ? detalhe : nome)
    }

    private var ehErro: Bool { if case .erro = estado { true } else { false } }

    private var detalhe: String {
        switch estado {
        case .erro(let m): m
        case .enviando: "subindo…"
        case .pronto: [RegrasDaBarra.tamanho(tamanho), (nome as NSString).pathExtension.uppercased()].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }
}

/// Os cartões lado a lado, quebrando a linha quando não cabem.
struct FlowDeAnexos: Layout {
    var espaco: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { arrumar(proposal.width ?? .infinity, subviews).0 }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, arrumar(bounds.width, subviews).1) { v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }

    private func arrumar(_ largura: CGFloat, _ subviews: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, linha: CGFloat = 0, maior: CGFloat = 0
        var pontos: [CGPoint] = []
        for v in subviews {
            let t = v.sizeThatFits(.unspecified)
            if x > 0, x + t.width > largura {
                x = 0
                y += linha + espaco
                linha = 0
            }
            pontos.append(CGPoint(x: x, y: y))
            x += t.width + espaco
            linha = max(linha, t.height)
            maior = max(maior, x - espaco)
        }
        return (CGSize(width: maior, height: y + linha), pontos)
    }
}
