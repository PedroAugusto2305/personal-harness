import AppKit
import MetisNucleo
import SwiftUI

/// O Estudo: o placar, o plano em foco, o mapa do que você sabe, as conversas com o agente de estudo e o
/// Pomodoro, que segue correndo em qualquer tela.
@MainActor @Observable
final class EstudoEstado {
    /// As abas fixas; uma nota aberta é a aba com o caminho dela.
    enum Aba: Hashable { case hoje, mapa, planos, cadernos, nota(String) }

    @ObservationIgnored unowned let app: EstadoApp
    var aba: Aba = .hoje
    private(set) var notas: [String] { didSet { Preferencias.casa.set(notas, forKey: "estudo.notas") } }
    /// A coluna da esquerda: o cronograma ou os arquivos do plano.
    var arquivos: Bool { didSet { Preferencias.casa.set(arquivos, forKey: "estudo.arquivos") } }

    private(set) var resumo: ResumoDoEstudo?
    private(set) var mapa: MapaDoEstudo?
    private(set) var semMapa: String?
    private(set) var plano: PlanoDeEstudo?
    private(set) var proposta: SituacaoDaProposta?
    var notebook: SituacaoDoNotebook?

    /// A conversa à vista (sem escolha, a mais nova).
    var escolhida: String?
    private(set) var abrindo: SessaoDeEstudo?
    /// A tela de Planos pede o formulário de plano novo.
    var novoPlano = false
    /// A página do NotebookLM, viva enquanto o app está aberto.
    @ObservationIgnored var pagina: AbaWeb?

    var pomodoro: Pomodoro { didSet { if pomodoro != oldValue { guardarPomodoro() } } }
    @ObservationIgnored private var relogio: Task<Void, Never>?

    init(app: EstadoApp) {
        self.app = app
        let p = Preferencias.casa
        notas = p.stringArray(forKey: "estudo.notas") ?? []
        arquivos = p.bool(forKey: "estudo.arquivos")
        pomodoro = p.data(forKey: "estudo.pomodoro").flatMap { try? JSONDecoder().decode(Pomodoro.self, from: $0) } ?? Pomodoro()
        contarTempo()
    }

    /// O que a linha de comando pediu, uma vez: `--modo hoje|mapa|planos|cadernos|arquivos` e `--doc <nota>`.
    func atender(_ p: Pedido) {
        guard !atendeu else { return }
        atendeu = true
        switch p.modo {
        case "mapa": aba = .mapa
        case "planos": aba = .planos
        case "cadernos": aba = .cadernos
        case "arquivos": arquivos = true
        default: break
        }
        if p.dialogo == "novo" { aba = .planos; novoPlano = true }
        if let nota = p.documento { abrir(caminho: nota) }
        if p.mandar.first == "foco" { comecarFoco("RAG com pgvector") }
        if p.mandar.first == "conversa" { estudar(.conversa) }
    }
    @ObservationIgnored private var atendeu = false

    // MARK: Ler

    func ler() async {
        guard let nucleo = app.nucleo else { return }
        if let lido = try? await nucleo.estudo(), lido != resumo { resumo = lido }
        do { let m = try await nucleo.mapaDoEstudo(); if m != mapa { mapa = m }; semMapa = nil } catch { mapa = nil; semMapa = error.localizedDescription }
        guard let foco = resumo?.foco?.nadaSeVazio else { (plano, proposta) = (nil, nil); return }
        if let p = try? await nucleo.planoDeEstudo(foco), p != plano { plano = p }
        if let s = try? await nucleo.proposta(foco), s != proposta { proposta = s }
    }

    func lerNotebook(conferir: Bool = false) async {
        if let s = try? await app.nucleo?.notebook(conferir: conferir), s != notebook { notebook = s }
    }

    // MARK: O agente e as conversas

    /// O agente conectado aos botões do Estudo.
    var tutor: Agente? { resumo?.agente?.nadaSeVazio.flatMap { id in app.agentes.first { $0.id == id } } }
    /// Os que podem ser conectados: o modo de estudo vai no papel de sistema, que a outra CLI não tem.
    var elegiveis: [Agente] { app.agentes.filter { !$0.outraCLI } }

    /// As conversas de estudo abertas e as do agente conectado, da mais nova à mais velha.
    var conversas: [Sessao] {
        let id = resumo?.agente?.nadaSeVazio
        return app.sessoes.values.filter { $0.viva && $0.kind != "shell" && ($0.tag == "estudo" || (id != nil && $0.agent == id)) }.sorted { ($0.created_at ?? 0) > ($1.created_at ?? 0) }
    }
    var conversa: Sessao? { let lista = conversas; return lista.first { $0.id == escolhida } ?? lista.first }
    func agente(de s: Sessao?) -> Agente? { s?.agent.flatMap { id in app.agentes.first { $0.id == id } } }
    /// Quem fala na conversa à vista; sem conversa, o conectado.
    var quemFala: Agente? { agente(de: conversa) ?? tutor }

    func conectar(_ id: String) {
        app.pedir { [self] nucleo in
            try await nucleo.conectarAoEstudo(id)
            resumo?.agente = id
            escolhida = nil
        }
    }

    func focar(_ nome: String) {
        app.pedir { [self] nucleo in
            try await nucleo.focarPlano(nome)
            resumo?.foco = nome
            await ler()
        }
    }

    /// Abre uma conversa de estudo e a põe à vista. `texto` fica na barra, para revisar e mandar.
    func estudar(_ tipo: SessaoDeEstudo, conceito: String? = nil, plano: String? = nil, texto: String? = nil) {
        guard abrindo == nil else { return }
        abrindo = tipo
        // O + segue com o agente de estudo da conversa à vista, quando ele não é o conectado.
        let outro = tipo == .conversa ? agente(de: conversa).flatMap { $0.tipoDele == .estudo && $0.id != tutor?.id ? $0.id : nil } : nil
        app.pedir { [self] nucleo in
            defer { abrindo = nil }
            let s = try await nucleo.estudar(tipo, conceito: conceito, plano: plano, agente: outro)
            mostrar(s)
            if let texto { rascunhar(texto, em: s) }
        }
    }

    /// A conversa de estudo aberta por outra tela (a Casa dos agentes) aparece aqui.
    func mostrar(_ s: Sessao) {
        app.sessoes[s.id] = s
        escolhida = s.id
        app.tela = .estudo
    }

    /// Uma pergunta pronta (do NotebookLM) vai para a barra do agente.
    func perguntar(_ texto: String) {
        if let s = conversa { rascunhar(texto, em: s) } else { estudar(.conversa, texto: texto) }
    }

    private func rascunhar(_ texto: String, em s: Sessao) {
        let barra = app.terminais.barra(s.id)
        barra.texto = texto
        barra.focar()
    }

    // MARK: Notas

    func abrir(caminho: String) {
        if !notas.contains(caminho) { notas = notas.suffix(9) + [caminho] }
        aba = .nota(caminho)
    }

    func abrir(titulo: String) { app.pedir { [self] in abrir(caminho: try await $0.nota(titulo: titulo).path) } }

    func fechar(nota: String) {
        notas.removeAll { $0 == nota }
        if aba == .nota(nota) { aba = notas.last.map(Aba.nota) ?? .hoje }
    }

    /// A resposta vai ao agente e fica marcada na nota.
    func responder(_ p: PerguntaDaNota, na nota: NotaDoBrain, opcao: Int, confianca: Int, raciocinio: String) async {
        guard let nucleo = app.nucleo, let s = conversa else { return }
        let r = Estudo.responder(p, nota: nota.title, opcao: opcao, confianca: confianca, raciocinio: raciocinio)
        do {
            try await nucleo.mensagem(s.id, r.mensagem)
            let atual = try await nucleo.textoDaNota(nota.path), novo = Nota.marcar(atual.texto, pergunta: p.ordem, opcao: p.opcoes[opcao].texto, resumo: r.resumo)
            if novo != atual.texto { try await nucleo.gravarNota(nota.path, texto: novo, hash: atual.hash) }
        } catch { app.avisarAqui(error.localizedDescription) }
    }

    // MARK: Pomodoro

    func comecarFoco(_ assunto: String? = nil) {
        pomodoro.comecar(assunto ?? pomodoro.assunto, plano: resumo?.foco ?? "")
        contarTempo()
    }

    func pararFoco() {
        if let bloco = pomodoro.parar() { contar(bloco) }
        relogio?.cancel()
    }

    private func guardarPomodoro() { if let d = try? JSONEncoder().encode(pomodoro) { Preferencias.casa.set(d, forKey: "estudo.pomodoro") } }

    /// Dorme até a hora de trocar de fase; o relógio à vista se desenha sozinho.
    private func contarTempo() {
        relogio?.cancel()
        guard pomodoro.correndo else { return }
        relogio = Task { [weak self] in
            while let self, let acaba = self.pomodoro.acaba {
                // Em pedaços: o Mac pode dormir no meio do foco.
                try? await Task.sleep(for: .seconds(min(20, max(0.2, acaba.timeIntervalSinceNow))))
                guard !Task.isCancelled else { return }
                guard let passo = self.pomodoro.andar() else { continue }
                if passo.acabou == .foco {
                    self.app.sino.avisar(AvisoDoSino(.estudo, "Foco de \(self.pomodoro.foco) minutos concluído", self.pomodoro.correndo ? "Pausa de \(self.pomodoro.pausa) minutos." : "A pausa também já passou."))
                    if let bloco = passo.bloco { self.contar(bloco) }
                } else {
                    self.app.sino.avisar(AvisoDoSino(.estudo, "A pausa acabou", "Mais um bloco?"))
                }
            }
        }
    }

    private func contar(_ b: Pomodoro.Bloco) {
        app.pedir { [app] nucleo in
            let feito = try await nucleo.contar(b)
            app.avisarAqui("\(Int(b.minutos.rounded())) min de estudo anotados" + (feito.plano?.nadaSeVazio.map { " no plano \($0)" } ?? "") + ".")
        }
    }
}
