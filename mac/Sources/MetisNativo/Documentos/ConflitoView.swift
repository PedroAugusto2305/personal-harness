import MetisNucleo
import SwiftUI

/// Um arquivo em conflito, bloco a bloco: o lado deste branch e o que está entrando. Escolha um, os dois ou a
/// base; sem marcador sobrando, o arquivo fica marcado como resolvido.
struct ConflitoView: View {
    let estado: EstadoApp
    let documento: Documento
    let tirar: (() -> Void)?
    @Environment(\.tema) private var tema
    @State private var blocos: [BlocoDeConflito]?
    @State private var escolhas: [Int: BlocoDeConflito.Escolha] = [:]
    @State private var aplicando = false
    @State private var resolvido = false
    @State private var erro: String?

    var body: some View {
        VStack(spacing: 0) {
            CabecaDoDocumento(documento: documento, tirar: tirar) {
                if let n = blocos?.count, n > 0 {
                    Text(Texto.plural(n, "conflito", "conflitos")).font(.metis(12)).foregroundStyle(tema.cor("mut")).fixedSize()
                    Button("Resolver com o agente") {
                        estado.terminais.pedirAoAgente("Resolva os conflitos de \(documento.caminho) nesta worktree mantendo a intenção dos dois lados, rode os testes que houver e marque o arquivo (git add). Se a escolha não for óbvia, me pergunte.", em: documento.raiz)
                    }
                    .buttonStyle(BotaoMetis(papel: .normal))
                }
                BotaoDeSimbolo(simbolo: "doc.text", ajuda: "Abrir o arquivo") { estado.terminais.abrir(Documento(.arquivo, raiz: documento.raiz, caminho: documento.caminho)) }
            }
            if let erro { ColunaVazia(simbolo: "exclamationmark.triangle", texto: erro).frame(maxHeight: .infinity) }
            else if let blocos {
                if blocos.isEmpty {
                    ColunaVazia(simbolo: resolvido ? "checkmark.circle" : "equal.circle", texto: resolvido ? "Resolvido e marcado para o commit." : "Nenhum marcador de conflito neste arquivo.").frame(maxHeight: .infinity)
                } else {
                    ScrollView { LazyVStack(spacing: 18) { ForEach(blocos) { bloco($0) } }.padding(16) }
                    pe(blocos)
                }
            } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: estado.painel.vez) { await ler() }
    }

    private func ler() async {
        guard let nucleo = estado.nucleo else { return }
        do {
            let lidos = try await nucleo.conflito(documento.raiz, documento.caminho)
            if lidos != blocos { (blocos, escolhas) = (lidos, [:]) }
            erro = nil
        } catch { if !Task.isCancelled { erro = error.localizedDescription } }
    }

    private func bloco(_ b: BlocoDeConflito) -> some View {
        let escolha = escolhas[b.indice]
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("Conflito \(b.indice + 1)").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer(minLength: 6)
                Text("Ficar com").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                Segmentado<BlocoDeConflito.Escolha?>(opcoes: b.escolhas.map { ($0, $0.rotulo) }, escolhida: Binding(get: { escolha }, set: { escolhas[b.indice] = $0 }))
            }
            HStack(alignment: .top, spacing: 10) {
                lado("nosso · \(b.rotulo_nosso.nadaSeVazio ?? "este branch")", b.nosso, escolha == .nosso || escolha == .ambos, escolha != nil)
                lado("deles · \(b.rotulo_deles.nadaSeVazio ?? "o que entra")", b.deles, escolha == .deles || escolha == .ambos, escolha != nil)
            }
            if let base = b.base, escolha == .base { lado("base · antes dos dois", base, true, true) }
        }
    }

    private func lado(_ rotulo: String, _ texto: String, _ fica: Bool, _ decidido: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(rotulo).font(.metisMono(11.5)).foregroundStyle(tema.cor(fica ? "run" : "mut")).lineLimit(1)
            Text(texto.isEmpty ? AttributedString("(vazio)") : CodigoPintado.linha(texto.hasSuffix("\n") ? String(texto.dropLast()) : texto, lingua: (documento.caminho as NSString).pathExtension, tema: tema))
                .foregroundStyle(tema.cor("fnt")).lineSpacing(2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(fica ? tema.cor("run").opacity(0.12) : tema.cor("side"), in: RoundedRectangle(cornerRadius: 10)).opacity(decidido && !fica ? 0.5 : 1)
    }

    private func pe(_ blocos: [BlocoDeConflito]) -> some View {
        let feitas = blocos.filter { escolhas[$0.indice] != nil }.count
        return HStack {
            Text("\(feitas) de \(blocos.count) escolhidos" + (feitas < blocos.count ? ": os outros ficam com o nosso" : "")).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            Spacer()
            Button(aplicando ? "Aplicando…" : "Aplicar e marcar") {
                aplicando = true
                estado.painel.fazer(documento.raiz, fim: { aplicando = false }) { nucleo in resolvido = try await nucleo.resolver(documento.raiz, documento.caminho, blocos.map { escolhas[$0.indice] ?? .nosso }) }
            }
            .buttonStyle(BotaoMetis(papel: .primario)).disabled(aplicando || feitas == 0)
        }
        .padding(.horizontal, 16).frame(height: 48).background(tema.cor("bar").opacity(0.6)).overlay(alignment: .top) { Rectangle().fill(tema.hair).frame(height: 1) }
    }
}
