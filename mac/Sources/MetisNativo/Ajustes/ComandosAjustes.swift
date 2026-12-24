import MetisNucleo
import SwiftUI

/// Comandos salvos: os do shell e os prompts que você repete, em todos os projetos ou só num.
struct ComandosAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    /// O comando em edição; id vazio: um novo.
    @State private var editando: ComandoSalvo?
    @State private var salvando = false
    @State private var erro: String?

    private var grupos: [(projeto: String?, lista: [ComandoSalvo])] {
        Dictionary(grouping: estado.comandos, by: \.projeto).map { ($0.key, $0.value) }.sorted { a, b in
            guard let x = a.projeto else { return true }
            guard let y = b.projeto else { return false }
            return nome(x).localizedStandardCompare(nome(y)) == .orderedAscending
        }
    }

    private func nome(_ caminho: String) -> String { estado.projetos.first { $0.path == caminho }?.name ?? Formato.caminhoCurto(caminho) }

    var body: some View {
        let tecla = AtalhosEstado.casa.rotulo("comandos")
        Pagina {
            Cabecalho(titulo: "Comandos salvos", texto: "Comandos do shell e prompts que você repete, para rodar \(tecla.isEmpty ? "pelo salto rápido" : "com \(tecla) ou pelo salto rápido"). Cada um vale em todos os projetos ou só num; ficam em ~/.harness/comandos.json.")
                .acende("Comandos salvos")
            if let erro { CaixaDeErro(texto: erro) }
            if editando?.id == "" { formulario.padding(.bottom, 16) } else {
                Button { editando = ComandoSalvo(projeto: estado.terminais.lugarAtual?.projeto.path) } label: { Label("Novo comando", systemImage: "plus").labelStyle(Junto()) }
                    .buttonStyle(BotaoMetis(papel: .primario)).padding(.bottom, 18)
            }
            if estado.comandos.isEmpty, editando == nil { ColunaVazia(simbolo: "terminal", texto: "Nenhum comando salvo ainda. Guarde aqui o que você digita toda hora: rodar os testes, subir o servidor, o pedido de revisão que vai para o agente.") }
            ForEach(grupos, id: \.projeto) { grupo in
                Bloco(titulo: grupo.projeto.map(nome) ?? "Todos os projetos") {
                    Cartao {
                        ForEach(grupo.lista) { c in
                            if editando?.id == c.id { formulario.padding(.vertical, 12) } else { linha(c, ultima: c.id == grupo.lista.last?.id) }
                        }
                    }
                }
            }
        }
    }

    private func linha(_ c: ComandoSalvo, ultima: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: c.prompt ? "text.bubble" : "terminal").font(.system(size: 13)).foregroundStyle(tema.cor("mut")).frame(width: 20).help(c.prompt ? "Prompt para o agente" : "Comando do shell")
            VStack(alignment: .leading, spacing: 3) {
                Text(c.nome).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                Text(c.texto).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(2).help(c.texto)
            }
            Spacer(minLength: 0)
            Button("Rodar") { estado.rodar(c) }.buttonStyle(BotaoMetis(papel: .normal))
            BotaoDeSimbolo(simbolo: "pencil", ajuda: "Editar \(c.nome)", tamanho: 26) { erro = nil; editando = c }
            BotaoConfirmado(rotulo: "Apagar", confirmar: "Apagar mesmo") { estado.pedir { try await $0.apagarComando(c.id) } }
        }
        .padding(.vertical, 10).acende(c.nome)
        .overlay(alignment: .bottom) { if !ultima { Rectangle().fill(tema.hair).frame(height: 1) } }
    }

    @ViewBuilder
    private var formulario: some View {
        if let c = editando {
            let campo = Binding(get: { editando ?? c }, set: { editando = $0 })
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    LinhaDeTexto(dica: "Nome, ex.: Rodar os testes", texto: campo.nome)
                    Escolha(nome: "Tipo", opcoes: [("comando", "Comando do shell"), ("prompt", "Prompt para o agente")], escolhida: campo.tipo)
                    Escolha(nome: "Onde vale", opcoes: [("", "Todos os projetos")] + estado.projetos.map { ($0.path, "Só em \($0.name)") }, escolhida: Binding(get: { c.projeto ?? "" }, set: { editando?.projeto = $0.nadaSeVazio }))
                }
                CampoLongo(dica: c.prompt ? "O pedido, como você mandaria na barra de entrada" : "ex.: cd core && uv run pytest -q", texto: campo.texto, altura: c.prompt ? 110 : 70, mono: !c.prompt)
                Text(c.prompt ? "Vai para a barra de entrada do agente em foco, para você revisar e mandar." : "Roda no shell em foco; sem shell aberto na worktree, abre um.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                HStack(spacing: 8) {
                    Button(salvando ? "Salvando…" : "Salvar", action: salvar).buttonStyle(BotaoMetis(papel: .primario)).disabled(!c.pronto || salvando)
                    Button("Cancelar") { editando = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
            }
            .onExitCommand { editando = nil }
        }
    }

    private func salvar() {
        guard let c = editando, c.pronto, let nucleo = estado.nucleo else { return }
        salvando = true
        erro = nil
        Task {
            defer { salvando = false }
            do {
                _ = try await nucleo.gravarComando(c)
                editando = nil
            } catch { erro = error.localizedDescription }
        }
    }
}
