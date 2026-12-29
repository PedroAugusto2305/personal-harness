import MetisNucleo
import SwiftUI

/// A Casa em dots, em duas versões: o monte (com física) e o chão (todos de pé, separados pelo que pedem de você).
struct CasaDosDots: View {
    let nucleo: Nucleo?
    let mesas: [MesaDoAgente]
    let chao: Bool
    let escolhido: String?
    let escolher: (String?) -> Void
    let abrir: (MesaDoAgente) -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        Group {
            if chao { ChaoDeDots(nucleo: nucleo, mesas: mesas, escolhido: escolhido, escolher: escolher, abrir: abrir) } else { MonteDeDots(nucleo: nucleo, mesas: mesas, escolhido: escolhido, escolher: escolher, abrir: abrir) }
        }
        .background(tema.cor(tema.claro ? "side" : "bg"))
        .overlay(alignment: .topLeading) {
            Text(chao ? "Clique para ver a ficha · dois cliques abrem a conversa" : "Pegue e arraste · quem espera você fica em cima · dois cliques abrem a conversa")
                .font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 24).padding(.top, 14).allowsHitTesting(false)
        }
    }
}

/// Todos de pé no mesmo chão. Quem espera você vem primeiro e maior; quem descansa fica no fundo, pequeno e de olhos fechados.
private struct ChaoDeDots: View {
    let nucleo: Nucleo?
    let mesas: [MesaDoAgente]
    let escolhido: String?
    let escolher: (String?) -> Void
    let abrir: (MesaDoAgente) -> Void
    @Environment(\.tema) private var tema

    private struct Grupo: Identifiable { let id: String, mesas: [MesaDoAgente], peso: CGFloat, cor: String }

    var body: some View {
        let quem = { (estados: [String]) in mesas.filter { estados.contains($0.estado) } }
        let grupos = [Grupo(id: "Precisam de você", mesas: quem(["waiting", "error"]), peso: 1.25, cor: "wait"),
                      Grupo(id: "Em ação", mesas: quem(["working", "done"]), peso: 1, cor: "run"),
                      Grupo(id: "Descansando", mesas: quem(["idle", "sleeping"]), peso: 0.66, cor: "fnt")].filter { !$0.mesas.isEmpty }
        let total = grupos.reduce(0) { $0 + CGFloat($1.mesas.count) * $1.peso }
        GeometryReader { g in
            // O maior grupo enche o palco: com todos descansando, eles não ficam miúdos num chão vazio.
            let vao: CGFloat = 40, maior = grupos.map(\.peso).max() ?? 1
            let u = min(212 / maior, (g.size.width - 48 - vao * CGFloat(grupos.count - 1)) / max(total, 1), g.size.height * 0.42 / maior)
            let piso = min(g.size.height * 0.36, 200)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: vao) {
                    ForEach(grupos) { grupo in
                        HStack(alignment: .bottom, spacing: 0) { ForEach(grupo.mesas) { pessoa($0, u * grupo.peso) } }
                            .overlay(alignment: .bottomLeading) {
                                // embaixo do piso: os nomes ficam na linha de cada um e o grupo, sob todos
                                VStack(alignment: .leading, spacing: 8) {
                                    Capsule().fill(tema.cor(grupo.cor)).frame(height: 3)
                                    Text(grupo.id).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("mut")).fixedSize()
                                }
                                .padding(.horizontal, 8).alignmentGuide(.bottom) { $0[.top] - 62 }
                            }
                    }
                }
                .frame(maxWidth: .infinity)
                (tema.claro ? tema.cor("line") : tema.cor("elev")).opacity(0.6).frame(height: piso).zIndex(-1)
            }
        }
    }

    private func pessoa(_ m: MesaDoAgente, _ lado: CGFloat) -> some View {
        let pede = m.estado == "waiting" || m.estado == "error"
        return DotVivo(dot: Dot.de(m.agente), estado: m.estado, semente: m.id, corpo: 0.86, pelucia: EnderecoDaPelucia(m.agente, m.estado, nucleo)).frame(width: lado, height: lado)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { abrir(m) }
            .simultaneousGesture(TapGesture().onEnded { escolher(escolhido == m.id ? nil : m.id) })
            .overlay(alignment: .top) {
                // Quem pula não encosta no balão.
                if pede || m.estado == "done" { Balao(texto: m.balao, cor: m.estado == "waiting" ? "wait" : m.estado == "error" ? "err" : nil).offset(y: m.estado == "waiting" ? -31 - lado * 0.08 : -31 + lado * 0.07).allowsHitTesting(false) }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 1) {
                    Text(m.agente.name).font(.metis(13, .medium)).foregroundStyle(tema.cor(escolhido == m.id ? "acct" : "tx"))
                    Text(m.situacao).font(.metis(11.5)).foregroundStyle(tema.cor(pede ? corDaPose(m.estado) : "mut"))
                }
                .lineLimit(2).multilineTextAlignment(.center).frame(width: lado).fixedSize(horizontal: false, vertical: true)
                .alignmentGuide(.bottom) { $0[.top] - 12 }.allowsHitTesting(false)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("\(m.agente.name), \(m.situacao)").accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { abrir(m) }
    }
}
