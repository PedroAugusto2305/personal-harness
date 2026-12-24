import MetisNucleo
import SwiftUI
import WebKit

/// As cópias dos artefatos que o núcleo guarda, para a tela e para os links da conversa.
@MainActor @Observable
final class ArtefatosEstado {
    private(set) var copias: [CopiaDeArtefato] = []
    private(set) var lido = false
    private(set) var problema: String?
    var procurando = false
    /// O artefato aberto na tela.
    var escolhido: String?

    func ler(_ nucleo: Nucleo?, procurar: Bool = false) async {
        guard let nucleo else { return }
        if procurar { procurando = true }
        defer { if procurar { procurando = false } }
        do {
            let lidas = try await nucleo.artefatos(procurar: procurar)
            if lidas != copias { copias = lidas }
            problema = nil
            lido = true
        } catch { if !Task.isCancelled { problema = error.localizedDescription; lido = true } }
    }
}

/// A tela Artefatos (etapa 7c, `ArtifactsView.tsx`): tudo que os agentes publicaram, com o escolhido rodando
/// ao lado, isolado do app.
struct ArtefatosTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var vez = 0

    var body: some View {
        let a = estado.artefatos, achados = CopiaDeArtefato.filtrar(a.copias, busca: busca)
        let atual = a.copias.first { $0.id == a.escolhido } ?? achados.first
        HStack(spacing: 0) {
            lista(achados, atual).frame(width: 286).background(tema.cor("bar").opacity(0.45))
            Rectangle().fill(tema.hair).frame(width: 1)
            if let atual { aberto(atual).id(atual.id) } else { vazio }
        }
        .task(id: Chave(estado, .artefatos)) { await a.ler(estado.nucleo) }
        .onAppear { if let b = estado.pedido.buscar { busca = b } }
    }

    private func lista(_ achados: [CopiaDeArtefato], _ atual: CopiaDeArtefato?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Artefatos").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                Spacer()
                if estado.artefatos.procurando { ProgressView().controlSize(.small).frame(width: 28) }
                else { BotaoDeSimbolo(simbolo: "arrow.clockwise", ajuda: "Procurar artefatos novos nas conversas", tamanho: 28) { Task { await estado.artefatos.ler(estado.nucleo, procurar: true) } } }
            }
            .padding(.leading, 18).padding(.trailing, 10).padding(.top, 40).padding(.bottom, 10)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(tema.cor("fnt"))
                TextField("Buscar por título ou projeto", text: $busca).textFieldStyle(.plain).font(.metis(13)).onExitCommand { busca = "" }
            }
            .padding(.horizontal, 10).frame(height: 30).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(achados) { linha($0, $0.id == atual?.id) }
                    if let problema = estado.artefatos.problema { Text("Não deu para ler os artefatos: \(problema)").font(.metis(12.5)).foregroundStyle(tema.cor("err")).padding(10) }
                    else if achados.isEmpty, !busca.isEmpty { Text("Nenhum artefato com esse nome.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(10) }
                }
                .padding(.horizontal, 8).padding(.bottom, 16)
            }
        }
    }

    private func linha(_ a: CopiaDeArtefato, _ aqui: Bool) -> some View {
        Button { estado.artefatos.escolhido = a.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(a.nome).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 0) {
                    Text([a.lugar, a.quando()].filter { !$0.isEmpty }.joined(separator: " · "))
                    if a.incompleto { Text(" · incompleto").foregroundStyle(tema.cor("warn")) }
                }
                .font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(aqui ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(aqui ? .isSelected : [])
    }

    private func aberto(_ a: CopiaDeArtefato) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(a.nome).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                Text([a.lugar, a.quando()].filter { !$0.isEmpty }.joined(separator: " · ")).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                Spacer(minLength: 8)
                BotaoDeSimbolo(simbolo: "arrow.clockwise", ajuda: "Recarregar", tamanho: 28) { vez += 1 }
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais ações do artefato", tamanho: 28) {
                    if !a.url.isEmpty { Button("Copiar o link") { copiar(a.url); estado.avisarAqui("Link do artefato copiado.") } }
                    Button("Tirar a cópia da MÊTIS") {
                        estado.pedir { nucleo in
                            try await nucleo.esquecerArtefato(a.id)
                            estado.artefatos.escolhido = nil
                            await estado.artefatos.ler(nucleo)
                            estado.avisarAqui("Cópia tirada da MÊTIS. O artefato continua no claude.ai.")
                        }
                    }
                }
                if let url = URL(string: a.url), !a.url.isEmpty { Button("Abrir no claude.ai") { NSWorkspace.shared.open(url) }.buttonStyle(BotaoMetis(papel: .normal)) }
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.top, 30).frame(height: 78)
            PaginaDoArtefato(estado: estado, artefato: a, vez: vez)
        }
    }

    private var vazio: some View {
        VStack(spacing: 10) {
            if estado.artefatos.lido {
                Image(systemName: "doc.richtext").font(.system(size: 26)).foregroundStyle(tema.cor("fnt"))
                Text("Os artefatos dos agentes aparecem aqui").font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx"))
                Text("Quando um agente publica um artefato do Claude (uma página, um painel, um protótipo), a MÊTIS guarda uma cópia e mostra aqui dentro, isolada do resto do app.")
                    .font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(4).multilineTextAlignment(.center).frame(maxWidth: 420)
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A página do artefato com o aviso em cima, ou o motivo de não haver página.
struct PaginaDoArtefato: View {
    let estado: EstadoApp
    let artefato: CopiaDeArtefato
    let vez: Int
    /// Clique dentro da página (o WebKit fica com ele, e o painel em volta não o vê).
    var aoClicar: () -> Void = {}
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 0) {
            if let aviso = artefato.aviso {
                Label(aviso, systemImage: "exclamationmark.triangle").font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(2).padding(.horizontal, 18).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("warn").opacity(0.14))
            }
            if artefato.pronto, let url = estado.nucleo?.pagina(do: artefato) {
                WebIsolada(url: url, chave: artefato.chave, vez: "\(artefato.edicao)|\(vez)", aoClicar: aoClicar) { estado.abrirLink($0) }
            } else {
                ColunaVazia(simbolo: "doc.questionmark", texto: "A página deste artefato não chegou à MÊTIS: o agente publicou os arquivos do disco e eles já não estavam lá quando a MÊTIS leu. Ele continua no claude.ai.")
                    .frame(maxWidth: 420, maxHeight: .infinity).frame(maxWidth: .infinity)
            }
        }
    }
}

/// Um WebKit só para a página de um artefato: sem cookies guardados, sem o script da MÊTIS e sem sair da
/// própria pasta. O núcleo a serve sem token e com `Content-Security-Policy: sandbox`, numa origem opaca: ela
/// não lê o núcleo nem o app. Link para fora abre no navegador da MÊTIS.
struct WebIsolada: NSViewRepresentable {
    let url: URL
    let chave: String
    let vez: String
    var aoClicar: () -> Void = {}
    let abrirFora: (URL) -> Void

    func makeCoordinator() -> Guarda { Guarda() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = PaginaQueAvisa(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsMagnification = true
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        (web as? PaginaQueAvisa)?.aoClicar = aoClicar
        let guarda = context.coordinator
        guarda.abrirFora = abrirFora
        guard guarda.vez != vez else { return }
        guarda.vez = vez
        guarda.pasta = url.absoluteString.components(separatedBy: "/\(chave)/")[0] + "/\(chave)/"
        web.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    @MainActor
    final class Guarda: NSObject, WKNavigationDelegate, WKUIDelegate {
        var vez = ""
        var pasta = ""
        var abrirFora: (URL) -> Void = { _ in }

        func webView(_ web: WKWebView, decidePolicyFor acao: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = acao.request.url else { return .cancel }
            // Dentro de um quadro da página (about:srcdoc, blob:, um vídeo embutido) quem manda é o CSP dela.
            if acao.targetFrame?.isMainFrame == false || url.absoluteString.hasPrefix(pasta) { return .allow }
            if acao.navigationType == .linkActivated, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { abrirFora(url) }
            return .cancel
        }

        /// `target=_blank` e `window.open`: só um clique abre.
        func webView(_ web: WKWebView, createWebViewWith config: WKWebViewConfiguration, for acao: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = acao.request.url, acao.navigationType == .linkActivated, ["http", "https"].contains(url.scheme?.lowercased() ?? "") { abrirFora(url) }
            return nil
        }
    }
}

private final class PaginaQueAvisa: WKWebView {
    var aoClicar: () -> Void = {}

    override func mouseDown(with evento: NSEvent) {
        aoClicar()
        super.mouseDown(with: evento)
    }
}
