import AppKit
import MetisNucleo
import SwiftUI

/// A tela de carregamento da troca de versão (o `UpdateCover.tsx` da A4): os passos enquanto o
/// ajudante troca o app e reinicia o núcleo, e as novidades da versão nova quando termina. Aqui ela
/// só aparece na janela que segue aberta; quando o app nativo foi trocado, ele fecha no `abrindo` e
/// a cópia nova abre direto nas novidades.
struct CapaAtualizacao: View {
    let estado: EstadoApp
    let aplicar: Aplicar
    let fechar: () -> Void
    @Environment(\.tema) private var tema
    @State private var alturaDoTexto: CGFloat = 0

    var body: some View {
        let modo = Atualizacao.modo(aplicar)
        ZStack {
            tema.cor("bar").opacity(0.97).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text("MÊTIS").font(.metisTitulo(13, .bold)).tracking(1.2).foregroundStyle(tema.cor("acc")).padding(.bottom, 14)
                Text(Atualizacao.titulo(aplicar)).font(.metisTitulo(26)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
                Text(modo == .passos ? Atualizacao.origem(aplicar.gatilho) : Atualizacao.texto(aplicar, nativaTrocada: Atualizacao.nativaTrocada(aplicar)))
                    .font(.metis(14)).foregroundStyle(tema.cor("mut")).lineSpacing(3).padding(.bottom, 24)
                if modo == .passos {
                    passos
                } else {
                    if let erro = aplicar.erro, aplicar.estado != "aplicada" { CaixaDeErro(texto: erro).padding(.bottom, 12) }
                    if let erro = aplicar.nativa?.erro { CaixaDeErro(texto: "MÊTIS nativa: \(erro)").padding(.bottom, 12) }
                    novidades
                    HStack {
                        Spacer()
                        Button("Continuar", action: fechar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.defaultAction)
                    }
                    .padding(.top, 20)
                }
            }
            .padding(36)
            .frame(width: 620, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(tema.cor("line"), lineWidth: 1) }
            .shadow(color: .black.opacity(0.35), radius: 40, y: 12)
        }
    }

    private var passos: some View {
        let estados = Atualizacao.estados(aplicar.passo)
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(Atualizacao.passos.enumerated()), id: \.element.id) { i, passo in
                let agora = estados[i]
                HStack(spacing: 12) {
                    Group {
                        switch agora {
                        case .feito: Image(systemName: "checkmark.circle.fill").foregroundStyle(tema.cor("ok"))
                        case .agora: ProgressView().controlSize(.small)
                        case .falta: Image(systemName: "circle").foregroundStyle(tema.cor("fnt"))
                        }
                    }
                    .font(.system(size: 16)).frame(width: 20)
                    Text(passo.rotulo).font(.metis(14, agora == .agora ? .medium : .regular))
                        .foregroundStyle(tema.cor(agora == .falta ? "fnt" : "tx"))
                }
            }
            if aplicar.passo == "voltando" {
                Text("A versão nova não subiu: voltando para a anterior…").font(.metis(13)).foregroundStyle(tema.cor("warn"))
            }
        }
    }

    @ViewBuilder
    private var novidades: some View {
        let lista = aplicar.estado == "aplicada" ? (aplicar.novidades ?? []) : []
        if !lista.isEmpty {
            // Cabe inteira: do tamanho do texto; não cabe: rola até 340 pt.
            ScrollView {
                listaDeNovidades(lista)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alturaDoTexto = $0 }
            }
            .frame(height: min(max(alturaDoTexto, 40), 340))
        }
    }

    private func listaDeNovidades(_ lista: [Novidade]) -> some View {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(lista) { novidade in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(novidade.versao).font(.metisMono(12, .medium)).foregroundStyle(tema.cor("acc"))
                                Text(novidade.titulo).font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx"))
                            }
                            ForEach(Array(Atualizacao.blocos(novidade.texto).enumerated()), id: \.offset) { _, bloco in
                                BlocoDeNovidade(bloco: bloco)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BlocoDeNovidade: View {
    let bloco: Atualizacao.Bloco
    @Environment(\.tema) private var tema

    var body: some View {
        switch bloco.tipo {
        case .titulo:
            linha.font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx")).padding(.top, 4)
        case .item:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(tema.cor("fnt"))
                linha
            }
            .font(.metis(13)).foregroundStyle(tema.cor("mut"))
            .padding(.leading, CGFloat(bloco.nivel) * 16)
        case .paragrafo:
            linha.font(.metis(13)).foregroundStyle(tema.cor("mut"))
        }
    }

    private var linha: Text {
        bloco.partes.reduce(Text("")) { soma, trecho in
            var parte = Text(trecho.texto)
            if trecho.negrito { parte = parte.bold().foregroundColor(tema.cor("tx")) }
            if trecho.codigo { parte = parte.font(.metisMono(12)) }
            return Text("\(soma)\(parte)")
        }
    }
}
