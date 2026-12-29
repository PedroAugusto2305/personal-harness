import AppKit
import MetisNucleo
import SwiftUI

/// A janela de prova dos dots: os dez agentes em cada estado, as duas Casas e o tamanho real de hoje ao lado do
/// novo. Não fala com núcleo nenhum; as artes de hoje são lidas da pasta dos agentes, só para comparar.
struct ProvaDosDots: View {
    enum Aba: String, CaseIterable { case dez, monte, chao, tamanhos }
    static let dez = [("agamenon", "Agamenon"), ("aurora", "Aurora"), ("dedalo", "Dédalo"), ("gerente-de-projetos", "Gerente de Projetos"), ("hermes", "Hermes"),
                      ("imu", "Imu"), ("moneta", "Moneta"), ("paladino", "Paladino"), ("platao", "Platão"), ("ronda", "Ronda")].map { Agente(id: $0.0, name: $0.1) }
    static let estados = [("idle", "Parado"), ("working", "Trabalhando"), ("waiting", "Esperando você"), ("done", "Concluiu"), ("error", "Erro"), ("sleeping", "Dormindo")]
    private static let mistura = ["paladino": "waiting", "gerente-de-projetos": "waiting", "ronda": "error", "dedalo": "working", "agamenon": "working", "hermes": "working",
                                  "moneta": "done", "platao": "idle", "imu": "idle", "aurora": "sleeping"]

    @State private var aba: Aba
    @State private var estado: String
    @State private var tema: Tema
    @State private var escolhido: String?
    @State private var estadoDe = mistura
    private let acao: String?

    init(pedido: Pedido) {
        acao = pedido.acao
        _aba = State(initialValue: pedido.modo.flatMap(Aba.init(rawValue:)) ?? .dez)
        _estado = State(initialValue: pedido.escrever ?? "cada")
        _tema = State(initialValue: Tema.escolher(pedido.tema ?? "claro"))
    }

    private var mesas: [MesaDoAgente] {
        Self.dez.map { a in
            let e = estadoDe[a.id] ?? "idle"
            let (situacao, balao) = ["waiting": ("esperando você", a.id == "paladino" ? "Posso publicar?" : "Qual das duas?"), "error": ("deu erro", "Não consegui entrar"), "working": ("trabalhando", ""),
                                     "done": ("concluiu", "Pronto!"), "sleeping": ("dormindo", "")][e] ?? ("parado", "")
            var m = MesaDoAgente.de(a, sessoes: [], eventos: [], rotinas: [])
            (m.estado, m.situacao, m.balao) = (e, situacao, balao)
            return m
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("Dots").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                Segmentado(opcoes: [(Aba.dez, "Os dez"), (.monte, "Casa: o monte"), (.chao, "Casa: o chão"), (.tamanhos, "Tamanho real")], escolhida: $aba)
                Spacer(minLength: 0)
                Segmentado(opcoes: Tema.daCasa.map { ($0.id, $0.nome) }, escolhida: Binding(get: { tema.id }, set: { tema = Tema.escolher($0) }))
            }
            .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 12)
            switch aba {
            case .dez: osDez
            case .monte, .chao:
                CasaDosDots(mesas: mesas, chao: aba == .chao, escolhido: escolhido, escolher: { escolhido = $0 }, abrir: { _ in })
                    .overlay(alignment: .bottom) { if let id = escolhido, let a = Self.dez.first(where: { $0.id == id }) { mudar(a) } }
            case .tamanhos: tamanhos
            }
        }
        .background(tema.cor("bg")).environment(\.tema, tema).preferredColorScheme(tema.claro ? .light : .dark)
        .ignoresSafeArea()
        .task { if let acao { await Ensaio.rodar(acao) } }
    }

    // MARK: Os dez

    private var osDez: some View {
        VStack(spacing: 0) {
            Segmentado(opcoes: [("cada", "Cada um num estado")] + Self.estados.map { ($0.0, $0.1) }, escolhida: $estado).padding(.top, 8)
            GeometryReader { g in
                let lado = min(g.size.width / 5.6, g.size.height / 2 - 74)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                    ForEach(Self.dez) { a in
                        let dot = Dot.de(a), e = estado == "cada" ? estadoDe[a.id] ?? "idle" : estado
                        VStack(spacing: 3) {
                            DotVivo(dot: dot, estado: e, semente: a.id, corpo: 0.8).frame(width: lado, height: lado)
                            Text(a.name).font(.metis(14, .medium)).foregroundStyle(tema.cor("tx")).padding(.top, 8)
                            Text(estado == "cada" ? Self.estados.first { $0.0 == e }?.1.lowercased() ?? "" : dot.porque).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
    }

    /// Na Casa, trocar o estado de quem está escolhido mostra a reação dele.
    private func mudar(_ a: Agente) -> some View {
        HStack(spacing: 10) {
            DotParado(dot: Dot.de(a), estado: estadoDe[a.id] ?? "idle", semente: a.id, tamanho: 26)
            Text(a.name).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
            Segmentado(opcoes: Self.estados.map { ($0.0, $0.1) }, escolhida: Binding(get: { estadoDe[a.id] ?? "idle" }, set: { estadoDe[a.id] = $0 }))
        }
        .padding(.horizontal, 14).padding(.vertical, 8).background(tema.cor("bar"), in: RoundedRectangle(cornerRadius: 12)).padding(.bottom, 12)
    }

    // MARK: Tamanho real

    private var tamanhos: some View {
        HStack(alignment: .top, spacing: 28) {
            barra("Hoje") { a, lado, _ in ArteDeHoje(agente: a, tamanho: lado) }
            barra("Com dots") { a, lado, e in DotParado(dot: Dot.de(a), estado: e, semente: a.id, tamanho: lado) }
            VStack(alignment: .leading, spacing: 18) {
                Text("Nos tamanhos em que aparecem").font(.metis(12.5, .medium)).foregroundStyle(tema.cor("mut"))
                ForEach([("abas e listas", 20), ("conversa", 24), ("barra recolhida", 32), ("ficha", 44)] as [(String, CGFloat)], id: \.0) { onde, lado in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 9) { ForEach(Self.dez) { ArteDeHoje(agente: $0, tamanho: lado) } }
                        HStack(spacing: 9) { ForEach(Self.dez) { DotParado(dot: Dot.de($0), estado: estadoDe[$0.id] ?? "idle", semente: $0.id, tamanho: lado) } }
                        Text("\(onde), \(Int(lado)) pontos").font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
    }

    private func barra<Arte: View>(_ titulo: String, @ViewBuilder arte: @escaping (Agente, CGFloat, String) -> Arte) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("mut"))
            VStack(alignment: .leading, spacing: 2) {
                Text("Equipe · 10").font(.metis(11.5, .semibold)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8).padding(.bottom, 4)
                ForEach(mesas.filter { $0.emAcao }) { m in
                    HStack(spacing: 10) {
                        arte(m.agente, 34, m.estado)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.agente.name).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                            Text(m.situacao).font(.metisMono(10.5)).foregroundStyle(tema.cor(corDaPose(m.estado)))
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                }
                HStack(spacing: 4) {
                    ForEach(mesas.filter { !$0.emAcao }) { m in arte(m.agente, 24, "sleeping") }
                    Text("3 descansando").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.leading, 6)
                }
                .padding(.horizontal, 8).padding(.top, 6)
            }
            .padding(12).frame(width: 248, alignment: .leading).background(tema.cor("bar"), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// O recorte da arte pintada como a MÊTIS mostra hoje (o `Busto`), lido do disco.
private struct ArteDeHoje: View {
    let agente: Agente
    let tamanho: CGFloat
    @Environment(\.tema) private var tema

    var body: some View {
        ZStack(alignment: .top) {
            tema.cor("acc").opacity(0.22)
            if let i = NSImage(contentsOf: Runtime.pasta().appendingPathComponent("agentes/sprites/\(agente.id).png")) {
                Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(width: tamanho * 2.6, height: tamanho * 2.6).offset(y: -tamanho * 1.6 * 0.07)
            }
        }
        .frame(width: tamanho, height: tamanho, alignment: .top).clipShape(RoundedRectangle(cornerRadius: tamanho * 0.3))
    }
}

/// `--acao arrastar|seguir`: os mesmos eventos do mouse, postos na fila do app, sem tocar no cursor de quem usa o Mac.
@MainActor
private enum Ensaio {
    static func rodar(_ acao: String) async {
        try? await Task.sleep(for: .seconds(3))
        guard let j = NSApp.windows.first(where: { $0.isVisible && $0.parent == nil }), let v = j.contentView else { return }
        func manda(_ tipo: NSEvent.EventType, _ p: NSPoint) {
            guard let e = NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: j.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(e, atStart: false)
        }
        if acao == "seguir" { for i in 0...100 { manda(.mouseMoved, NSPoint(x: 40 + Double(i) * 0.5, y: 60)); try? await Task.sleep(for: .milliseconds(40)) }; return }
        func monte(_ v: NSView) -> VistaDoMonte? { v as? VistaDoMonte ?? v.subviews.lazy.compactMap(monte).first }
        guard let m = monte(v), let de = m.topo.map({ m.convert($0, to: nil) }) else { return }
        let ate = NSPoint(x: v.bounds.width - 150, y: 320)
        manda(.leftMouseDown, de)
        for i in 1...40 { let t = Double(i) / 40; manda(.leftMouseDragged, NSPoint(x: de.x + (ate.x - de.x) * t, y: de.y + (ate.y - de.y) * t)); try? await Task.sleep(for: .milliseconds(25)) }
        manda(.leftMouseUp, ate)
    }
}
