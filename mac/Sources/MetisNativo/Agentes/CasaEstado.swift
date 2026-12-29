import AppKit
import MetisNucleo
import SwiftUI

/// A Casa dos agentes: quem está escolhido, a vista, o dia ou a noite, o lugar de cada um no Templo e o
/// editor aberto. Fica no app: sair da tela no meio de um desenho não perde o estúdio.
@MainActor @Observable
final class CasaEstado {
    /// `casa` é o Templo na arte pintada e o monte nos dots; `chao` só existe nos dots.
    enum Vista: String { case casa, chao, lista }

    @ObservationIgnored unowned let app: EstadoApp
    var vista: Vista { didSet { Preferencias.casa.set(vista.rawValue, forKey: "casa.vista") } }
    /// `dia` ou `noite` escolhido à mão; sem escolha, a hora decide.
    private(set) var periodo: String?
    var escolhido: String? { didSet { Preferencias.casa.set(escolhido, forKey: "casa.escolhido") } }
    private(set) var guardados: [String: LugarNoTemplo]
    /// O editor, por cima da Casa (nil: a Casa).
    var editor: EditorEstado?
    var apagando: Agente?

    init(app: EstadoApp) {
        self.app = app
        let p = Preferencias.casa
        let guardada = p.string(forKey: "casa.vista").flatMap(Vista.init(rawValue:))
        // Na primeira vez com os dots, quem estava no Templo começa pelo chão, que mostra o que cada um pede.
        let estreia = !p.bool(forKey: "casa.dots")
        let primeira = estreia && guardada != .lista ? .chao : guardada ?? .chao
        if estreia { p.set(true, forKey: "casa.dots"); p.set(primeira.rawValue, forKey: "casa.vista") }
        vista = primeira
        periodo = p.string(forKey: "casa.periodo")
        escolhido = p.string(forKey: "casa.escolhido")
        guardados = p.data(forKey: "casa.lugares").flatMap { try? JSONDecoder().decode([String: LugarNoTemplo].self, from: $0) } ?? [:]
    }

    /// O que a linha de comando pediu, uma vez, com os agentes já na mão.
    func atender(_ p: Pedido) {
        guard !atendeu, !app.agentes.isEmpty else { return }
        atendeu = true
        if let id = p.agente { escolhido = id }
        let a = app.agentes.first { $0.id == escolhido }
        switch p.modo {
        case "lista": vista = .lista
        case "casa": vista = .casa
        case "chao": vista = .chao
        case "novo": editar(nil)
        case "papel", "sprite": if let a { editar(a) }
        default: break
        }
        guard let estudio = editor?.estudio else { return }
        if p.modo == "sprite" { editor?.aba = .sprite }
        if let texto = p.escrever { estudio.texto = texto }
        for texto in p.mandar { if texto == "poses" { estudio.pintarPoses() } else { estudio.texto = texto; estudio.mandar() } }
    }
    @ObservationIgnored private var atendeu = false

    var mesas: [MesaDoAgente] {
        let sessoes = Array(app.sessoes.values)
        return app.agentes.map { MesaDoAgente.de($0, sessoes: sessoes, eventos: app.atividade, rotinas: app.inicio.rotinas) }
    }

    // MARK: O Templo

    var lugares: [String: LugarNoTemplo] { Templo.lugares(app.agentes.map(\.id), guardados: guardados) }

    /// Quem ganhou lugar agora fica com ele, para os outros não mudarem quando alguém sair.
    func firmarLugares() {
        let agora = lugares
        guard agora.contains(where: { guardados[$0.key] != $0.value }) else { return }
        guardar(guardados.merging(agora) { $1 })
    }

    func soltar(_ id: String, em p: PontoDaCena) { guardar(guardados.merging(Templo.soltar(id, em: p, lugares: lugares)) { $1 }) }

    private func guardar(_ novos: [String: LugarNoTemplo]) {
        guardados = novos
        if let dados = try? JSONEncoder().encode(novos) { Preferencias.casa.set(dados, forKey: "casa.lugares") }
    }

    func eDia(_ agora: Date) -> Bool { periodo.map { $0 == "dia" } ?? Templo.eDia(agora) }

    /// Escolher o que a hora já daria volta ao automático.
    func escolher(dia: Bool) {
        periodo = dia == Templo.eDia() ? nil : dia ? "dia" : "noite"
        Preferencias.casa.set(periodo, forKey: "casa.periodo")
    }

    // MARK: Abrir, editar, apagar

    /// Abre a Casa com a ficha dele.
    func ver(_ a: Agente) {
        app.tela = .agentes
        escolhido = a.id
    }

    /// Onde a conversa aberta por aqui aparece: a já aberta fica onde nasceu; a nova segue o tipo do agente.
    func noEstudo(_ mesa: MesaDoAgente) -> Bool { mesa.sessao.flatMap { $0.viva ? $0.tag == "estudo" : nil } ?? (mesa.agente.tipoDele == .estudo) }

    func abrir(_ mesa: MesaDoAgente) {
        // A conversa de estudo encerrada não volta: o agente de estudo abre outra.
        if let s = mesa.sessao, s.viva || mesa.agente.tipoDele == .trabalho { ir(s) } else { chamar(mesa.agente) }
    }

    /// A conversa de estudo aberta fica no Estudo; o resto, nos Terminais.
    func ir(_ s: Sessao) { if s.tag == "estudo", s.viva { app.estudo.mostrar(s) } else { app.tela = .terminal(s.id) } }

    /// Uma sessão nova com o agente: o de estudo numa conversa de estudo; o de trabalho, na pasta dele ou
    /// na worktree escolhida.
    func chamar(_ a: Agente) {
        app.pedir { [self] nucleo in
            let sessao = a.tipoDele == .estudo ? try await nucleo.estudar(.conversa, agente: a.id)
                : try await nucleo.criarSessao(NovaSessao(kind: a.outraCLI ? "shell" : a.cli ?? "claude", cwd: a.folder?.nadaSeVazio == nil ? app.terminais.pastaAqui : nil, agent: a.id))
            app.sessoes[sessao.id] = sessao
            ir(sessao)
        }
    }

    /// Um terminal com o rascunho, sem salvar.
    func testar(_ r: RascunhoDeAgente) {
        guard r.cli != "outra" else { return app.avisarAqui("Salve o agente para testar outra CLI: o teste sem salvar é só do Claude e do Codex.") }
        app.pedir { [app] nucleo in
            var nova = NovaSessao(kind: r.cli, cwd: r.folder.nadaSeVazio ?? app.terminais.pastaAqui, title: "\(r.name) (teste)")
            nova.draft = .init(r)
            let sessao = try await nucleo.criarSessao(nova)
            app.sessoes[sessao.id] = sessao
            app.tela = .terminal(sessao.id)
        }
    }

    func editar(_ a: Agente?) { editor = EditorEstado(a, app: app) }

    func mudar(_ a: Agente, para tipo: TipoDeAgente) {
        guard a.tipoDele != tipo else { return }
        app.pedir { [self] nucleo in
            var r = RascunhoDeAgente(a)
            r.tipo = tipo.rawValue
            try await nucleo.gravar(r, id: a.id)
            let aberta = app.sessoes.values.contains { $0.agent == a.id && $0.viva } ? " A conversa já aberta fica onde está." : ""
            app.avisarAqui(tipo == .estudo ? "\(a.name) agora é de estudo: aberto por aqui, vira uma conversa de estudo.\(aberta)" : "\(a.name) agora é de trabalho: aberto por aqui, vai para Terminais.\(aberta)")
        }
    }

    func apagar(_ a: Agente) {
        app.pedir { [self] nucleo in
            try await nucleo.apagarAgente(a.id)
            if escolhido == a.id { escolhido = nil }
            if editor?.id == a.id { editor = nil }
            app.avisarAqui("\(a.name) foi para a lixeira dos agentes.")
        }
    }
}
