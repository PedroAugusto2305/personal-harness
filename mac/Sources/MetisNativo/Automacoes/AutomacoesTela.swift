import MetisNucleo
import SwiftUI

/// As automações (etapa 9e): a lista à esquerda, o canvas no meio e o passo aberto à direita. O canvas mexe no rascunho,
/// que grava sozinho; o que roda é sempre a versão publicada.
struct AutomacoesTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        let a = estado.automacoes!
        HStack(spacing: 0) {
            ListaDeAutomacoes(estado: estado, a: a).frame(width: 256)
            Rectangle().fill(tema.hair).frame(width: 1)
            if a.lista?.isEmpty == true { BoasVindas(a: a) } else {
                VStack(spacing: 0) {
                    AltoDaAutomacao(estado: estado, a: a)
                    Rectangle().fill(tema.hair).frame(height: 1)
                    PalcoDaAutomacao(estado: estado, a: a)
                }
            }
        }
        .task {
            // O arquivo também muda por fora (Pedir conserto, edição à mão): confere enquanto a tela está aberta.
            while !Task.isCancelled { await a.ler(); try? await Task.sleep(for: .seconds(5)) }
        }
        .task { await a.lerCatalogo(); while !Task.isCancelled, a.rascunho == nil { try? await Task.sleep(for: .milliseconds(150)) }; await a.atender(estado.pedido) }
        .onDisappear { Task { await a.salvarJa() } }
        .sheet(isPresented: Binding(get: { a.criando != nil }, set: { if !$0 { a.criando = nil } })) { NovaAutomacao(estado: estado, a: a).environment(\.tema, tema) }
        .background {
            Group {
                Button("Desfazer") { if !desfazerNoTexto() { a.desfazer() } }.keyboardShortcut("z", modifiers: .command)
                Button("Refazer") { if !desfazerNoTexto(refazer: true) { a.refazer() } }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            .opacity(0).accessibilityHidden(true)
        }
    }
}

private struct BoasVindas: View {
    let a: AutomacoesEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 34, weight: .light)).foregroundStyle(tema.cor("fnt"))
            Text("Passos ligados que rodam sozinhos").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
            Text("Ferramentas dos seus conectores, agentes do Claude e do Codex pelo seu plano, condições, aprovações e o Brain. Você monta e testa o rascunho à vontade; o que roda é sempre a versão publicada, com o Mac acordado.")
                .font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Nova automação") { a.criando = .nome }.buttonStyle(BotaoMetis(papel: .primario))
                Button("Descrever numa frase") { a.criando = .frase }.buttonStyle(BotaoMetis(papel: .normal))
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: 460, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - A lista

private struct ListaDeAutomacoes: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Automações").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx")).padding(.horizontal, 16).padding(.top, 40).padding(.bottom, 10)
            HStack(spacing: 6) {
                Button { a.criando = .nome } label: { Label("Nova", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario))
                Button { a.criando = .frase } label: { Label("Descrever", systemImage: "wand.and.stars").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)).help("Diga numa frase o que ela faz: o Claude propõe o desenho")
            }
            .padding(.horizontal, 16).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let e = a.erroDaLista {
                        VStack(alignment: .leading, spacing: 8) { Text("Não deu para ler a lista: \(e)").font(.metis(12.5)).foregroundStyle(tema.cor("err")); Button("Tentar de novo") { Task { await a.ler() } }.buttonStyle(BotaoMetis(papel: .normal)) }.padding(8)
                    } else if a.lista == nil { ProgressView().controlSize(.small).padding(10) }
                    ForEach(a.lista ?? []) { item($0) }
                    if !a.estrategias.isEmpty {
                        Text("Estratégias prontas").font(.metis(12, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 2)
                        ForEach(a.estrategias) { estrategia($0) }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 20)
            }
        }
    }

    private func item(_ x: ResumoDaAutomacao) -> some View {
        let ligado = x.id == a.aberta, nome = ligado ? a.rascunho?.nome.nadaSeVazio ?? x.nome : x.nome
        return ComMouse { sobre in
            Button { Task { await a.abrir(x.id) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: (x.gatilho?.tipo ?? .manual).simbolo).font(.system(size: 13)).foregroundStyle(tema.cor(ligado ? "acct" : "mut")).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nome).font(.metis(13, ligado ? .medium : .regular)).foregroundStyle(tema.cor(x.situacao == .pausada || x.situacao == .rascunho ? "mut" : "tx")).lineLimit(1)
                        Text(x.erro == nil ? [x.gatilho?.quando ?? "na mão", x.ultima.map { Relogio.quando($0.comecou) }].compactMap(\.self).joined(separator: " · ") : "não abre: erro no arquivo")
                            .font(.metis(11.5)).foregroundStyle(tema.cor(x.erro == nil ? "fnt" : "err")).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    ponto(x)
                }
                .padding(.horizontal, 10).frame(height: 46).background(ligado ? tema.cor(tema.claro ? "bg" : "elev") : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(x.dica).accessibilityLabel("\(nome), \(x.dica)").accessibilityAddTraits(ligado ? .isSelected : [])
        }
    }

    @ViewBuilder
    private func ponto(_ x: ResumoDaAutomacao) -> some View {
        if x.ultima?.estado == .rodando { PontoVivo(cor: tema.cor("run"), vivo: true) }
        else if x.erro != nil || x.ultima?.estado == .erro { PontoVivo(cor: tema.cor("err")) }
        else if x.ativa { PontoVivo(cor: tema.cor("ok")) }
        else if x.publicada != nil { Image(systemName: "pause.fill").font(.system(size: 8)).foregroundStyle(tema.cor("fnt")) }
        else { Circle().stroke(tema.cor("fnt"), lineWidth: 1.2).frame(width: 6, height: 6) }
    }

    private func estrategia(_ s: EstrategiaDeAgentes) -> some View {
        ComMouse { sobre in
            Button { a.estrategia = s.id; a.criando = .estrategia } label: {
                HStack(spacing: 10) {
                    Image(systemName: s.simbolo).font(.system(size: 12)).foregroundStyle(tema.cor("fnt")).frame(width: 20)
                    Text(s.nome).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 30).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(s.descricao)
        }
    }
}

// MARK: - O alto

private struct AltoDaAutomacao: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    @Environment(\.tema) private var tema
    @State private var nome = ""
    @State private var tirando = false
    @FocusState private var noNome: Bool

    var body: some View {
        // Sem desenho (o arquivo não abre) não há o que editar, testar nem publicar.
        if a.rascunho == nil {
            HStack {
                Text(a.lista?.first { $0.id == a.aberta }?.nome ?? "").font(.metis(16, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer()
            }
            .frame(height: 38).padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 12)
        } else { completo }
    }

    private var completo: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                if a.mexe { TextField("Nome da automação", text: $nome).textFieldStyle(.plain).font(.metis(16, .semibold)).foregroundStyle(tema.cor("tx")).focused($noNome).onSubmit { noNome = false } }
                else { Text(a.rascunho?.nome ?? "").font(.metis(16, .semibold)).foregroundStyle(tema.cor("tx")).lineLimit(1) }
                HStack(spacing: 5) {
                    Button { a.detalhes.toggle(); a.gaveta = nil } label: { Text(versao).font(.metis(12)).foregroundStyle(tema.cor("mut")).contentShape(Rectangle()) }.buttonStyle(.plain).help("Versões, a diferença para a publicada e o arquivo").disabled(a.detalhe == nil)
                    Text("·").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                    gravacao
                }
            }
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
            Segmentado(opcoes: [(AutomacoesEstado.Modo.editor, "Editor"), (.execucoes, a.execucoes.isEmpty ? "Execuções" : "Execuções \(a.execucoes.count)")], escolhida: Binding(get: { a.modo }, set: { a.trocar(para: $0) })).fixedSize()
            HStack(spacing: 8) {
                if a.publicada != nil {
                    let ativa = a.detalhe?.resumo.ativa == true
                    Toggle(isOn: Binding(get: { ativa }, set: { a.ativar($0) })) { Text(ativa ? "Ativa" : "Pausada").font(.metis(12.5)).foregroundStyle(tema.cor(ativa ? "tx" : "mut")) }
                        .toggleStyle(.switch).controlSize(.mini).disabled(a.ocupado == "ativar").help(ativa ? "Pausar: ela só roda se você mandar" : "Ativar: roda sozinha, \(a.detalhe?.resumo.gatilho?.quando ?? "")").fixedSize()
                }
                testar
                Button(rotuloDePublicar) { a.publicar() }.buttonStyle(BotaoMetis(papel: a.mudou ? .primario : .normal)).disabled(!a.mudou || semPassos || a.ocupado != nil || naoSalvou).help(naoSalvou ? "Corrija o rascunho antes de publicar" : "Grava o rascunho como a versão que roda")
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais", tamanho: 28) {
                    Button("Detalhes e versões") { a.detalhes = true; a.gaveta = nil }
                    if a.publicada != nil { Button("Rodar a publicada agora") { a.rodarPublicada() } }
                    Button("Enquadrar o desenho") { a.enquadrar() }
                    Divider()
                    Button("Tirar da lista…", role: .destructive) { tirando = true }
                }
                .disabled(a.aberta == nil)
            }
            .fixedSize()
        }
        .padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 12)
        .onChange(of: a.rascunho?.nome, initial: true) { _, n in if !noNome { nome = n ?? "" } }
        .onChange(of: noNome) { _, foco in if !foco { trocarNome() } }
        .confirmationDialog("Tirar «\(a.rascunho?.nome ?? "")» da lista?", isPresented: $tirando) {
            Button("Tirar da lista", role: .destructive) { a.arquivar() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Ela para de rodar. O arquivo e o histórico ficam guardados em arquivadas/.") }
    }

    private var semPassos: Bool { a.rascunho?.passos.isEmpty != false }
    private var naoSalvou: Bool { if case .erro = a.gravacao { true } else { false } }

    private var versao: String { a.publicada.map { "v\($0)\(a.mudou ? " · mudou" : "")" } ?? "Rascunho" }

    @ViewBuilder
    private var gravacao: some View {
        switch a.gravacao {
        case .salvo: Text("salvo").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
        case .esperando, .salvando: Text("salvando…").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
        case .erro(let e): Text("não salvo: \(e)").font(.metis(12)).foregroundStyle(tema.cor("err")).lineLimit(1).help(e)
        }
    }

    private var rotuloDePublicar: String { a.ocupado == "publicar" ? "Publicando…" : !a.mudou ? "Publicada" : a.publicada.map { "Publicar v\($0 + 1)" } ?? "Publicar" }

    @ViewBuilder
    private var testar: some View {
        if a.testando, let t = a.doTeste {
            Button { a.parar(t.resumo.id) } label: { Label("Parar · \(t.prontos) de \(t.desenho.passos.count + 1)", systemImage: "stop.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)).monospacedDigit()
        } else {
            Button { a.testar() } label: { Label(a.ocupado == "testar" ? "Começando…" : "Testar", systemImage: "play.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(semPassos || a.ocupado != nil || a.proposta != nil).keyboardShortcut(.return, modifiers: .command).help("Roda o rascunho agora (⌘↩); o que fala com outras pessoas vira ensaio")
        }
    }

    private func trocarNome() {
        let limpo = nome.trimmingCharacters(in: .whitespaces)
        if limpo.isEmpty { nome = a.rascunho?.nome ?? "" } else if limpo != a.rascunho?.nome { a.mudar { $0.nome = limpo } }
    }
}

// MARK: - O palco

private struct PalcoDaAutomacao: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    @Environment(\.tema) private var tema
    @State private var largura = 0.0

    var body: some View {
        HStack(spacing: 0) {
            // Com o passo aberto numa janela estreita, a coluna dá lugar ao canvas.
            if !a.editando, a.painel == nil || largura > 1050 { ColunaDeExecucoes(a: a).frame(width: 248); Rectangle().fill(tema.hair).frame(width: 1) }
            ZStack(alignment: .trailing) {
                meio.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let onde = a.gaveta, a.mexe, let d = a.rascunho { lateral(320) { GavetaDePassos(estado: estado, a: a, onde: onde, desenho: d) } }
                else if a.detalhes, let d = a.detalhe { lateral(400) { DetalhesView(a: a, detalhe: d) } }
                if a.largo, let p = a.painel, let d = a.desenho { PainelDoPasso(estado: estado, a: a, id: p, desenho: d).id("\(a.editando)\(p)") }
            }
            if !a.largo, let p = a.painel, let d = a.desenho {
                Rectangle().fill(tema.hair).frame(width: 1)
                PainelDoPasso(estado: estado, a: a, id: p, desenho: d).id("\(a.editando)\(p)").frame(width: 368)
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { largura = $0 }
        .animation(.smooth(duration: 0.22), value: a.gaveta)
        .animation(.smooth(duration: 0.22), value: a.detalhes)
    }

    private func lateral(_ largura: CGFloat, @ViewBuilder _ dentro: () -> some View) -> some View {
        dentro().frame(width: largura).frame(maxHeight: .infinity).background(tema.cor("side"))
            .overlay(alignment: .leading) { Rectangle().fill(tema.hair).frame(width: 1) }
            .shadow(color: .black.opacity(tema.claro ? 0.08 : 0.3), radius: 18, x: -4)
            .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    @ViewBuilder
    private var meio: some View {
        if let e = a.erroDaAberta {
            VStack(alignment: .leading, spacing: 10) {
                Text("Esta automação não abre").font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
                Text(e).font(.metisMono(12)).foregroundStyle(tema.cor("err")).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text("O arquivo foi editado à mão e tem um erro. Corrija e tente de novo.").font(.metis(13)).foregroundStyle(tema.cor("mut"))
                HStack(spacing: 8) {
                    Button("Tentar de novo") { if let id = a.aberta { Task { await a.abrir(id) } } }.buttonStyle(BotaoMetis(papel: .normal))
                    if let u = arquivo { Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(BotaoMetis(papel: .normal)) }
                }
            }
            .frame(maxWidth: 460, alignment: .leading)
        } else if let d = a.desenho {
            CanvasDaAutomacao(estado: estado, a: a, desenho: d)
                .overlay(alignment: .top) { faixaDoAlto.padding(14) }
                .overlay { if a.mexe, d.passos.isEmpty { primeiro(d) } }
                .overlay(alignment: .bottom) { pe(d).padding(14) }
        } else if a.aberta != nil || a.lista == nil { ProgressView().controlSize(.small) }
        else { Text("Escolha uma automação na lista.").font(.metis(13.5)).foregroundStyle(tema.cor("mut")) }
    }

    /// O arquivo que não abre: o núcleo não manda o caminho junto do erro.
    private var arquivo: URL? {
        guard let id = a.aberta else { return nil }
        let u = Runtime.pasta().appending(path: "automacoes/\(id).yaml")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    private func primeiro(_ d: DesenhoDaAutomacao) -> some View {
        VStack(spacing: 12) {
            Button { a.abrirGaveta(.depois(DesenhoDaAutomacao.gatilho, nil)) } label: { Label("Escolher o primeiro passo", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario))
            HStack(spacing: 5) {
                Text("Ela começa \(d.gatilho.tipo == .agendado ? "agendada (\(d.gatilho.quando))" : d.gatilho.tipo == .manual ? "na mão" : "por \(d.gatilho.quando)").").font(.metis(13)).foregroundStyle(tema.cor("mut"))
                BotaoDeTexto(texto: "Trocar o gatilho") { a.abrirGaveta(.gatilho) }
            }
        }
        .padding(.top, 190)
    }

    // MARK: O que aparece por cima do canvas

    @ViewBuilder
    private var faixaDoAlto: some View {
        if a.editando { if let p = a.proposta { FaixaDaProposta(a: a, proposta: p) } }
        else if let e = a.daVista { FaixaDaExecucao(a: a, execucao: e) }
        else if a.execucoes.isEmpty { Text("Nenhuma execução ainda. Este é o rascunho, só para ver.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 14).padding(.vertical, 9).modifier(Flutuante()) }
    }

    @ViewBuilder
    private func pe(_ d: DesenhoDaAutomacao) -> some View {
        VStack(spacing: 10) {
            if a.mexe, let t = a.doTeste { FaixaDoTeste(a: a, teste: t) }
            HStack(alignment: .bottom, spacing: 12) {
                if a.mexe {
                    HStack(spacing: 2) {
                        BotaoDeSimbolo(simbolo: "plus", ajuda: "Adicionar um passo", tamanho: 28) { a.abrirGaveta(d.passos.isEmpty ? .depois(DesenhoDaAutomacao.gatilho, nil) : a.escolhido.flatMap { e in d.pontas.first { $0.bloco.id == e } }.map { .depois($0.bloco.id, $0.ramo) } ?? .solto) }
                        BotaoDeSimbolo(simbolo: "note.text", ajuda: "Pôr uma nota no canvas", tamanho: 28) { a.porNota() }
                        Rectangle().fill(tema.hair).frame(width: 1, height: 16).padding(.horizontal, 3)
                        BotaoDeSimbolo(simbolo: "arrow.uturn.backward", ajuda: "Desfazer (⌘Z)", tamanho: 28) { a.desfazer() }.disabled(!a.podeDesfazer)
                        BotaoDeSimbolo(simbolo: "arrow.uturn.forward", ajuda: "Refazer (⇧⌘Z)", tamanho: 28) { a.refazer() }.disabled(!a.podeRefazer)
                    }
                    .padding(3).modifier(Flutuante())
                }
                if a.mexe, !d.passos.isEmpty { FaixaDeExecucoes(a: a, estreita: a.tela.width < 680) } else { Spacer(minLength: 0) }
                HStack(spacing: 2) {
                    BotaoDeSimbolo(simbolo: "minus", ajuda: "Afastar", tamanho: 28) { withAnimation(.smooth(duration: 0.18)) { a.aproximar(0.8) } }
                    Button { withAnimation(.smooth(duration: 0.25)) { a.enquadrar() } } label: { Text("\(Int((a.camera.escala * 100).rounded()))%").font(.metis(11.5)).monospacedDigit().foregroundStyle(tema.cor("mut")).frame(width: 40, height: 28).contentShape(Rectangle()) }.buttonStyle(.plain).help("Enquadrar o desenho")
                    BotaoDeSimbolo(simbolo: "plus.magnifyingglass", ajuda: "Aproximar", tamanho: 28) { withAnimation(.smooth(duration: 0.18)) { a.aproximar(1.25) } }
                }
                .padding(3).modifier(Flutuante())
            }
        }
    }
}

/// O fundo do que flutua sobre o canvas.
private struct Flutuante: ViewModifier {
    @Environment(\.tema) private var tema
    func body(content: Content) -> some View {
        content.background(tema.cor(tema.claro ? "bg" : "elev"), in: RoundedRectangle(cornerRadius: 11)).overlay { RoundedRectangle(cornerRadius: 11).stroke(tema.hair, lineWidth: 1) }.shadow(color: .black.opacity(tema.claro ? 0.07 : 0.22), radius: 9, y: 3)
    }
}

/// O que pede atenção no teste: uma aprovação esperando ou como ele terminou.
private struct FaixaDoTeste: View {
    let a: AutomacoesEstado
    let teste: ExecucaoDaAutomacao
    @Environment(\.tema) private var tema

    var body: some View {
        if let p = teste.passo(.esperando) {
            faixa("wait", "Esperando você", "Responda no cartão de aprovação de «\(teste.desenho.passo(p)?.titulo ?? p)».") { Button("Ver o passo") { a.abrirPasso(p) }.buttonStyle(BotaoMetis(papel: .normal)) }
        } else if teste.resumo.estado != .rodando, teste.resumo.estado != .ok {
            faixa(teste.resumo.estado.cor, teste.resumo.estado.fimDoTeste, teste.resumo.erroCurto ?? "") {
                if teste.resumo.estado == .erro {
                    Button(a.ocupado == "conserto" ? "Chamando…" : "Pedir conserto") { a.pedirConserto(teste.resumo.id) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(a.ocupado != nil).help("Abre um Claude com o arquivo e o erro; a correção vai para o rascunho")
                    if let f = teste.passo(.erro) { Button("Repetir daqui") { a.reexecutar(teste.resumo.id, desde: f) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(a.ocupado != nil).help("Os passos de antes não rodam de novo") }
                }
                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Limpar o teste", tamanho: 24) { a.limparTeste() }
            }
        }
    }

    private func faixa(_ cor: String, _ titulo: String, _ texto: String, @ViewBuilder _ botoes: () -> some View) -> some View {
        HStack(spacing: 12) {
            PontoVivo(cor: tema.cor(cor))
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                if !texto.isEmpty { Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(3).textSelection(.enabled) }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) { botoes() }.fixedSize()
        }
        .padding(.leading, 15).padding(.trailing, 10).padding(.vertical, 10).modifier(Flutuante())
    }
}

/// As últimas execuções, e mudar o desenho por frase.
private struct FaixaDeExecucoes: View {
    let a: AutomacoesEstado
    /// Com o passo aberto sobra pouco: só o botão.
    let estreita: Bool
    @Environment(\.tema) private var tema
    @State private var frase = ""
    @FocusState private var naFrase: Bool

    var body: some View {
        HStack(spacing: 10) { if a.ajustando { porFrase } else { ultimas } }
            .padding(.horizontal, a.ajustando ? 12 : 5).frame(height: 34).frame(maxWidth: estreita && !a.ajustando ? nil : .infinity).modifier(Flutuante())
            .frame(maxWidth: .infinity)
            .onChange(of: a.ajustando) { _, sim in if sim { naFrase = true } else { frase = "" } }
    }

    @ViewBuilder
    private var porFrase: some View {
        let pensando = a.ocupado == "ajustar"
        Image(systemName: "wand.and.stars").font(.system(size: 12)).foregroundStyle(tema.cor("acct"))
        TextField("Ex.: antes de mandar no Slack, pedir minha aprovação", text: $frase).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).focused($naFrase).onSubmit(propor).onExitCommand { a.ajustando = false }.disabled(a.ocupado != nil)
        if pensando { ProgressView().controlSize(.small) }
        Button(pensando ? "Pensando…" : "Propor", action: propor).buttonStyle(BotaoMetis(papel: .primario)).disabled(a.ocupado != nil || frase.trimmingCharacters(in: .whitespaces).count < 3)
        BotaoDeSimbolo(simbolo: "xmark", ajuda: "Cancelar (Esc)", tamanho: 24) { a.ajustando = false }.disabled(pensando)
    }

    @ViewBuilder
    private var ultimas: some View {
        if !estreita {
            // Cabem quantas a largura deixar.
            ViewThatFits(in: .horizontal) { ForEach([4, 3, 2, 1, 0], id: \.self) { n in fila(n) } }
            Spacer(minLength: 0)
        }
        Button { a.ajustando = true } label: { Label(estreita ? "Ajustar" : "Ajustar por frase", systemImage: "wand.and.stars").labelStyle(Junto()) }
            .buttonStyle(BotaoMetis(papel: .normal)).fixedSize().help("O Claude muda o desenho a partir de uma frase; você vê antes de aplicar")
    }

    private func fila(_ n: Int) -> some View {
        let ok = a.doTeste.flatMap { $0.resumo.estado == .ok ? $0 : nil }
        return HStack(spacing: 4) {
            if let ok { concluido(ok) } else if a.execucoes.isEmpty { Text("Nenhuma execução ainda").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8) }
            ForEach(a.execucoes.filter { $0.id != ok?.resumo.id }.prefix(n)) { r in execucao(r) }
        }
        .fixedSize()
    }

    private func concluido(_ t: ExecucaoDaAutomacao) -> some View {
        HStack(spacing: 6) {
            PontoVivo(cor: tema.cor("ok"))
            Text("Teste concluído em \(t.resumo.durou)").font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
            BotaoDeTexto(texto: "Limpar") { a.limparTeste() }
        }
        .padding(.horizontal, 8)
    }

    private func execucao(_ r: ResumoDaExecucao) -> some View {
        let cor = tema.cor(r.estado.cor), texto = "\(Relogio.quando(r.comecou)) · \(r.resultado)"
        return ComMouse { sobre in
            Button { Task { await a.ver(r.id) } } label: {
                HStack(spacing: 6) {
                    PontoVivo(cor: cor, vivo: r.estado == .rodando)
                    Text(texto).font(.metis(12)).monospacedDigit().foregroundStyle(tema.cor("mut"))
                }
                .padding(.horizontal, 8).frame(height: 26).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("#\(r.id) · \(r.deOnde)")
        }
    }

    private func propor() { let f = frase.trimmingCharacters(in: .whitespaces); if f.count >= 3 { a.ajustar(f) } }
}

/// A proposta por cima do rascunho: o que mudou, o que revisar, aplicar ou descartar.
private struct FaixaDaProposta: View {
    let a: AutomacoesEstado
    let proposta: PropostaDeAutomacao
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Proposta: ainda não está no rascunho").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                if !proposta.explicacao.isEmpty { Text(proposta.explicacao).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
                if !proposta.revisar.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(proposta.revisar.enumerated()), id: \.offset) { _, r in
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(tema.cor("wait"))
                                Text("\(Text(r.passo).fontWeight(.medium).foregroundStyle(tema.cor("tx"))): \(r.motivo)").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button("Descartar") { a.descartarProposta() }.buttonStyle(BotaoMetis(papel: .normal))
                Button("Aplicar ao rascunho") { a.aplicarProposta() }.buttonStyle(BotaoMetis(papel: .primario))
            }
            .fixedSize()
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12).frame(maxWidth: 780).modifier(Flutuante())
    }
}

// MARK: - Execuções

private struct ColunaDeExecucoes: View {
    let a: AutomacoesEstado
    @Environment(\.tema) private var tema

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if a.execucoes.isEmpty { Text("Nenhuma ainda. Teste no Editor para criar a primeira.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).padding(10) }
                ForEach(a.execucoes) { r in item(r) }
            }
            .padding(8)
        }
        .background(tema.cor("side"))
    }

    private func item(_ r: ResumoDaExecucao) -> some View {
        let ligado = r.id == a.vista, aceso = tema.cor(tema.claro ? "bg" : "elev")
        return ComMouse { sobre in
            Button { Task { await a.ver(r.id) } } label: {
                linha(r).padding(.horizontal, 10).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                    .background(ligado ? aceso : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(ligado ? .isSelected : [])
        }
    }

    private func linha(_ r: ResumoDaExecucao) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            PontoVivo(cor: tema.cor(r.estado.cor), vivo: r.estado == .rodando)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Relogio.quando(r.comecou)).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                    Spacer(minLength: 0)
                    Text(r.resultado).font(.metis(12)).monospacedDigit().foregroundStyle(tema.cor(r.estado == .erro ? "err" : "mut"))
                }
                Text(r.deOnde).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                if let n = r.erroCurto ?? r.nota { Text(n).font(.metis(12)).foregroundStyle(tema.cor(r.erro == nil ? "mut" : "err")).lineLimit(2).multilineTextAlignment(.leading) }
            }
        }
    }
}

private struct FaixaDaExecucao: View {
    let a: AutomacoesEstado
    let execucao: ExecucaoDaAutomacao
    @Environment(\.tema) private var tema

    var body: some View {
        let r = execucao.resumo
        VStack(alignment: .leading, spacing: 8) {
            // Com pouca largura os botões descem.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { quem(r).fixedSize(); Spacer(minLength: 8); botoes(r) }
                VStack(alignment: .leading, spacing: 10) { quem(r); botoes(r) }
            }
            if let e = r.erroCurto ?? r.nota { Text(e).font(.metis(12.5)).foregroundStyle(tema.cor(r.erro == nil ? "mut" : "err")).lineLimit(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.leading, 18) }
        }
        .padding(.leading, 15).padding(.trailing, 10).padding(.vertical, 11).frame(maxWidth: 820, alignment: .leading).modifier(Flutuante())
    }

    private func quem(_ r: ResumoDaExecucao) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            PontoVivo(cor: tema.cor(r.estado.cor), vivo: r.estado == .rodando)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo(r)).font(.metis(13, .semibold)).monospacedDigit().foregroundStyle(tema.cor("tx"))
                Text("\(Relogio.quando(r.comecou)) · \(r.deOnde)").font(.metis(12)).foregroundStyle(tema.cor("mut"))
            }
        }
    }

    private func botoes(_ r: ResumoDaExecucao) -> some View {
        HStack(spacing: 6) {
            if r.estado == .rodando { Button { a.parar(r.id) } label: { Label("Parar", systemImage: "stop.fill").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal)) } else {
                if r.estado == .erro {
                    Button("Pedir conserto") { a.pedirConserto(r.id) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(a.ocupado != nil).help("Abre um Claude com o arquivo e o erro; a correção vai para o rascunho")
                    if let f = execucao.passo(.erro) { Button("Repetir daqui") { a.reexecutar(r.id, desde: f) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(a.ocupado != nil).help("Os passos de antes não rodam de novo") }
                }
                BotaoConfirmado(rotulo: "Copiar para o editor", confirmar: "Trocar o rascunho") { a.copiar(execucao) }.help("O desenho desta execução vira o rascunho; dá para desfazer")
            }
        }
        .fixedSize()
    }

    private func titulo(_ r: ResumoDaExecucao) -> String {
        let fim = switch r.estado { case .ok: "ok em \(r.durou)"; case .rodando: "rodando: \(execucao.prontos) de \(execucao.desenho.passos.count + 1)"; default: r.estado.rotulo }
        return "Execução #\(r.id), \(fim)"
    }
}
