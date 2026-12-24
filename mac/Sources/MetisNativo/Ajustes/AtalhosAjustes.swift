import MetisNucleo
import SwiftUI

/// Atalhos: cada ação com a tecla em vigor. "Mudar" grava a próxima combinação apertada; se ela era de outra ação, a
/// outra fica sem atalho e a tela diz.
struct AtalhosAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var gravando: String?
    @State private var nota: (id: String, texto: String, ruim: Bool)?

    private var atalhos: AtalhosEstado { estado.atalhos }

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Atalhos", texto: "Clique na tecla e aperte a combinação nova; Esc cancela. Eles valem em toda a janela, também por cima das páginas do navegador. O que você muda vai para \(Formato.caminhoCurto(atalhos.arquivo)), o mesmo arquivo da MÊTIS atual.")
                .acende("Atalhos")
            ForEach(Atalhos.grupos, id: \.self) { grupo in
                Bloco(titulo: grupo) {
                    Cartao {
                        let acoes = Atalhos.acoes.filter { $0.grupo == grupo }
                        ForEach(acoes) { linha($0, ultima: $0.id == acoes.last?.id) }
                    }
                }
            }
            Bloco(titulo: "Fixos") {
                Cartao {
                    ForEach(Atalhos.fixos, id: \.rotulo) { f in
                        HStack {
                            Text(f.rotulo).font(.metis(13)).foregroundStyle(tema.cor("tx"))
                            Spacer()
                            Tecla(texto: f.teclas)
                        }
                        .frame(height: Aparencia.altura(42))
                        .overlay(alignment: .bottom) { if f.rotulo != Atalhos.fixos.last?.rotulo { Rectangle().fill(tema.hair).frame(height: 1) } }
                    }
                }
            }
            if !atalhos.mudados.isEmpty {
                BotaoConfirmado(rotulo: "Voltar todos ao padrão", confirmar: "Voltar todos mesmo") { nota = nil; gravar([:]) }
            }
        }
        .onAppear { estado.pedir { atalhos.guardar(try await $0.atalhos()) } }  // o arquivo pode ter sido editado à mão
        .onDisappear { parar() }
    }

    private func linha(_ a: AcaoDeAtalho, ultima: Bool) -> some View {
        let combo = atalhos.vale[a.id] ?? "", mudou = combo != a.padrao, esta = gravando == a.id
        return ComMouse { sobre in HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.rotulo).font(.metis(13)).foregroundStyle(tema.cor("tx"))
                if let n = nota, n.id == a.id { Text(n.texto).font(.metis(12)).foregroundStyle(tema.cor(n.ruim ? "err" : "mut")) }
            }
            Spacer(minLength: 12)
            if esta { BotaoDeTexto(texto: "Cancelar", cor: "mut") { parar() } } else {
                // Só com o mouse em cima: 34 linhas com os mesmos dois botões cansam. A tecla é o botão de mudar.
                if !combo.isEmpty { BotaoDeTexto(texto: "Desligar", cor: "mut") { mudar(a, "") }.opacity(sobre ? 1 : 0) }
                if mudou { BotaoDeTexto(texto: "Padrão", cor: "mut") { mudar(a, a.padrao) }.help(a.padrao.isEmpty ? "O padrão é sem atalho" : "Padrão: \(Atalhos.rotulo(a.padrao))") }
            }
            Button { esta ? parar() : comecar(a) } label: { Tecla(texto: esta ? "aperte…" : combo.isEmpty ? "sem atalho" : Atalhos.rotulo(combo), viva: esta, apagada: combo.isEmpty && !esta) }.buttonStyle(.plain)
                .help("Mudar o atalho").accessibilityLabel("Mudar o atalho de \(a.rotulo), hoje \(combo.isEmpty ? "sem atalho" : Atalhos.rotulo(combo))").frame(minWidth: 84, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .frame(minHeight: Aparencia.altura(42)).acende(a.rotulo)
        .overlay(alignment: .bottom) { if !ultima { Rectangle().fill(tema.hair).frame(height: 1) } } }
    }

    private func comecar(_ a: AcaoDeAtalho) {
        nota = nil
        gravando = a.id
        atalhos.gravador = { combo in
            guard let combo else { return parar() }
            if let problema = Atalhos.problema(combo) { return nota = (a.id, problema, true) }
            mudar(a, combo)
        }
    }

    private func parar() {
        gravando = nil
        atalhos.gravador = nil
    }

    private func mudar(_ a: AcaoDeAtalho, _ combo: String) {
        parar()
        let (novos, de) = Atalhos.mudar(a.id, para: combo, em: atalhos.mudados)
        nota = de.map { (a.id, "\(Atalhos.rotulo(combo)) era de “\($0.rotulo)”, que ficou sem atalho.", false) }
        gravar(novos)
    }

    private func gravar(_ mudados: [String: String]) { estado.pedir { atalhos.guardar(try await $0.gravarAtalhos(mudados)) } }
}

/// Uma combinação de teclas, como num teclado.
struct Tecla: View {
    let texto: String
    var viva = false
    var apagada = false
    @Environment(\.tema) private var tema

    var body: some View {
        Text(texto).font(.metis(13, .medium)).foregroundStyle(tema.cor(viva ? "onacc" : apagada ? "fnt" : "tx")).lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 4).background(viva ? tema.cor("acc") : apagada ? .clear : tema.realce, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
    }
}
