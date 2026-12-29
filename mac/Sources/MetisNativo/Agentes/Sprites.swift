import AppKit
import ImageIO
import MetisNucleo
import SwiftUI

/// As sprites baixadas do núcleo, uma vez por imagem (o endereço leva a versão), no tamanho em que
/// aparecem: a pintura tem 640 px e dez agentes com seis poses não cabem inteiras na memória à toa.
@MainActor
final class EstanteDeSprites {
    static let casa = EstanteDeSprites()

    private final class Caixa { let imagem: CGImage; init(_ i: CGImage) { imagem = i } }
    private let imagens: NSCache<NSString, Caixa> = { let c = NSCache<NSString, Caixa>(); c.totalCostLimit = 48 << 20; return c }()
    private var baixando: [String: Task<CGImage?, Never>] = [:]
    private var efeitos: [String: Task<EfeitoPronto?, Never>] = [:]
    private var ordem: [String] = []
    private var bustos: [String: CGImage] = [:]
    private var moldes: [String: MoldeDaPelucia] = [:]

    /// Os degraus de tamanho, em pixels.
    private static func degrau(_ lado: CGFloat) -> Int { lado <= 128 ? 128 : lado <= 320 ? 320 : 640 }
    /// O endereço sem o token, que muda quando o núcleo reinicia. O visual conta: a sprite e o dot moram na mesma rota.
    private static func chave(_ url: URL) -> String {
        let itens = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return url.path + "?" + itens.filter { ["v", "look"].contains($0.name) }.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
    }

    func pronta(_ url: URL, lado: CGFloat) -> CGImage? { imagens.object(forKey: "\(Self.chave(url))@\(Self.degrau(lado))" as NSString)?.imagem }

    func imagem(_ url: URL, lado: CGFloat) async -> CGImage? {
        if let p = pronta(url, lado: lado) { return p }
        let px = Self.degrau(lado), chave = "\(Self.chave(url))@\(px)"
        if let t = baixando[chave] { return await t.value }
        let tarefa = Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let (dados, r) = try? await URLSession.shared.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200, let fonte = CGImageSourceCreateWithData(dados as CFData, nil) else { return nil }
            // `ThumbnailMaxPixelSize` não aumenta: a pixel art antiga fica do tamanho dela.
            let opcoes = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: px, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            return CGImageSourceCreateThumbnailAtIndex(fonte, 0, opcoes)
        }
        baixando[chave] = tarefa
        let imagem = await tarefa.value
        baixando[chave] = nil
        if let imagem { imagens.setObject(Caixa(imagem), forKey: chave as NSString, cost: imagem.bytesPerRow * imagem.height) }
        return imagem
    }

    /// O dot de pelúcia, na hora, se a imagem e o molde já estão aqui.
    func peluciaPronta(_ p: EnderecoDaPelucia, lado: CGFloat) -> Pelucia? {
        guard let imagem = p.apagada ? imagens.object(forKey: Self.chaveApagada(p.pose))?.imagem : pronta(p.pose, lado: lado), let molde = moldes[Self.chave(p.parada)] else { return nil }
        return Pelucia(imagem: imagem, molde: molde)
    }

    func pelucia(_ p: EnderecoDaPelucia, lado: CGFloat) async -> Pelucia? {
        let chave = Self.chave(p.parada)
        if moldes[chave] == nil {
            guard let parada = await imagem(p.parada, lado: 320) else { return nil }
            let n = 96, px = EfeitoPronto.pixels(parada, n)
            moldes[chave] = MoldeDaPelucia(alfa: stride(from: 3, to: px.count, by: 4).map { px[$0] }, lado: n)
        }
        guard let molde = moldes[chave], var imagem = await imagem(p.pose, lado: lado) else { return nil }
        if p.apagada, let escura = Self.escurecer(imagem) {
            imagem = escura
            imagens.setObject(Caixa(escura), forKey: Self.chaveApagada(p.pose), cost: escura.bytesPerRow * escura.height)
        }
        return Pelucia(imagem: imagem, molde: molde)
    }

    private static func chaveApagada(_ url: URL) -> NSString { "\(chave(url))|apagada" as NSString }

    /// Escurece só o corpo, sem deixá-lo transparente: no monte, um fica na frente do outro.
    private static func escurecer(_ imagem: CGImage) -> CGImage? {
        guard let c = CGContext(data: nil, width: imagem.width, height: imagem.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let quadro = CGRect(x: 0, y: 0, width: imagem.width, height: imagem.height)
        c.draw(imagem, in: quadro)
        c.setBlendMode(.sourceAtop)
        c.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.14, alpha: 0.45))
        c.fill(quadro)
        return c.makeImage()
    }

    /// Os desenhos prontos dos efeitos (a aura, o brilho, a faísca) para esta sprite e esta cor.
    func efeito(_ url: URL, _ e: EfeitosVivos, corDoAgente: String?) async -> EfeitoPronto? {
        let chave = "\(Self.chave(url))|\(e.emOrdem.map(\.rawValue).joined(separator: ","))|\(e.cor)|\(corDoAgente ?? "")"
        if let t = efeitos[chave] { return await t.value }
        let tarefa = Task { () -> EfeitoPronto? in
            guard let imagem = await imagem(url, lado: 320) else { return nil }
            return await Task.detached(priority: .utility) { EfeitoPronto(imagem, e, corDoAgente: corDoAgente) }.value
        }
        efeitos[chave] = tarefa
        ordem.append(chave)
        if ordem.count > 40 { efeitos[ordem.removeFirst()] = nil }
        let pronto = await tarefa.value
        if pronto == nil { efeitos[chave] = nil }
        return pronto
    }

    /// O busto greco-romano de quem não tem sprite, em 16 × 16 pontos.
    func busto(_ semente: String, cor: String) -> CGImage? {
        let chave = "\(semente)|\(cor)"
        if let b = bustos[chave] { return b }
        var px = [UInt8](repeating: 0, count: 16 * 16 * 4)
        for (l, linha) in BustoGrego.celulas(semente: semente, cor: cor).enumerated() {
            for (c, celula) in linha.enumerated() {
                guard let celula else { continue }
                let i = (l * 16 + c) * 4
                (px[i], px[i + 1], px[i + 2], px[i + 3]) = (UInt8(celula.r * 255), UInt8(celula.g * 255), UInt8(celula.b * 255), 255)
            }
        }
        let imagem = CGImage.rgba(px, lado: 16)
        bustos[chave] = imagem
        return imagem
    }
}

extension CGImage {
    /// Uma imagem quadrada de bytes RGBA sem alfa pré-multiplicado.
    static func rgba(_ px: [UInt8], lado: Int) -> CGImage? {
        CGDataProvider(data: Data(px) as CFData).flatMap {
            CGImage(width: lado, height: lado, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: lado * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    /// A pixel art de antes da v1.11.0 (até 160 px) pede o pixel marcado ao aumentar.
    var pixelArt: Bool { width <= 160 }
}

/// O que um efeito precisa para animar, desenhado uma vez fora da tela.
struct EfeitoPronto: @unchecked Sendable {
    /// Folga em volta da sprite (fração do lado) onde a aura e os raios cabem.
    static let margem: CGFloat = 0.3
    static let lado: CGFloat = 360

    let leitura: LeituraDaSprite
    let acesos: [PontoDaCena]
    let folga: Double
    let cor: CorRGB
    let aura: CGImage?
    let brilho: CGImage?
    let faisca: CGImage?

    init?(_ imagem: CGImage, _ e: EfeitosVivos, corDoAgente: String?) {
        let n = LeituraDaSprite.lado
        guard let l = LeituraDaSprite(rgba: Self.pixels(imagem, n)) else { return nil }
        leitura = l
        cor = l.cor(escolhida: e.cor, doAgente: corDoAgente)
        let (h, s, _) = cor.hsv
        let aceso = e.quais.isDisjoint(with: [.raios, .faiscas, .brilho]) ? nil : l.aceso(matiz: s > 0.15 ? h : nil)
        acesos = aceso?.pontos ?? []
        folga = aceso?.folga ?? 1
        let tinta = cor.cg()
        aura = e.quais.contains(.aura) ? Self.sombra(imagem, tinta, [(0.08, 1), (0.035, 0.9), (0.014, 1)], comImagem: false) : nil
        brilho = aceso?.pixels.flatMap { CGImage.rgba($0, lado: n) }.flatMap { Self.sombra($0, tinta, [(0.035, 1), (0.035, 1)], comImagem: true) }
        faisca = Self.ponto(cor)
    }

    /// A sprite em `n` × `n`, sem alfa pré-multiplicado, para ler as cores.
    static func pixels(_ imagem: CGImage, _ n: Int) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { p in
            guard let c = CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.interpolationQuality = .high
            c.draw(imagem, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 0 && px[i + 3] < 255 {
            let a = Double(px[i + 3]) / 255
            for k in 0..<3 { px[i + k] = UInt8(min(255, (Double(px[i + k]) / a).rounded())) }
        }
        return px
    }

    private static func tela(_ lado: Int) -> CGContext? {
        CGContext(data: nil, width: lado, height: lado, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// O halo da figura: só a sombra dela (a figura é desenhada fora do quadro), em camadas.
    private static func sombra(_ imagem: CGImage, _ cor: CGColor, _ camadas: [(CGFloat, CGFloat)], comImagem: Bool) -> CGImage? {
        let total = Int(lado * (1 + margem * 2)), fora = CGFloat(total * 2)
        guard let c = tela(total) else { return nil }
        c.interpolationQuality = .high
        let quadro = CGRect(x: margem * lado, y: margem * lado, width: lado, height: lado)
        for (borrao, forca) in camadas {
            c.setShadow(offset: CGSize(width: fora, height: 0), blur: borrao * lado, color: cor.copy(alpha: forca))
            c.draw(imagem, in: quadro.offsetBy(dx: -fora, dy: 0))
        }
        if comImagem {
            c.setShadow(offset: .zero, blur: 0, color: nil)
            c.setAlpha(0.6)
            c.draw(imagem, in: quadro)
        }
        return c.makeImage()
    }

    private static func ponto(_ cor: CorRGB) -> CGImage? {
        guard let c = tela(32), let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [CorRGB(1, 1, 1).cg(), cor.clareada(0.5).cg(0.95), cor.cg(0.4), cor.cg(0)] as CFArray, locations: [0, 0.22, 0.5, 1]) else { return nil }
        c.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        return c.makeImage()
    }
}

extension CorRGB {
    func cg(_ alfa: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alfa) }
}

// MARK: - Vistas

/// Uma imagem da estante: aparece na hora quando já foi baixada, sem piscar.
struct ImagemDaSprite: View {
    let url: URL
    let lado: CGFloat
    @Environment(\.displayScale) private var escala
    @State private var baixada: (url: URL, imagem: CGImage)?

    var body: some View {
        let px = lado * escala
        let imagem = EstanteDeSprites.casa.pronta(url, lado: px) ?? baixada?.imagem
        Group {
            if let imagem {
                Image(decorative: imagem, scale: 1).resizable().interpolation(imagem.pixelArt && CGFloat(imagem.width) < px ? .none : .high).scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: lado, height: lado)
        .task(id: url) { if let nova = await EstanteDeSprites.casa.imagem(url, lado: px) { baixada = (url, nova) } }
    }
}

/// O busto desenhado de quem não tem sprite.
struct BustoDesenhado: View {
    let agente: Agente
    let lado: CGFloat

    var body: some View {
        if let b = EstanteDeSprites.casa.busto(agente.id + agente.name, cor: agente.color ?? "#82a0ff") {
            Image(decorative: b, scale: 1).resizable().interpolation(.none).frame(width: lado, height: lado)
        }
    }
}

/// O busto do agente: a cabeça e os ombros recortados da sprite, sobre a cor dele. Sem sprite, o busto
/// greco-romano desenhado a partir do nome.
struct Busto: View {
    @Environment(\.tema) private var tema
    let agente: Agente
    let estado: EstadoApp
    var tamanho: CGFloat = 34
    /// Descansando: sem cor e mais escuro.
    var apagado = false

    var body: some View { if Dots.ligados { dot } else { recorte } }

    /// Até no ícone os olhos dizem como ele está.
    @ViewBuilder
    private var dot: some View {
        let sessao = estado.sessoesVivas.first { $0.agent == agente.id }
        let como = apagado ? "sleeping" : ["working": "working", "waiting": "waiting"][sessao?.status ?? ""] ?? "idle"
        if let p = EnderecoDaPelucia(agente, como, estado.nucleo) {
            IconeDaPelucia(imagem: p.pose, tamanho: tamanho).saturation(apagado ? 0.5 : 1).opacity(apagado ? 0.75 : 1)
        } else {
            DotParado(dot: Dot.de(agente), estado: como, semente: agente.id, tamanho: tamanho)
        }
    }

    private var recorte: some View {
        let forma = RoundedRectangle(cornerRadius: tamanho * 0.3)
        // A pixel art (tira de quadros) tem a cabeça maior e mais baixa que a arte pintada.
        let tira = (agente.sprite_frames ?? 0) > 1, zoom: CGFloat = tira ? 1.8 : 2.6, alto: CGFloat = tira ? 0.12 : 0.07
        return ZStack(alignment: .top) {
            tema.corDe(agente).opacity(0.22)
            if let url = estado.nucleo?.sprite(agente: agente) {
                ImagemDaSprite(url: url, lado: tamanho * zoom).offset(y: -tamanho * (zoom - 1) * alto)
            } else {
                BustoDesenhado(agente: agente, lado: (tamanho * 0.86).rounded()).frame(maxHeight: .infinity)
            }
        }
        .frame(width: tamanho, height: tamanho, alignment: .top)
        .clipShape(forma)
        .saturation(apagado ? 0.35 : 1).brightness(apagado ? -0.08 : 0)
        .overlay { forma.stroke(tema.cor("bar"), lineWidth: apagado ? 2 : 0) }
        .accessibilityHidden(true)
    }
}

extension Tema {
    /// A cor do agente, ou a de destaque quando a dele não se lê.
    func corDe(_ agente: Agente) -> Color { corDe(hex: agente.color ?? "") }
    func corDe(hex: String) -> Color { Tema.rgb(hex) != nil ? Tema.ns(hex).swiftUI : cor("acc") }
}

/// O agente de corpo inteiro na pose do estado, respirando, com os efeitos vivos dele em volta.
struct SpriteDoAgente: View {
    let agente: Agente
    let estado: EstadoApp
    let pose: String
    let tamanho: CGFloat

    var body: some View {
        if Dots.ligados {
            DotVivo(dot: Dot.de(agente), estado: pose, semente: agente.id, pelucia: EnderecoDaPelucia(agente, pose, estado.nucleo)).frame(width: tamanho, height: tamanho)
        } else if let nucleo = estado.nucleo, let url = nucleo.sprite(agente: agente, estado: pose) {
            SpriteViva(url: url, estado: pose, efeitos: EfeitosVivos(agente), cor: agente.color, semente: agente.id).frame(width: tamanho, height: tamanho)
        } else {
            BustoDesenhado(agente: agente, lado: tamanho * 0.5).frame(width: tamanho, height: tamanho, alignment: .bottom)
        }
    }
}
