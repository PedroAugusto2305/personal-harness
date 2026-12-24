import MetisNucleo
import SwiftUI

/// Um botão que só age no segundo clique: o primeiro pede a confirmação, que some em 4 s.
struct BotaoConfirmado: View {
    let rotulo: String
    let confirmar: String
    var papel: BotaoMetis.Papel = .fantasma
    let acao: () -> Void
    @State private var armado = false

    var body: some View {
        Button(armado ? confirmar : rotulo) { if armado { armado = false; acao() } else { armado = true } }
            .buttonStyle(BotaoMetis(papel: armado ? .perigo : papel))
            .modifier(Desarma(armado: $armado))
    }
}

struct Desarma: ViewModifier {
    @Binding var armado: Bool

    func body(content: Content) -> some View {
        content.task(id: armado) {
            guard armado else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { armado = false }
        }
    }
}

/// Um texto que se clica, na cor de destaque.
struct BotaoDeTexto: View {
    let texto: String
    var cor = "acct"
    let acao: () -> Void
    @Environment(\.tema) private var tema
    @Environment(\.isEnabled) private var habilitado

    var body: some View {
        Button(action: acao) { Text(texto).font(.metis(12)).foregroundStyle(tema.cor(cor)).contentShape(Rectangle()) }
            .buttonStyle(.plain).opacity(habilitado ? 1 : 0.4)
    }
}

/// O título de uma seção do painel, com a conta e uma ação à direita.
struct CabecaDeSecao<Direita: View>: View {
    let titulo: String
    var conta: Int?
    @ViewBuilder var direita: Direita
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 6) {
            Text(titulo).font(.metis(12, .semibold)).foregroundStyle(tema.cor("mut"))
            if let conta { Text("\(conta)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")) }
            Spacer(minLength: 6)
            direita
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 5)
    }
}

extension CabecaDeSecao where Direita == EmptyView {
    init(titulo: String, conta: Int? = nil) { self.init(titulo: titulo, conta: conta) { EmptyView() } }
}

/// A saída de um comando que falhou (o push recusado, o pre-commit), com o que dá para fazer.
struct SaidaDeErro<Acoes: View>: View {
    var titulo: String?
    let texto: String
    @ViewBuilder var acoes: Acoes
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let titulo { Text(titulo).font(.metis(12.5, .semibold)).foregroundStyle(tema.cor("err")) }
            ScrollView {
                Text(texto).font(.metisMono(11)).foregroundStyle(tema.cor("tx")).lineSpacing(2).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 170).fixedSize(horizontal: false, vertical: true)
            acoes
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("err").opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Um arquivo com a pasta apagada ao lado, a letra do git no fim e o que mais couber.
struct LinhaDeArquivo<Antes: View, Depois: View>: View {
    let caminho: String
    let marca: (letra: String, cor: String)
    let ajuda: String
    let abrir: () -> Void
    @ViewBuilder var antes: Antes
    @ViewBuilder var depois: (_ sobre: Bool) -> Depois
    @Environment(\.tema) private var tema

    var body: some View {
        ComMouse { sobre in
            HStack(spacing: 8) {
                antes
                Button(action: abrir) {
                    HStack(spacing: 7) {
                        Text((caminho as NSString).lastPathComponent).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(1)
                        Text((caminho as NSString).deletingLastPathComponent).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(ajuda)
                depois(sobre)
                Text(marca.letra).font(.metisMono(11.5, .medium)).foregroundStyle(tema.cor(marca.cor)).frame(width: 13)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(sobre ? tema.realce.opacity(0.7) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 6)
        }
    }
}

/// Escolher um branch, uma tag ou um commit: digita e filtra os que existem.
struct EscolhaDeRef: View {
    let estado: EstadoApp
    let raiz: String
    let escolher: (String) -> Void
    @Environment(\.tema) private var tema
    @State private var texto = ""
    @State private var refs: RefsDoGit?
    @FocusState private var foco: Bool

    var body: some View {
        let busca = texto.trimmingCharacters(in: .whitespaces)
        let todas = refs?.todas ?? []
        let achadas = busca.isEmpty ? todas : todas.filter { $0.localizedCaseInsensitiveContains(busca) }
        VStack(alignment: .leading, spacing: 8) {
            TextField("Branch, tag ou commit (HEAD~3)", text: $texto).textFieldStyle(.plain).font(.metisMono(12)).focused($foco).campo(tema)
                .onSubmit { if !busca.isEmpty { escolher(busca) } else if let padrao = refs?.padrao { escolher(padrao) } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(achadas.prefix(200), id: \.self) { r in
                        Button { escolher(r) } label: {
                            HStack {
                                Text(r).font(.metisMono(12)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 6)
                                if r == refs?.padrao { Text("padrão").font(.metis(11)).foregroundStyle(tema.cor("fnt")) }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 210)
        }
        .padding(12).frame(width: 290).background(tema.cor("bg"))
        .task {
            refs = try? await estado.nucleo?.refs(raiz)
            foco = true
        }
    }
}
