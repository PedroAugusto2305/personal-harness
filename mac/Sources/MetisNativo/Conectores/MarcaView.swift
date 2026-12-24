import AppKit
import MetisNucleo
import SwiftUI

/// O quadradinho com o logo da ferramenta (`BrandIcon.tsx`). Os desenhos vêm do simple-icons (CC0), em `marcas.json`;
/// o Slack saiu do pacote e é desenhado aqui; `metis` é o interno (Brain e kanban).
struct MarcaView: View {
    let marca: String
    var tamanho: CGFloat = 32
    @Environment(\.tema) private var tema

    var body: some View {
        let desenho = Desenhos.todos[marca]
        let tinta = desenho.flatMap { Marcas.escura($0.cor) ? nil : Tema.ns("#\($0.cor)").swiftUI }
        ZStack {
            RoundedRectangle(cornerRadius: tamanho / 4).fill(tema.cor("elev"))
            if let tinta { RoundedRectangle(cornerRadius: tamanho / 4).fill(tinta.opacity(0.16)) }
            if marca == "slack" { Slack().frame(width: tamanho * 0.56, height: tamanho * 0.56) }
            else if marca == "metis" { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: tamanho * 0.86, height: tamanho * 0.86) }
            else if let imagem = Desenhos.imagem(marca) {
                Image(nsImage: imagem).resizable().renderingMode(.template).frame(width: tamanho * 0.56, height: tamanho * 0.56).foregroundStyle(tinta ?? tema.cor("tx"))
            } else { Image(systemName: "powerplug").font(.system(size: tamanho * 0.42)).foregroundStyle(tema.cor("mut")) }
        }
        .frame(width: tamanho, height: tamanho)
        .accessibilityLabel(desenho?.titulo ?? (marca == "slack" ? "Slack" : marca == "metis" ? "MÊTIS" : marca))
    }

    /// Os quatro traços com o ponto de cada cor.
    private struct Slack: View {
        private static let partes: [(CGRect, String)] = [
            (CGRect(x: 1.5, y: 6.5, width: 9, height: 4), "#36C5F0"), (CGRect(x: 6.5, y: 1.5, width: 4, height: 4), "#36C5F0"),
            (CGRect(x: 13.5, y: 1.5, width: 4, height: 9), "#2EB67D"), (CGRect(x: 18.5, y: 6.5, width: 4, height: 4), "#2EB67D"),
            (CGRect(x: 13.5, y: 13.5, width: 9, height: 4), "#ECB22E"), (CGRect(x: 13.5, y: 18.5, width: 4, height: 4), "#ECB22E"),
            (CGRect(x: 6.5, y: 13.5, width: 4, height: 9), "#E01E5A"), (CGRect(x: 1.5, y: 13.5, width: 4, height: 4), "#E01E5A"),
        ]

        var body: some View {
            Canvas { c, t in
                c.scaleBy(x: t.width / 24, y: t.height / 24)
                for (r, cor) in Self.partes { c.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(Tema.ns(cor).swiftUI)) }
            }
        }
    }

    @MainActor
    private enum Desenhos {
        struct Desenho: Decodable { var titulo: String; var cor: String; var desenho: String }

        static let todos: [String: Desenho] = {
            let lugares = [Bundle.main.resourceURL?.appendingPathComponent("marcas.json"),
                           URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Recursos/marcas.json").standardizedFileURL]
            for lugar in lugares.compactMap({ $0 }) {
                if let dados = try? Data(contentsOf: lugar), let lidas = try? JSONDecoder().decode([String: Desenho].self, from: dados) { return lidas }
            }
            return [:]
        }()
        private static var prontas: [String: NSImage] = [:]

        static func imagem(_ marca: String) -> NSImage? {
            if let pronta = prontas[marca] { return pronta }
            guard let d = todos[marca] ?? todos["modelcontextprotocol"] else { return nil }
            let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"96\" height=\"96\" viewBox=\"0 0 24 24\"><path d=\"\(d.desenho)\"/></svg>"
            let imagem = NSImage(data: Data(svg.utf8))
            imagem?.isTemplate = true
            prontas[marca] = imagem
            return imagem
        }
    }
}
