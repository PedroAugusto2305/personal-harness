import MetisNucleo
import SwiftUI

/// O tempo de trabalho da conversa, no cabeçalho dela (com a conversa ou com o terminal à vista). Fica fora da
/// `ConversaView`: o contador andar não redesenha as mensagens.
struct ContadorDaConversa: View {
    let estado: EstadoApp
    let sessao: Sessao
    var icone = true
    @Environment(\.tema) private var tema

    private struct Leitura: Hashable { var sessao: String, status: String, atencao: String?, transcript: String?, nucleo: String? }

    var body: some View {
        let conversa = estado.terminais!.conversa(sessao.id)
        // Sem conversa ainda, um lugar vazio: a tarefa precisa de uma view montada para ler.
        ZStack {
            if let tempo = conversa.tempo {
                // Os toques caem nos minutos cheios do contador; parado, ele não acorda a tela.
                if tempo.correndo {
                    TimelineView(.periodic(from: tempo.inicio, by: 60)) { rotulo(tempo.total(em: $0.date), correndo: true) }
                } else { rotulo(tempo.segundos, correndo: false) }
            } else { Color.clear.frame(width: 0, height: 0) }
        }
        .task(id: Leitura(sessao: sessao.id, status: sessao.status, atencao: sessao.atencao, transcript: sessao.statusline?.transcript, nucleo: estado.nucleo?.runtime.token)) {
            guard let nucleo = estado.nucleo else { return }
            await conversa.acompanharTempo(sessao.id, nucleo: nucleo)
        }
    }

    private func rotulo(_ segundos: Double, correndo: Bool) -> some View {
        let texto = TempoDaConversa.texto(segundos)
        return HStack(spacing: 4) {
            if icone { Image(systemName: "clock").font(.system(size: 10)) }
            Text(texto).font(.metisMono(10.5)).lineLimit(1)
        }
        .foregroundStyle(tema.cor(correndo ? "mut" : "fnt")).fixedSize()
        .help("Tempo de trabalho nesta conversa: \(texto)\(correndo ? "" : ", parado agora"). Conta o agente trabalhando e as suas pausas de até 5 minutos entre uma resposta e a próxima mensagem.")
        .accessibilityElement(children: .ignore).accessibilityLabel("Tempo de trabalho nesta conversa: \(texto)")
    }
}
