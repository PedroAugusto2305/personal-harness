import MetisNucleo
import SwiftUI

/// O PR do branch no GitHub, pelo `gh` já logado: estado, checks e revisão, com o que dá para fazer. Sem PR, só
/// fora do branch padrão: abrir um pelo formulário ou pedir ao agente.
struct CaixaDoPR: View {
    let estado: EstadoApp
    let raiz: String
    let git: EstadoDoGit
    @Environment(\.tema) private var tema
    @State private var github: EstadoDoGitHub?
    @State private var refs: RefsDoGit?
    @State private var formulario: Formulario?
    @State private var metodo = "rebase"
    @State private var fazendo: String?
    @State private var erro: String?

    private struct Formulario { var titulo: String; var corpo = ""; var rascunho = false; var base: String }
    private struct Quem: Hashable { let raiz: String; let branch: String? }

    var body: some View {
        Group {
            if let github, github.gh, let repo = github.repo {
                if let pr = github.pr, pr.estado == "OPEN" { caixa { aberto(pr) } }
                else if let pr = github.pr, pr.estado == "MERGED" { caixa { juntado(pr) } }
                else if let branch = git.branch, let padrao = refs?.padrao, branch != padrao, git.upstream != nil || git.ahead > 0 || git.ultimo_commit != nil { caixa { semPR(repo, branch, padrao) } }
            }
        }
        // Trocou de branch na mesma pasta: o PR mostrado era o do branch anterior.
        .task(id: Quem(raiz: raiz, branch: git.branch)) {
            (github, formulario, erro) = (nil, nil, nil)
            refs = try? await estado.nucleo?.refs(raiz)
            while !Task.isCancelled {
                await ler()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func caixa<C: View>(@ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            conteudo()
            if let erro { SaidaDeErro(texto: erro) { BotaoDeTexto(texto: "fechar", cor: "mut") { self.erro = nil } } }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 12).padding(.top, 12)
    }

    private func ler() async {
        guard let lido = try? await estado.nucleo?.github(raiz), !Task.isCancelled else { return }
        if lido != github { github = lido }
    }

    private func fazer(_ nome: String, _ feito: String? = nil, _ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo = estado.nucleo, fazendo == nil else { return }
        (fazendo, erro) = (nome, nil)
        Task {
            do {
                try await acao(nucleo)
                if let feito { estado.avisarAqui(feito) }
                await ler()
            } catch { erro = error.localizedDescription }
            fazendo = nil
        }
    }

    private func titulo(_ pr: PullRequest, _ selo: String, _ cor: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button { if let url = URL(string: pr.url) { estado.abrirLink(url) } } label: {
                Text("#\(pr.numero) \(pr.titulo)").font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).multilineTextAlignment(.leading).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain).help("Abrir no navegador da MÊTIS")
            Spacer(minLength: 4)
            Text(selo).font(.metis(11, .medium)).foregroundStyle(tema.cor(cor)).padding(.horizontal, 8).padding(.vertical, 2.5).background(tema.cor(cor).opacity(0.15), in: Capsule())
        }
    }

    private func aberto(_ pr: PullRequest) -> some View {
        Group {
            titulo(pr, pr.rascunho ? "rascunho" : "aberto", pr.rascunho ? "mut" : "run")
            VStack(alignment: .leading, spacing: 5) {
                Text("\(pr.cabeca) → \(pr.base)").font(.metisMono(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 10) {
                    if pr.checks.falhou > 0 { sinal("xmark.circle.fill", "\(pr.checks.falhou)", "err", "checks que falharam") }
                    if pr.checks.pendente > 0 { sinal("clock", "\(pr.checks.pendente)", "wait", "checks rodando") }
                    if pr.checks.ok > 0 { sinal("checkmark.circle.fill", "\(pr.checks.ok)", "run", "checks que passaram") }
                    if pr.revisao == "APPROVED" { sinal("person.fill.checkmark", "aprovado", "run", "Revisão aprovada") }
                    if pr.revisao == "CHANGES_REQUESTED" { sinal("person.fill.xmark", "pediram mudanças", "err", "Alguém pediu mudanças na revisão") }
                }
                if pr.conflita { Text("Conflita com o \(pr.base).").font(.metis(12)).foregroundStyle(tema.cor("err")) }
            }
            HStack(spacing: 8) {
                if pr.rascunho {
                    Button("Pronto para revisão") { fazer("pronto", "O PR saiu do rascunho.") { try await $0.prPronto(raiz, pr.numero) } }.buttonStyle(BotaoMetis(papel: .normal))
                } else {
                    BotaoConfirmado(rotulo: fazendo == "juntar" ? "Juntando…" : "Juntar", confirmar: "Confirmar: juntar no \(pr.base)", papel: .normal) {
                        fazer("juntar", "PR #\(pr.numero) juntado no \(pr.base).") { try await $0.juntarPR(raiz, pr.numero, metodo: metodo) }
                    }
                    .disabled(pr.conflita).help(pr.checks.falhou > 0 ? "Há checks falhando" : "Juntar no \(pr.base) por \(metodo)")
                }
                Spacer(minLength: 0)
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Mais ações do PR", tamanho: 26) {
                    if !pr.rascunho { Picker("Juntar por", selection: $metodo) { ForEach(["rebase", "squash", "merge"], id: \.self) { Text($0) } }.pickerStyle(.inline) }
                    Section("Revisar com IA, só de leitura") {
                        Button("Claude") { revisar("claude") }
                        Button("Codex") { revisar("codex") }
                    }
                }
            }
            .disabled(fazendo != nil)
            if pr.checks.falhou > 0 {
                Button(fazendo == "checks" ? "Juntando os logs…" : "Mandar os checks falhos ao agente") {
                    fazer("checks") { nucleo in estado.terminais.pedirAoAgente(try await nucleo.pedidoDosChecks(raiz), em: raiz) }
                }
                .buttonStyle(BotaoMetis(papel: .primario)).disabled(fazendo != nil).help("Junta os logs dos checks que falharam e manda ao agente da worktree, para achar a causa e corrigir")
            }
        }
    }

    private func sinal(_ simbolo: String, _ texto: String, _ cor: String, _ ajuda: String) -> some View {
        Label(texto, systemImage: simbolo).labelStyle(Junto()).font(.metis(12)).foregroundStyle(tema.cor(cor)).help(ajuda)
    }

    private func revisar(_ cli: String) {
        fazer("revisao", "A revisão abriu num terminal novo, só de leitura.") { nucleo in
            let sessao = try await nucleo.revisarPR(raiz, cli: cli)
            estado.sessoes[sessao.id] = sessao
            estado.terminais.selecionar(sessao.id, lugar: raiz)
        }
    }

    private func juntado(_ pr: PullRequest) -> some View {
        Group {
            titulo(pr, "juntado", "acct")
            Text("Este branch já entrou no \(pr.base).").font(.metis(12)).foregroundStyle(tema.cor("mut"))
        }
    }

    @ViewBuilder
    private func semPR(_ repo: String, _ branch: String, _ padrao: String) -> some View {
        if let f = formulario {
            let form = Binding(get: { formulario ?? f }, set: { formulario = $0 })
            TextField("Título", text: form.titulo).textFieldStyle(.plain).font(.metis(13, .medium)).campo(tema)
            TextField("O que mudou, por quê e como testar", text: form.corpo, axis: .vertical).textFieldStyle(.plain).font(.metis(12.5)).lineLimit(4...12).campo(tema)
            HStack {
                Picker("para", selection: form.base) { ForEach((refs?.branches ?? [padrao]).filter { $0 != branch }, id: \.self) { Text($0) } }.controlSize(.small).fixedSize()
                Spacer()
                Toggle("rascunho", isOn: form.rascunho).toggleStyle(.checkbox).controlSize(.small)
            }
            .font(.metis(12)).foregroundStyle(tema.cor("mut"))
            HStack(spacing: 8) {
                Button(fazendo == "criar" ? "Abrindo…" : "Abrir PR") {
                    fazer("criar") { nucleo in
                        let pr = try await nucleo.criarPR(raiz, titulo: f.titulo.trimmingCharacters(in: .whitespaces), corpo: f.corpo, base: f.base, rascunho: f.rascunho)
                        formulario = nil
                        estado.avisarAqui("PR #\(pr.numero) aberto.")
                    }
                }
                .buttonStyle(BotaoMetis(papel: .primario)).disabled(fazendo != nil || f.titulo.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancelar") { formulario = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
            }
        } else {
            HStack(spacing: 8) {
                Text("Sem PR em \(repo)").font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                BotaoDeTexto(texto: "Pedir ao agente") {
                    let receita = estado.ajustes?.receita_pr?.nadaSeVazio ?? "Abra um pull request deste branch para o {base} com o gh: título curto no padrão dos commits recentes e corpo com o que mudou, o porquê e como testar. Se o branch não subiu, suba antes. Me devolva o link."
                    estado.terminais.pedirAoAgente(receita.replacingOccurrences(of: "{base}", with: padrao).replacingOccurrences(of: "{branch}", with: branch), em: raiz)
                }
                .help("O agente da worktree escreve o título e o texto e abre o PR com o gh (a receita fica em Ajustes → Git)")
                Button("Criar PR") { formulario = Formulario(titulo: git.ultimo_commit?.assunto ?? "", base: padrao) }.buttonStyle(BotaoMetis(papel: .normal))
            }
        }
    }
}
