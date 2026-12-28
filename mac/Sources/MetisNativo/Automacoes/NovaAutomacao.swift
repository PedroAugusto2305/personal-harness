import AppKit
import MetisNucleo
import SwiftUI

/// Os quatro jeitos de começar: do zero, por uma frase, trazendo do n8n ou de uma estratégia pronta. A frase e o n8n viram
/// uma proposta por cima do canvas; nada entra no rascunho sem o Pedro aplicar.
struct NovaAutomacao: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    @Environment(\.dismiss) private var fechar
    @Environment(\.tema) private var tema
    @State private var nome = ""
    @State private var frase = ""
    @State private var json = ""
    @State private var conta = ""
    @State private var fluxos: [Nucleo.FluxoDoN8n]?
    @State private var fluxo = ""
    @State private var estrategia = ""
    @State private var parametros = JSONEmOrdem.Campos()
    @State private var tarefa: Task<Void, Never>?
    @State private var lendoFluxos = false
    @State private var erro: String?
    @FocusState private var foco: Bool

    private var jeito: AutomacoesEstado.JeitoDeCriar { a.criando ?? .nome }
    private var ocupado: Bool { tarefa != nil }
    private var contas: [ContaDeConector] { estado.conectores.filter { $0.kind == "mcp" } }
    private var escolhida: EstrategiaDeAgentes? { a.estrategias.first { $0.id == estrategia } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Nova automação").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
            Segmentado(opcoes: [(.nome, "Do zero"), (.frase, "Por uma frase"), (.n8n, "Do n8n"), (.estrategia, "Estratégia pronta")], escolhida: Binding(get: { jeito }, set: { a.criando = $0; erro = nil })).disabled(ocupado)
            Group {
                switch jeito {
                case .nome: doZero
                case .frase: porFrase
                case .n8n: doN8n
                case .estrategia: daEstrategia
                }
            }
            .disabled(ocupado)
            if let erro { CaixaDeErro(texto: erro) }
            HStack(spacing: 8) {
                if ocupado { ProgressView().controlSize(.small); if jeito == .frase { Text("O Claude está montando. Costuma levar menos de um minuto.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) } }
                Spacer()
                Button("Cancelar") { tarefa?.cancel(); fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button(ocupado ? rotulos.1 : rotulos.0, action: criar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command).disabled(ocupado || !pronto)
            }
        }
        .padding(26).frame(width: 560).background(tema.cor("side"))
        .onAppear {
            foco = true
            conta = contas.first?.id ?? ""
            escolher(a.estrategia ?? a.estrategias.first?.id ?? "")
        }
        .onChange(of: a.estrategias.count) { if estrategia.isEmpty { escolher(a.estrategia ?? a.estrategias.first?.id ?? "") } }
        .onDisappear { tarefa?.cancel(); a.estrategia = nil }
    }

    private func explicar(_ t: String) -> some View { Text(t).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }

    // MARK: Os jeitos

    private var doZero: some View {
        Rotulado(rotulo: "Nome", texto: "Nasce como rascunho, com o gatilho na mão. Nada roda até você publicar.") { TextField("Ex.: Bom dia do kanban", text: $nome).textFieldStyle(.plain).font(.metis(13)).foregroundStyle(tema.cor("tx")).focused($foco).onSubmit(criar).campo(tema) }
    }

    private var porFrase: some View {
        VStack(alignment: .leading, spacing: 12) {
            explicar("Diga o que ela faz, quando começa e onde chega o resultado. O Claude monta com os seus conectores e agentes, e você vê a proposta antes de aplicar.")
            CampoLongo(dica: "Toda segunda às 8h, ler as tarefas atrasadas do ClickUp, pedir ao Claude um resumo por cliente e mandar na minha DM do Slack", texto: $frase, altura: 104).focused($foco)
        }
    }

    private var doN8n: some View {
        VStack(alignment: .leading, spacing: 12) {
            explicar("Cole o JSON de um workflow. A MÊTIS traduz nó a nó; o que não tem igual (webhook, HTTP solto, nó de IA) entra marcado para revisar. As credenciais não vêm junto.")
            CampoLongo(dica: #"{"name": "…", "nodes": […], "connections": {…}}"#, texto: $json, altura: 130, mono: true)
            HStack(spacing: 8) {
                BotaoDeTexto(texto: "Abrir um arquivo…", acao: abrirArquivo)
                if !contas.isEmpty {
                    Text("ou ler de uma conta ligada:").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                    Picker("Conta", selection: $conta) { ForEach(contas) { Text($0.name).tag($0.id) } }.labelsHidden().fixedSize().onChange(of: conta) { (fluxos, fluxo) = (nil, "") }
                    if let fluxos {
                        if fluxos.isEmpty { Text("Nenhum workflow nela.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
                        else { Picker("Workflow", selection: $fluxo) { ForEach(fluxos) { Text($0.ativo ? "\($0.nome) · ativo" : $0.nome).tag($0.id) } }.labelsHidden() }
                    } else { Button(lendoFluxos ? "Lendo…" : "Ver workflows", action: lerFluxos).buttonStyle(BotaoMetis(papel: .normal)).disabled(lendoFluxos || conta.isEmpty) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var daEstrategia: some View {
        VStack(alignment: .leading, spacing: 16) {
            if a.estrategias.isEmpty { ProgressView().controlSize(.small) }
            VStack(spacing: 2) {
                ForEach(a.estrategias) { s in
                    let ligada = s.id == estrategia
                    ComMouse { sobre in
                        Button { escolher(s.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: s.simbolo).font(.system(size: 14)).foregroundStyle(tema.cor(ligada ? "acct" : "mut")).frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.nome).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                                    Text(s.descricao).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 11).padding(.vertical, 8).background(ligada ? tema.cor("acc").opacity(0.14) : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
                    }
                }
            }
            if let s = escolhida { ForEach(s.parametros) { parametro($0) } }
        }
    }

    @ViewBuilder
    private func parametro(_ p: EstrategiaDeAgentes.Parametro) -> some View {
        let texto = Binding(get: { parametros[p.id]?.corrido ?? "" }, set: { parametros[p.id] = .texto($0) })
        switch p.tipo {
        case "cli": Rotulado(rotulo: p.rotulo) { Segmentado(opcoes: [("claude", "Claude"), ("codex", "Codex")], escolhida: texto).fixedSize() }
        case "numero":
            Rotulado(rotulo: p.rotulo) {
                Stepper(value: Binding(get: { Int(parametros[p.id]?.numero ?? 0) }, set: { parametros[p.id] = .numero(Double($0)) }), in: 1...50) { Text("\(Int(parametros[p.id]?.numero ?? 0))").font(.metis(13)).monospacedDigit().foregroundStyle(tema.cor("tx")) }.fixedSize()
            }
        case "pasta":
            Rotulado(rotulo: p.rotulo) { HStack(spacing: 8) { LinhaDeTexto(dica: "~/metis/worktrees/projeto/tarefa", texto: texto, mono: true); Button("Escolher…") { if let c = escolherPasta() { texto.wrappedValue = c } }.buttonStyle(BotaoMetis(papel: .normal)) } }
        default: Rotulado(rotulo: p.rotulo) { CampoLongo(dica: "", texto: texto, altura: 62) }
        }
    }

    // MARK: Criar

    private var rotulos: (String, String) {
        switch jeito { case .nome: ("Criar", "Criando…"); case .frase: ("Montar a proposta", "Montando…"); case .n8n: ("Traduzir", "Traduzindo…"); case .estrategia: ("Criar o rascunho", "Criando…") }
    }
    private func limpo(_ t: String) -> String { t.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var pronto: Bool { switch jeito { case .nome: !limpo(nome).isEmpty; case .frase: limpo(frase).count >= 3; case .n8n: !limpo(json).isEmpty || !fluxo.isEmpty; case .estrategia: escolhida != nil } }

    private func escolher(_ id: String) {
        estrategia = id
        parametros = [:]
        for p in escolhida?.parametros ?? [] { parametros[p.id] = p.padrao }
    }

    private func criar() {
        guard pronto, !ocupado, let nucleo = estado.nucleo else { return }
        erro = nil
        tarefa = Task {
            defer { tarefa = nil }
            do {
                switch jeito {
                case .nome: try await a.criar(limpo(nome))
                case .frase:
                    let p = try await nucleo.proporAutomacao(limpo(frase))
                    try Task.checkCancellation()
                    try await a.criar(p.nome.nadaSeVazio ?? String(limpo(frase).prefix(60)), com: p)
                case .n8n:
                    let p: PropostaDeAutomacao
                    if limpo(json).isEmpty { p = try await nucleo.importarDoN8n(conta: conta, fluxo: fluxo) } else {
                        guard let j = JSONEmOrdem.ler(Data(json.utf8)), j.campos != nil else { erro = "Isso não é o JSON de um workflow. No n8n, abra o menu … e escolha Download, ou selecione tudo no canvas e copie."; return }
                        p = try await nucleo.importarDoN8n(j)
                    }
                    try Task.checkCancellation()
                    try await a.criar(p.nome.nadaSeVazio ?? "Do n8n", com: p)
                case .estrategia: try await a.criarDaEstrategia(estrategia, parametros)
                }
                fechar()
            } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
    }

    private func lerFluxos() {
        guard let nucleo = estado.nucleo else { return }
        (lendoFluxos, erro) = (true, nil)
        Task { defer { lendoFluxos = false }; do { let r = try await nucleo.fluxosDoN8n(conta); (fluxos, fluxo) = (r, r.first?.id ?? "") } catch { erro = error.localizedDescription } }
    }

    private func abrirArquivo() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let u = p.url else { return }
        do { json = try String(contentsOf: u, encoding: .utf8) } catch { erro = error.localizedDescription }
    }

    private func escolherPasta() -> String? {
        let p = NSOpenPanel()
        (p.canChooseDirectories, p.canChooseFiles) = (true, false)
        return p.runModal() == .OK ? p.url?.path : nil
    }
}
