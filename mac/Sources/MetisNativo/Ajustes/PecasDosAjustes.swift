import AppKit
import MetisNucleo
import SwiftUI

extension EnvironmentValues {
    /// O título da linha que a busca dos Ajustes acendeu.
    @Entry var ajusteAceso: String?
}

private struct Acende: ViewModifier {
    let nome: String
    @Environment(\.ajusteAceso) private var aceso
    @Environment(\.tema) private var tema

    func body(content: Content) -> some View {
        content
            .background { if aceso == nome { RoundedRectangle(cornerRadius: 10).fill(tema.cor("acc").opacity(0.16)).padding(.horizontal, -10) } }
            .id(nome)
    }
}

extension View {
    /// Dá nome à linha (ou ao título do bloco) para a busca dos Ajustes chegar nela.
    func acende(_ nome: String) -> some View { modifier(Acende(nome: nome)) }
}

/// Um bloco da página: título, uma frase e o conteúdo.
struct Bloco<Conteudo: View>: View {
    let titulo: String
    var texto: String?
    @ViewBuilder var conteudo: Conteudo
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titulo).font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).acende(titulo)
            if let texto { Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 720, alignment: .leading).padding(.top, 4) }
            conteudo.padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 14)
    }
}

/// Uma linha com chave de ligar e desligar.
struct LinhaDeChave: View {
    let titulo: String
    var detalhe = ""
    var ultima = false
    @Binding var ligada: Bool

    var body: some View {
        Linha(titulo: titulo, detalhe: detalhe, ultima: ultima) { Toggle(titulo, isOn: $ligada).toggleStyle(.switch).labelsHidden() }
    }
}

/// Um menu de escolha, do tamanho do que está escrito nele.
struct Escolha<Valor: Hashable>: View {
    let nome: String
    let opcoes: [(valor: Valor, rotulo: String)]
    @Binding var escolhida: Valor

    var body: some View {
        Picker(nome, selection: $escolhida) { ForEach(opcoes, id: \.valor) { Text($0.rotulo).tag($0.valor) } }
            .labelsHidden().pickerStyle(.menu).fixedSize().accessibilityLabel(nome)
    }
}

/// Um campo de uma linha, na cara da casa.
struct LinhaDeTexto: View {
    let dica: String
    @Binding var texto: String
    var mono = false
    var aoEnviar: () -> Void = {}
    @Environment(\.tema) private var tema

    var body: some View {
        TextField(dica, text: $texto).textFieldStyle(.plain).font(mono ? .metisMono(12) : .metis(13)).foregroundStyle(tema.cor("tx")).onSubmit(aoEnviar).campo(tema)
    }
}

/// Um texto de várias linhas (receita, prompt, tema colado). A dica some ao escrever.
struct CampoLongo: View {
    let dica: String
    @Binding var texto: String
    var altura: CGFloat = 90
    var mono = false
    @Environment(\.tema) private var tema

    var body: some View {
        TextEditor(text: $texto).font(mono ? .metisMono(12) : .metis(13)).foregroundStyle(tema.cor("tx")).scrollContentBackground(.hidden).frame(height: altura).padding(.horizontal, -5)
            .overlay(alignment: .topLeading) { if texto.isEmpty { Text(dica).font(mono ? .metisMono(12) : .metis(13)).foregroundStyle(tema.cor("fnt")).allowsHitTesting(false) } }
            .campo(tema)
            .accessibilityLabel(dica)
    }
}

/// O fim de uma ação da página: o que deu certo ou o erro.
struct Resultado: Equatable {
    var feito: String?
    var erro: String?
}

struct FaixaDeResultado: View {
    let resultado: Resultado
    @Environment(\.tema) private var tema

    var body: some View {
        if let erro = resultado.erro { CaixaDeErro(texto: erro) }
        if let feito = resultado.feito {
            Label(feito, systemImage: "checkmark.circle").font(.metis(12.5)).foregroundStyle(tema.cor("tx")).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(tema.cor("ok").opacity(0.12), in: RoundedRectangle(cornerRadius: 10)).padding(.vertical, 6)
        }
    }
}

extension EstadoApp {
    /// Grava só o que mudou nos ajustes do núcleo; a resposta (e o evento) atualizam as duas janelas.
    func gravarAjustes(_ mudancas: [String: Any]) {
        guard let corpo = try? JSONSerialization.data(withJSONObject: mudancas) else { return }
        pedir { nucleo in self.aplicarAjustes(try await nucleo.gravarAjustes(corpo: corpo)) }
    }

    /// Vai à seção e acende a linha por uns segundos.
    func abrirAjuste(_ a: AjusteAchado) {
        tela = .ajustes(a.secao)
        ajusteAceso = nil
        Task {
            ajusteAceso = a.linha
            try? await Task.sleep(for: .seconds(2.6))
            if ajusteAceso == a.linha { ajusteAceso = nil }
        }
    }
}
