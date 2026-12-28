import AppKit
import MetisNucleo
import SwiftUI

/// O que o ⌘K acha fora da lista pronta, conforme se digita: arquivos da worktree, notas do Brain, conversas antigas e o
/// navegador (o endereço digitado, as páginas visitadas ou a busca na web).
@MainActor
enum AchadosDaPaleta {
    /// A worktree de onde vêm os arquivos: a do contexto ou a escolhida nos Terminais.
    static func raiz(_ estado: EstadoApp) -> String { estado.raizDoContexto.nadaSeVazio ?? estado.terminais.lugar }

    static func buscar(_ texto: String, estado: EstadoApp, arquivos: [String]) async -> [ItemDaPaleta] {
        let q = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, let nucleo = estado.nucleo else { return [] }
        async let notas = try? nucleo.buscarNoBrain(q, limite: 6)
        async let visitas = try? nucleo.visitas(q)
        async let conversas = q.count >= 3 ? try? nucleo.historico(busca: q, limite: 5) : nil
        let raiz = raiz(estado)
        return await daWorktree(q, raiz: raiz, arquivos: arquivos, estado: estado) + doBrain(notas ?? [], estado) + antigas(conversas ?? [], estado) + daWeb(q, visitas ?? [], raiz: raiz, estado)
    }

    private static func daWorktree(_ q: String, raiz: String, arquivos: [String], estado: EstadoApp) -> [ItemDaPaleta] {
        guard !raiz.isEmpty else { return [] }
        return BuscaDeArquivo.achar(q, em: arquivos, maximo: 8).map { caminho in
            let partes = caminho as NSString
            return ItemDaPaleta(id: "arquivo-\(caminho)", grupo: "Arquivos · \((raiz as NSString).lastPathComponent)", rotulo: partes.lastPathComponent, dica: partes.deletingLastPathComponent, simbolo: "doc.text") {
                estado.tela = .terminais
                estado.terminais.abrir(Documento(.arquivo, raiz: raiz, caminho: caminho))
            }
        }
    }

    private static func doBrain(_ notas: [AchadoDoBrain], _ estado: EstadoApp) -> [ItemDaPaleta] {
        notas.map { n in ItemDaPaleta(id: "nota-\(n.path)", grupo: "Brain", rotulo: n.title, dica: n.projeto, simbolo: n.simbolo) { estado.brain.abrir(caminho: n.path) } }
    }

    private static func antigas(_ itens: [ItemDoHistorico], _ estado: EstadoApp) -> [ItemDaPaleta] {
        itens.map { c in
            ItemDaPaleta(id: "conversa-\(c.id)", grupo: "Conversas anteriores", rotulo: c.titulo.nadaSeVazio ?? "Conversa sem título", dica: Formato.caminhoCurto(c.cwd), tipo: c.cli) {
                estado.tela = .terminais
                Task { if let erro = await estado.terminais.retomar(c) { estado.avisarAqui(erro) } }
            }
        }
    }

    private static func daWeb(_ q: String, _ visitas: [VisitaDoNavegador], raiz: String, _ estado: EstadoApp) -> [ItemDaPaleta] {
        let url = Endereco.normalizar(q), endereco = Endereco.parece(q)
        func item(_ id: String, _ rotulo: String, _ dica: String, _ simbolo: String = "globe", _ alvo: String) -> ItemDaPaleta {
            ItemDaPaleta(id: id, grupo: "Navegador", rotulo: rotulo, dica: dica, simbolo: simbolo) { if let u = URL(string: alvo) { estado.abrirNaMetis(u) } }
        }
        if ArtefatoCitado.achar(q).first != nil {
            return [ItemDaPaleta(id: "web-artefato", grupo: "Artefatos", rotulo: "Abrir o artefato", dica: Endereco.curto(q), simbolo: "sparkles.rectangle.stack") { estado.tela = .terminais; estado.terminais.abrirArtefato(url) }]
        }
        let vistas = visitas.filter { !endereco || $0.url.trimmingCharacters(in: ["/"]) != url.trimmingCharacters(in: ["/"]) }.map { v in
            item("visita-\(v.url)", v.titulo?.nadaSeVazio ?? Endereco.curto(v.url), Endereco.curto(v.url), "clock.arrow.circlepath", v.url)
        }
        return endereco ? [item("web-abrir", "Abrir \(Endereco.curto(url))", "aba nova", "globe", url)] + vistas : vistas + [item("web-buscar", "Buscar “\(q)” no Google", "", "magnifyingglass", url)]
    }

    /// Os comandos do navegador, das contas e as outras ações com atalho: só com texto na busca, para o ⌘K vazio ficar curto.
    static func comandos(_ estado: EstadoApp) -> [ItemDaPaleta] {
        let raiz = raiz(estado), nav = "Navegador"
        func web(_ id: String, _ rotulo: String, _ dica: String, _ simbolo: String, _ faz: @escaping () -> Void) -> ItemDaPaleta { ItemDaPaleta(id: id, grupo: nav, rotulo: rotulo, dica: dica, simbolo: simbolo, soNaBusca: true, chaves: "web internet site", acao: faz) }
        let abrir = [
            web("web-novo", "Abrir o navegador", raiz.isEmpty ? "" : (raiz as NSString).lastPathComponent, "globe") { estado.fazer("web.aba") },
            web("web-anonima", "Abrir aba anônima", "sem histórico nem logins", "eyeglasses") { estado.navegador.abrir("about:blank", raiz: raiz, anonima: true); estado.navegador.aberto = true },
        ]
        let portas = estado.sessoes.values.sorted { $0.title < $1.title }.flatMap { s in
            (s.ports ?? []).map { p in web("porta-\(s.id)-\(p)", "Abrir localhost:\(p)", s.title, "network") { if let u = URL(string: "http://localhost:\(p)") { estado.abrirNaMetis(u) } } }
        }
        let contas = [("claude", "Claude Code"), ("codex", "Codex")].flatMap { cli, nome in
            (estado.contas[cli]?.accounts ?? []).filter { $0.id != estado.contas[cli]?.active }.map { c in
                ItemDaPaleta(id: "conta-\(cli)-\(c.id)", grupo: "Contas", rotulo: "Usar a conta \(c.name) no \(nome)", dica: "vale para as sessões novas", tipo: cli, soNaBusca: true, chaves: "trocar conta account") { estado.pedir { try await $0.usarConta(cli, c.id); estado.avisarAqui("As sessões novas do \(nome) usam a conta \(c.name).") } }
            }
        }
        // As que já têm item próprio no ⌘K ficam de fora.
        let jaTem: Set<String> = ["paleta", "workspace.novo", "tarefa.nova", "terminal.novo", "flutuante", "terminais", "ajustes", "dividir.direita", "dividir.baixo", "dividir.fechar", "dividir.juntar", "web.aba"]
        let acoes = Atalhos.acoes.filter { !jaTem.contains($0.id) && estado.podeFazer($0.id) }.map { a in
            ItemDaPaleta(id: "acao-\(a.id)", grupo: "Ações", rotulo: a.rotulo, tecla: estado.atalhos.rotulo(a.id), simbolo: "command", soNaBusca: true, chaves: a.grupo) {
                // Depois que o ⌘K fechou: algumas abrem outra paleta ou devolvem o foco.
                DispatchQueue.main.async { MainActor.assumeIsolated { _ = estado.fazer(a.id) } }
            }
        }
        let captura = ItemDaPaleta(id: "captura", grupo: "Ações", rotulo: "Captura rápida", dica: "lembrete, tarefa, nota ou pedido ao Hermes", simbolo: "square.and.pencil", soNaBusca: true) { Captura.compartilhada.alternar() }
        return abrir + portas + contas + acoes + [captura]
    }
}
