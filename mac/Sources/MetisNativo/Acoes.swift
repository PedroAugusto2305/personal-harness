import AppKit
import MetisNucleo
import SwiftUI

/// Os atalhos em vigor e a tela de Atalhos gravando uma tecla.
@MainActor @Observable
final class AtalhosEstado {
    private(set) var mudados: [String: String] = [:]
    private(set) var vale = Atalhos.emVigor([:])
    private(set) var arquivo = "~/.harness/atalhos.json"
    /// Quem recebe a próxima tecla, antes de qualquer ação (nil: ninguém está gravando). `nil` na chamada: Esc.
    @ObservationIgnored var gravador: ((String?) -> Void)?
    @ObservationIgnored private var acoes: [String: String] = [:]

    /// Um só no app: as dicas dos botões leem daqui sem carregar o estado.
    static let casa = AtalhosEstado()

    private init() { indexar() }

    private func indexar() { acoes = Dictionary(vale.filter { !$0.value.isEmpty }.map { ($0.value, $0.key) }) { a, _ in a } }

    func guardar(_ lidos: AtalhosGuardados) {
        mudados = lidos.atalhos
        vale = Atalhos.emVigor(lidos.atalhos)
        arquivo = lidos.arquivo?.nadaSeVazio ?? arquivo
        indexar()
    }

    func acao(_ combo: String) -> String? { acoes[combo] }
    /// "⇧⌘D"; vazio quando a ação está sem atalho.
    func rotulo(_ id: String) -> String { Atalhos.rotulo(vale[id] ?? "") }
    /// " (⇧⌘D)", para o fim de uma dica.
    func dica(_ id: String) -> String { rotulo(id).nadaSeVazio.map { " (\($0))" } ?? "" }

    /// O atalho no menu. Quem atende a tecla é o monitor: aqui ela só aparece escrita (e vale, se o monitor deixar passar).
    func menu(_ id: String) -> KeyboardShortcut? {
        guard let (mods, codigo) = Atalhos.partes(vale[id] ?? ""), let tecla = Self.tecla(codigo) else { return nil }
        var m: EventModifiers = []
        if mods.contains(.command) { m.insert(.command) }
        if mods.contains(.control) { m.insert(.control) }
        if mods.contains(.option) { m.insert(.option) }
        if mods.contains(.shift) { m.insert(.shift) }
        return KeyboardShortcut(tecla, modifiers: m)
    }

    /// O mesmo, para um menu do AppKit.
    func menuDoMac(_ id: String) -> (String, NSEvent.ModifierFlags)? {
        guard let (mods, codigo) = Atalhos.partes(vale[id] ?? ""), let tecla = Self.tecla(codigo) else { return nil }
        var m: NSEvent.ModifierFlags = []
        if mods.contains(.command) { m.insert(.command) }
        if mods.contains(.control) { m.insert(.control) }
        if mods.contains(.option) { m.insert(.option) }
        if mods.contains(.shift) { m.insert(.shift) }
        return (String(tecla.character), m)
    }

    private static let especiais: [String: KeyEquivalent] = [
        "ArrowLeft": .leftArrow, "ArrowRight": .rightArrow, "ArrowUp": .upArrow, "ArrowDown": .downArrow, "Space": .space, "Enter": .return, "Escape": .escape,
        "Tab": .tab, "Backspace": .delete, "Delete": .deleteForward, "Home": .home, "End": .end, "PageUp": .pageUp, "PageDown": .pageDown,
    ]

    private static func tecla(_ codigo: String) -> KeyEquivalent? {
        if let especial = especiais[codigo] { return especial }
        if codigo.first == "F", let n = Int(codigo.dropFirst()), let u = UnicodeScalar(NSF1FunctionKey + n - 1) { return KeyEquivalent(Character(u)) }
        let escrita = Atalhos.rotulo(codigo).lowercased()
        return escrita.count == 1 ? KeyEquivalent(Character(escrita)) : nil
    }
}

/// " (⇧⌘D)", o atalho em vigor no fim da dica de um botão.
@MainActor func teclas(_ acao: String) -> String { AtalhosEstado.casa.dica(acao) }

extension View {
    /// O atalho em vigor de uma ação, no item de menu dela.
    @MainActor func atalho(_ estado: EstadoApp, _ id: String) -> some View { keyboardShortcut(estado.atalhos.menu(id)).disabled(!estado.podeFazer(id)) }
}

extension Atalhos.Modificadores {
    init(_ m: NSEvent.ModifierFlags) {
        self = []
        if m.contains(.command) { insert(.command) }
        if m.contains(.control) { insert(.control) }
        if m.contains(.option) { insert(.option) }
        if m.contains(.shift) { insert(.shift) }
    }
}

// MARK: - As ações

/// O que cada atalho faz, num lugar só: o teclado, os menus, a paleta e os botões passam por aqui.
extension EstadoApp {
    /// A aba do navegador que os atalhos dele mexem: a da worktree à vista, com o painel aberto.
    var abaDoNavegador: AbaWeb? {
        let raiz = raizDoContexto
        return navegador.aberto ? ((raiz.isEmpty ? nil : navegador.ativa(em: raiz)) ?? navegador.abas.last) : nil
    }

    private var agenteEmFoco: String? { terminais.focada.flatMap { sessoes[$0] }.flatMap { $0.kind == "shell" ? nil : $0.id } }

    /// O teclado está numa página do navegador (ou no endereço dela).
    private var focoNoNavegador: Bool {
        guard let aba = abaDoNavegador, let quem = janelaPrincipal?.firstResponder as? NSView else { return false }
        return quem.isDescendant(of: aba.web)
    }

    /// O teclado está num terminal.
    private var focoNumTerminal: Bool {
        guard let quem = janelaPrincipal?.firstResponder as? NSView else { return false }
        return terminais.hospedes.values.contains { quem.isDescendant(of: $0.vista) }
    }

    var janelaPrincipal: NSWindow? { NSApp.windows.first { $0.isVisible && $0.canBecomeMain } }

    func podeFazer(_ id: String) -> Bool {
        let aqui = tela == .terminais && nucleo != nil
        return switch id {
        case "ajustes", "barra.lateral", "terminais", "zoom.mais", "zoom.menos", "zoom.normal", "avisos": true
        case "buscar": tela == .kanban || (aqui && terminais.focada != nil)
        case "conversa.alternar": aqui && agenteEmFoco != nil
        case "ditar": aqui && agenteEmFoco != nil
        case "barra": focoNoNavegador || (aqui && terminais.focada != nil) || abaDoNavegador != nil
        case _ where id.hasPrefix("dividir.") || id.hasPrefix("foco."): aqui
        case "web.mostrar", "web.aba": nucleo != nil
        case _ where id.hasPrefix("web."): abaDoNavegador != nil
        case "nucleo.reiniciar": nucleo != nil && ocupado == nil
        default: nucleo != nil
        }
    }

    /// Faz a ação; false quando ela não cabe agora (a tecla segue para quem está em foco).
    @discardableResult
    func fazer(_ id: String) -> Bool {
        guard podeFazer(id) else { return false }
        let t = terminais!
        func paleta(_ qual: TerminaisEstado.Paleta) { t.paleta = t.paleta == qual ? nil : qual }
        switch id {
        case "paleta": paleta(.tudo)
        case "pular": paleta(.pular)
        case "comandos": paleta(.comandos)
        case "workspace.novo": t.dialogo = projetos.isEmpty ? .projeto(voltar: true) : .workspace(projeto: t.lugarAtual?.projeto.id)
        case "tarefa.nova": kanban.comecarNova()
        case "arquivo": tela = .terminais; painel.buscarArquivo()
        case "ajustes": tela = tela.ehAjustes ? telaAntesDosAjustes : .ajustes(.contas)
        case "avisos":
            if barraRecolhida { barraRecolhida = false }
            sino.aberto.toggle()
        case "painel": tela = .terminais; painel.aberto.toggle()
        case "barra.lateral": barraRecolhida.toggle()
        case "zoom.mais", "zoom.menos", "zoom.normal": mudarLetra(id)
        case "nucleo.reiniciar": reiniciarNucleo()
        case "terminais": tela = .terminais
        case "terminal.novo": tela = .terminais; t.criar("shell")
        case "flutuante": t.alternarFlutuante()
        case "barra":
            if focoNoNavegador || !(tela == .terminais && t.focada != nil) { navegador.focarEndereco += 1 } else if let id = t.focada { irParaABarra(id) }
        case "ditar": if let id = agenteEmFoco { t.barra(id).alternarDitado() }
        case "buscar": if tela == .kanban { kanban.buscando = true } else { t.buscar() }
        case "conversa.alternar": t.alternarVista()
        case "dividir.direita": t.dividir(.direita)
        case "dividir.baixo": t.dividir(.baixo)
        case "dividir.fechar": t.tirarPainel()
        case "dividir.juntar": t.juntarTudo()
        case "foco.esquerda": t.moverFoco(.esquerda)
        case "foco.direita": t.moverFoco(.direita)
        case "foco.cima": t.moverFoco(.cima)
        case "foco.baixo": t.moverFoco(.baixo)
        case "artefato.reabrir":
            guard let ultimo = t.ultimoArtefato else { avisarAqui("Nenhum artefato aberto ainda: clique num link de artefato do Claude na conversa ou no terminal."); break }
            t.abrirArtefato(ultimo)
        case "web.mostrar": navegador.aberto.toggle()
        case "web.aba":
            navegador.abrir("about:blank", raiz: raizDoContexto)
            navegador.aberto = true
            navegador.focarEndereco += 1
        case "web.recarregar": abaDoNavegador?.recarregar()
        case "web.voltar": abaDoNavegador?.voltar()
        case "web.avancar": abaDoNavegador?.avancar()
        case "web.design": if let aba = abaDoNavegador { aba.ligarDesign(!aba.design) }
        default: return false
        }
        return true
    }

    /// No agente, a barra (a conversa abre se estava no terminal); no shell, o próprio terminal.
    private func irParaABarra(_ id: String) {
        if sessoes[id]?.kind != "shell", sessoes[id] != nil { terminais.barra(id).focar() } else { terminais.focarDepois(id) }
    }

    /// Com um terminal em foco, a letra dele; nas outras telas, a da interface.
    private func mudarLetra(_ id: String) {
        if focoNumTerminal {
            terminais.mudarLetra(id == "zoom.normal" ? 13 : terminais.aparencia.tamanho + (id == "zoom.mais" ? 1 : -1))
        } else {
            escala = id == "zoom.normal" ? 1 : escala + (id == "zoom.mais" ? 0.05 : -0.05)
        }
    }

    /// A tecla apertada na janela principal, antes dos menus e de quem está em foco. true: era um atalho, e foi feito.
    func tecla(_ evento: NSEvent) -> Bool {
        guard let janela = evento.window, janela === janelaPrincipal, let combo = Atalhos.combo(tecla: evento.keyCode, .init(evento.modifierFlags)) else { return false }
        if let gravador = atalhos.gravador {
            if !evento.isARepeat { gravador(combo == "Escape" ? nil : combo) }
            return true
        }
        guard let id = atalhos.acao(combo) else { return false }
        if evento.isARepeat, !id.hasPrefix("zoom.") { return podeFazer(id) }
        return fazer(id)
    }

    // MARK: - Comandos salvos

    /// O projeto da worktree à vista: os comandos dele aparecem junto dos de todos.
    var comandosDaqui: [ComandoSalvo] { ComandoSalvo.daqui(comandos, projeto: terminais.lugarAtual?.projeto.path) }

    /// O prompt vai para a barra do agente em foco, para revisar e mandar. O comando roda no shell em foco, senão no mais
    /// novo desta worktree, senão num shell novo.
    func rodar(_ c: ComandoSalvo) {
        let t = terminais!
        tela = .terminais
        if c.prompt {
            guard let id = agenteEmFoco else { return avisarAqui("Abra um terminal do Claude ou do Codex: o prompt fica na barra de entrada dele.") }
            t.mostrar(.conversa, em: id)
            return t.barra(id).inserir(c.texto)
        }
        let serve = { (s: Sessao) in s.kind == "shell" && s.viva && s.tag != "float" }
        if let id = t.focada.flatMap({ sessoes[$0] }).flatMap({ serve($0) ? $0.id : nil }) ?? t.abas.last(where: { serve($0) && t.lugarDaAba($0.id) == t.lugar })?.id {
            t.selecionar(id)
            t.hospede(id).digitar(c.texto + "\r")
            return
        }
        let pasta = t.pastaAqui, lugar = t.lugar
        pedir { nucleo in
            let sessao = try await nucleo.criarSessao(t.noTamanhoDaqui(NovaSessao(kind: "shell", cwd: pasta, title: c.nome)))
            self.sessoes[sessao.id] = sessao
            t.selecionar(sessao.id, lugar: lugar)
            t.hospede(sessao.id).digitarQuandoPronto(c.texto + "\r")
        }
    }
}
