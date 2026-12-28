import MetisNucleo
import SwiftUI

/// O NotebookLM dentro do Estudo: o site de verdade no navegador da MÊTIS e, ao lado dele, o caderno que o agente
/// de estudo usa como base (resumo, perguntas que o NotebookLM sugere e as fontes).
struct CadernosView: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    @Environment(\.tema) private var tema
    @State private var cadernos: [Caderno]?
    @State private var detalhe: DetalheDoCaderno?
    @State private var aoLado = Preferencias.casa.object(forKey: "estudo.fontes") as? Bool ?? true
    @State private var erro: String?
    @State private var vez = 0

    static let endereco = "https://notebook.google.com"

    var body: some View {
        let n = estudo.notebook, escolhido = n?.caderno?.id.nadaSeVazio
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let n {
                    if n.logado {
                        Menu {
                            Button("Sem caderno: ele explica por conta própria") { escolher(nil) }
                            Divider()
                            ForEach(cadernos ?? []) { c in Button { escolher(c) } label: { if c.id == escolhido { Label(c.titulo, systemImage: "checkmark") } else { Text(c.titulo) } } }
                        } label: { Text.comSeta(escolhido == nil ? "Escolha o caderno do estudo" : n.caderno?.titulo.nadaSeVazio ?? "Caderno escolhido").font(.metis(13, .medium)) }
                            .menuStyle(.button).buttonStyle(.plain).foregroundStyle(tema.cor("tx")).lineLimit(1).disabled(cadernos == nil).help("O caderno que o agente de estudo usa como base das respostas")
                        if cadernos == nil, erro == nil { ProgressView().controlSize(.mini) }
                    } else {
                        Text(n.recado ?? "").font(.metis(12.5)).foregroundStyle(tema.cor(n.podeEntrar && n.entrando?.ok != false || n.entrando?.rodando == true ? "mut" : "warn")).lineLimit(2).help(n.erro ?? "")
                        if n.podeEntrar { Button("Entrar e ligar à conversa") { estado.pedir { try await $0.entrarNoNotebook(); await estudo.lerNotebook() } }.buttonStyle(BotaoMetis(papel: .primario)) }
                    }
                } else { ProgressView().controlSize(.mini); Text("Conferindo o NotebookLM…").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
                Spacer(minLength: 0)
                if let aba = estudo.pagina {
                    BotaoDeSimbolo(simbolo: "arrow.left", ajuda: "Voltar", tamanho: 26) { aba.voltar() }.disabled(!aba.podeVoltar)
                    BotaoDeSimbolo(simbolo: "arrow.clockwise", ajuda: "Recarregar a página", tamanho: 26) { aba.recarregar() }
                }
                BotaoDeSimbolo(simbolo: "checkmark.arrow.trianglehead.counterclockwise", ajuda: "Conferir o login e os cadernos de novo", tamanho: 26) { Task { await estudo.lerNotebook(conferir: true); vez += 1 } }
                BotaoDeSimbolo(simbolo: "sidebar.right", ajuda: "Resumo e fontes do caderno", ligado: aoLado, tamanho: 26) { aoLado.toggle(); Preferencias.casa.set(aoLado, forKey: "estudo.fontes") }
            }
            .padding(.horizontal, 16).frame(height: 46)
            if let erro { Text(erro).font(.metis(12.5)).foregroundStyle(tema.cor("err")).padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading) }
            Rectangle().fill(tema.hair).frame(height: 1)
            HStack(spacing: 0) {
                if let aba = estudo.pagina { PaginaWeb(navegador: estado.navegador, aba: aba) } else { Color.clear }
                if aoLado, n?.logado == true {
                    Rectangle().fill(tema.hair).frame(width: 1)
                    lateral(escolhido).frame(width: 250)
                }
            }
        }
        .onAppear {
            guard estudo.pagina == nil else { return }
            estudo.pagina = AbaWeb(id: "estudo-web", raiz: "", url: n?.caderno?.url.nadaSeVazio ?? Self.endereco, perfil: estado.navegador.perfil(estado.navegador.perfilPadrao), anonima: false, navegador: estado.navegador)
            vez += 1
        }
        .task(id: "\(n?.logado == true)|\(vez)") {
            guard n?.logado == true, let nucleo = estado.nucleo else { return }
            do { cadernos = try await nucleo.cadernos(conferir: vez > 1); erro = nil } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
        .task(id: "\(escolhido ?? "")|\(n?.logado == true)|\(aoLado)") {
            detalhe = nil
            guard let escolhido, n?.logado == true, aoLado, let nucleo = estado.nucleo else { return }
            do { detalhe = try await nucleo.caderno(escolhido) } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
    }

    private func escolher(_ c: Caderno?) {
        estado.pedir { nucleo in
            let novo = try await nucleo.escolherCaderno(c?.id ?? "", titulo: c?.titulo ?? "")
            estudo.notebook?.caderno = novo
            // O site vai junto para o caderno escolhido.
            estudo.pagina?.carregar(novo.url)
        }
    }

    @ViewBuilder
    private func lateral(_ escolhido: String?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if escolhido == nil {
                    Text("Escolha um caderno: o agente de estudo passa a explicar com base nas fontes dele e diz de onde veio cada ponto.").font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
                } else if let d = detalhe {
                    if !d.topicos.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Pergunte a \(estudo.quemFala?.name ?? "o agente")").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                            ForEach(d.topicos, id: \.self) { t in
                                Button { estudo.perguntar(t) } label: { Text(t).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(10).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle()) }
                                    .buttonStyle(.plain).help("Põe a pergunta na barra do agente de estudo")
                            }
                        }
                    }
                    if !d.resumo.isEmpty {
                        VStack(alignment: .leading, spacing: 7) { Text("Resumo").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")); Text(d.resumo).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).textSelection(.enabled) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Texto.plural(d.fontes.count, "fonte", "fontes")).font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                        ForEach(d.fontes) { f in
                            VStack(alignment: .leading, spacing: 1) {
                                if let url = f.url.flatMap(URL.init(string:)) { BotaoDeTexto(texto: f.titulo) { estado.abrirLink(url) } } else { Text(f.titulo).font(.metis(12.5)).foregroundStyle(tema.cor("tx")) }
                                Text(f.rotulo).font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                            }
                        }
                    }
                } else if erro == nil { ProgressView().controlSize(.small) }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
