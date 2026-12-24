import AppKit
import MetisNucleo
import SwiftUI

/// Skills: as que o Claude e o Codex enxergam, a da MÊTIS e como trazer outra.
struct SkillsAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var skills: [Skill]?
    @State private var daMetis: SkillDaMetis?
    @State private var verTexto = false
    @State private var busca = ""
    @State private var origem = ""
    @State private var destino = DestinoDaSkill.claude
    @State private var substituir = false
    @State private var ocupada: String?
    @State private var resultado = Resultado()
    @State private var apagando: String?

    private var raiz: String { estado.terminais.lugar }

    var body: some View {
        let lista = Skill.filtrar(skills ?? [], busca)
        Pagina {
            Cabecalho(titulo: "Skills", texto: "As skills que o Claude Code e o Codex enxergam: as suas (em ~/.claude/skills, ~/.codex/skills e nas pastas de cada conta) e as do projeto \(raiz.isEmpty ? "em foco" : estado.terminais.rotuloDoLugar). Cada uma é uma pasta com um SKILL.md.")
            FaixaDeResultado(resultado: resultado)
            Cartao {
                if let m = daMetis {
                    Linha(titulo: "Skill da MÊTIS", detalhe: "Ensina o Claude e o Codex a usar o comando metis e a central de MCP: Brain, tarefas, lembretes, worktrees e sessões. \(m.onde)") {
                        HStack(spacing: 8) {
                            Button(verTexto ? "Esconder o texto" : "Ver o texto") { verTexto.toggle() }.buttonStyle(BotaoMetis(papel: .fantasma))
                            Button(ocupada == "metis" ? "Instalando…" : m.instalada.claude && m.instalada.codex ? "Atualizar" : "Instalar nos dois") {
                                fazer("metis") { nucleo in
                                    daMetis = try await nucleo.instalarSkillDaMetis()
                                    return "Skill da MÊTIS instalada no Claude e no Codex."
                                }
                            }
                            .buttonStyle(BotaoMetis(papel: .normal)).disabled(ocupada != nil)
                        }
                    }
                    if verTexto {
                        ScrollView { Text(m.texto).font(.metisMono(11.5)).foregroundStyle(tema.cor("mut")).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12) }
                            .frame(height: 260).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 9)).padding(.vertical, 10)
                    }
                }
                instalar
            }
            HStack(spacing: 12) {
                LinhaDeTexto(dica: "Buscar skill pelo nome ou pelo que ela faz", texto: $busca).frame(maxWidth: 420)
                if let skills { Text(lista.count == skills.count ? Texto.plural(skills.count, "skill", "skills") : "\(lista.count) de \(skills.count)").font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
                Spacer()
            }
            .padding(.bottom, 12)
            if skills == nil { Text("Lendo as skills…").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
            if skills?.isEmpty == true { ColunaVazia(simbolo: "puzzlepiece.extension", texto: "Nenhuma skill ainda. Crie uma pasta em ~/.claude/skills com um SKILL.md, ou em .claude/skills dentro do projeto, e ela aparece aqui.") }
            if skills?.isEmpty == false, lista.isEmpty { Text("Nenhuma skill com “\(busca)”.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
            if !lista.isEmpty { Cartao { LazyVStack(spacing: 0) { ForEach(lista) { linha($0, ultima: $0.id == lista.last?.id) } } } }
        }
        .task(id: "\(raiz)|\(estado.nucleo == nil)") { await ler() }
    }

    private var instalar: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Instalar uma skill").font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                Text("De um repositório git (https), de uma pasta ou de um .zip. A MÊTIS acha cada pasta com SKILL.md e copia; nada é executado.").font(.metis(12)).foregroundStyle(tema.cor("mut"))
            }
            HStack(spacing: 8) {
                LinhaDeTexto(dica: "https://github.com/… ou ~/Downloads/skill.zip", texto: $origem, mono: true, aoEnviar: trazer)
                BotaoDeSimbolo(simbolo: "folder", ajuda: "Escolher uma pasta ou um .zip", tamanho: 28) { escolher() }
                Escolha(nome: "Onde instalar", opcoes: DestinoDaSkill.allCases.filter { $0 != .projeto || !raiz.isEmpty }.map { ($0, $0.onde) }, escolhida: $destino)
                Button(ocupada == "instalar" ? "Instalando…" : "Instalar", action: trazer).buttonStyle(BotaoMetis(papel: .primario)).disabled(origem.vazio || ocupada != nil)
            }
            Toggle("Substituir a que tiver o mesmo nome", isOn: $substituir).toggleStyle(.checkbox).font(.metis(12)).foregroundStyle(tema.cor("mut"))
        }
        .padding(.vertical, 12).acende("Instalar uma skill")
    }

    private func linha(_ s: Skill, ultima: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(s.nome).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                    Text(s.origem).font(.metis(11)).foregroundStyle(tema.cor(s.origem == "projeto" ? "acct" : "fnt"))
                }
                if let d = s.descricao?.nadaSeVazio { Text(d).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineLimit(2).help(d) }
                Text(Formato.caminhoCurto(s.pasta)).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if apagando == s.id {
                Button("Mandar para a Lixeira") { apagando = nil; fazer(s.id) { try await $0.apagarSkill(s, raiz: raiz); return "\(s.nome) foi para a Lixeira." } }.buttonStyle(BotaoMetis(papel: .perigo))
                Button("Cancelar") { apagando = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
            } else if ocupada == s.id { ProgressView().controlSize(.small) } else {
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "O que fazer com \(s.nome)") {
                    Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: s.arquivo)]) }
                    if let d = s.destino {
                        if s.doGit { Button("Buscar a versão nova no git") { fazer(s.id) { try await $0.atualizarSkill(s, raiz: raiz) ? "\(s.nome) atualizada." : "\(s.nome) já estava em dia." } } }
                        Button("Copiar \(d.outro.onde.replacingOccurrences(of: "no ", with: "para o "))") { fazer(s.id) { try await $0.copiarSkill(s, para: d.outro, raiz: raiz); return "\(s.nome) copiada \(d.outro.onde.replacingOccurrences(of: "no ", with: "para o "))." } }
                        Button("Exportar um .zip em Downloads") { fazer(s.id) { "Zip em \(Formato.caminhoCurto(try await $0.exportarSkill(s, raiz: raiz)))." } }
                        Divider()
                        Button("Apagar…", role: .destructive) { apagando = s.id }
                    }
                }
                .disabled(ocupada != nil)
            }
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { if !ultima { Rectangle().fill(tema.hair).frame(height: 1) } }
    }

    private func ler() async {
        guard let nucleo = estado.nucleo else { return }
        async let m = try? nucleo.skillDaMetis()
        do { skills = try await nucleo.skills(raiz) } catch { if !Task.isCancelled { resultado = Resultado(erro: error.localizedDescription) } }
        daMetis = await m
    }

    private func trazer() {
        guard !origem.vazio, ocupada == nil else { return }
        fazer("instalar") { nucleo in
            let frase = try await nucleo.instalarSkill(origem.trimmingCharacters(in: .whitespaces), em: destino, raiz: raiz, substituir: substituir)
            origem = ""
            return frase
        }
    }

    private func escolher() {
        let painel = NSOpenPanel()
        painel.canChooseDirectories = true
        painel.allowedContentTypes = [.zip, .folder]
        painel.prompt = "Escolher"
        if painel.runModal() == .OK, let url = painel.url { origem = Formato.caminhoCurto(url.path) }
    }

    private func fazer(_ quem: String, _ acao: @escaping @MainActor (Nucleo) async throws -> String) {
        guard let nucleo = estado.nucleo else { return }
        ocupada = quem
        resultado = Resultado()
        Task {
            do {
                resultado = Resultado(feito: try await acao(nucleo))
                await ler()
            } catch { resultado = Resultado(erro: error.localizedDescription) }
            ocupada = nil
        }
    }
}
