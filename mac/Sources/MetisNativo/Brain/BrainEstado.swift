import AppKit
import MetisNucleo
import SwiftUI

/// O Brain na tela: a busca, as notas abertas, o editor e o grafo.
@MainActor @Observable
final class BrainEstado {
    @ObservationIgnored unowned let app: EstadoApp
    var noGrafo = true
    private(set) var abertas: [String] { didSet { Preferencias.casa.set(abertas, forKey: "brain.abertas") } }
    private(set) var atual: String?
    private(set) var nota: NotaDoBrain?
    private(set) var vez = 0
    var editando = false
    /// A coluna da direita: em volta da nota ou a conversa sobre o vault.
    var conversando = false
    var conversaEscolhida: String?

    var busca = ""
    /// O tipo escolhido nos contadores.
    var tipo: String?
    var projeto = ""
    private(set) var achados: [AchadoDoBrain] = []
    private(set) var buscando = false

    private(set) var situacao: SituacaoDoBrain?
    var semantica: SemanticaDoBrain?
    /// Os títulos do vault, para completar `[[`.
    private(set) var titulos: [String] = []
    let motor = MotorDoGrafo()

    init(app: EstadoApp) {
        self.app = app
        abertas = Preferencias.casa.stringArray(forKey: "brain.abertas") ?? []
    }

    var procurando: Bool { !busca.trimmingCharacters(in: .whitespaces).isEmpty || tipo != nil }

    // MARK: Ler

    func ler() async {
        guard let nucleo = app.nucleo else { return }
        if let s = try? await nucleo.situacaoDoBrain(), s != situacao { situacao = s }
        semantica = (try? await nucleo.semanticaDoBrain()) ?? semantica
        if let atual, let n = try? await nucleo.nota(caminho: atual), n != nota, atual == self.atual { nota = n; vez += 1 }
        guard let g = try? await nucleo.grafoDoBrain() else { return }
        titulos = g.nodes.map(\.title)
        await motor.receber(g)
    }

    /// Procura com uma pausa curta; sem palavra, o tipo escolhido lista os registros mais recentes.
    func procurar() async {
        guard procurando, let nucleo = app.nucleo else { achados = []; buscando = false; return }
        buscando = true
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled else { return }
        do {
            let r = try await nucleo.buscarNoBrain(busca, tipos: tipo.map { t in GrafoInteiro.categorias.first { $0.id == t }?.tipos ?? [t] } ?? [], projeto: projeto)
            if !Task.isCancelled { (achados, buscando) = (r, false) }
        } catch { if !Task.isCancelled { buscando = false; app.avisarAqui(error.localizedDescription) } }
    }

    // MARK: Notas

    func abrir(caminho: String) { abrir { try await $0.nota(caminho: caminho) } }
    func abrir(titulo: String) { abrir { try await $0.nota(titulo: titulo) } }

    private func abrir(_ pedir: @escaping @MainActor (Nucleo) async throws -> NotaDoBrain) {
        app.pedir { [self] nucleo in
            let n = try await pedir(nucleo)
            app.tela = .brain
            sairDoEditor()
            (nota, atual, noGrafo) = (n, n.path, false)
            vez += 1
            if !abertas.contains(n.path) { abertas = abertas.suffix(11) + [n.path] }
        }
    }

    func fechar(_ caminho: String) {
        if atual == caminho { sairDoEditor() }
        abertas.removeAll { $0 == caminho }
        guard atual == caminho else { return }
        if let outra = abertas.last { abrir(caminho: outra) } else { (atual, nota, noGrafo) = (nil, nil, true) }
    }

    func mostrarNotas() {
        noGrafo = false
        if nota == nil, let ultima = abertas.last { abrir(caminho: ultima) }
    }

    // MARK: Editar

    private var documento: Documento? { atual.flatMap { a in situacao.map { Documento(.nota, raiz: $0.vault, caminho: a) } } }
    var editor: EditorDeArquivo? { editando ? documento.map { app.terminais.editor($0) } : nil }

    func alternarEdicao() {
        if editando { sairDoEditor() } else { editando = true }
    }

    /// Voltar a ler grava o que ainda esperava.
    private func sairDoEditor() {
        guard editando, let e = editor else { editando = false; return }
        editando = false
        Task {
            guard e.outro == nil, await e.salvar() || !e.sujo else { app.avisarAqui("A edição de \(e.doc.titulo) não foi gravada: ela volta quando você abrir o editor."); return }
            if let n = try? await app.nucleo?.nota(caminho: e.doc.caminho), n.path == atual { nota = n; vez += 1 }
        }
    }

    /// A nota numa aba ao lado dos terminais.
    func aoLado() {
        guard let documento else { return }
        sairDoEditor()
        app.tela = .terminais
        app.terminais.abrir(documento)
    }

    // MARK: Conversas

    /// As conversas abertas, as do vault primeiro.
    var conversas: [Sessao] {
        let vault = situacao?.vault ?? ""
        let vivas = app.sessoes.values.filter { $0.viva && $0.kind != "shell" }.sorted { ($0.created_at ?? 0) > ($1.created_at ?? 0) }
        return vivas.filter { !vault.isEmpty && $0.cwd.hasPrefix(vault) }
    }
    var conversa: Sessao? { let lista = conversas; return lista.first { $0.id == conversaEscolhida } ?? lista.first }
    /// O Hermes atende o Brain; sem ele, o Claude comum.
    var hermes: Agente? { app.agentes.first { $0.id == "hermes" && !$0.outraCLI } }

    func perguntar(_ texto: String) {
        guard let vault = situacao?.vault else { return }
        app.pedir { [self] nucleo in
            var nova = NovaSessao(kind: hermes?.cli ?? "claude", cwd: hermes?.folder?.nadaSeVazio ?? vault, title: hermes == nil ? "Brain" : nil, agent: hermes?.id)
            nova.prompt = texto
            let s = try await nucleo.criarSessao(nova)
            app.sessoes[s.id] = s
            (conversaEscolhida, conversando) = (s.id, true)
        }
    }

    func procurarPrecedentes() async {
        guard let nucleo = app.nucleo else { return }
        do {
            app.avisarAqui(try await nucleo.procurarPrecedentes().recado)
            semantica = try await nucleo.semanticaDoBrain()
            await app.inicio.lerPrecedentes(nucleo)
        } catch { app.avisarAqui(error.localizedDescription) }
    }

    /// `--modo editar|conversa|nomes`, `--doc <nota.md>` e `--buscar <texto>`, uma vez.
    func atender(_ p: Pedido) {
        guard !atendeu else { return }
        atendeu = true
        if let b = p.buscar { busca = b }
        if p.modo == "conversa" { conversando = true }
        if p.modo == "nomes" { motor.nomes = true }
        guard let doc = p.documento else { return }
        app.pedir { [self] nucleo in
            situacao = try await nucleo.situacaoDoBrain()
            let n = try await nucleo.nota(caminho: doc)
            (nota, atual, noGrafo, editando) = (n, n.path, false, p.modo == "editar")
            if !abertas.contains(n.path) { abertas.append(n.path) }
            if p.modo == "editar", let texto = p.escrever, let e = editor {
                titulos = try await nucleo.grafoDoBrain().nodes.map(\.title)
                await e.ler()
                for letra in texto { e.moldura.campo.insertText(String(letra), replacementRange: NSRange(location: NSNotFound, length: 0)) }
            }
        }
    }
    @ObservationIgnored private var atendeu = false
}
