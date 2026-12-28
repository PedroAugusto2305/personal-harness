import MetisNucleo
import SwiftUI

/// Um cartão do quadro, no tamanho dele (quem aproxima é o quadro).
struct CartaoView: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    let cartao: CartaoDoQuadro
    let escolhido: Bool
    /// Vai receber a nota ou a ligação que está sendo arrastada.
    let alvo: Bool
    @Environment(\.tema) private var tema

    var body: some View {
        let cor = cartao.cor.map { CoresDoQuadro.cor($0, tema) }, forma = RoundedRectangle(cornerRadius: 13, style: .continuous)
        if cartao.tipo == .grupo { grupo(cor ?? tema.cor("mut")) } else {
            Group {
                switch cartao.tipo {
                case .nota: NotaNoQuadro(estado: estado, q: q, cartao: cartao)
                case .sessao: ConversaNoQuadro(estado: estado, q: q, cartao: cartao)
                case .tarefa: TarefaNoQuadro(estado: estado, cartao: cartao)
                case .link: LinkNoQuadro(estado: estado, url: cartao.url)
                case .anexo: AnexoNoQuadro(estado: estado, arquivo: cartao.arquivo)
                case .solta: SoltaNoQuadro(estado: estado, q: q, cartao: cartao)
                case .grupo: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { ZStack { tema.cor("side"); if let cor { cor.opacity(0.14) } } }
            .clipShape(forma)
            .overlay { forma.stroke(alvo ? tema.cor("acc") : cor?.opacity(0.55) ?? tema.cor("line"), lineWidth: alvo ? 3 : 1) }
            .shadow(color: .black.opacity(tema.claro ? 0.06 : 0.18), radius: 6, y: 2)
            .contentShape(forma)
            .simultaneousGesture(TapGesture(count: 2).onEnded { abrir() })
            .simultaneousGesture(TapGesture().onEnded { if q.editando != cartao.id { (q.escolhido, q.editando) = (cartao.id, nil) } })
            .contextMenu {
                Button("Abrir", action: abrir)
                if let s = cartao.sessao, estado.sessoes[s.id] == nil { Button("Abrir de novo") { q.reabrir(cartao.id) } }
                Divider()
                Button("Tirar do quadro") { q.escolhido = cartao.id; q.tirarEscolhido() }
            }
        }
    }

    private func abrir() {
        switch cartao.tipo {
        case .nota: estado.brain.abrir(caminho: cartao.arquivo)
        case .sessao: if let s = cartao.sessao, estado.sessoes[s.id] != nil { estado.tela = .terminal(s.id) }
        case .tarefa: if let t = cartao.tarefa { estado.kanban.abrir(projeto: t.projeto) }
        case .link: if let u = URL(string: cartao.url) { estado.abrirLink(u) }
        case .solta, .grupo: q.editando = cartao.id
        case .anexo: if let v = estado.brain.situacao?.vault { NSWorkspace.shared.open(URL(fileURLWithPath: v).appendingPathComponent(cartao.arquivo)) }
        }
    }

    private func grupo(_ cor: Color) -> some View {
        let forma = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return forma.fill(cor.opacity(0.07)).overlay { forma.stroke(alvo ? tema.cor("acc") : cor.opacity(0.4), lineWidth: alvo ? 3 : 1.5) }
            .overlay(alignment: .topLeading) {
                Group {
                    if q.editando == cartao.id { CampoNoQuadro(texto: Binding(get: { cartao.nome }, set: { n in q.mudar(continua: true) { $0.mudar(cartao.id) { $0.nome = n } } }), dica: "Nome do grupo", acabou: { q.editando = nil }).frame(width: 260) } else { Text(cartao.nome.nadaSeVazio ?? "Grupo").lineLimit(1) }
                }
                .font(.metis(15, .semibold)).foregroundStyle(cor).padding(.horizontal, 14).padding(.vertical, 10)
            }
            .contentShape(forma)
            .simultaneousGesture(TapGesture(count: 2).onEnded { q.marcar(); q.editando = cartao.id })
            .simultaneousGesture(TapGesture().onEnded { if q.editando != cartao.id { (q.escolhido, q.editando) = (cartao.id, nil) } })
    }
}

/// Um campo de uma linha que já abre focado.
private struct CampoNoQuadro: View {
    @Binding var texto: String
    let dica: String
    let acabou: () -> Void
    @FocusState private var focado: Bool

    var body: some View {
        TextField(dica, text: $texto).textFieldStyle(.plain).focused($focado).onSubmit(acabou).onExitCommand(perform: acabou).onAppear { focado = true }
    }
}

private struct NotaNoQuadro: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    let cartao: CartaoDoQuadro
    @Environment(\.tema) private var tema

    var body: some View {
        let lida = q.info?.notas[cartao.arquivo], n = lida.flatMap { $0 }
        VStack(alignment: .leading, spacing: 7) {
            if let n {
                let cat = GrafoInteiro.categorias.first { $0.id == GrafoInteiro.categoria(n.tipo) }!, fora = !n.projeto.isEmpty && n.projeto != q.info?.projeto
                HStack(spacing: 6) {
                    Circle().fill(tema.cor(cat.cor)).frame(width: 7, height: 7)
                    Text(fora ? "Precedente de \(n.projeto)" : [Nota.rotulo(n.tipo) ?? "Nota", n.status.nadaSeVazio].compactMap { $0 }.joined(separator: ", ")).font(.metis(12)).foregroundStyle(tema.cor(fora ? "acct" : "mut")).lineLimit(1)
                }
                Text(n.title).font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                if !n.resumo.isEmpty { Text(Texto.emLinha(n.resumo)).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(2).tint(tema.cor("acct")) }
            } else {
                Text(Quadro.nomeDoArquivo(cartao.arquivo)).font(.metis(15, .semibold)).foregroundStyle(tema.cor("mut")).lineLimit(4)
                Text(lida == nil ? "Lendo a nota…" : "Esta nota não está mais no vault.").font(.metis(12.5)).foregroundStyle(tema.cor(lida == nil ? "fnt" : "warn"))
            }
        }
        .padding(15)
    }
}

private struct ConversaNoQuadro: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    let cartao: CartaoDoQuadro
    @Environment(\.tema) private var tema
    @State private var olhar: OlharDaSessao?
    @State private var texto = ""

    var body: some View {
        if let m = cartao.sessao {
            let s = estado.sessoes[m.id], agente = (s?.agent ?? m.agente).flatMap { id in estado.agentes.first { $0.id == id } }, viva = s?.viva == true, nome = agente?.name ?? m.titulo
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    if let agente { Busto(agente: agente, estado: estado, tamanho: 38, apagado: !viva) } else { IconeDoTipo(tipo: m.tipo).frame(width: 38, height: 38).background(tema.realce, in: RoundedRectangle(cornerRadius: 11)) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nome).font(.metis(14.5, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        HStack(spacing: 6) {
                            PontoVivo(cor: tema.cor(EstadoSessao.token(s?.status ?? "exited")), vivo: s?.status == "working")
                            Text(viva ? EstadoSessao.rotulo(s!.status) : "encerrada").foregroundStyle(tema.cor(viva ? EstadoSessao.token(s!.status) : "fnt"))
                            Text(Formato.caminhoCurto(s?.cwd ?? m.pasta)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.head)
                        }
                        .font(.metis(12))
                    }
                    Spacer(minLength: 0)
                    if s != nil { BotaoDeSimbolo(simbolo: "arrow.up.right", ajuda: "Abrir a conversa inteira", tamanho: 26) { estado.tela = .terminal(m.id) } }
                }
                .padding(13)
                Rectangle().fill(tema.hair).frame(height: 1)
                if s == nil {
                    Text("Esta conversa não existe mais. Abra outra na mesma pasta: o cartão passa a apontar para ela.").font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).padding(14)
                } else { falas(nome) }
                Spacer(minLength: 0)
                if viva {
                    HStack(spacing: 8) {
                        TextField("Mensagem para \(nome)", text: $texto).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).onSubmit { mandar(m.id) }
                        BotaoDeEnviar(ligado: !texto.trimmingCharacters(in: .whitespaces).isEmpty, ajuda: "Mandar (⏎)") { mandar(m.id) }
                    }
                    .padding(.leading, 13).padding(.trailing, 6).frame(height: 40).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 11)).padding(10)
                } else { Button("Abrir de novo") { q.reabrir(cartao.id) }.buttonStyle(BotaoMetis(papel: .normal)).padding(12) }
            }
            // As últimas falas, só com o cartão à vista.
            .task(id: "\(m.id)|\(s?.status ?? "")") {
                while !Task.isCancelled, s != nil { olhar = (try? await estado.nucleo?.olhar(m.id)) ?? olhar; try? await Task.sleep(for: .seconds(4)) }
            }
        }
    }

    private func falas(_ nome: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let u = olhar?.ultimas, !u.isEmpty {
                    ForEach(Array(u.suffix(8).enumerated()), id: \.offset) { _, f in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.role == "voce" ? "você" : nome).font(.metis(11.5, .medium)).foregroundStyle(tema.cor(f.role == "voce" ? "acct" : "fnt"))
                            Text(Texto.emLinha(f.text)).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineSpacing(2).tint(tema.cor("acct")).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if let l = olhar?.linhas, !l.isEmpty {
                    Text(l.joined(separator: "\n")).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).lineSpacing(2)
                } else { Text(olhar == nil ? "Lendo a conversa…" : "Nada ainda.").font(.metis(13)).foregroundStyle(tema.cor("fnt")) }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
    }

    private func mandar(_ id: String) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        estado.pedir { try await $0.mensagem(id, t); texto = "" }
    }
}

private struct TarefaNoQuadro: View {
    let estado: EstadoApp
    let cartao: CartaoDoQuadro
    @Environment(\.tema) private var tema

    var body: some View {
        if let m = cartao.tarefa {
            let t = estado.kanban.tarefas.first { $0.id == m.id && $0.projeto == m.projeto }, feita = t?.state == .concluida || t?.cancelled == true
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(tema.cor(t?.state.cor ?? "fnt")).frame(width: 7, height: 7)
                    Text(t.map { $0.cancelled ? "Cancelada" : $0.state.rotulo } ?? "Fora do kanban").foregroundStyle(tema.cor(t?.state.cor ?? "fnt"))
                    Spacer(minLength: 0)
                    Text(m.projeto).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                }
                .font(.metis(12))
                Text(Texto.emLinha(t.map { Texto.semRotulos($0.text) } ?? cartao.resumo)).font(.metis(14, .medium)).foregroundStyle(tema.cor(feita || t == nil ? "mut" : "tx")).strikethrough(feita).lineSpacing(2).tint(tema.cor("acct"))
                Spacer(minLength: 0)
                if let t, t.subtasks_total > 0 {
                    HStack(spacing: 9) { Medidor(parte: Double(t.subtasks_done) / Double(t.subtasks_total), cor: tema.cor("ok")); Text("\(t.subtasks_done) de \(t.subtasks_total)").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).fixedSize() }
                }
            }
            .padding(15)
        }
    }
}

private struct LinkNoQuadro: View {
    let estado: EstadoApp
    let url: String
    @Environment(\.tema) private var tema

    var body: some View {
        let e = EnderecoDoCartao(url)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: e.local ? "desktopcomputer" : "globe").font(.system(size: 12)).foregroundStyle(tema.cor("mut"))
                Text(e.casa).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1)
            }
            Text(e.caminho.nadaSeVazio ?? "/").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(2)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                BotaoDeTexto(texto: "Abrir na MÊTIS") { if let u = URL(string: url) { estado.abrirNaMetis(u) } }
                BotaoDeTexto(texto: "No navegador do Mac", cor: "mut") { if let u = URL(string: url) { NSWorkspace.shared.open(u) } }
            }
        }
        .padding(15)
    }
}

private struct AnexoNoQuadro: View {
    let estado: EstadoApp
    let arquivo: String
    @Environment(\.tema) private var tema

    var body: some View {
        let caminho = estado.brain.situacao.map { $0.vault + "/" + arquivo }
        if TipoDeArquivo.de(arquivo) == .imagem, let caminho, let imagem = NSImage(contentsOfFile: caminho) {
            Image(nsImage: imagem).resizable().scaledToFill().frame(maxWidth: .infinity, maxHeight: .infinity).clipped().accessibilityLabel(Quadro.nomeDoArquivo(arquivo))
        } else {
            VStack(alignment: .leading, spacing: 5) {
                Label(Quadro.nomeDoArquivo(arquivo), systemImage: "paperclip").labelStyle(Junto()).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(2)
                Text((arquivo as NSString).deletingLastPathComponent).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(2)
            }
            .padding(15)
        }
    }
}

private struct SoltaNoQuadro: View {
    let estado: EstadoApp
    let q: QuadrosEstado
    let cartao: CartaoDoQuadro
    @Environment(\.tema) private var tema
    @FocusState private var focado: Bool

    var body: some View {
        if q.editando == cartao.id {
            TextEditor(text: Binding(get: { cartao.texto }, set: { t in q.mudar(continua: true) { $0.mudar(cartao.id) { $0.texto = t } } }))
                .font(.metis(14)).foregroundStyle(tema.cor("tx")).scrollContentBackground(.hidden).focused($focado).padding(10)
                .onAppear { q.marcar(); focado = true }.onExitCommand { q.editando = nil }
        } else if cartao.texto.allSatisfy(\.isWhitespace) {
            Text("Dois cliques para escrever").font(.metis(13.5)).foregroundStyle(tema.cor("fnt")).padding(15)
        } else {
            ScrollView { MarkdownView(texto: Nota.preparar(cartao.texto), chave: "quadro|\(cartao.id)|\(cartao.texto.hashValue)").padding(15) }.scrollIndicators(.never)
                .environment(\.acoesDaConversa, acoes)
        }
    }

    private var acoes: AcoesDaConversa {
        let a = AcoesDaConversa(), estado = self.estado
        a.abrirLink = { url, fora in estado.abrirLink(url, fora: fora) }
        a.abrirArquivo = { estado.terminais.abrirArquivo($0) }
        return a
    }
}
