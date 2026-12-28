import AppKit
import MetisNucleo
import SwiftUI

/// Quem roda a simulação, fora da fila principal.
private actor OficinaDoGrafo {
    private var sim: SimulacaoDeForcas
    init(_ s: SimulacaoDeForcas) { sim = s }

    func passos(_ n: Int) -> (x: [Double], y: [Double], parou: Bool) {
        for _ in 0..<n where !sim.parou { sim.passo() }
        return (sim.x, sim.y, sim.parou)
    }
    func mudar(_ f: @Sendable (inout SimulacaoDeForcas) -> Void) { f(&sim) }
}

/// O grafo na tela: as posições, a câmera, o que está à mostra e a nota sob o mouse. Fica no app: voltar ao grafo não
/// recomeça do zero.
@MainActor @Observable
final class MotorDoGrafo {
    private(set) var grafo: GrafoInteiro?
    private(set) var x: [Double] = []
    private(set) var y: [Double] = []
    var camera = Camera()
    var escondidos: Set<String> = []
    var areasEscondidas: Set<String> = []
    var entreProjetos = true
    var soltas = true
    var nomes = false
    var forcas: GrafoInteiro.Forcas { didSet { if forcas != oldValue { rearrumar() } } }
    var sobre: Int?

    @ObservationIgnored private var oficina: OficinaDoGrafo?
    @ObservationIgnored private var rodando: Task<Void, Never>?
    /// Você já mexeu na vista: ela não se enquadra mais sozinha.
    @ObservationIgnored private var mexeu = false
    @ObservationIgnored var tela = CGSize.zero { didSet { if tela != oldValue, !mexeu { enquadrar() } } }

    init() { forcas = Preferencias.casa.data(forKey: "brain.forcas").flatMap { try? JSONDecoder().decode(GrafoInteiro.Forcas.self, from: $0) } ?? .init() }

    func receber(_ dados: GrafoDoBrain) async {
        guard dados != grafo?.dados else { return }
        let f = forcas, antigo = grafo, (ax, ay) = (x, y)
        // Nota nova no vault: as outras ficam onde estavam, e só a vizinhança se arruma.
        let feito = await Task.detached { () -> (GrafoInteiro, SimulacaoDeForcas, Bool) in
            let g = GrafoInteiro(dados)
            guard let antigo else { return (g, g.simulacao(f), false) }
            let onde = Dictionary(antigo.dados.nodes.enumerated().map { ($0.element.path, $0.offset) }) { a, _ in a }, alvos = g.alvos
            var s = g.simulacao(f, de: g.dados.nodes.enumerated().map { i, n in onde[n.path].map { (ax[$0], ay[$0]) } ?? alvos[i] })
            s.esfriar()
            s.aquecer(0.15)
            return (g, s, true)
        }.value
        let o = OficinaDoGrafo(feito.1)
        // Os primeiros passos sem desenhar: não abre num emaranhado.
        let p = await o.passos(feito.2 ? 1 : 60)
        (oficina, grafo, x, y) = (o, feito.0, p.x, p.y)
        if !mexeu { enquadrar() }
        rodar()
    }

    private func rodar() {
        rodando?.cancel()
        guard let oficina else { return }
        rodando = Task { [weak self] in
            while !Task.isCancelled {
                let p = await oficina.passos(1)
                guard let self, !Task.isCancelled, p.x.count == self.grafo?.dados.nodes.count else { return }
                (self.x, self.y) = (p.x, p.y)
                if p.parou { if !self.mexeu { self.enquadrar() }; return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func parar() { rodando?.cancel(); rodando = nil }
    func continuar() { if rodando == nil, oficina != nil { rodar() } }

    private func mudar(_ f: @escaping @Sendable (inout SimulacaoDeForcas) -> Void) {
        guard let oficina else { return }
        Task { await oficina.mudar(f); rodar() }
    }

    private func rearrumar() {
        if let d = try? JSONEncoder().encode(forcas) { Preferencias.casa.set(d, forKey: "brain.forcas") }
        guard let grafo else { return }
        let f = forcas, ligacoes = grafo.ligacoes(f)
        mudar { s in (s.ligacoes, s.repulsao, s.centro) = (ligacoes, -(4 + f.repulsao / 100 * 120), f.centro / 100 * 0.2); s.aquecer(0.5) }
    }

    func reorganizar() { mudar { $0.aquecer(1) } }
    func segurar(_ i: Int, _ p: (x: Double, y: Double)) { let (x, y) = p; mudar { $0.segurar(i, x, y) } }
    func largar() { mudar { $0.largar() } }

    // MARK: A vista

    func aMostra(_ i: Int) -> Bool {
        guard let n = grafo?.dados.nodes[i] else { return false }
        return !escondidos.contains(GrafoInteiro.categoria(n.tipo)) && !areasEscondidas.contains(n.group) && (soltas || n.degree > 0)
    }

    func enquadrar() {
        guard let grafo, tela.width > 0 else { return }
        var (a, b, c, d) = (Double.infinity, -Double.infinity, Double.infinity, -Double.infinity)
        for i in grafo.dados.nodes.indices where aMostra(i) { a = min(a, x[i]); b = max(b, x[i]); c = min(c, y[i]); d = max(d, y[i]) }
        if a < b { camera = .enquadrar(CGRect(x: a, y: c, width: b - a, height: d - c), em: tela) }
    }

    func centralizar() { mexeu = false; enquadrar() }
    func andar(_ d: CGSize) { mexeu = true; camera.andar(d) }
    func aproximar(_ f: Double, em p: CGPoint? = nil) { mexeu = true; camera.aproximar(f, em: p ?? CGPoint(x: tela.width / 2, y: tela.height / 2), limites: 0.08...8) }

    /// A nota embaixo do ponto (a mais perto, com uma folga que não depende do zoom).
    func nota(em p: CGPoint) -> Int? {
        guard let grafo else { return nil }
        let (mx, my) = camera.noMundo(p), folga = 5 / camera.escala
        var (melhor, perto): (Int?, Double) = (nil, .infinity)
        for i in x.indices {
            let d = hypot(x[i] - mx, y[i] - my)
            if d < grafo.raios[i] + folga, d < perto, aMostra(i) { (melhor, perto) = (i, d) }
        }
        return melhor
    }
}

/// O vault inteiro em forças, como no Obsidian: a cor é do tipo da nota, a nuvem é da área, e as ligações entre
/// projetos (os precedentes) saem no acento.
struct GrafoDoBrainView: View {
    let motor: MotorDoGrafo
    /// As achadas pela busca: o resto apaga.
    let achadas: Set<String>?
    let atual: String?
    let abrir: (String) -> Void
    @Environment(\.tema) private var tema
    @State private var arrasto: (no: Int?, camera: Camera)?
    @State private var ajustes = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                desenho
                SensorDeTela(passou: { p in let n = p.flatMap(motor.nota(em:)); if n != motor.sobre { motor.sobre = n } }, gesto: gesto, andar: { motor.andar($0) }, aproximar: { motor.aproximar($0, em: $1) },
                             cursor: motor.sobre == nil ? .openHand : .pointingHand)
                if let i = motor.sobre, let n = motor.grafo?.dados.nodes[i] { dica(n, i, g.size) }
                if motor.grafo == nil { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .onChange(of: g.size, initial: true) { motor.tela = g.size }
        }
        .overlay(alignment: .topTrailing) { ferramentas.padding(14) }
        .overlay(alignment: .bottomLeading) { legenda.padding(14) }
        .onAppear { motor.continuar() }
        .onDisappear { motor.parar(); motor.sobre = nil }
        .accessibilityElement(children: .contain).accessibilityLabel("Grafo das notas do Brain")
    }

    // MARK: O desenho

    private var desenho: some View {
        let sobre = motor.sobre, claro = tema.claro
        return Canvas(opaque: false, rendersAsynchronously: false) { c, tela in
            guard let g = motor.grafo, motor.x.count == g.dados.nodes.count else { return }
            let nos = g.dados.nodes, cam = motor.camera, k = cam.escala, x = motor.x, y = motor.y
            let mostra = nos.indices.map(motor.aMostra)
            let perto = sobre.map { Set(g.vizinhos[$0]) }
            let aceso = { (i: Int) in perto.map { i == sobre || $0.contains(i) } ?? achadas.map { $0.contains(nos[i].path) } ?? true }
            let onde = { (i: Int) in cam.naTela(x[i], y[i]) }

            // As nuvens das áreas.
            var soma: [String: (x: Double, y: Double, n: Double)] = [:]
            for i in nos.indices where mostra[i] { let s = soma[nos[i].group] ?? (0, 0, 0); soma[nos[i].group] = (s.x + x[i], s.y + y[i], s.n + 1) }
            var espalha: [String: Double] = [:]
            for i in nos.indices where mostra[i] { let s = soma[nos[i].group]!; espalha[nos[i].group, default: 0] += hypot(x[i] - s.x / s.n, y[i] - s.y / s.n) }
            for (area, s) in soma {
                let r = max(120, espalha[area]! / s.n * 2.2) * k, p = cam.naTela(s.x / s.n, s.y / s.n), cor = GrafoView.cor(area, claro: claro)
                c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(colors: [cor.opacity(0.18), cor.opacity(0)]), center: p, startRadius: 0, endRadius: r))
            }

            // As ligações, um traço só por jeito.
            var (comuns, cruzadas, apagadas, quentes) = (Path(), Path(), Path(), Path())
            for e in g.dados.edges where mostra[e[0]] && mostra[e[1]] {
                let (a, b) = (e[0], e[1])
                if let sobre {
                    if a == sobre || b == sobre { quentes.move(to: onde(a)); quentes.addLine(to: onde(b)) } else { apagadas.move(to: onde(a)); apagadas.addLine(to: onde(b)) }
                } else if !(aceso(a) && aceso(b)) {
                    apagadas.move(to: onde(a)); apagadas.addLine(to: onde(b))
                } else if motor.entreProjetos, g.entreProjetos(e) { cruzadas.move(to: onde(a)); cruzadas.addLine(to: onde(b)) } else { comuns.move(to: onde(a)); comuns.addLine(to: onde(b)) }
            }
            let traco = max(0.5, 0.8 * k), linha = tema.cor("line2")
            c.stroke(apagadas, with: .color(linha.opacity(0.12)), lineWidth: traco)
            c.stroke(comuns, with: .color(linha.opacity(claro ? 0.55 : 0.4)), lineWidth: traco)
            c.stroke(cruzadas, with: .color(tema.cor("acc").opacity(0.22)), lineWidth: traco)
            c.stroke(quentes, with: .color(tema.cor("acc").opacity(0.9)), lineWidth: max(1, traco))

            // Os nós, um preenchimento por cor.
            var cheios: [String: Path] = [:], fracos: [String: Path] = [:], halos = Path()
            let quadro = CGRect(origin: .zero, size: tela).insetBy(dx: -20, dy: -20)
            for i in nos.indices where mostra[i] {
                let p = onde(i), r = max(1.2, g.raios[i] * k)
                guard quadro.contains(p) else { continue }
                let bola = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2), cat = GrafoInteiro.categoria(nos[i].tipo)
                if aceso(i) { cheios[cat, default: Path()].addEllipse(in: bola); if cat == "projeto" { halos.addEllipse(in: bola.insetBy(dx: -4 * k, dy: -4 * k)) } } else { fracos[cat, default: Path()].addEllipse(in: bola) }
            }
            c.fill(halos, with: .color(tema.cor("tx").opacity(0.1)))
            for cat in GrafoInteiro.categorias {
                if let p = fracos[cat.id] { c.fill(p, with: .color(tema.cor(cat.cor).opacity(0.14))) }
                if let p = cheios[cat.id] { c.fill(p, with: .color(tema.cor(cat.cor))) }
            }
            for i in [sobre, atual.flatMap { a in nos.firstIndex { $0.path == a } }].compactMap({ $0 }) where mostra[i] {
                let p = onde(i), r = g.raios[i] * k + 3.5
                c.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(tema.cor("acc")), lineWidth: 2)
            }
            // Os nomes dos projetos, só quando pedidos.
            if motor.nomes {
                for i in nos.indices where mostra[i] && nos[i].tipo == "projeto" {
                    let p = onde(i), grande = nos[i].degree > 40
                    guard quadro.contains(p) else { continue }
                    c.draw(Text(nos[i].title.count > 42 ? nos[i].title.prefix(40) + "…" : nos[i].title).font(.metis(grande ? 13.5 : 12, .semibold)).foregroundStyle(tema.cor(grande ? "tx" : "mut").opacity(aceso(i) ? 1 : 0.3)), at: CGPoint(x: p.x, y: p.y + g.raios[i] * k + 10))
                }
            }
        }
    }

    // MARK: O mouse

    private func gesto(_ g: SensorDeTela.Gesto) {
        switch g.fase {
        case .comecou: arrasto = (motor.nota(em: g.ponto), motor.camera)
        case .andou:
            guard g.arrastou, let a = arrasto else { return }
            if let no = a.no { motor.segurar(no, motor.camera.noMundo(g.ponto)) } else {
                motor.andar(CGSize(width: a.camera.x + g.andado.width - motor.camera.x, height: a.camera.y + g.andado.height - motor.camera.y))
            }
        case .acabou:
            if let no = arrasto?.no { if g.arrastou { motor.largar() } else if let n = motor.grafo?.dados.nodes[no] { abrir(n.path) } }
            arrasto = nil
        }
    }

    private func dica(_ n: GrafoDoBrain.Nota, _ i: Int, _ tela: CGSize) -> some View {
        let p = motor.camera.naTela(motor.x[i], motor.y[i])
        let outros = motor.grafo.map { g in g.vizinhos[i].count { g.entreProjetos([i, $0]) } } ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            Text(n.title).font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(3)
            Text([Nota.rotulo(n.tipo), n.projeto.nadaSeVazio].compactMap { $0 }.joined(separator: " · ")).font(.metis(12)).foregroundStyle(tema.cor("mut"))
            Text(Texto.plural(n.degree, "ligação", "ligações") + (outros > 0 ? ", \(outros) com outros projetos" : "")).font(.metis(12)).foregroundStyle(tema.cor("fnt"))
        }
        .padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: 270, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 11)).shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .offset(x: min(max(8, p.x + 14), tela.width - 284), y: min(max(8, p.y + 12), tela.height - 96)).allowsHitTesting(false)
    }

    // MARK: Os controles

    private var ferramentas: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 2) {
                BotaoDeSimbolo(simbolo: "minus", ajuda: "Afastar", tamanho: 28) { motor.aproximar(1 / 1.3) }
                BotaoDeSimbolo(simbolo: "plus", ajuda: "Aproximar", tamanho: 28) { motor.aproximar(1.3) }
                BotaoDeSimbolo(simbolo: "scope", ajuda: "Centralizar", tamanho: 28) { motor.centralizar() }
                BotaoDeSimbolo(simbolo: "arrow.triangle.2.circlepath", ajuda: "Reorganizar", tamanho: 28) { motor.reorganizar() }
                BotaoDeSimbolo(simbolo: "slider.horizontal.3", ajuda: "Áreas, o que mostrar e forças", ligado: ajustes, tamanho: 28) { ajustes.toggle() }
            }
            .padding(4).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 11))
            if ajustes { painel }
        }
    }

    private var painel: some View {
        @Bindable var m = motor
        let conta = Dictionary(grouping: motor.grafo?.dados.nodes ?? [], by: \.group).mapValues(\.count)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                titulo("Áreas")
                ForEach(GrafoInteiro.areas.filter { conta[$0.id] != nil }, id: \.id) { a in
                    chave(a.rotulo, GrafoView.cor(a.id, claro: tema.claro), ligada: !m.areasEscondidas.contains(a.id), conta: conta[a.id]) { m.areasEscondidas.formSymmetricDifference([a.id]) }
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                titulo("Mostrar")
                Toggle("Ligações entre projetos", isOn: $m.entreProjetos)
                Toggle("Notas sem ligação", isOn: $m.soltas)
                Toggle("Nomes dos projetos", isOn: $m.nomes)
            }
            .toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
            VStack(alignment: .leading, spacing: 6) {
                titulo("Forças")
                forca("Centro", $m.forcas.centro, "Puxa cada nota para a nuvem da área e o centro do projeto")
                forca("Repulsão", $m.forcas.repulsao, "As notas se empurram")
                forca("Ligação", $m.forcas.ligacao, "Quanto uma ligação puxa as duas notas")
                forca("Distância", $m.forcas.distancia, "O comprimento da ligação em repouso")
                BotaoDeTexto(texto: "Voltar ao padrão") { motor.forcas = .init() }
            }
        }
        .padding(16).frame(width: 230).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 14)).shadow(color: .black.opacity(0.2), radius: 14, y: 5)
    }

    private func titulo(_ t: String) -> some View { Text(t).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("tx")) }

    private func forca(_ nome: String, _ valor: Binding<Double>, _ ajuda: String) -> some View {
        HStack(spacing: 10) {
            Text(nome).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).frame(width: 62, alignment: .leading)
            Slider(value: valor, in: 0...100).controlSize(.mini).accessibilityLabel(nome)
        }
        .help(ajuda)
    }

    private func chave(_ nome: String, _ cor: Color, ligada: Bool, conta: Int? = nil, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 7) {
                Circle().fill(ligada ? cor : tema.cor("line2")).frame(width: 8, height: 8)
                Text(nome).font(.metis(12.5)).foregroundStyle(tema.cor(ligada ? "tx" : "fnt"))
                if let conta { Text("\(conta)").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : []).help(ligada ? "Esconder" : "Mostrar")
    }

    private var legenda: some View {
        HStack(spacing: 15) {
            ForEach(GrafoInteiro.categorias, id: \.id) { cat in chave(cat.rotulo, tema.cor(cat.cor), ligada: !motor.escondidos.contains(cat.id)) { motor.escondidos.formSymmetricDifference([cat.id]) } }
        }
        .padding(.horizontal, 14).padding(.vertical, 9).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 11))
    }
}

/// As ligações diretas de uma nota, em volta dela. Clicar abre.
struct VizinhancaView: View {
    let grafo: GrafoInteiro?
    let nota: NotaDoBrain
    let abrir: (String) -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        if let grafo {
            let (total, perto) = grafo.emVolta(nota.path)
            if perto.isEmpty { Text("Nenhuma ligação ainda.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) } else {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { g in
                        let meio = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
                        let pontos = perto.enumerated().map { i, n in
                            let a = -Double.pi / 2 + 2 * .pi * Double(i) / Double(perto.count) + (perto.count % 2 == 1 ? 0 : 0.3)
                            return (n, CGPoint(x: meio.x + cos(a) * (g.size.width / 2 - 30), y: meio.y + sin(a) * (g.size.height / 2 - 24)))
                        }
                        ForEach(pontos, id: \.0.path) { n, p in
                            Path { $0.move(to: meio); $0.addLine(to: p) }.stroke(!n.projeto.isEmpty && n.projeto != nota.projeto ? tema.cor("acc").opacity(0.55) : tema.cor("line2"), lineWidth: 1)
                        }
                        ForEach(pontos, id: \.0.path) { n, p in
                            ComMouse { sobre in
                                Button { abrir(n.path) } label: {
                                    Circle().fill(tema.cor(cor(n.tipo))).frame(width: sobre ? 13 : 9, height: sobre ? 13 : 9).frame(width: 26, height: 26).contentShape(Circle())
                                }
                                .buttonStyle(.plain).help([n.title, n.projeto.nadaSeVazio].compactMap { $0 }.joined(separator: "\n")).accessibilityLabel(n.title)
                            }
                            .position(p)
                        }
                        // Com poucas, o nome cabe; com muitas, ele vem na dica.
                        if perto.count <= 6 {
                            ForEach(pontos, id: \.0.path) { n, p in
                                Text(n.title).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1).frame(maxWidth: 104).position(x: min(max(p.x, 54), g.size.width - 54), y: p.y + 14).allowsHitTesting(false)
                            }
                        }
                        Circle().fill(tema.cor(cor(nota.tipo ?? ""))).frame(width: 14, height: 14).padding(5).background(tema.cor("acc").opacity(0.25), in: Circle()).position(meio)
                    }
                    .frame(height: 190)
                    if total > perto.count { Text("Mais \(total - perto.count) no grafo").font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
                }
            }
        } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 120) }
    }

    private func cor(_ tipo: String) -> String { let c = GrafoInteiro.categoria(tipo); return GrafoInteiro.categorias.first { $0.id == c }!.cor }
}
