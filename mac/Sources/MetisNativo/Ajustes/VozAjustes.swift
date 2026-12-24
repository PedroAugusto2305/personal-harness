import MetisNucleo
import SwiftUI

/// Voz: o Whisper do ditado, que roda no Mac.
struct VozAjustes: View {
    let estado: EstadoApp
    @State private var voz: SituacaoDaVoz?
    @AppStorage(Ditado.chaveDaLingua, store: Preferencias.casa) private var lingua = "pt"

    var body: some View {
        let tecla = AtalhosEstado.casa.rotulo("ditar")
        Pagina {
            Cabecalho(titulo: "Voz", texto: "Aperte Ditar na barra de entrada\(tecla.isEmpty ? "" : " (ou \(tecla))"), fale e aperte Parar. O áudio é transcrito no seu Mac pelo Whisper, sem internet e sem custo, e o texto cai na barra para você revisar antes de enviar.")
            Cartao {
                Linha(titulo: "Modelo do ditado", detalhe: "Whisper “\(voz?.model ?? "small")”, em ~/.harness/modelos") {
                    HStack(spacing: 10) {
                        Chip(texto: voz?.rotulo ?? "…", ligado: voz?.state == "ready")
                        if voz?.state == "idle" || voz?.state == "error" {
                            Button("Carregar agora") { estado.pedir { try await $0.prepararVoz(); voz = try? await $0.voz() } }.buttonStyle(BotaoMetis(papel: .fantasma))
                        }
                    }
                }
                if let erro = voz?.error?.nadaSeVazio { CaixaDeErro(texto: erro) }
                Linha(titulo: "Idioma do ditado", detalhe: "Termos técnicos em inglês no meio da frase são esperados.", ultima: true) {
                    Segmentado(opcoes: Ditado.linguas.map { ($0.0, $0.1) }, escolhida: $lingua)
                }
            }
        }
        .task(id: estado.nucleo == nil) {
            while !Task.isCancelled, let nucleo = estado.nucleo {
                if let lida = try? await nucleo.voz(), lida != voz { voz = lida }
                try? await Task.sleep(for: .seconds(voz?.state == "loading" ? 1.5 : 5))
            }
        }
    }
}
