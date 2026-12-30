import MetisNucleo
import SwiftUI

/// A barra de entrada no pé do painel do agente: escreve ou dita, revisa e manda. ⏎ envia, ⌥⏎ só cola,
/// ⇧⏎ quebra a linha. Os anexos aparecem como prévia, e o modelo e a força se escolhem aqui.
struct BarraView: View {
    let estado: EstadoApp
    let sessao: Sessao
    let barra: BarraDoAgente
    /// Num painel pequeno, as margens encolhem.
    var apertada = false
    let ver: (Visto) -> Void
    let aoFocar: () -> Void
    @Environment(\.tema) private var tema
    @State private var altura: CGFloat = 25
    @State private var arrastando = false
    @State private var atalhos = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let aviso { aviso }
            VStack(alignment: .leading, spacing: 9) {
                if !barra.anexos.isEmpty {
                    FlowDeAnexos {
                        ForEach(barra.anexos) { a in
                            CartaoDeAnexo(nome: a.nome, tipo: a.tipo, tamanho: a.tamanho, miniatura: a.caminho.flatMap { estado.nucleo?.miniatura($0) },
                                          local: a.local, estado: a.estado, tirar: { barra.tirar(a.id) }) {
                                if let c = a.caminho { ver(.arquivo(c)) } else if let i = a.local { ver(.imagem(i, titulo: a.nome)) }
                            }
                        }
                    }
                }
                if barra.ditado.fase == .gravando { OndaDoDitado(ditado: barra.ditado) } else {
                    CampoDaBarra(barra: barra, dica: dica, ligado: barra.ditado.fase != .transcrevendo, altura: $altura, aoFocar: aoFocar).frame(height: altura)
                }
                linha
            }
            .padding(.horizontal, apertada ? 9 : 14).padding(.top, 11).padding(.bottom, 9)
            .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).stroke(tema.cor(arrastando ? "acc" : "line2"), lineWidth: arrastando ? 2 : 1) }
            .overlay(alignment: .topLeading) {
                // Altura zero presa por baixo: a lista cresce para cima, por cima da conversa.
                VStack {
                    if let s = barra.sugestao { ListaDeSugestoes(sugestao: s) { barra.aceitar($0) } }
                }
                .fixedSize().frame(height: 0, alignment: .bottom).offset(y: -8)
            }
        }
        .frame(maxWidth: 860)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, apertada ? 8 : 16).padding(.top, 6).padding(.bottom, apertada ? 8 : 12)
        .background(tema.cor("bg"))
        .dropDestination(for: URL.self) { urls, _ in
            let arquivos = urls.filter(\.isFileURL).map(\.path)
            barra.anexar(arquivos)
            return !arquivos.isEmpty
        } isTargeted: { arrastando = $0 }
        .task(id: sessao.id) { await barra.lerModelos() }
        .background {
            if barra.ditado.fase == .gravando { Button("") { barra.ditado.descartar() }.keyboardShortcut(.cancelAction).opacity(0) }
        }
    }

    private var dica: String {
        switch barra.ditado.fase {
        case .transcrevendo: "Transcrevendo no seu Mac…"
        case .abrindo: "Abrindo o microfone…"
        default: barra.anexos.isEmpty ? "Responda ou peça algo…  @ cita uma nota · / roda um comando" : "Diga o que fazer com os anexos…"
        }
    }

    // MARK: - Aviso em cima da barra

    private var aviso: AnyView? {
        if let erro = barra.erro {
            return AnyView(HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(tema.cor("err"))
                Text(erro).foregroundStyle(tema.cor("tx")).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Fechar") { barra.erro = nil }.buttonStyle(.plain).foregroundStyle(tema.cor("mut"))
            }.font(.metis(12)).padding(.horizontal, 6))
        }
        if let texto = barra.aplicando ?? (barra.fila != nil ? esperando : nil) {
            return AnyView(HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(texto).foregroundStyle(tema.cor("mut"))
                Spacer(minLength: 4)
                if barra.fila != nil { Button("Não mandar") { barra.desistirDaFila() }.buttonStyle(.plain).foregroundStyle(tema.cor("acct")) }
            }.font(.metis(12)).padding(.horizontal, 6))
        }
        if let texto = barra.avisoDoModelo {
            return AnyView(HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(tema.cor("warn"))
                Text(texto).foregroundStyle(tema.cor("tx")).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Fechar") { barra.fecharAvisoDoModelo() }.buttonStyle(.plain).foregroundStyle(tema.cor("mut"))
            }.font(.metis(12)).padding(.horizontal, 6))
        }
        return nil
    }

    private var esperando: String {
        barra.esperaMenu ? "O agente está com um menu na tela: a mensagem vai assim que ele fechar" : barra.enviando ? "Vai assim que o anexo subir" : "Vai assim que o agente estiver pronto"
    }

    // MARK: - A linha de baixo

    /// Num painel estreito (terminais divididos, o Estudo) os botões ficam só com o símbolo; no menor deles, o modelo e a força também.
    private var linha: some View {
        ViewThatFits(in: .horizontal) {
            botoes(estreita: false)
            botoes(estreita: true)
            botoes(estreita: true, minima: true)
        }
    }

    private func botoes(estreita: Bool, minima: Bool = false) -> some View {
        HStack(spacing: estreita ? 0 : 4) {
            switch barra.ditado.fase {
            case .gravando:
                Pilula(simbolo: "stop.fill", rotulo: "Parar", ajuda: "Parar e transcrever\(teclas("ditar"))", cor: "err") { barra.pararDitado() }
                BotaoIcone(simbolo: "xmark", ajuda: "Descartar (Esc)") { barra.ditado.descartar() }
            case .parado: Pilula(simbolo: "mic", rotulo: estreita ? "" : "Ditar", ajuda: "Ditar\(teclas("ditar")): o áudio é transcrito no seu Mac") { barra.alternarDitado() }
            default:
                HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(barra.ditado.fase == .abrindo ? "Abrindo…" : "Transcrevendo…") }
                    .font(.metis(12)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 9)
            }
            Pilula(simbolo: "paperclip", rotulo: estreita ? "" : "Anexar", ajuda: "Anexar arquivos (ou colar um print com ⌘V, ou arrastar do Finder)") { barra.escolherArquivos() }
            Pilula(simbolo: "at", rotulo: estreita ? "" : "Nota", ajuda: "Citar uma nota do Brain (o mesmo que digitar @)") { barra.citarNota() }
            escolhas(so: minima)
            Spacer(minLength: minima ? 0 : 6)
            if !estreita {
                BotaoIcone(simbolo: "keyboard", ajuda: "Atalhos da barra") { atalhos.toggle() }
                    .popover(isPresented: $atalhos, arrowEdge: .top) { AtalhosDaBarra(agente: sessao.kind == "codex" ? "Codex" : "Claude").environment(\.tema, tema) }
            }
            if sessao.status == "working", barra.vazia {
                Button { estado.terminais.hospedes[sessao.id]?.digitar("\u{1b}") } label: { redondo("stop.fill", ligado: true, cor: "elev", tinta: "tx") }
                    .buttonStyle(.plain).help("Interromper o agente (Esc)")
            } else {
                let ligado = !barra.vazia && !barra.quebrada && barra.ditado.fase == .parado && barra.fila == nil
                Button { barra.enviar() } label: { redondo("arrow.up", ligado: ligado, cor: "acc", tinta: "onacc") }
                    .buttonStyle(.plain).disabled(!ligado).help("Enviar (⏎) · ⌥⏎ só cola · ⇧⏎ quebra a linha")
            }
        }
    }

    private func redondo(_ simbolo: String, ligado: Bool, cor: String, tinta: String) -> some View {
        Image(systemName: simbolo).font(.system(size: 13, weight: .bold)).foregroundStyle(tema.cor(ligado ? tinta : "fnt"))
            .frame(width: 30, height: 30).background(tema.cor(ligado ? cor : "elev"), in: Circle())
    }

    @ViewBuilder
    private func escolhas(so simbolo: Bool) -> some View {
        let (modelo, forca) = RegrasDaBarra.escolha(sessao, barra.modelos)
        let trava = barra.travaDoModelo
        Menu {
            if let m = barra.modelos {
                let padrao = m.padrao.modelo.map { m.nome($0) } ?? (sessao.kind == "claude" ? "o que o Claude Code escolher" : "o do config do Codex")
                // A sessão de um agente nasce com o modelo dele escolhido.
                let noPadrao = sessao.modelo == nil || (m.padrao.do_agente == true && sessao.modelo == m.padrao.modelo)
                item((m.padrao.do_agente == true ? "O do agente" : "Padrão da CLI") + " (\(padrao))", ligado: noPadrao) { barra.escolherModelo(nil) }
                ForEach(m.familias, id: \.first?.id) { familia in
                    Divider()
                    ForEach(familia) { x in item(x.rotulo, ligado: !noPadrao && m.achar(sessao.modelo)?.id == x.id) { barra.escolherModelo(x.id) } }
                }
                if sessao.kind == "claude" {
                    Divider()
                    Button("Atualizar a lista") { barra.atualizarModelos() }
                }
            }
        } label: { rotulo("cpu", simbolo ? "" : modelo.isEmpty ? "Modelo" : modelo) }
            .modifier(MenuDePilula(ajuda: trava ?? "Modelo desta conversa\(simbolo && !modelo.isEmpty ? ": \(modelo)" : "") (vale a partir da próxima resposta)", ligado: trava == nil))
        let semForca = barra.modelos.map { $0.forcas(sessao.modelo).isEmpty } == true
        let travaDaForca = trava ?? (semForca ? "O \(modelo.isEmpty ? "modelo" : modelo) não tem ajuste de força" : nil)
        Menu {
            if let m = barra.modelos {
                item("Padrão" + (m.padrao.esforco.map { " (\(RegrasDaBarra.nomeDaForca($0).lowercased()))" } ?? ""), ligado: sessao.esforco == nil) { barra.escolherForca(nil) }
                Divider()
                ForEach(m.forcas(sessao.modelo), id: \.self) { f in
                    let dica = RegrasDaBarra.forcas.first { $0.id == f }?.dica
                    item(RegrasDaBarra.nomeDaForca(f) + (dica.map { ": \($0)" } ?? ""), ligado: sessao.esforco == f) { barra.escolherForca(f) }
                }
            }
        } label: { rotulo("gauge.with.needle", simbolo ? "" : forca.isEmpty ? "Força" : forca) }
            .modifier(MenuDePilula(ajuda: travaDaForca ?? "Força do raciocínio desta conversa\(simbolo && !forca.isEmpty ? ": \(forca)" : "")", ligado: travaDaForca == nil))
    }

    private func item(_ titulo: String, ligado: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) { if ligado { Label(titulo, systemImage: "checkmark") } else { Text(titulo) } }
    }

    private func rotulo(_ simbolo: String, _ texto: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: simbolo).font(.system(size: 11.5))
            if !texto.isEmpty { Text(texto).font(.metis(12, .medium)).lineLimit(1) }
        }
    }
}

private struct MenuDePilula: ViewModifier {
    let ajuda: String
    let ligado: Bool
    @Environment(\.tema) private var tema

    func body(content: Content) -> some View {
        content.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(tema.cor("mut")).opacity(ligado ? 1 : 0.5)
            .padding(.horizontal, 9).frame(height: 28).contentShape(Rectangle())
            .disabled(!ligado).help(ajuda)
    }
}

struct Pilula: View {
    let simbolo: String
    let rotulo: String
    let ajuda: String
    var cor = "mut"
    let acao: () -> Void
    @Environment(\.tema) private var tema
    @State private var sobre = false

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 5) {
                Image(systemName: simbolo).font(.system(size: 12))
                if !rotulo.isEmpty { Text(rotulo).font(.metis(12, .medium)) }
            }
            .foregroundStyle(tema.cor(sobre && cor == "mut" ? "tx" : cor))
            .padding(.horizontal, 9).frame(height: 28)
            .background(sobre ? tema.cor("elev") : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize().onHover { sobre = $0 }.help(ajuda).accessibilityLabel(rotulo.isEmpty ? ajuda : rotulo)
    }
}

struct ListaDeSugestoes: View {
    let sugestao: BarraDoAgente.Sugestao
    let aceitar: (BarraDoAgente.Sugestao.Item) -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(sugestao.itens.enumerated()), id: \.offset) { i, item in
                Button { aceitar(item) } label: {
                    HStack(spacing: 10) {
                        Text(item.rotulo).font(item.mono ? .metisMono(12.5) : .metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1).layoutPriority(1)
                        Text(item.detalhe).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(height: 29)
                    .background(i == sugestao.escolhida ? tema.cor("sel") : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5).frame(width: 520)
        .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(tema.cor("line2"), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
    }
}

struct AtalhosDaBarra: View {
    let agente: String
    @Environment(\.tema) private var tema

    var body: some View {
        let linhas: [(String, String)] = [
            ("⏎", "envia"), ("⌥⏎", "só cola no terminal, sem enviar"), ("⇧⏎", "quebra a linha"), ("@", "cita uma nota do Brain"), ("/", "comandos e skills do \(agente)"),
            ("⌘V", "print ou arquivo copiado vira anexo"), (AtalhosEstado.casa.rotulo("ditar"), "dita, e para de ditar"), (AtalhosEstado.casa.rotulo("conversa.alternar"), "alterna conversa e terminal"), (AtalhosEstado.casa.rotulo("buscar"), "busca na conversa ou no terminal"),
            ("↑ ↓ ⏎ Esc", "com a barra vazia, vão para o menu do \(agente)"), ("⇧⇥", "com a barra vazia, troca o modo do \(agente)"), ("⌃C", "com a barra vazia, interrompe"),
        ]
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            ForEach(linhas, id: \.0) { tecla, faz in
                GridRow {
                    Text(tecla).font(.metisMono(12, .medium)).foregroundStyle(tema.cor("tx"))
                    Text(faz).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                }
            }
        }
        .padding(16)
    }
}
