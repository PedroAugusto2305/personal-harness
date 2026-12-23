import AppKit
import ImageIO
import MetisNucleo
import QuickLookUI
import SwiftUI

/// O que o visor mostra: uma imagem já pronta (diagrama), uma do núcleo, ou um arquivo do Mac.
enum Visto: Equatable {
    case imagem(NSImage, titulo: String)
    case remota(URL, titulo: String)
    case arquivo(String)

    var titulo: String {
        switch self {
        case .imagem(_, let t), .remota(_, let t): t
        case .arquivo(let c): (c as NSString).lastPathComponent
        }
    }
}

/// Imagens que o núcleo serve (miniatura do anexo, imagem do transcript), guardadas na memória já no
/// tamanho em que aparecem: um print de 6 MB não fica inteiro na memória para virar uma miniatura.
@MainActor
enum CofreDeImagens {
    private static let guardadas: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    static func pronta(_ url: URL, maximo: CGFloat) -> NSImage? { guardadas.object(forKey: "\(Int(maximo))|\(url.absoluteString)" as NSString) }

    static func buscar(_ url: URL, maximo: CGFloat) async throws -> NSImage {
        if let p = pronta(url, maximo: maximo) { return p }
        let imagem = try await Task.detached(priority: .userInitiated) { () throws -> CGImage in
            let (dados, resposta) = try await URLSession.shared.data(from: url)
            guard (resposta as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true else { throw URLError(.fileDoesNotExist) }
            guard let fonte = CGImageSourceCreateWithData(dados as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(fonte, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: maximo,
                  ] as CFDictionary) else { throw URLError(.cannotDecodeContentData) }
            return cg
        }.value
        let pronta = NSImage(cgImage: imagem, size: NSSize(width: imagem.width, height: imagem.height))
        guardadas.setObject(pronta, forKey: "\(Int(maximo))|\(url.absoluteString)" as NSString, cost: imagem.width * imagem.height * 4)
        return pronta
    }
}

/// Uma imagem do núcleo. `maximo` em pixels do lado maior.
struct ImagemDoNucleo: View {
    let url: URL?
    var maximo: CGFloat = 900
    var preencher = false
    @Environment(\.tema) private var tema
    @State private var imagem: NSImage?
    @State private var falhou = false

    var body: some View {
        Group {
            if let mostrada = imagem ?? url.flatMap({ CofreDeImagens.pronta($0, maximo: maximo) }) {
                if preencher { Image(nsImage: mostrada).resizable().interpolation(.high).scaledToFill() } else {
                    Image(nsImage: mostrada).resizable().interpolation(.high).scaledToFit()
                }
            } else {
                ZStack {
                    tema.cor("elev")
                    Image(systemName: falhou ? "photo.badge.exclamationmark" : "photo").foregroundStyle(tema.cor("fnt"))
                }
            }
        }
        .task(id: url) {
            guard let url else { falhou = true; return }
            do { imagem = try await CofreDeImagens.buscar(url, maximo: maximo) } catch is CancellationError {} catch { falhou = true }
        }
    }
}

/// O visor por cima do painel: imagem com zoom de pinça e arrasto, ou o arquivo pela Visualização
/// Rápida do Mac (PDF, vídeo, planilha, código…). Esc fecha.
struct Visor: View {
    let visto: Visto
    let fechar: () -> Void
    @Environment(\.tema) private var tema
    @State private var imagem: NSImage?
    @State private var erro: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(visto.titulo).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                Spacer()
                if let imagem {
                    BotaoIcone(simbolo: "doc.on.doc", ajuda: "Copiar a imagem") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects([imagem])
                    }
                    BotaoIcone(simbolo: "square.and.arrow.down", ajuda: "Salvar…") { salvar(imagem) }
                }
                if case .arquivo(let caminho) = visto {
                    BotaoIcone(simbolo: "doc.on.clipboard", ajuda: "Copiar o caminho") { copiar(caminho) }
                    BotaoIcone(simbolo: "folder", ajuda: "Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: caminho)]) }
                    BotaoIcone(simbolo: "arrow.up.forward.app", ajuda: "Abrir no app dele") { NSWorkspace.shared.open(URL(fileURLWithPath: caminho)) }
                }
                BotaoIcone(simbolo: "xmark", ajuda: "Fechar (Esc)", acao: fechar)
            }
            .padding(.leading, 14).padding(.trailing, 8).frame(height: 38)
            .background(tema.cor("bar"))
            ZStack {
                tema.cor("bg")
                if let imagem { ImagemComZoom(imagem: imagem) } else if case .arquivo(let caminho) = visto {
                    if FileManager.default.fileExists(atPath: caminho) { VisualizacaoRapida(caminho: caminho) } else {
                        VStack(spacing: 8) {
                            Image(systemName: "questionmark.folder").font(.system(size: 26)).foregroundStyle(tema.cor("fnt"))
                            Text("Não achei esse arquivo").font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                            Text(caminho).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).textSelection(.enabled)
                        }
                    }
                } else if let erro { Text(erro).font(.metis(13)).foregroundStyle(tema.cor("mut")) } else { ProgressView() }
            }
        }
        .background { Button("", action: fechar).keyboardShortcut(.cancelAction).opacity(0) }
        .task {
            switch visto {
            case .imagem(let i, _): imagem = i
            case .remota(let url, _):
                do { imagem = try await CofreDeImagens.buscar(url, maximo: 4096) } catch { erro = "Não deu para abrir a imagem." }
            case .arquivo: break
            }
        }
    }

    private func salvar(_ imagem: NSImage) {
        let painel = NSSavePanel()
        painel.nameFieldStringValue = (visto.titulo as NSString).deletingPathExtension + ".png"
        guard painel.runModal() == .OK, let url = painel.url, let tiff = imagem.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}

struct VisualizacaoRapida: NSViewRepresentable {
    let caminho: String

    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!
        v.autostarts = false
        v.previewItem = URL(fileURLWithPath: caminho) as NSURL
        return v
    }

    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL)?.path != caminho { v.previewItem = URL(fileURLWithPath: caminho) as NSURL }
    }

    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

struct ImagemComZoom: NSViewRepresentable {
    let imagem: NSImage

    func makeNSView(context: Context) -> RolagemComZoom {
        let rolagem = RolagemComZoom()
        rolagem.por(imagem)
        return rolagem
    }

    func updateNSView(_ v: RolagemComZoom, context: Context) { v.por(imagem) }
}

final class RolagemComZoom: NSScrollView {
    private let quadro = NSImageView()
    private var ajustou = false

    init() {
        super.init(frame: .zero)
        contentView = CentroDaRolagem()
        documentView = quadro
        quadro.imageScaling = .scaleAxesIndependently
        drawsBackground = false
        allowsMagnification = true
        minMagnification = 0.05
        maxMagnification = 16
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func por(_ imagem: NSImage) {
        guard quadro.image !== imagem else { return }
        quadro.image = imagem
        quadro.setFrameSize(imagem.size)
        ajustou = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard !ajustou, bounds.width > 40, quadro.frame.width > 0 else { return }
        ajustou = true
        magnification = min(1, (bounds.width - 40) / quadro.frame.width, (bounds.height - 40) / quadro.frame.height)
    }

    /// Dois cliques: cabe na tela ou tamanho real.
    override func mouseDown(with evento: NSEvent) {
        guard evento.clickCount == 2 else { return super.mouseDown(with: evento) }
        let cabe = min(1, (bounds.width - 40) / quadro.frame.width, (bounds.height - 40) / quadro.frame.height)
        let ponto = quadro.convert(evento.locationInWindow, from: nil)
        animator().setMagnification(abs(magnification - cabe) < 0.01 ? max(1, cabe * 2.5) : cabe, centeredAt: ponto)
    }
}

/// Mantém a imagem no meio quando ela é menor que a área.
private final class CentroDaRolagem: NSClipView {
    override func constrainBoundsRect(_ pedido: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(pedido)
        guard let doc = documentView else { return r }
        if r.width > doc.frame.width { r.origin.x = (doc.frame.width - r.width) / 2 }
        if r.height > doc.frame.height { r.origin.y = (doc.frame.height - r.height) / 2 }
        return r
    }
}
