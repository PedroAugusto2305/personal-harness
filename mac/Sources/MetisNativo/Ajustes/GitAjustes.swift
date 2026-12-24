import MetisNucleo
import SwiftUI

/// Git: as receitas do que o agente da worktree faz (o commit e o PR), quem abre quando não há agente, a assinatura e
/// o editor externo.
struct GitAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var rascunhos: [String: String] = [:]
    @State private var config: ConfigDoGit?
    @State private var editores: [EditorExterno] = []

    private static let receitas = [
        ("receita_commit", "Commit (nada marcado)", "O que o agente da worktree recebe em “Pedir ao agente” quando nada está marcado."),
        ("receita_commit_marcado", "Commit (só o marcado)", "O mesmo, quando há arquivos marcados: o commit é só deles."),
        ("receita_pr", "Pull request", "“Pedir ao agente” no cartão do PR. {base} vira o branch de destino; {branch}, o desta worktree."),
    ]

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Git", texto: "O commit e o PR escritos por IA são feitos pelo agente da worktree, no terminal dele. Aqui ficam as receitas: o pedido que ele recebe em cada ação. Elas valem para todos os projetos.")
            Cartao {
                Linha(titulo: "Agente do git", detalhe: "Quem abre quando a worktree não tem um Claude ou um Codex aberto.") {
                    Segmentado(opcoes: [("claude", "Claude Code"), ("codex", "Codex")], escolhida: Binding(get: { estado.ajustes?.agente_git?.nadaSeVazio ?? "claude" }, set: { estado.gravarAjustes(["agente_git": $0]) }))
                }
                LinhaDeChave(titulo: "Assinar os commits", detalhe: textoDaAssinatura, ligada: Binding(get: { config?.assinar == true }, set: { sim in estado.pedir { config = try await $0.assinarCommits(sim) } })).disabled(config == nil)
                Linha(titulo: "Editor externo", detalhe: "O “Abrir no editor” do painel de mudanças abre a worktree nele.", ultima: true) {
                    Escolha(nome: "Editor externo", opcoes: [("", "Nenhum")] + editores.map { ($0.id, $0.nome) }, escolhida: Binding(get: { estado.ajustes?.editor_externo ?? "" }, set: { estado.gravarAjustes(["editor_externo": $0]) }))
                }
            }
            Bloco(titulo: "Receitas") { ForEach(Self.receitas, id: \.0) { receita($0.0, $0.1, $0.2) } }
        }
        .task(id: estado.nucleo == nil) {
            guard let nucleo = estado.nucleo else { return }
            async let c = try? nucleo.configDoGit()
            async let e = try? nucleo.editores()
            config = await c
            editores = await e ?? []
        }
    }

    private var textoDaAssinatura: String {
        guard let c = config else { return "Lendo o git…" }
        let chave = c.tem_chave == true ? "com chave definida" : "sem user.signingkey: defina a chave antes"
        return "git config --global commit.gpgsign (\(c.formato ?? "openpgp"), \(chave)). Autor: \(c.nome?.nadaSeVazio ?? "sem nome") <\(c.email?.nadaSeVazio ?? "sem e-mail")>"
    }

    private func receita(_ chave: String, _ titulo: String, _ dica: String) -> some View {
        let gravada = [("receita_commit", estado.ajustes?.receita_commit), ("receita_commit_marcado", estado.ajustes?.receita_commit_marcado), ("receita_pr", estado.ajustes?.receita_pr)].first { $0.0 == chave }?.1 ?? ""
        let rascunho = rascunhos[chave], mudou = rascunho != nil && rascunho != gravada
        return Cartao {
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titulo).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                    Text(dica).font(.metis(12)).foregroundStyle(tema.cor("mut"))
                }
                .acende(titulo)
                CampoLongo(dica: titulo, texto: Binding(get: { rascunho ?? gravada }, set: { rascunhos[chave] = String($0.prefix(4000)) }), altura: 104)
                HStack(spacing: 8) {
                    Button("Salvar") { gravar(chave, rascunho ?? "") }.buttonStyle(BotaoMetis(papel: mudou ? .primario : .normal)).disabled(!mudou || (rascunho ?? "").vazio)
                    if mudou { Button("Desfazer") { rascunhos[chave] = nil }.buttonStyle(BotaoMetis(papel: .fantasma)) }
                    Spacer()
                    BotaoDeTexto(texto: "Voltar ao texto da MÊTIS", cor: "mut") { gravar(chave, "") }
                }
            }
            .padding(.vertical, 10)
        }
    }

    /// Vazio volta ao texto que vem com a MÊTIS.
    private func gravar(_ chave: String, _ texto: String) {
        estado.pedir { nucleo in
            estado.aplicarAjustes(try await nucleo.gravarAjustes([chave: texto]))
            rascunhos[chave] = nil
        }
    }
}
