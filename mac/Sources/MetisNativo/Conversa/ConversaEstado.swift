import Foundation
import MetisNucleo
import SwiftUI

/// A conversa de uma sessão neste app: a janela de itens lida do núcleo, os blocos prontos para a
/// tela e a busca. Fica guardada enquanto a sessão está aberta: voltar à aba mostra na hora.
@MainActor @Observable
final class ConversaDaSessao {
    private(set) var janela = JanelaDaConversa()
    private(set) var blocos: [BlocoDaConversa] = []
    /// Quantos blocos do começo ainda não estão montados (`CorteDaConversa`).
    private(set) var corte = 0
    private(set) var ultimoPlano: String?
    /// O cartão de cada artefato, na primeira vez que ele aparece (id do bloco → artefatos).
    private(set) var artefatos: [String: [ArtefatoCitado]] = [:]
    private(set) var erro: String?
    private(set) var lendoAnteriores = false
    var gruposAbertos: Set<String> = []
    /// A tela acompanha o fim; só você a solta, rolando para cima.
    var noFim = true
    /// Quanto você já subiu desde o fim (`FimDaConversa`); não redesenha a tela.
    @ObservationIgnored var subiu = 0.0
    /// Sobe quando a barra manda uma mensagem: a tela vai para o fim e confere na hora.
    private(set) var pedidos = 0
    /// O que você acabou de mandar e o transcript ainda não mostrou.
    private(set) var enviada: (texto: String, depoisDe: Int)?
    /// O tempo de trabalho da conversa (`ContadorDaConversa`); nil enquanto ela não começa.
    private(set) var tempo: TempoDaConversa?

    // A busca (⌘F).
    var buscaAberta = false
    var busca = "" { didSet { if busca != oldValue { procurar(); atual = achados.isEmpty ? 0 : achados.count - 1 } } }
    private(set) var achados: [String] = []
    var atual = 0

    static let pagina = 160

    /// Pergunta ao núcleo o que mudou enquanto a conversa está na tela: a cada 0,9 s com o agente
    /// trabalhando, 2,5 s com ele parado. Quem muda o estado da sessão recomeça a tarefa (confere na hora).
    func acompanhar(_ id: String, nucleo: Nucleo, trabalhando: Bool) async {
        while !Task.isCancelled {
            await ler(id, nucleo)
            try? await Task.sleep(for: .milliseconds(trabalhando || enviada != nil ? 900 : 2500))
        }
    }

    /// Lê o tempo ao mudar o estado da sessão, de novo 2 s depois (a CLI pode gravar a linha depois do aviso) e a
    /// cada 20 s; entre as leituras quem anda é a tela.
    func acompanharTempo(_ id: String, nucleo: Nucleo) async {
        var espera = 2.0
        while !Task.isCancelled {
            do {
                let novo = try await nucleo.tempoDaConversa(id).map { tempo?.trocar(por: $0) ?? $0 }
                // Sem tempo (/clear) a conta é outra, e some até a primeira mensagem.
                if !Task.isCancelled, novo != tempo { tempo = novo }
            } catch {}  // o núcleo está reiniciando: fica o que estava
            try? await Task.sleep(for: .seconds(espera))
            espera = 20
        }
    }

    private func ler(_ id: String, _ nucleo: Nucleo) async {
        do {
            let p = janela.fonte.isEmpty ? try await nucleo.conversa(id, limite: Self.pagina)
                : try await nucleo.conversa(id, fonte: janela.fonte, apos: janela.seq)
            if Task.isCancelled { return }
            if erro != nil { erro = nil }
            if !p.reset, p.disponivel, p.fonte == janela.fonte, p.itens.isEmpty, p.seq == janela.seq { return }
            var nova = janela
            nova.aplicar(p)
            por(nova)
        } catch is CancellationError {} catch let falha as URLError where falha.code == .cancelled {} catch {
            erro = error.localizedDescription
        }
    }

    func lerAnteriores(_ id: String, _ nucleo: Nucleo) async -> Bool {
        guard !lendoAnteriores, janela.inicio > 0, !janela.fonte.isEmpty else { return false }
        lendoAnteriores = true
        defer { lendoAnteriores = false }
        do {
            let p = try await nucleo.conversa(id, fonte: janela.fonte, antes: janela.inicio, limite: Self.pagina)
            var nova = janela
            nova.aplicarAnteriores(p)
            por(nova)
            return true
        } catch {
            erro = error.localizedDescription
            return false
        }
    }

    private func por(_ nova: JanelaDaConversa) {
        let itensMudaram = nova.itens != janela.itens
        janela = nova
        if let e = enviada, nova.itens.contains(where: { $0.n >= e.depoisDe && ($0.tipo == "voce" || $0.tipo == "evento") }) { enviada = nil }
        guard itensMudaram else { return }
        let ancora = blocos.indices.contains(corte) ? blocos[corte].primeiro : nil
        blocos = BlocoDaConversa.agrupar(nova.itens)
        corte = CorteDaConversa.novo(blocos.count, noFim: noFim, ancora: ancora.flatMap { a in blocos.firstIndex { $0.tem(a) } })
        ultimoPlano = nova.itens.last { $0.tipo == "plano" }?.id
        acharArtefatos()
        if !busca.isEmpty { procurar() }
    }

    /// Monta mais um pedaço para cima; devolve se havia o que montar. Quem chama espera a rolagem parar.
    func completar(pertoDoTopo: Bool) -> Bool {
        let novo = CorteDaConversa.completar(corte, total: blocos.count, pertoDoTopo: pertoDoTopo)
        if novo != corte { corte = novo; return true }
        return false
    }

    /// A busca achou uma mensagem que ainda não está montada.
    func montarAte(_ id: String) {
        if let i = blocos.firstIndex(where: { $0.id == id }), i < corte { corte = max(0, i - 4) }
    }

    /// A conversa saiu da tela: ela volta no fim, montando só ele.
    func recolher() {
        noFim = true
        corte = CorteDaConversa.novo(blocos.count, noFim: true, ancora: nil)
    }

    func mandou(_ texto: String) {
        noFim = true
        pedidos += 1
        // Comando da CLI (/clear, /model) não vira mensagem no transcript.
        guard !texto.hasPrefix("/") else { return }
        enviada = (texto, janela.inicio + janela.itens.count)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            self?.enviada = nil
        }
    }

    /// Trocou de sessão por baixo (reiniciou, trocou o modelo): a conversa é a mesma, a leitura recomeça.
    func esquecerEnviada() { enviada = nil }

    // MARK: - Artefatos

    private func acharArtefatos() {
        var vistos = Set<String>()
        var novos: [String: [ArtefatoCitado]] = [:]
        for bloco in blocos {
            let citados: [ArtefatoCitado] = switch bloco {
            case .item(let i) where i.tipo == "agente": ArtefatoCitado.achar(i.texto ?? "")
            case .ferramentas(_, let itens):
                itens.filter { $0.tipo == "ferramenta" && $0.estado != "erro" && ArtefatoCitado.publica($0.nome) }.flatMap { ArtefatoCitado.publicados($0.saida ?? "") }
            default: []
            }
            let ineditos = citados.filter { vistos.insert($0.id).inserted }
            if !ineditos.isEmpty { novos[bloco.id] = ineditos }
        }
        if novos != artefatos { artefatos = novos }
    }

    // MARK: - Busca

    private func procurar() {
        guard !busca.isEmpty else { achados = []; return }
        achados = blocos.flatMap { bloco -> [String] in
            let textos: [String] = switch bloco {
            case .item(let i): [i.texto ?? ""] + (i.passos ?? []).map(\.texto)
            case .ferramentas(_, let itens): itens.flatMap { [$0.rotulo ?? $0.nome ?? "", $0.tipo == "pensamento" ? "" : $0.detalhe ?? "", $0.saida ?? ""] }
            }
            return Array(repeating: bloco.id, count: textos.reduce(0) { $0 + BuscaNoTexto.achar(busca, em: $1).count })
        }
        if atual >= achados.count { atual = max(0, achados.count - 1) }
    }

    func andar(_ passo: Int) {
        guard !achados.isEmpty else { return }
        atual = (atual + passo + achados.count) % achados.count
    }

    func fecharBusca() {
        buscaAberta = false
        busca = ""
    }
}
