import AppKit
import MetisNucleo
import SwiftUI
import WebKit

/// Os fluxogramas do agente. O Mermaid só existe em JavaScript, então um WebKit escondido, um só para
/// o app inteiro, desenha cada diagrama uma vez e devolve um PDF: a conversa mostra um desenho vetorial
/// nativo, nítido em qualquer zoom, e o WebKit é desligado depois de um minuto sem uso.
@MainActor
final class DesenhistaDeDiagramas: NSObject, WKNavigationDelegate {
    static let compartilhado = DesenhistaDeDiagramas()

    enum Falha: LocalizedError {
        case semBiblioteca, naoAbriu, sintaxe(String)
        var errorDescription: String? {
            switch self {
            case .semBiblioteca: "a biblioteca do Mermaid não veio no app"
            case .naoAbriu: "o desenhista não abriu"
            case .sintaxe(let m): m
            }
        }
    }

    private let prontos = NSCache<NSString, NSImage>()
    private var web: WKWebView?
    private var janela: NSWindow?
    private var aberta: CheckedContinuation<Void, any Error>?
    private var fila: Task<Void, Never>?
    private var descanso: Task<Void, Never>?
    private var contador = 0

    private func chave(_ fonte: String, _ tema: Tema) -> NSString { "\(tema.id)|\(tema["bg"])|\(fonte)" as NSString }

    func pronto(_ fonte: String, tema: Tema) -> NSImage? { prontos.object(forKey: chave(fonte, tema)) }

    func desenhar(_ fonte: String, tema: Tema) async throws -> NSImage {
        if let p = pronto(fonte, tema: tema) { return p }
        // Um por vez: o desenhista é um só.
        let anterior = fila
        let tarefa = Task { () throws -> NSImage in
            await anterior?.value
            if let p = pronto(fonte, tema: tema) { return p }
            return try await umSo(fonte, tema: tema)
        }
        fila = Task { _ = try? await tarefa.value }
        return try await tarefa.value
    }

    private func umSo(_ fonte: String, tema: Tema) async throws -> NSImage {
        descanso?.cancel()
        defer { descansarDepois() }
        let web = try await abrir()
        contador += 1
        let resposta = try await web.callAsyncJavaScript(Self.script, arguments: [
            "fonte": fonte, "id": "d\(contador)", "escuro": !tema.claro,
            "cores": ["fundo": tema["bg"], "caixa": tema["elev"], "borda": tema["acc"], "texto": tema["tx"], "linha": tema["mut"], "nota": tema["side"]],
        ], contentWorld: .page)
        guard let r = resposta as? [String: Any] else { throw Falha.naoAbriu }
        if let erro = r["erro"] as? String { throw Falha.sintaxe(erro) }
        let largura = (r["largura"] as? NSNumber)?.doubleValue ?? 0, altura = (r["altura"] as? NSNumber)?.doubleValue ?? 0
        guard largura > 1, altura > 1 else { throw Falha.sintaxe("o diagrama saiu vazio") }
        web.setFrameSize(NSSize(width: min(6000, largura), height: min(6000, altura)))
        let config = WKPDFConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: largura, height: altura)
        config.allowTransparentBackground = true
        let pdf = try await web.pdf(configuration: config)
        guard let imagem = NSImage(data: pdf) else { throw Falha.naoAbriu }
        imagem.size = NSSize(width: largura, height: altura)
        prontos.setObject(imagem, forKey: chave(fonte, tema))
        return imagem
    }

    private func abrir() async throws -> WKWebView {
        if let web { return web }
        guard let js = Self.biblioteca, let codigo = try? String(contentsOf: js, encoding: .utf8) else { throw Falha.semBiblioteca }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(source: codigo, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let nova = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), configuration: config)
        nova.navigationDelegate = self
        nova.setValue(false, forKey: "drawsBackground")
        // Sem janela o WebKit não faz layout: uma, invisível, fora da tela.
        let fundo = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1200, height: 900), styleMask: .borderless, backing: .buffered, defer: true)
        fundo.isReleasedWhenClosed = false
        fundo.contentView?.addSubview(nova)
        janela = fundo
        web = nova
        // Só o que veio aqui: a página não busca nada na rede.
        let pagina = """
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:; img-src data:">
        <style>html,body{margin:0;background:transparent}#d{display:inline-block}svg{display:block}</style><div id="d"></div>
        """
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            aberta = c
            nova.loadHTMLString(pagina, baseURL: nil)
        }
        return nova
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        aberta?.resume()
        aberta = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        aberta?.resume(throwing: error)
        aberta = nil
        fechar()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        aberta?.resume(throwing: Falha.naoAbriu)
        aberta = nil
        fechar()
    }

    private func descansarDepois() {
        descanso?.cancel()
        descanso = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { self?.fechar() }
        }
    }

    private func fechar() {
        web?.removeFromSuperview()
        web = nil
        janela?.close()
        janela = nil
    }

    private static var biblioteca: URL? {
        [Bundle.main.resourceURL?.appendingPathComponent("mermaid.min.js"),
         URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Recursos/mermaid.min.js").standardizedFileURL]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static let script = """
    const m = window.mermaid;
    if (!m) return { erro: "a biblioteca do Mermaid não carregou" };
    m.initialize({
      startOnLoad: false, securityLevel: "strict", theme: "base", darkMode: escuro, htmlLabels: false,
      flowchart: { htmlLabels: false, useMaxWidth: false }, sequence: { useMaxWidth: false }, gantt: { useMaxWidth: false },
      fontFamily: "-apple-system, sans-serif",
      themeVariables: {
        darkMode: escuro, background: cores.fundo, primaryColor: cores.caixa, primaryBorderColor: cores.borda, primaryTextColor: cores.texto,
        secondaryColor: cores.nota, tertiaryColor: cores.nota, lineColor: cores.linha, textColor: cores.texto, mainBkg: cores.caixa,
        nodeBorder: cores.borda, clusterBkg: cores.nota, clusterBorder: cores.linha, edgeLabelBackground: cores.fundo,
        noteBkgColor: cores.nota, noteTextColor: cores.texto, noteBorderColor: cores.linha, actorBkg: cores.caixa, actorTextColor: cores.texto,
        actorBorder: cores.borda, signalColor: cores.linha, signalTextColor: cores.texto, labelTextColor: cores.texto,
      },
    });
    const alvo = document.getElementById("d");
    try {
      const { svg } = await m.render(id, fonte);
      alvo.innerHTML = svg;
      const el = alvo.querySelector("svg");
      const vb = el.viewBox && el.viewBox.baseVal;
      const largura = Math.ceil((vb && vb.width) || el.getBoundingClientRect().width);
      const altura = Math.ceil((vb && vb.height) || el.getBoundingClientRect().height);
      el.style.maxWidth = "none";
      el.setAttribute("width", largura);
      el.setAttribute("height", altura);
      return { largura, altura };
    } catch (e) {
      document.querySelectorAll("#d" + id + ", #" + id).forEach((x) => x.remove());
      alvo.innerHTML = "";
      return { erro: String((e && e.message) || e).split("\\n").slice(0, 4).join("\\n") };
    }
    """
}

struct DiagramaView: View {
    let fonte: String
    @Environment(\.tema) private var tema
    @Environment(\.acoesDaConversa) private var acoes
    @State private var imagem: NSImage?
    @State private var erro: String?
    @State private var verFonte = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if verFonte || erro != nil {
                BlocoDeCodigo(lingua: "mermaid", texto: fonte)
                if let erro {
                    // Enquanto o agente escreve, o diagrama está pela metade: o erro é discreto.
                    Text("Não deu para desenhar: \(erro)").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).padding(.top, 5)
                }
            } else if let imagem = imagem ?? DesenhistaDeDiagramas.compartilhado.pronto(fonte, tema: tema) {
                Button { acoes?.ver(.imagem(imagem, titulo: "Diagrama")) } label: {
                    Image(nsImage: imagem).resizable().interpolation(.high).scaledToFit()
                        .frame(maxWidth: min(imagem.size.width, 760), maxHeight: min(imagem.size.height, 520))
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Abrir com zoom")
                .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tema.hair, lineWidth: 1))
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Desenhando o diagrama…").font(.metis(12)).foregroundStyle(tema.cor("mut"))
                }
                .frame(maxWidth: .infinity).frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tema.hair, lineWidth: 1))
            }
        }
        .contextMenu {
            if let imagem { Button("Copiar a imagem") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([imagem]) } }
            Button("Copiar o código do diagrama") { copiar(fonte) }
            Button(verFonte ? "Mostrar o desenho" : "Mostrar o código") { verFonte.toggle() }
        }
        .task(id: "\(tema.id)|\(tema["bg"])|\(fonte)") {
            // Uma pausa curta: com o agente escrevendo, o texto muda a cada leitura.
            if DesenhistaDeDiagramas.compartilhado.pronto(fonte, tema: tema) == nil { try? await Task.sleep(for: .milliseconds(250)) }
            if Task.isCancelled { return }
            do {
                imagem = try await DesenhistaDeDiagramas.compartilhado.desenhar(fonte, tema: tema)
                erro = nil
            } catch is CancellationError {} catch { erro = error.localizedDescription }
        }
    }
}
