import AppKit
import MetisNucleo
import SwiftUI

/// O painel da worktree (etapa 7c, `Inspector.tsx`): à direita dos terminais, o git, os arquivos, as portas, o
/// projeto do Brain e a janela de contexto. As notas da revisão e a mensagem do commit ficam por worktree.
@MainActor @Observable
final class PainelEstado {
    enum Aba: String, CaseIterable {
        case mudancas, arquivos, portas, brain, contexto

        var rotulo: String { ["mudancas": "Mudanças", "arquivos": "Arquivos", "portas": "Portas", "brain": "Brain", "contexto": "Contexto"][rawValue]! }
        var simbolo: String {
            ["mudancas": "arrow.triangle.branch", "arquivos": "folder", "portas": "network", "brain": "brain", "contexto": "gauge.with.dots.needle.33percent"][rawValue]!
        }
    }

    @ObservationIgnored unowned let app: EstadoApp

    var aberto = Preferencias.casa.bool(forKey: "painel.aberto") { didSet { Preferencias.casa.set(aberto, forKey: "painel.aberto") } }
    var aba = Aba(rawValue: Preferencias.casa.string(forKey: "painel.aba") ?? "") ?? .mudancas {
        didSet { Preferencias.casa.set(aba.rawValue, forKey: "painel.aba") }
    }
    var largura = CGFloat(Preferencias.casa.double(forKey: "painel.largura").nonZero ?? 344) {
        didSet { Preferencias.casa.set(Double(largura), forKey: "painel.largura") }
    }

    /// O estado do git de cada pasta e o motivo de não haver (pasta sem git, sumiu).
    private(set) var git: [String: EstadoDoGit] = [:]
    private(set) var semGit: [String: String] = [:]
    /// As notas da revisão de cada worktree, guardadas até irem ao agente.
    var notas: [String: [NotaDeRevisao]] = PainelEstado.lerNotas() {
        didSet { if let dados = try? JSONEncoder().encode(notas) { Preferencias.casa.set(dados, forKey: "painel.notas") } }
    }
    var mensagens: [String: String] = [:]
    /// Algo mudou no git por aqui: o diff aberto relê na hora.
    var vez = 0
    /// O último aviso do `graphify update`.
    var grafo: (raiz: String, erro: String?, vez: Int)?
    /// ⌘P: o filtro de arquivos ganha o foco.
    private(set) var pedidosDeBusca = 0
    @ObservationIgnored private var buscouRemoto: [String: Date] = [:]
    @ObservationIgnored private var fila: Task<Void, Never>?

    init(app: EstadoApp) { self.app = app }

    /// A worktree do painel: a escolhida nos Terminais (nil fora dos projetos).
    var raiz: String? { app.terminais.lugarAtual?.worktree.path }

    func mostrar(_ aba: Aba) {
        self.aba = aba
        aberto = true
    }

    func buscarArquivo() {
        mostrar(.arquivos)
        pedidosDeBusca += 1
    }

    func ler(_ raiz: String) async {
        guard let nucleo = app.nucleo else { return }
        do {
            let lido = try await nucleo.git(raiz)
            if lido != git[raiz] { git[raiz] = lido }
            semGit[raiz] = nil
        } catch {
            guard !Task.isCancelled, case ErroNucleo.http? = error as? ErroNucleo else { return }
            git[raiz] = nil
            semGit[raiz] = error.localizedDescription
        }
    }

    /// Uma mudança no git por vez, na ordem dos cliques (dois `git add` juntos brigam pelo índice). No fim relê o
    /// estado e avisa o diff. O erro vai para `falhou` ou vira recado.
    func fazer(_ raiz: String, falhou: ((String) -> Void)? = nil, fim: @escaping () -> Void = {}, _ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo = app.nucleo else { return app.avisarAqui("O núcleo está fora do ar.") }
        let antes = fila
        fila = Task {
            await antes?.value
            do { try await acao(nucleo) } catch {
                if let falhou { falhou(error.localizedDescription) } else { app.avisarAqui(error.localizedDescription) }
            }
            await ler(raiz)
            vez += 1
            fim()
            Task { await app.terminais.lerWorktrees() }
        }
    }

    /// O `fetch` ao abrir a aba, no máximo a cada 3 minutos por pasta, para o ↑↓ valer.
    func buscarRemotoSeVelho(_ raiz: String) async {
        guard Date().timeIntervalSince(buscouRemoto[raiz] ?? .distantPast) > 180, let nucleo = app.nucleo else { return }
        buscouRemoto[raiz] = Date()
        try? await nucleo.buscarRemoto(raiz)
        await ler(raiz)
    }

    func buscou(_ raiz: String) { buscouRemoto[raiz] = Date() }

    /// Leva as notas para a barra do agente da worktree, para você revisar antes de mandar.
    func mandarNotas(_ raiz: String) {
        guard let lista = notas[raiz], !lista.isEmpty else { return }
        let branch = git[raiz]?.branch ?? URL(fileURLWithPath: raiz).lastPathComponent
        app.terminais.pedirAoAgente(NotaDeRevisao.pedido(lista, branch: branch), em: raiz, revisar: true)
    }

    private static func lerNotas() -> [String: [NotaDeRevisao]] {
        guard let dados = Preferencias.casa.data(forKey: "painel.notas"), let lidas = try? JSONDecoder().decode([String: [NotaDeRevisao]].self, from: dados) else { return [:] }
        return lidas.filter { !$0.value.isEmpty && FileManager.default.fileExists(atPath: $0.key) }
    }
}
