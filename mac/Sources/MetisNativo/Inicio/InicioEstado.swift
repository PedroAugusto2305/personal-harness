import MetisNucleo
import SwiftUI

/// O que o Início leu do núcleo. Fica no app (não na tela): voltar ao Início mostra o de antes na hora e
/// relê por trás.
@MainActor @Observable
final class InicioEstado {
    var hoje: Hoje?
    var rotinas: [Rotina] = []
    var projetos: [ProjetoDoQuadro] = []
    var precedentes: [Precedente] = []
    var grafo: GrafoDeProjetos?
    private(set) var notas = 0
    var uso: UsoDosModelos?
    var filtro: FiltroDaEntrada = .tudo
    var escolhido: String?
    /// "Depois": some da Entrada até a tela abrir de novo.
    var adiados: Set<String> = []
    @ObservationIgnored private var dados: GrafoDoBrain?
    @ObservationIgnored static let quadro = CGSize(width: 400, height: 250)

    func lerRotinas(_ nucleo: Nucleo?) async {
        guard let nucleo else { return }
        async let hoje = try? nucleo.hoje()
        async let rotinas = try? nucleo.rotinas()
        if let lido = await hoje { self.hoje = lido }
        if let lidas = await rotinas { self.rotinas = lidas }
        uso = (try? await nucleo.usoDosModelos()) ?? uso
    }

    func lerProjetos(_ nucleo: Nucleo?) async {
        guard let nucleo else { return }
        await lerQuadro(nucleo)
        guard let lido = try? await nucleo.grafoDoBrain(), lido != dados else { return }
        dados = lido
        notas = lido.nodes.count
        // A simulação do grafo sai da fila principal: com o Brain inteiro, são centenas de milhares de contas.
        let quadro = Self.quadro
        grafo = await Task.detached { GrafoDeProjetos.montar(lido, largura: quadro.width, altura: quadro.height) }.value
    }

    /// Só a lista (o Kanban usa a mesma, sem o grafo).
    func lerQuadro(_ nucleo: Nucleo) async {
        if let lidos = try? await nucleo.quadroDeProjetos(), lidos != projetos { projetos = lidos }
    }

    func lerPrecedentes(_ nucleo: Nucleo?) async {
        if let lidos = try? await nucleo?.precedentes() { precedentes = lidos }
    }

    /// Muda na tela na hora; se o núcleo recusar, volta.
    func mover(_ nome: String, para estagio: String, _ estado: EstadoApp) {
        guard let i = projetos.firstIndex(where: { $0.name == nome }), projetos[i].stage != estagio, let nucleo = estado.nucleo else { return }
        let antes = projetos[i]
        projetos[i].stage = estagio
        Task {
            do {
                let salvo = try await nucleo.estagio(nome, estagio)
                if let i = projetos.firstIndex(where: { $0.name == nome }) { projetos[i] = salvo }
            } catch {
                if let i = projetos.firstIndex(where: { $0.name == nome }) { projetos[i] = antes }
                estado.avisarAqui(error.localizedDescription)
            }
        }
    }

    func adiar(_ item: ItemDaEntrada, visiveis: [ItemDaEntrada]) {
        let i = visiveis.firstIndex { $0.id == item.id } ?? 0
        adiados.insert(item.id)
        escolhido = visiveis.indices.contains(i + 1) ? visiveis[i + 1].id : i > 0 ? visiveis[i - 1].id : nil
    }
}
