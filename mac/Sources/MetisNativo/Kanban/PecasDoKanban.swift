import AppKit
import MetisNucleo
import SwiftUI

extension Tema {
    /// A cor estável de um projeto ou rótulo (o `hsl` da MÊTIS atual, claro ou escuro).
    func matiz(_ nome: String) -> Color {
        let (s, l) = claro ? (0.55, 0.42) : (0.62, 0.68)
        let v = l + s * min(l, 1 - l)
        return Color(hue: Double(Kanban.matiz(nome)) / 360, saturation: 2 * (1 - l / v), brightness: v)
    }

    /// O fundo das colunas: entre o da tela e o da barra.
    var coluna: Color { cor("side").mix(with: cor("bar"), by: 0.55) }
}

/// Os títulos e linhas com Markdown já lidos: o quadro redesenha muito e o leitor do Foundation não é de graça.
@MainActor
enum EmLinha {
    private final class Lido { let valor: AttributedString; init(_ v: AttributedString) { valor = v } }
    private static let guardados: NSCache<NSString, Lido> = { let c = NSCache<NSString, Lido>(); c.countLimit = 2000; return c }()

    static func ler(_ texto: String) -> AttributedString {
        if let l = guardados.object(forKey: texto as NSString) { return l.valor }
        let lido = Texto.emLinha(texto)
        guardados.setObject(Lido(lido), forKey: texto as NSString)
        return lido
    }
}

struct PontoDoProjeto: View {
    let nome: String
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 3).fill(tema.matiz(nome)).frame(width: 8, height: 8)
            Text(nome).lineLimit(1).truncationMode(.tail)
        }
        .help(nome)
    }
}

/// Uma etiqueta (#rótulo), na cor estável dela. Clicável, filtra o quadro.
struct Rotulo: View {
    let nome: String
    var ligado = false
    var acao: (() -> Void)?
    @Environment(\.tema) private var tema

    var body: some View {
        let cor = tema.matiz(nome)
        let chapa = Text("#\(nome)").font(.metisMono(11)).foregroundStyle(ligado ? tema.cor("bg") : cor).lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(cor.opacity(ligado ? 1 : 0.15), in: Capsule())
        if let acao { Button(action: acao) { chapa }.buttonStyle(.plain).help(ligado ? "Tirar do filtro" : "Filtrar por #\(nome)") } else { chapa }
    }
}

/// As subtarefas em segmentos; muitas viram uma barra contínua.
struct Segmentacao: View {
    let feitas: Int
    let total: Int
    let cor: Color
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 8) {
            if total > 12 {
                GeometryReader { g in
                    Capsule().fill(tema.cor("line"))
                    Capsule().fill(cor).frame(width: g.size.width * CGFloat(feitas) / CGFloat(max(1, total)))
                }
                .frame(height: 4)
            } else {
                HStack(spacing: 3) { ForEach(0..<total, id: \.self) { i in Capsule().fill(i < feitas ? cor : tema.cor("line")).frame(height: 4) } }
            }
            Text("\(feitas)/\(total)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).fixedSize()
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(feitas) de \(total) subtarefas")
    }
}

/// O busto do agente ou a marca da CLI.
struct QuemRoda: View {
    let estado: EstadoApp
    let jeito: JeitoDeRodar
    var tamanho: CGFloat = 26
    @Environment(\.tema) private var tema

    var body: some View {
        if let a = estado.agentes.first(where: { $0.id == jeito.agente }) {
            Busto(agente: a, estado: estado, tamanho: tamanho)
        } else {
            IconeDoTipo(tipo: jeito.cli).frame(width: tamanho, height: tamanho).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: tamanho * 0.3))
        }
    }
}

/// Um botão quadrado só com o símbolo.
struct BotaoDeSimbolo: View {
    let simbolo: String
    let ajuda: String
    var ligado = false
    var tamanho: CGFloat = 24
    let acao: () -> Void
    @Environment(\.tema) private var tema
    @Environment(\.isEnabled) private var habilitado
    @State private var sobre = false

    var body: some View {
        Button(action: acao) {
            Image(systemName: simbolo).font(.system(size: tamanho * 0.5, weight: .medium))
                .foregroundStyle(tema.cor(ligado ? "acct" : sobre ? "tx" : "mut")).frame(width: tamanho, height: tamanho)
                .background(ligado ? tema.cor("acc").opacity(0.18) : sobre && habilitado ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle()).opacity(habilitado ? 1 : 0.4)
        }
        .buttonStyle(.plain).onHover { sobre = $0 }.help(ajuda).accessibilityLabel(ajuda)
    }
}

/// Um menu "…" sem a setinha do sistema.
struct MenuDeSimbolo<Itens: View>: View {
    let simbolo: String
    let ajuda: String
    var tamanho: CGFloat = 24
    @ViewBuilder var itens: Itens
    @Environment(\.tema) private var tema

    var body: some View {
        Menu { itens } label: {
            Image(systemName: simbolo).font(.system(size: tamanho * 0.5, weight: .medium)).foregroundStyle(tema.cor("mut")).frame(width: tamanho, height: tamanho).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(ajuda).accessibilityLabel(ajuda)
    }
}

/// Uma coluna do quadro: cabeçalho, cartões que rolam e o pé. Soltar algo nela chama `soltar`.
struct ColunaDoQuadro<Cabeca: View, Conteudo: View, Pe: View>: View {
    let titulo: String
    var simbolo: String?
    let cor: Color
    let conta: Int
    var recolher: (() -> Void)?
    /// O cartão marcado pelas setas: a coluna rola até ele.
    var cursor: String?
    var soltar: (([String]) -> Void)?
    @ViewBuilder var cabeca: Cabeca
    @ViewBuilder var conteudo: Conteudo
    @ViewBuilder var pe: Pe
    @Environment(\.tema) private var tema
    @State private var alvo = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let simbolo { Image(systemName: simbolo).font(.system(size: 13, weight: .medium)).foregroundStyle(cor).frame(width: 17) }
                else { Capsule().fill(cor).frame(width: 3, height: 14) }
                Text(titulo).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                Text("\(conta)").font(.metisMono(12)).foregroundStyle(tema.cor("fnt"))
                Spacer(minLength: 0)
                cabeca
                if let recolher { BotaoDeSimbolo(simbolo: "chevron.left", ajuda: "Recolher \(titulo)", tamanho: 22, acao: recolher) }
            }
            .padding(.leading, 14).padding(.trailing, 9).frame(height: 44)
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(spacing: 10) { conteudo }.padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 12)
                }
                .scrollIndicators(.never)
                .onChange(of: cursor) { _, novo in if let novo { withAnimation(.easeOut(duration: 0.12)) { rolagem.scrollTo(novo) } } }
            }
            pe
        }
        .frame(maxHeight: .infinity)
        .background(alvo ? tema.coluna.mix(with: cor, by: 0.1) : tema.coluna, in: RoundedRectangle(cornerRadius: 16))
        .overlay { if alvo { RoundedRectangle(cornerRadius: 16).stroke(cor, lineWidth: 1) } }
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .dropDestination(for: String.self) { chaves, _ in
            guard let soltar, !chaves.isEmpty else { return false }
            soltar(chaves)
            return true
        } isTargeted: { alvo = $0 && soltar != nil }
        .accessibilityElement(children: .contain).accessibilityLabel("\(titulo): \(conta)")
    }
}

extension ColunaDoQuadro where Cabeca == EmptyView, Pe == EmptyView {
    init(titulo: String, simbolo: String? = nil, cor: Color, conta: Int, soltar: (([String]) -> Void)? = nil, @ViewBuilder conteudo: () -> Conteudo) {
        self.init(titulo: titulo, simbolo: simbolo, cor: cor, conta: conta, soltar: soltar, cabeca: { EmptyView() }, conteudo: conteudo, pe: { EmptyView() })
    }
}

/// A coluna recolhida: a faixa com o nome em pé. Também aceita cartões.
struct ColunaRecolhida: View {
    let titulo: String
    let simbolo: String
    let cor: Color
    let conta: Int
    let abrir: () -> Void
    let soltar: ([String]) -> Void
    @Environment(\.tema) private var tema
    @State private var alvo = false

    var body: some View {
        Button(action: abrir) {
            VStack(spacing: 12) {
                Image(systemName: simbolo).font(.system(size: 13, weight: .medium)).foregroundStyle(cor)
                Text("\(conta)").font(.metisMono(12)).foregroundStyle(tema.cor("fnt"))
                Text(titulo).font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")).fixedSize().rotationEffect(.degrees(90)).frame(width: 20, height: 110)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 15).frame(width: 44).frame(maxHeight: .infinity)
            .background(alvo ? tema.coluna.mix(with: cor, by: 0.12) : tema.coluna, in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Abrir \(titulo)").accessibilityLabel("\(titulo): \(conta). Abrir")
        .dropDestination(for: String.self) { chaves, _ in soltar(chaves); return !chaves.isEmpty } isTargeted: { alvo = $0 }
    }
}

struct ColunaVazia: View {
    let simbolo: String
    let texto: String
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: simbolo).font(.system(size: 20)).opacity(0.7)
            Text(texto).font(.metis(12.5)).lineSpacing(3).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tema.cor("fnt")).padding(.horizontal, 12).padding(.vertical, 40).frame(maxWidth: .infinity)
    }
}

/// O fundo de um cartão do quadro, com a borda que acende no mouse e no cursor das setas.
struct FundoDeCartao: ViewModifier {
    var marcado = false
    var aviso = false
    @Environment(\.tema) private var tema
    @State private var sobre = false

    func body(content: Content) -> some View {
        let borda = marcado ? tema.cor("acc") : aviso ? tema.cor("err").opacity(0.5) : sobre ? tema.cor("line2") : tema.cor("line").opacity(0.62)
        content.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(borda, lineWidth: marcado ? 1.5 : 1) }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onHover { sobre = $0 }
    }
}

/// O campo pequeno dentro do cartão (rótulos, subtarefa nova): ⏎ grava, Esc desiste.
struct CampoCurto: View {
    let dica: String
    @Binding var texto: String
    var focar = true
    let gravar: () -> Void
    let desistir: () -> Void
    @Environment(\.tema) private var tema
    @FocusState private var focado: Bool

    var body: some View {
        TextField(dica, text: $texto).textFieldStyle(.plain).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).focused($focado)
            .padding(.horizontal, 8).frame(height: 28)
            .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).stroke(tema.cor(focado ? "acc" : "line2"), lineWidth: 1) }
            .onSubmit(gravar).onExitCommand(perform: desistir)
            .onAppear { if focar { focado = true } }
    }
}

/// Um ponto que pulsa enquanto algo acontece. Quem pulsa é o Core Animation: no SwiftUI, uma animação que
/// não acaba refaz o layout da janela a cada quadro (um ponto só custava 16% de um núcleo).
struct PontoVivo: View {
    let cor: Color
    var vivo = false
    @Environment(\.accessibilityReduceMotion) private var semMovimento

    var body: some View {
        if vivo && !semMovimento { Pulso(cor: NSColor(cor)).frame(width: 6, height: 6) } else { Circle().fill(cor).frame(width: 6, height: 6) }
    }

    private struct Pulso: NSViewRepresentable {
        let cor: NSColor
        func makeNSView(context: Context) -> Ponto { Ponto() }
        func updateNSView(_ v: Ponto, context: Context) { v.ponto.backgroundColor = cor.cgColor }

        final class Ponto: NSView {
            let ponto = CALayer()

            init() {
                super.init(frame: .zero)
                wantsLayer = true
                layer?.addSublayer(ponto)
            }

            @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
            override func hitTest(_ point: NSPoint) -> NSView? { nil }

            override func layout() {
                super.layout()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                ponto.frame = bounds
                ponto.cornerRadius = bounds.width / 2
                CATransaction.commit()
            }

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                ponto.removeAllAnimations()
                guard window != nil else { return }
                let pulsa = CABasicAnimation(keyPath: "opacity")
                (pulsa.fromValue, pulsa.toValue, pulsa.duration, pulsa.autoreverses, pulsa.repeatCount) = (1, 0.35, 0.8, true, .infinity)
                pulsa.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                ponto.add(pulsa, forKey: "pulsa")
            }
        }
    }
}
