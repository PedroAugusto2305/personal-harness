import AppKit
import MetisNucleo
import SwiftUI

/// O diff de um arquivo: marcar, desmarcar e descartar por trecho ou por linha (clique no número; ⇧ escolhe um
/// intervalo) e anotar uma linha para o agente. Contra outro branch é outra aba, só de leitura.
struct DiffDoArquivo: View {
    let estado: EstadoApp
    let documento: Documento
    let tirar: (() -> Void)?
    @Environment(\.tema) private var tema
    @State private var cru: String?
    @State private var diff = Diff()
    @State private var patch = Patch("")
    @State private var erro: String?
    @State private var escolhidas: Set<ChaveDaLinha> = []
    @State private var ancora: Int?
    @State private var anotando: Int?
    @State private var rascunho = ""
    @State private var aplicando = false
    @State private var escolhendoRef = false

    private struct Leitura: Hashable { let modo: ModoDoDiff, vez: Int, nucleo: String? }

    private var modo: ModoDoDiff { documento.modo ?? .head }
    private var marca: Bool { (modo == .worktree || modo == .staged) && !documento.solto }
    private var p: PainelEstado { estado.painel }

    var body: some View {
        VStack(spacing: 0) {
            CabecaDoDocumento(documento: documento, tirar: tirar) { acoes }
            if marca, !escolhidas.isEmpty { barraDaEscolha }
            corpo
        }
        .task(id: Leitura(modo: modo, vez: p.vez, nucleo: estado.nucleo?.runtime.token)) {
            while !Task.isCancelled {
                await ler()
                try? await Task.sleep(for: .seconds(NSApp.isActive ? 4 : 15))  // o agente pode estar mexendo no arquivo
            }
        }
    }

    private func ler() async {
        guard let nucleo = estado.nucleo else { return }
        do {
            let novo = try await nucleo.diff(documento.raiz, documento.caminho, modo: modo, solto: documento.solto, ref: documento.ref ?? "")
            guard !Task.isCancelled else { return }
            erro = nil
            guard novo != cru else { return }
            let (lido, partes) = await Task.detached { (Diff.ler(novo), Patch(novo)) }.value
            guard !Task.isCancelled else { return }
            // A escolha de linhas vale para um diff só; a nota que você escreve continua na mesma linha.
            let linha = anotando.flatMap { i in diff.linhas.indices.contains(i) ? diff.linhas[i] : nil }
            (cru, diff, patch, escolhidas, ancora) = (novo, lido, partes, [], nil)
            if let linha { anotando = lido.linhas.firstIndex { $0.texto == linha.texto && $0.depois == linha.depois && $0.antes == linha.antes } ?? lido.linhas.firstIndex { $0.texto == linha.texto && $0.tipo == linha.tipo } }
        } catch { if !Task.isCancelled { erro = error.localizedDescription } }
    }

    // MARK: - Cabeçalho

    @ViewBuilder
    private var acoes: some View {
        if cru != nil, !diff.binario {
            HStack(spacing: 5) { Text("+\(diff.mais)").foregroundStyle(tema.cor("run")); Text("−\(diff.menos)").foregroundStyle(tema.cor("err")) }.font(.metisMono(11.5)).fixedSize()
        }
        if modo == .ref {
            Button { escolhendoRef = true } label: { Label("contra \(documento.ref ?? "")", systemImage: "chevron.down").labelStyle(Invertido()) }.buttonStyle(BotaoMetis(papel: .fantasma)).modifier(comparar)
        } else {
            if !documento.solto {
                Segmentado(opcoes: [ModoDoDiff.head, .staged, .worktree].map { ($0, $0.rotulo) }, escolhida: Binding(get: { modo }, set: { novo in
                    var outro = documento
                    outro.modo = novo
                    estado.terminais.abrir(outro)
                }))
                BotaoDeSimbolo(simbolo: "arrow.left.arrow.right", ajuda: "Comparar com outro branch, tag ou commit") { escolhendoRef = true }.modifier(comparar)
            }
        }
        BotaoDeSimbolo(simbolo: "doc.text", ajuda: "Abrir o arquivo") { estado.terminais.abrir(Documento(.arquivo, raiz: documento.raiz, caminho: documento.caminho)) }
    }

    private var comparar: some ViewModifier {
        NoPopover(aberto: $escolhendoRef) {
            EscolhaDeRef(estado: estado, raiz: documento.raiz) { ref in
                escolhendoRef = false
                estado.terminais.abrir(Documento(.diff, raiz: documento.raiz, caminho: documento.caminho, modo: .ref, ref: ref))
            }
        }
    }

    private var barraDaEscolha: some View {
        HStack(spacing: 8) {
            Text(Texto.plural(escolhidas.count, "linha escolhida", "linhas escolhidas")).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx"))
            Spacer(minLength: 6)
            if modo == .worktree {
                BotaoConfirmado(rotulo: "Descartar", confirmar: "Confirmar descarte") { aplicar(.descartar) { escolhidas.contains($0) } }
                Button("Marcar") { aplicar(.marcar) { escolhidas.contains($0) } }.buttonStyle(BotaoMetis(papel: .primario))
            } else {
                Button("Desmarcar") { aplicar(.desmarcar) { escolhidas.contains($0) } }.buttonStyle(BotaoMetis(papel: .primario))
            }
            BotaoDeTexto(texto: "limpar", cor: "mut") { escolhidas = [] }
        }
        .disabled(aplicando).padding(.leading, 14).padding(.trailing, 12).frame(height: 38).background(tema.cor("acc").opacity(0.13))
    }

    private enum Acao { case marcar, desmarcar, descartar }

    private func aplicar(_ acao: Acao, _ escolha: (ChaveDaLinha) -> Bool) {
        guard let texto = patch.montar(aoContrario: acao != .marcar, escolha: escolha) else { return }
        aplicando = true
        p.fazer(documento.raiz, fim: { aplicando = false }) { nucleo in
            try await nucleo.aplicar(documento.raiz, patch: texto, noIndice: acao != .descartar, aoContrario: acao != .marcar)
            escolhidas = []
        }
    }

    // MARK: - Linhas

    @ViewBuilder
    private var corpo: some View {
        let imagem = TipoDeArquivo.de(documento.caminho) == .imagem
        if let erro { ColunaVazia(simbolo: "exclamationmark.triangle", texto: erro).frame(maxHeight: .infinity) }
        else if imagem, !documento.solto { imagens }
        else if cru == nil { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        else if diff.binario { ColunaVazia(simbolo: "doc.zipper", texto: "Arquivo binário: abra para ver.").frame(maxHeight: .infinity) }
        else if diff.linhas.isEmpty { ColunaVazia(simbolo: "equal.circle", texto: modo == .staged ? "Nada marcado neste arquivo." : modo == .worktree ? "Tudo o que mudou neste arquivo já está marcado." : "Sem diferenças neste modo.").frame(maxHeight: .infinity) }
        else {
            let notas = Dictionary(grouping: (p.notas[documento.raiz] ?? []).filter { $0.arquivo == documento.caminho }) { "\($0.antes)\($0.linha)" }
            let lingua = (documento.caminho as NSString).pathExtension
            let digitos = String(max(diff.linhas.last?.antes ?? 0, diff.linhas.compactMap(\.depois).last ?? 0)).count
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(diff.linhas) { l in
                        if l.tipo == .trecho { trecho(l) } else {
                            LinhaDoDiffView(linha: l, lingua: lingua, coluna: CGFloat(max(3, digitos)) * 7.4 + 8, escolhida: escolhidas.contains(l.chave), pode: marca && l.mudou, escolher: { alternar(l.id) }) {
                                (anotando, rascunho) = (l.id, "")
                            }
                            ForEach(notas[l.depois.map { "false\($0)" } ?? "true\(l.antes ?? -1)"] ?? []) { nota($0) }
                            if anotando == l.id { escrever(l) }
                        }
                    }
                }
                .padding(.bottom, 30)
            }
        }
    }

    private func trecho(_ l: LinhaDoGit) -> some View {
        HStack(spacing: 12) {
            Text(l.texto.isEmpty ? "···" : l.texto).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
            Spacer(minLength: 8)
            if marca {
                if modo == .staged { BotaoDeTexto(texto: "desmarcar trecho") { aplicar(.desmarcar) { $0.trecho == l.trecho } } } else {
                    DescartarTrecho { aplicar(.descartar) { $0.trecho == l.trecho } }
                    BotaoDeTexto(texto: "marcar trecho") { aplicar(.marcar) { $0.trecho == l.trecho } }
                }
            }
        }
        .disabled(aplicando).padding(.leading, 14).padding(.trailing, 14).frame(height: 30).background(tema.cor("side")).padding(.top, l.id == 0 ? 0 : 8)
    }

    /// Clique no número: escolhe a linha; com ⇧, todas as mudanças entre a última escolhida e esta.
    private func alternar(_ i: Int) {
        let linha = diff.linhas[i]
        if NSEvent.modifierFlags.contains(.shift), let ancora, diff.linhas.indices.contains(ancora) {
            for l in diff.linhas[min(ancora, i)...max(ancora, i)] where l.mudou { escolhidas.insert(l.chave) }
        } else if escolhidas.contains(linha.chave) { escolhidas.remove(linha.chave) } else { escolhidas.insert(linha.chave) }
        ancora = i
    }

    // MARK: - Notas

    private func nota(_ n: NotaDeRevisao) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "text.bubble").font(.system(size: 11.5)).foregroundStyle(tema.cor("acct"))
            Text(n.texto).font(.metis(13)).foregroundStyle(tema.cor("tx")).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            BotaoDeSimbolo(simbolo: "xmark", ajuda: "Apagar a nota", tamanho: 20) { p.notas[documento.raiz]?.removeAll { $0.id == n.id } }
        }
        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 7).background(tema.cor("acc").opacity(0.13), in: RoundedRectangle(cornerRadius: 9)).frame(maxWidth: 640, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 4)
    }

    private func escrever(_ l: LinhaDoGit) -> some View {
        EscreverNota(texto: $rascunho, desistir: { anotando = nil }) {
            let limpo = rascunho.trimmingCharacters(in: .whitespacesAndNewlines)
            if !limpo.isEmpty { p.notas[documento.raiz, default: []].append(NotaDeRevisao(arquivo: documento.caminho, linha: l.depois ?? l.antes ?? 0, antes: l.depois == nil, codigo: l.texto, texto: limpo)) }
            anotando = nil
        }
    }

    // MARK: - Imagens

    private var imagens: some View {
        let antes = estado.nucleo?.versao(documento.raiz, documento.caminho, ref: modo == .ref ? documento.ref ?? "HEAD" : "HEAD")
        let agora = estado.nucleo?.cru(documento.raiz, documento.caminho)?.absoluteString.appending("&v=\(cru?.hashValue ?? 0)")
        return HStack(spacing: 14) {
            ForEach([(modo == .ref ? documento.ref ?? "antes" : "último commit", antes), ("agora", agora.flatMap(URL.init(string:)))], id: \.0) { rotulo, url in
                VStack(spacing: 8) {
                    ImagemDoNucleo(url: url, maximo: 1800).clipShape(RoundedRectangle(cornerRadius: 8)).frame(maxHeight: .infinity)
                    Text(rotulo).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(18)
    }
}

private struct NoPopover<C: View>: ViewModifier {
    @Binding var aberto: Bool
    @ViewBuilder var conteudo: C
    @Environment(\.tema) private var tema

    func body(content: Content) -> some View { content.popover(isPresented: $aberto, arrowEdge: .bottom) { conteudo.environment(\.tema, tema) } }
}

private struct Invertido: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.title.lineLimit(1); configuration.icon.font(.system(size: 9, weight: .bold)) } }
}

private struct DescartarTrecho: View {
    let acao: () -> Void
    @State private var armado = false

    var body: some View {
        BotaoDeTexto(texto: armado ? "confirmar descarte" : "descartar trecho", cor: armado ? "err" : "mut") { if armado { armado = false; acao() } else { armado = true } }
            .modifier(Desarma(armado: $armado)).help("Volta este trecho ao que está marcado (ou ao último commit). Não dá para desfazer.")
    }
}

/// Uma linha do diff: os números de antes e de depois, o sinal e o código com as cores da linguagem.
struct LinhaDoDiffView: View {
    let linha: LinhaDoGit
    let lingua: String
    let coluna: CGFloat
    let escolhida: Bool
    let pode: Bool
    let escolher: () -> Void
    /// nil: não dá para anotar aqui.
    let anotar: (() -> Void)?
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        let cor = linha.tipo == .mais ? "run" : linha.tipo == .menos ? "err" : nil
        HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 0) {
                numero(linha.antes)
                numero(linha.depois)
            }
            .background(escolhida ? tema.cor("acc").opacity(0.45) : .clear).contentShape(Rectangle())
            .onTapGesture { if pode { escolher() } }
            .onHover { if pode { if $0 { NSCursor.pointingHand.push() } else { NSCursor.pop() } } }
            .help(pode ? "Escolher a linha (⇧ escolhe um intervalo)" : "")
            Button { anotar?() } label: { Image(systemName: "plus.bubble").font(.system(size: 11)).foregroundStyle(tema.cor("acct")).frame(width: 22, height: 19).contentShape(Rectangle()) }
                .buttonStyle(.plain).opacity(sobre && anotar != nil && linha.tipo != .aviso ? 1 : 0).help("Anotar esta linha para o agente").accessibilityLabel("Anotar esta linha")
            Text(linha.tipo == .mais ? "+" : linha.tipo == .menos ? "−" : " ").font(.metisMono(12)).foregroundStyle(tema.cor(cor ?? "fnt")).frame(width: 14)
            Group {
                if linha.tipo == .aviso { Text(linha.texto).font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
                else { Text(CodigoPintado.linha(linha.texto, lingua: lingua, tema: tema)).textSelection(.enabled) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 12)
        }
        .padding(.vertical, 1.5).background(cor.map { tema.cor($0).opacity(escolhida ? 0.2 : 0.11) } ?? .clear).onHover { sobre = $0 }
    }

    private func numero(_ n: Int?) -> some View {
        Text(n.map(String.init) ?? "").font(.metisMono(11)).foregroundStyle(tema.cor(escolhida ? "tx" : "fnt")).frame(width: coluna, alignment: .trailing).frame(minHeight: 16)
    }
}

/// A nota nascendo embaixo da linha: ⌘⏎ guarda, Esc desiste.
private struct EscreverNota: View {
    @Binding var texto: String
    let desistir: () -> Void
    let guardar: () -> Void
    @Environment(\.tema) private var tema
    @FocusState private var foco: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("O que o agente deve mudar aqui?", text: $texto, axis: .vertical).textFieldStyle(.plain).font(.metis(13)).lineLimit(2...8).focused($foco).campo(tema)
                .onKeyPress(keys: [.return], phases: .down) { t in
                    guard t.modifiers.contains(.command) else { return .ignored }
                    guardar()
                    return .handled
                }
                .onExitCommand(perform: desistir)
            HStack(spacing: 8) {
                Button("Guardar nota", action: guardar).buttonStyle(BotaoMetis(papel: .primario)).disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).help("⌘⏎")
                Button("Cancelar", action: desistir).buttonStyle(BotaoMetis(papel: .fantasma))
            }
        }
        .padding(12).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 11)).frame(maxWidth: 640, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 6)
        .onAppear { foco = true }
    }
}
