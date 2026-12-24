import AppKit
import MetisNucleo
import SwiftUI

/// Agentes e avisos: como o Claude e o Codex abrem, e quando a MÊTIS chama você. Tudo mora no núcleo: vale para as
/// duas MÊTIS.
struct AgentesAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    /// O volume enquanto o controle é arrastado: só grava ao soltar.
    @State private var volume: Double?

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Agentes e avisos", texto: "Como o Claude Code e o Codex abrem aqui, e quando a MÊTIS chama você. As mudanças valem para as sessões abertas depois; as que já estão abertas seguem como nasceram.")
            if let a = estado.ajustes {
                Bloco(titulo: "Modo de permissão das sessões novas") {
                    HStack(alignment: .top, spacing: 14) {
                        permissao("claude", "Claude Code", a.permissao_claude)
                        permissao("codex", "Codex", a.permissao_codex)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                sessoes(a)
                if let avisos = a.avisos { Bloco(titulo: "Avisos") { cartaoDosAvisos(avisos) } }
            } else { Text("Lendo os ajustes do núcleo…").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
        }
    }

    private func permissao(_ cli: String, _ nome: String, _ valor: String?) -> some View {
        let atual = ModoDePermissao(rawValue: valor ?? "") ?? .padrao
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                IconeDoTipo(tipo: cli)
                Text(nome).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
            }
            .padding(.horizontal, 10).padding(.bottom, 6)
            ForEach(ModoDePermissao.allCases, id: \.self) { m in
                Button { estado.gravarAjustes(["permissao_\(cli)": m.rawValue]) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: m == atual ? "largecircle.fill.circle" : "circle").font(.system(size: 14)).foregroundStyle(tema.cor(m == atual ? "acc" : "fnt")).padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.rotulo).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                            Text(m.dica(cli)).font(.metis(12)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8).background(m == atual ? tema.cor("acc").opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(m == atual ? .isSelected : [])
            }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sessoes(_ a: Ajustes) -> some View {
        Cartao {
            LinhaDeChave(titulo: "Confiar nas pastas da MÊTIS", detalhe: "Os projetos e as worktrees dela entram como confiáveis antes de a CLI abrir, e o “Do you trust this folder?” não trava cada worktree nova. Só essas pastas, nunca uma qualquer.",
                         ligada: Binding(get: { a.confiar_pastas ?? false }, set: { estado.gravarAjustes(["confiar_pastas": $0]) }))
            Linha(titulo: "Manter o Mac acordado", detalhe: "O Mac não dorme por inatividade (a tela pode apagar). “Com agente” vale enquanto um agente ou uma automação trabalha.") {
                Segmentado(opcoes: [("nunca", "Nunca"), ("agente", "Com agente"), ("sempre", "Sempre")], escolhida: Binding(get: { a.manter_acordado ?? "agente" }, set: { estado.gravarAjustes(["manter_acordado": $0]) }))
            }
            Linha(titulo: "Hibernar agente parado", detalhe: "O Claude ou o Codex esperando você há esse tempo fica pausado e para de gastar memória e CPU; acorda quando você foca o terminal ou escreve para ele. Automações e rotinas não hibernam.") {
                Segmentado(opcoes: [(0, "Nunca"), (15, "15 min"), (30, "30 min"), (60, "60 min")], escolhida: Binding(get: { a.hibernar_min ?? 0 }, set: { estado.gravarAjustes(["hibernar_min": $0]) }))
            }
            Linha(titulo: "O Claude e o Codex abrem em", detalhe: "Na conversa, as imagens, os fluxogramas, as tabelas e o código aparecem desenhados. O terminal de verdade continua no mesmo painel e aparece sozinho quando o agente abre um menu.\(AtalhosEstado.casa.rotulo("conversa.alternar").nadaSeVazio.map { " \($0) alterna." } ?? "")", ultima: true) {
                Segmentado(opcoes: [("conversa", "Conversa"), ("terminal", "Terminal")], escolhida: Binding(get: { a.vista_agente ?? "conversa" }, set: { estado.gravarAjustes(["vista_agente": $0]) }))
            }
        }
    }

    private func cartaoDosAvisos(_ v: Ajustes.Avisos) -> some View {
        let mudo = !v.som || v.silencio, nivel = volume ?? v.volume ?? 0.6
        func aviso(_ chave: String, _ valor: Bool) -> Binding<Bool> { Binding(get: { valor }, set: { estado.gravarAjustes(["avisos": [chave: $0]]) }) }
        return Cartao {
            LinhaDeChave(titulo: "Quando o agente termina", detalhe: "Ele estava trabalhando e parou: a resposta está pronta.", ligada: aviso("terminou", v.terminou))
            LinhaDeChave(titulo: "Quando ele espera você", detalhe: "Uma pergunta, um menu ou uma permissão da própria CLI.", ligada: aviso("espera", v.espera))
            LinhaDeChave(titulo: "Pedidos de aprovação", detalhe: "A central de MCP precisa do seu sim (Slack, ClickUp…).", ligada: aviso("aprovacao", v.aprovacao))
            LinhaDeChave(titulo: "Erros de automação", detalhe: "Uma execução de automação terminou com erro.", ligada: aviso("erro", v.erro))
            LinhaDeChave(titulo: "Som", detalhe: "Com a janela em foco, um sino curto; sem foco, o som da notificação do macOS.", ligada: aviso("som", v.som)).disabled(v.silencio)
            Linha(titulo: "Volume", detalhe: "\(Int((nivel * 100).rounded()))%") {
                HStack(spacing: 12) {
                    Slider(value: Binding(get: { nivel }, set: { volume = $0 }), in: 0...1) { mexendo in
                        guard !mexendo, let novo = volume else { return }
                        estado.gravarAjustes(["avisos": ["volume": (novo * 20).rounded() / 20]])
                        volume = nil
                    }
                    .frame(width: 180).tint(tema.cor("acc")).accessibilityLabel("Volume dos avisos")
                    Button("Testar") { estado.sino.tocar(notas: 2, volume: nivel) }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
                .disabled(mudo).opacity(mudo ? 0.45 : 1)
            }
            LinhaDeChave(titulo: "Silenciar tudo", detalhe: "Sem som, sem notificação do macOS e sem número no Dock. O sino da janela continua anotando.", ultima: true, ligada: aviso("silencio", v.silencio))
        }
    }
}
