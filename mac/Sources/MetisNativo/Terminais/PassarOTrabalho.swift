import AppKit
import MetisNucleo
import SwiftUI

/// "Passar para o Codex" (ou para o Claude) no alto do painel do agente: um recado opcional e a outra CLI abre na mesma
/// pasta com a conversa desta, que continua aberta. Perto do limite do plano, o botão diz o quanto já foi.
struct BotaoDePassar: View {
    let estado: EstadoApp
    let sessao: Sessao
    /// Num painel estreito, o aviso do limite fica só na cor e na dica.
    var curto = false
    @Environment(\.tema) private var tema

    private var t: TerminaisEstado { estado.terminais }

    var body: some View {
        if let para = Passagem.outra(sessao.kind) {
            let aviso = Passagem.aviso(sessao, uso: estado.uso, contas: estado.contas)
            Button { t.passando = t.passando == sessao.id ? nil : sessao.id } label: { rotulo(para, aviso) }
                .buttonStyle(.plain)
                .help((aviso.map { "\($0). " } ?? "") + "Passar para o \(Passagem.nome(para)): sessão nova na mesma pasta, com a conversa desta (que continua aberta)")
                .accessibilityLabel("Passar para o \(Passagem.nome(para))")
                .popover(isPresented: Binding(get: { t.passando == sessao.id }, set: { if !$0, t.passando == sessao.id { t.passando = nil } }), arrowEdge: .bottom) {
                    FolhaDePassar(estado: estado, sessao: sessao, para: para).environment(\.tema, tema)
                }
        }
    }

    private func rotulo(_ para: String, _ aviso: String?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(tema.cor(aviso == nil ? "mut" : "warn"))
            IconeDoTipo(tipo: para)
            if let aviso, !curto { Text("\(aviso) · passar").font(.metis(11.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1).fixedSize() }
        }
        .padding(.horizontal, aviso == nil ? 4 : 8).frame(height: 22)
        .background(aviso == nil ? .clear : tema.cor("warn").opacity(0.16), in: Capsule())
        .contentShape(Rectangle())
    }
}

private struct FolhaDePassar: View {
    let estado: EstadoApp
    let sessao: Sessao
    let para: String
    @Environment(\.tema) private var tema
    @State private var recado = ""
    @State private var passando = false
    @State private var erro: String?
    @FocusState private var focado: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Passar para o \(Passagem.nome(para))").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                Text("Abre o \(Passagem.nome(para)) nesta pasta com a conversa daqui. Esta sessão continua aberta.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
            }
            TextField("Recado (opcional): o que ele deve fazer agora", text: $recado, axis: .vertical)
                .textFieldStyle(.plain).font(.metis(13)).lineLimit(2...5).focused($focado).campo(tema).onSubmit(passar)
            if let erro { Text(erro).font(.metis(12.5)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancelar") { estado.terminais.passando = nil }.buttonStyle(BotaoMetis(papel: .fantasma)).disabled(passando)
                Button(passando ? "Passando…" : "Passar", action: passar).buttonStyle(BotaoMetis(papel: .primario)).disabled(passando).keyboardShortcut(.defaultAction)
            }
        }
        .padding(18).frame(width: 340).background(tema.cor("elev"))
        .onAppear { focado = true }
    }

    private func passar() {
        guard !passando else { return }
        (passando, erro) = (true, nil)
        Task {
            erro = await estado.terminais.passar(sessao, para: para, recado: String(recado.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000)))
            passando = false
        }
    }
}

extension TerminaisEstado {
    /// Passa o trabalho: a sessão nova vai para o painel vizinho, se a tela está dividida, ou para o lugar desta. Devolve o erro.
    func passar(_ s: Sessao, para: String, recado: String) async -> String? {
        guard let nucleo = app.nucleo else { return "O núcleo está fora do ar." }
        do {
            let nova = try await nucleo.passar(s.id, para: para, recado: recado)
            app.sessoes[nova.id] = nova
            passando = nil
            let onde = lugarDe(nova.cwd)?.worktree.path ?? ""
            if onde != lugar { irPara(onde) }
            let d = divisao(onde)
            if let daqui = Divisao.folhaComAba(d.raiz, s.id), let ao = Lado.allCases.lazy.compactMap({ Divisao.vizinho(d.raiz, de: daqui, lado: $0) }).first {
                soltar(nova.id, em: ao, lado: nil)
                tocar(nova.id)
            } else { selecionar(nova.id, lugar: onde) }
            app.avisarAqui("O trabalho passou para o \(Passagem.nome(para)). \(s.title) continua aberto.")
            return nil
        } catch { return error.localizedDescription }
    }

    /// Uma parte da conversa na área de transferência.
    func copiar(_ parte: ConversaParaCopiar.Parte, de id: String) {
        app.pedir { [app] nucleo in
            guard let texto = try await nucleo.conversaParaCopiar(id).parte(parte) else { return app.avisarAqui(parte.falta) }
            MetisNativo.copiar(texto)
            app.avisarAqui("Copiado.")
        }
    }

    /// O menu do botão direito no terminal: copiar, colar, o link sob o mouse, buscar, a conversa e a divisão.
    func menuDoTerminal(_ id: String, _ h: HospedeDoTerminal, link: URL?) -> NSMenu {
        let menu = NSMenu(), selecao = h.vista.getSelection() ?? "", atalhos = AtalhosEstado.casa
        menu.autoenablesItems = false
        func item(_ titulo: String, _ acao: String = "", tecla: String = "", ligado: Bool = true, _ faz: @escaping () -> Void) {
            let i = ItemDeMenu(titulo, tecla, faz)
            i.isEnabled = ligado
            if !acao.isEmpty, let k = atalhos.menuDoMac(acao) { (i.keyEquivalent, i.keyEquivalentModifierMask) = k }
            menu.addItem(i)
        }
        item("Copiar", tecla: "c", ligado: !selecao.isEmpty) { MetisNativo.copiar(selecao) }
        item("Colar", tecla: "v", ligado: app.sessoes[id]?.viva == true) { h.focar(); h.vista.paste(h) }
        item("Selecionar tudo", tecla: "a") { h.focar(); h.vista.selectAll() }
        if let link {
            menu.addItem(.separator())
            item("Abrir o link") { [weak self] in self?.abrirLink(link, fora: false) }
            item("Abrir no navegador do Mac") { NSWorkspace.shared.open(link) }
            item("Copiar o link") { MetisNativo.copiar(link.absoluteString) }
        }
        menu.addItem(.separator())
        item("Buscar no terminal", "buscar") { [weak self] in self?.buscar(id) }
        if h.tipo != "shell" { item("Mostrar a conversa", "conversa.alternar") { [weak self] in self?.mostrar(.conversa, em: id) } }
        menu.addItem(.separator())
        if flutuante?.id == id {
            item("Esconder", "flutuante") { [weak self] in self?.alternarFlutuante() }
        } else {
            item("Dividir à direita", "dividir.direita") { [weak self] in self?.focouTerminal(id); self?.dividir(.direita) }
            item("Dividir para baixo", "dividir.baixo") { [weak self] in self?.focouTerminal(id); self?.dividir(.baixo) }
            if Divisao.folhas(atual.raiz).count > 1 { item("Tirar da divisão", "dividir.fechar") { [weak self] in self.map { $0.tirarPainel(Divisao.folhaComAba($0.atual.raiz, id)) } } }
        }
        menu.addItem(.separator())
        item("Fechar") { [weak self] in self?.fechar(id) }
        return menu
    }
}
