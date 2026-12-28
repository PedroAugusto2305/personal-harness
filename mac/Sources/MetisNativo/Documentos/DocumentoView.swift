import MetisNucleo
import SwiftUI

extension Documento {
    var simbolo: String {
        switch tipo {
        case .diff: "plus.forwardslash.minus"
        case .conflito: "arrow.triangle.merge"
        case .artefato: "doc.richtext"
        case .nota: "brain"
        case .arquivo:
            switch TipoDeArquivo.de(caminho) {
            case .imagem: "photo"
            case .pdf: "doc.text.image"
            case .midia: "play.rectangle"
            case .tabela: "tablecells"
            case .markdown: "text.alignleft"
            case .html, .texto: "doc.text"
            }
        }
    }
}

/// Uma aba de documento num painel dos Terminais (`DocView.tsx`).
struct DocumentoView: View {
    let estado: EstadoApp
    let documento: Documento
    /// Tirar da divisão (só com mais de um painel).
    let tirar: (() -> Void)?
    @Environment(\.tema) private var tema

    var body: some View {
        Group {
            switch documento.tipo {
            case .diff: DiffDoArquivo(estado: estado, documento: documento, tirar: tirar)
            case .conflito: ConflitoView(estado: estado, documento: documento, tirar: tirar)
            case .arquivo, .nota: ArquivoView(estado: estado, documento: documento, tirar: tirar)
            case .artefato: ArtefatoAoLado(estado: estado, documento: documento, tirar: tirar)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(tema.cor("bg"))
    }
}

/// O cabeçalho das abas de documento: o caminho e as ações.
struct CabecaDoDocumento<Acoes: View>: View {
    let documento: Documento
    var titulo: String?
    let tirar: (() -> Void)?
    @ViewBuilder var acoes: Acoes
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: documento.simbolo).font(.system(size: 12)).foregroundStyle(tema.cor("mut"))
            HStack(spacing: 6) {
                Text(titulo ?? documento.nome).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(1)
                if titulo == nil { Text((documento.caminho as NSString).deletingLastPathComponent).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.head) }
            }
            .help(documento.caminho)
            Spacer(minLength: 6)
            acoes
            if let tirar { BotaoDeSimbolo(simbolo: "xmark", ajuda: "Tirar da divisão\(teclas("dividir.fechar"))", acao: tirar) }
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: 38).background(tema.cor("bar").opacity(0.6))
        .overlay(alignment: .bottom) { Rectangle().fill(tema.hair).frame(height: 1) }
    }
}

/// Duas ou três opções lado a lado, uma ligada.
struct Segmentado<Opcao: Hashable>: View {
    let opcoes: [(valor: Opcao, rotulo: String)]
    @Binding var escolhida: Opcao
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 2) {
            ForEach(opcoes, id: \.valor) { o in
                let ligada = o.valor == escolhida
                Button { escolhida = o.valor } label: {
                    Text(o.rotulo).font(.metis(12, ligada ? .medium : .regular)).foregroundStyle(tema.cor(ligada ? "tx" : "mut")).lineLimit(1).fixedSize()
                        .padding(.horizontal, 9).frame(height: 22).background(ligada ? tema.cor("bg") : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
            }
        }
        .padding(2).background(tema.realce, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// O artefato que o agente publicou, ao lado do terminal dele.
private struct ArtefatoAoLado: View {
    let estado: EstadoApp
    let documento: Documento
    let tirar: (() -> Void)?
    @State private var vez = 0

    var body: some View {
        let copia = CopiaDeArtefato.achar(estado.artefatos.copias, documento.caminho)
        VStack(spacing: 0) {
            CabecaDoDocumento(documento: documento, titulo: copia?.nome ?? "Artefato", tirar: tirar) {
                BotaoDeSimbolo(simbolo: "arrow.clockwise", ajuda: "Recarregar") { vez += 1 }
                if let url = URL(string: documento.caminho) { BotaoDeSimbolo(simbolo: "arrow.up.right", ajuda: "Abrir no claude.ai") { NSWorkspace.shared.open(url) } }
            }
            if let copia { PaginaDoArtefato(estado: estado, artefato: copia, vez: vez, aoClicar: { estado.terminais.focouTerminal(documento.id) }) }
            else if estado.artefatos.lido { ColunaVazia(simbolo: "doc.questionmark", texto: "A MÊTIS não tem mais a cópia deste artefato. Ele continua no claude.ai.").frame(maxHeight: .infinity) }
            else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task { if !estado.artefatos.lido { await estado.artefatos.ler(estado.nucleo) } }
    }
}
