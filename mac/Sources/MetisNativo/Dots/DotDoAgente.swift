import MetisNucleo
import SwiftUI

/// No editor, com os dots ligados: o dot dele grande, em cada estado. A arte pintada fica guardada.
struct DotDoAgente: View {
    let editor: EditorEstado
    @Environment(\.tema) private var tema
    @State private var pose = "idle"

    private static let poses = [("idle", "Parado"), ("working", "Trabalhando"), ("waiting", "Esperando"), ("done", "Pronto"), ("error", "Com erro"), ("sleeping", "Dormindo")]

    var body: some View {
        // O agente novo ainda não tem id: o nome dá o mesmo que o núcleo vai dar.
        let id = editor.id ?? NovoWorkspace.pasta(editor.rascunho.name), dot = Dot.de(id: id, cor: editor.rascunho.color)
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            DotVivo(dot: dot, estado: pose, semente: id).frame(width: 300, height: 300)
            tema.cor(tema.claro ? "line" : "elev").opacity(0.6).frame(height: 120)
                .overlay { Segmentado(opcoes: Self.poses.map { (valor: $0.0, rotulo: $0.1) }, escolhida: $pose) }
            VStack(spacing: 6) {
                Text(editor.id == nil && editor.rascunho.name.vazio ? "A forma sai do nome: dê um nome a ele na aba Papel." : "A forma: \(dot.porque).").font(.metis(13.5)).foregroundStyle(tema.cor("tx"))
                HStack(spacing: 6) {
                    Text("As artes pintadas continuam guardadas.").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                    BotaoDeTexto(texto: "Voltar à arte pintada", cor: "acct") { VisualDosAgentes.casa.dots = false }
                }
            }
            .padding(.vertical, 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
