import AppKit
import MetisNucleo
import SwiftUI

/// Núcleo: onde ele está, reiniciar e desligar tudo.
struct NucleoAjustes: View {
    let estado: EstadoApp

    var body: some View {
        let n = estado.sessoesVivas.count
        Pagina {
            Cabecalho(titulo: "Núcleo", texto: "O núcleo guarda as sessões, os projetos e as automações, e segue rodando com a janela fechada. É o mesmo da MÊTIS atual: as duas falam com ele ao mesmo tempo.")
            Cartao {
                Linha(titulo: "Núcleo", detalhe: estado.nucleo.map { "v\(estado.versaoNucleo ?? "?") · \($0.runtime.url) · pid \($0.runtime.pid.map(String.init) ?? "?")" } ?? estado.conexao.rotulo) {
                    Chip(texto: estado.conexao.rotulo, ligado: estado.conexao == .noAr)
                }
                Linha(titulo: "Pasta de dados", detalhe: Formato.caminhoCurto(estado.perfil.pasta.path)) {
                    Button("Abrir") { NSWorkspace.shared.open(estado.perfil.pasta) }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
                Linha(titulo: "Reiniciar o núcleo", detalhe: "Ele volta no mesmo endereço: a MÊTIS atual se religa sozinha e os agentes seguem vivos.") {
                    Button("Reiniciar") { estado.reiniciarNucleo() }.buttonStyle(BotaoMetis(papel: .normal)).disabled(estado.nucleo == nil || estado.ocupado != nil)
                }
                Linha(titulo: "Desligar a MÊTIS", detalhe: "Fechar a janela não para nada. Desligar fecha \(n == 0 ? "o núcleo" : "\(Texto.plural(n, "terminal", "terminais")) e o núcleo"): as automações, as rotinas e os lembretes param até você ligar de novo.", ultima: true) {
                    BotaoConfirmado(rotulo: "Desligar", confirmar: "Desligar mesmo") { estado.desligarTudo() }.disabled(estado.nucleo == nil || estado.ocupado != nil)
                }
            }
        }
    }
}

/// O que é só desta MÊTIS, até a troca.
struct AppAjustes: View {
    @Bindable var estado: EstadoApp
    @State private var situacao = "…"

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Este app", texto: "Até a troca, os avisos do Mac e o ⌥Espaço são da MÊTIS atual. Ligue aqui só para testar: com as duas ligadas, o aviso sai em dobro, e o atalho fica com quem pediu primeiro.")
            Cartao {
                LinhaDeChave(titulo: "Avisos do Mac", detalhe: "O toque, a notificação e o número no Dock. Quais avisos chegam, você escolhe em Agentes e avisos; o sino da janela anota todos. Permissão do macOS: \(situacao).", ligada: $estado.avisosLigados)
                Linha(titulo: "Conferir os avisos", detalhe: "O de teste aparece mesmo com a janela na frente.") {
                    HStack(spacing: 6) {
                        Button("Notificações do macOS") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
                        }
                        .buttonStyle(BotaoMetis(papel: .fantasma))
                        Button("Testar") {
                            Avisos.pedirPermissao()
                            Avisos.mostrar(.init(titulo: "MÊTIS nativa", texto: "Os avisos deste app estão funcionando.", subtitulo: "Aviso de teste"))
                        }
                        .buttonStyle(BotaoMetis(papel: .normal))
                    }
                }
                LinhaDeChave(titulo: "Captura rápida (⌥Espaço)", detalhe: Captura.compartilhada.problema ?? "Uma caixinha por cima de qualquer app: lembrete, tarefa, nota ou pedido ao Hermes.", ultima: true, ligada: $estado.capturaLigada)
            }
        }
        .task(id: estado.avisosLigados) { situacao = await Avisos.situacao() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { situacao = await Avisos.situacao() } }
    }
}

/// Sobre: a versão em uso, a nova (preparada em segundo plano) e a anterior guardada.
struct SobreAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var info: InfoVersao?
    @State private var ocupado: String?
    @State private var erro: String?
    /// O que segurou a última tentativa de trocar.
    @State private var segurou: (gatilho: String, versao: String?, motivos: [String])?

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Sobre", texto: "A MÊTIS nativa é a MÊTIS nova em Swift, ao lado da atual e sobre o mesmo núcleo. As duas trocam de versão juntas: quando a nova entra, este app é trocado também e abre de novo nas novidades.")
            Cartao {
                Linha(titulo: "Versão", detalhe: textoDaVersao) { Text("v\(Versao.app)").font(.metisMono(13)).foregroundStyle(tema.cor("tx")) }
                if let i = atual, i.instalada {
                    Linha(titulo: "Atualização", detalhe: i.textoDaAtualizacao + (i.preparo?.estado == "erro" ? i.preparo?.log?.nadaSeVazio.map { " Registro: \(Formato.caminhoCurto($0))" } ?? "" : "")) { botao(i) }
                    if let s = segurou { preso(s) }
                    Linha(titulo: "Entrar sozinha", detalhe: "A versão pronta entra quando ninguém trabalha há esse tempo: nenhum agente, lote, tarefa da coluna Auto ou automação rodando, e nada digitado. Ao abrir a MÊTIS ela entra sempre.") {
                        Segmentado(opcoes: [5, 10, 15, 30, 0].map { ($0, $0 == 0 ? "Só ao abrir" : "\($0) min") },
                                   escolhida: Binding(get: { estado.ajustes?.atualizar_ocioso_min ?? i.ocioso_min ?? 5 }, set: { info?.ocioso_min = $0; estado.gravarAjustes(["atualizar_ocioso_min": $0]) }))
                    }
                    if let antes = i.anterior {
                        Linha(titulo: "Voltar", detalhe: antes.pronta ? "O app da \(antes.versao) ficou guardado: voltar é a mesma troca, sem build, com os terminais vivos."
                              : "A \(antes.versao) ficou guardada sem o app pronto: voltar abre um terminal que monta e instala ela; depois é fechar e abrir a MÊTIS.") {
                            BotaoConfirmado(rotulo: ocupado == "voltar" ? "Começando…" : "Voltar para \(antes.versao)", confirmar: "Voltar mesmo") { antes.pronta ? trocar("voltar", antes.versao) : peloTerminal("voltar", antes.versao) }.disabled(ocupado != nil)
                        }
                    }
                }
                if let erro { CaixaDeErro(texto: erro) }
                Linha(titulo: "Este app", detalhe: Formato.caminhoCurto(Bundle.main.bundlePath)) { EmptyView() }
                Linha(titulo: "Código", detalhe: Formato.caminhoCurto(atual?.repositorio?.nadaSeVazio ?? atual?.pasta ?? "…"), ultima: true) { EmptyView() }
            }
            if let aplicar = estado.aplicar, aplicar.estado != nil { Text("Última troca: \(Atualizacao.titulo(aplicar))").font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
        }
        .task(id: estado.nucleo == nil) { info = try? await estado.nucleo?.versao() }
    }

    /// O que o núcleo disse, com o preparo que chegou depois pelos eventos.
    private var atual: InfoVersao? {
        guard var i = info else { return nil }
        if let p = estado.preparo, p.versao != nil, p.versao == i.nova {
            i.preparo = p
            i.preparando = p.estado == "preparando"
        }
        return i
    }

    private var textoDaVersao: String {
        guard let i = atual else { return "Lendo…" }
        let nucleo = i.versao == Versao.app ? "" : " O núcleo em execução é o da v\(i.versao)."
        return (i.instalada ? "Instalada da versão \(i.tag ?? i.versao)." : "O núcleo é o de desenvolvimento, rodando do repositório: ele não troca de versão sozinho.") + nucleo
    }

    @ViewBuilder
    private func botao(_ i: InfoVersao) -> some View {
        if let nova = i.nova {
            if i.preparo?.estado == "erro" {
                Button(ocupado == "preparar" ? "Começando…" : "Tentar de novo") { fazer("preparar") { try await $0.prepararVersao(); info = try await $0.versao() } }.buttonStyle(BotaoMetis(papel: .normal)).disabled(ocupado != nil || i.preparando == true)
            } else if i.preparo?.estado == "pronta" {
                Button(ocupado == "agora" ? "Começando…" : "Atualizar agora") { trocar("agora") }.buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado != nil)
            } else if i.preparo == nil, i.preparando != true {
                Button(ocupado == "atualizar" ? "Abrindo…" : "Atualizar para \(nova)") { peloTerminal("atualizar", nova) }.buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado != nil)
            } else { ProgressView().controlSize(.small) }
        } else {
            Button(ocupado == "buscar" ? "Procurando…" : "Procurar agora") { fazer("buscar") { info = try await $0.procurarVersao() } }.buttonStyle(BotaoMetis(papel: .normal)).disabled(ocupado != nil)
        }
    }

    private func preso(_ s: (gatilho: String, versao: String?, motivos: [String])) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Ainda não deu: \(Texto.lista(s.motivos)).").font(.metis(12.5)).foregroundStyle(tema.cor("tx")).frame(maxWidth: .infinity, alignment: .leading)
            if InfoVersao.daParaForcar(s.motivos) {
                Button(s.gatilho == "voltar" ? "Voltar mesmo assim" : "Atualizar mesmo assim") { trocar(s.gatilho, s.versao, forcar: true) }.buttonStyle(BotaoMetis(papel: .perigo)).disabled(ocupado != nil)
            }
        }
        .padding(12).background(tema.cor("warn").opacity(0.12), in: RoundedRectangle(cornerRadius: 10)).padding(.vertical, 8)
    }

    private func trocar(_ gatilho: String, _ versao: String? = nil, forcar: Bool = false) {
        segurou = nil
        fazer(gatilho) { _ in
            let motivos = await estado.trocarVersao(gatilho, versao: versao, forcar: forcar)
            if !motivos.isEmpty { segurou = (gatilho, versao, motivos) }
        }
    }

    private func peloTerminal(_ o: String, _ versao: String) {
        fazer(o) { nucleo in
            let sessao = try await nucleo.atualizarPeloTerminal(versao)
            estado.sessoes[sessao.id] = sessao
            estado.tela = .terminal(sessao.id)
        }
    }

    private func fazer(_ o: String, _ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo = estado.nucleo else { return }
        ocupado = o
        erro = nil
        Task {
            do { try await acao(nucleo) } catch { erro = error.localizedDescription }
            ocupado = nil
        }
    }
}
