import AppKit
import MetisNucleo
import SwiftUI
import WebKit

/// Um arquivo da worktree numa aba: texto para ler e editar, com a prévia de Markdown, tabela e HTML; imagem com
/// zoom; o resto pela Visualização Rápida do Mac.
struct ArquivoView: View {
    let estado: EstadoApp
    let documento: Documento
    let tirar: (() -> Void)?
    @Environment(\.tema) private var tema

    var body: some View {
        let tipo = TipoDeArquivo.de(documento.caminho)
        if tipo.temTexto { TextoAberto(estado: estado, documento: documento, tipo: tipo, editor: estado.terminais.editor(documento), tirar: tirar) } else {
            VStack(spacing: 0) {
                CabecaDoDocumento(documento: documento, tirar: tirar) { MenuDoArquivo(estado: estado, documento: documento) }
                if tipo == .imagem, let imagem = NSImage(contentsOfFile: documento.completo) { ImagemComZoom(imagem: imagem) }
                else if FileManager.default.fileExists(atPath: documento.completo) { VisualizacaoRapida(caminho: documento.completo) }
                else { ColunaVazia(simbolo: "questionmark.folder", texto: "Este arquivo não está mais no disco.").frame(maxHeight: .infinity) }
            }
        }
    }
}

private struct MenuDoArquivo: View {
    let estado: EstadoApp
    let documento: Documento
    var comTexto = false
    @AppStorage("editor.sozinho", store: Preferencias.casa) private var sozinho = false

    var body: some View {
        MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais ações do arquivo", tamanho: 26) {
            if comTexto { Toggle("Salvar sozinho", isOn: $sozinho); Divider() }
            if estado.painel.git[documento.raiz]?.files.contains(where: { $0.path == documento.caminho }) == true {
                Button("Ver as mudanças") { estado.terminais.abrir(Documento(.diff, raiz: documento.raiz, caminho: documento.caminho, modo: .head)) }
            }
            Button("Copiar o caminho") { copiar(documento.completo) }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: documento.completo)]) }
        }
    }
}

private struct TextoAberto: View {
    let estado: EstadoApp
    let documento: Documento
    let tipo: TipoDeArquivo
    @Bindable var editor: EditorDeArquivo
    let tirar: (() -> Void)?
    @Environment(\.tema) private var tema
    @State private var diferencas: Diff?

    var body: some View {
        VStack(spacing: 0) {
            CabecaDoDocumento(documento: documento, tirar: tirar) {
                situacao
                if tipo.temPrevia { Segmentado(opcoes: [(false, "Editar"), (true, "Visualizar")], escolhida: $editor.previa) }
                MenuDoArquivo(estado: estado, documento: documento, comTexto: true)
            }
            if editor.outro != nil { conflito }
            else if editor.arquivo != nil, let erro = editor.erro { faixa(erro) { EmptyView() } }
            if let diferencas, editor.outro != nil { SoLeitura(diff: diferencas, lingua: (documento.caminho as NSString).pathExtension) }
            else if editor.arquivo?.binary == true { ColunaVazia(simbolo: "doc.zipper", texto: "Arquivo binário (\(ByteCountFormatter.string(fromByteCount: Int64(editor.arquivo?.size ?? 0), countStyle: .file))).").frame(maxHeight: .infinity) }
            else if editor.arquivo == nil {
                if let erro = editor.erro { ColunaVazia(simbolo: "questionmark.folder", texto: erro).frame(maxHeight: .infinity) } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            else if editor.previa { previa } else { EditorNaTela(moldura: editor.moldura, tema: tema) }
        }
        .task {
            while !Task.isCancelled {
                await editor.ler()
                try? await Task.sleep(for: .seconds(2.5))
            }
        }
        .onChange(of: editor.outro) { if editor.outro == nil { diferencas = nil } else if diferencas != nil { Task { diferencas = await editor.diferencas() } } }
    }

    @ViewBuilder
    private var situacao: some View {
        if let travado = editor.arquivo?.travado { Text(travado).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1) }
        else if editor.salvando { Text("salvando…").font(.metis(12)).foregroundStyle(tema.cor("mut")).fixedSize() }
        else if editor.sujo { Button("Salvar") { Task { await editor.salvar() } }.buttonStyle(BotaoMetis(papel: .primario)).help("⌘S").disabled(editor.outro != nil) }
    }

    private func faixa<A: View>(_ texto: String, @ViewBuilder _ acoes: () -> A) -> some View {
        HStack(spacing: 8) {
            Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(2)
            Spacer(minLength: 6)
            acoes()
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 8).background(tema.cor("warn").opacity(0.15))
    }

    private var conflito: some View {
        faixa("O arquivo mudou no disco enquanto você editava.") {
            Button(diferencas == nil ? "Ver as diferenças" : "Esconder as diferenças") { if diferencas == nil { Task { diferencas = await editor.diferencas() } } else { diferencas = nil } }.buttonStyle(BotaoMetis(papel: .fantasma))
            Button("Ficar com o do disco") { editor.ficarComODisco() }.buttonStyle(BotaoMetis(papel: .fantasma))
            Button("Gravar o meu") { Task { await editor.salvar(porCima: true) } }.buttonStyle(BotaoMetis(papel: .primario)).disabled(editor.salvando)
        }
    }

    @ViewBuilder
    private var previa: some View {
        let _ = editor.vez
        switch tipo {
        case .markdown:
            ScrollView { MarkdownView(texto: editor.texto, chave: "\(documento.id)|\(editor.vez)").padding(.horizontal, 32).padding(.vertical, 24).frame(maxWidth: 820).frame(maxWidth: .infinity) }
                .environment(\.acoesDaConversa, acoes)
        case .tabela: TabelaNaTela(linhas: Tabela.ler(editor.texto, tsv: documento.caminho.lowercased().hasSuffix(".tsv")))
        default: HtmlParado(texto: editor.texto)
        }
    }

    private var acoes: AcoesDaConversa {
        let a = AcoesDaConversa(), t = estado.terminais!
        a.pasta = (documento.completo as NSString).deletingLastPathComponent
        a.abrirLink = { t.abrirLink($0, fora: $1) }
        a.abrirArquivo = { t.abrirArquivo($0) }
        return a
    }
}

/// A moldura mora no editor e muda de painel com a aba: aqui só um lugar para ela.
private struct EditorNaTela: NSViewRepresentable {
    let moldura: MolduraDoEditor
    let tema: Tema

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ lugar: NSView, context: Context) {
        moldura.vestir(tema)
        guard moldura.superview !== lugar else { return }
        moldura.removeFromSuperview()
        moldura.frame = lugar.bounds
        moldura.autoresizingMask = [.width, .height]
        lugar.addSubview(moldura)
    }
}

/// O que está no disco contra o que você editou.
private struct SoLeitura: View {
    let diff: Diff
    let lingua: String
    @Environment(\.tema) private var tema

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) { Text("− no disco").foregroundStyle(tema.cor("err")); Text("+ o seu").foregroundStyle(tema.cor("run")) }.font(.metis(12)).padding(.horizontal, 14).padding(.vertical, 8)
                ForEach(diff.linhas) { l in
                    if l.tipo == .trecho { Text("···").font(.metisMono(12)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 14).padding(.vertical, 5) }
                    else { LinhaDoDiffView(linha: l, lingua: lingua, coluna: 42, escolhida: false, pode: false, escolher: {}, anotar: nil) }
                }
            }
        }
    }
}

private struct TabelaNaTela: View {
    let linhas: [[String]]
    @Environment(\.tema) private var tema

    var body: some View {
        let colunas = linhas.map(\.count).max() ?? 0
        let larguras = (0..<colunas).map { c in CGFloat(min(44, max(6, linhas.prefix(200).map { $0.indices.contains(c) ? $0[c].count : 0 }.max() ?? 6))) * 7.6 + 24 }
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                Section { ForEach(Array(linhas.dropFirst().enumerated()), id: \.offset) { _, l in linha(l, larguras, false) } } header: { if let topo = linhas.first { linha(topo, larguras, true) } }
            }
        }
        .defaultScrollAnchor(.topLeading, for: .alignment)
    }

    private func linha(_ l: [String], _ larguras: [CGFloat], _ topo: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(larguras.indices, id: \.self) { c in
                Text(l.indices.contains(c) ? l[c] : "").font(.metis(12.5, topo ? .semibold : .regular)).foregroundStyle(tema.cor(topo ? "mut" : "tx")).lineLimit(1).help(l.indices.contains(c) ? l[c] : "")
                    .padding(.horizontal, 12).frame(width: larguras[c], height: 30, alignment: .leading)
            }
        }
        .background(topo ? tema.cor("side") : .clear).overlay(alignment: .bottom) { Rectangle().fill(tema.hair).frame(height: 1) }
    }
}

/// O HTML do repositório só desenhado: sem scripts e sem guardar nada.
private struct HtmlParado: NSViewRepresentable {
    let texto: String

    func makeCoordinator() -> Guardado { Guardado() }
    final class Guardado { var texto: String? }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        return WKWebView(frame: .zero, configuration: config)
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.texto != texto else { return }
        context.coordinator.texto = texto
        web.loadHTMLString(texto, baseURL: nil)
    }
}
