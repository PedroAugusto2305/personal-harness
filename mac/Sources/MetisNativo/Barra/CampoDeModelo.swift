import MetisNucleo
import SwiftUI

/// O modelo de um agente ou de um passo: escreve-se o nome ou escolhe-se a versão na lista da CLI.
struct CampoDeModelo: View {
    let estado: EstadoApp
    let cli: String
    var conta = ""
    let dica: String
    @Binding var texto: String
    var mono = false
    @Environment(\.tema) private var tema

    var body: some View {
        let lista = estado.modelos(cli, conta: conta)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                LinhaDeTexto(dica: dica, texto: $texto, mono: mono)
                Menu {
                    Button("Padrão") { texto = "" }
                    ForEach(lista?.familias ?? [], id: \.first?.id) { familia in
                        Divider()
                        ForEach(familia) { m in
                            Button { texto = m.id } label: { if lista?.achar(texto)?.id == m.id { Label(m.rotulo, systemImage: "checkmark") } else { Text(m.rotulo) } }
                        }
                    }
                } label: { Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .medium)) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .foregroundStyle(tema.cor("mut")).frame(width: 24, height: 30).contentShape(Rectangle())
                    .help("Escolher a versão").accessibilityLabel("Escolher a versão do modelo")
            }
            if lista?.foraDaLista(texto) == true { AvisoDeModelo(modelo: texto) }
        }
        .task(id: "\(cli)/\(conta)") { await estado.lerModelos(cli, conta: conta) }
    }
}

/// A versão escolhida não está na lista da CLI.
struct AvisoDeModelo: View {
    let modelo: String
    @Environment(\.tema) private var tema

    var body: some View {
        Label("O \(RegrasDaBarra.nomeDoModelo(modelo)) não está na lista da CLI para esta conta. Escolha outra versão.", systemImage: "exclamationmark.triangle")
            .font(.metis(11.5)).foregroundStyle(tema.cor("warn")).fixedSize(horizontal: false, vertical: true)
    }
}
