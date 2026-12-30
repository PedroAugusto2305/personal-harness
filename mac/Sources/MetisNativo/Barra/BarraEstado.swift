import AppKit
import MetisNucleo
import SwiftUI

/// Um anexo na barra: a prévia e se já subiu (o caminho é o que o agente recebe).
struct AnexoNaBarra: Identifiable, Equatable {
    let id = UUID()
    var nome: String
    var tipo: String
    var tamanho: Int?
    var caminho: String?
    var local: NSImage?
    var estado: CartaoDeAnexo.Estado
}

/// A barra de entrada de uma sessão (o `Dock.tsx`): o rascunho, os anexos, as sugestões, o modelo e a
/// força, o ditado e a mensagem que espera. Uma por sessão, guardada fora da tela: trocar de aba não
/// perde o que você escreveu, e o rascunho passa para a sessão que toma o lugar desta.
@MainActor @Observable
final class BarraDoAgente {
    struct Sugestao: Equatable {
        struct Item: Equatable { var rotulo: String, detalhe: String, texto: String, mono: Bool }
        /// Onde começa o que a sugestão troca (o `/` ou o `@`), em UTF-16.
        var inicio: Int
        var comando: Bool
        var itens: [Item]
        var escolhida = 0
    }

    private(set) var sessao: String
    @ObservationIgnored unowned let app: EstadoApp

    var texto = "" { didSet { if texto != oldValue { erro = nil } } }
    var anexos: [AnexoNaBarra] = []
    var erro: String?
    /// Mensagem pedida com o anexo subindo, o agente abrindo ou um menu na tela (true: envia; false: só cola).
    private(set) var fila: Bool?
    private(set) var esperaMenu = false
    /// Com a mensagem esperando o menu, ↑↓ daqui já mexeram nele: o próximo ⏎ confirma a opção.
    @ObservationIgnored private var escolheuNoMenu = false
    private(set) var aplicando: String?
    private(set) var modelos: ModelosDaSessao?
    private var avisoFechado: String?
    var sugestao: Sugestao?
    let ditado = Ditado()

    @ObservationIgnored weak var campo: CampoDeTexto?
    @ObservationIgnored private var espera: Task<Void, Never>?
    @ObservationIgnored private var comandos: [ComandoDaBarra]?
    @ObservationIgnored private var cofre: String?
    @ObservationIgnored private var pergunta: Task<Void, Never>?

    init(sessao: String, app: EstadoApp) {
        self.sessao = sessao
        self.app = app
    }

    private var hospede: HospedeDoTerminal? { app.terminais.hospedes[sessao] }
    private var dados: Sessao? { app.sessoes[sessao] }

    var vazia: Bool { texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && anexos.isEmpty }
    var enviando: Bool { anexos.contains { $0.estado == .enviando } }
    var quebrada: Bool { anexos.contains { if case .erro = $0.estado { true } else { false } } }

    /// A sessão desta barra foi reaberta com outro id: o rascunho e os anexos seguem com ela.
    func mudarPara(_ id: String) {
        sessao = id
        modelos = nil
        comandos = nil
    }

    // MARK: - Texto

    func focar() { campo.map { _ = $0.window?.makeFirstResponder($0) } }

    /// Junta um texto no fim, com espaço (o ditado, uma nota do diff).
    func inserir(_ novo: String) {
        let limpo = novo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return }
        texto = texto.isEmpty || texto.last?.isWhitespace == true ? texto + limpo : texto + " " + limpo
        noFim()
    }

    private func noFim() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let campo = self?.campo else { return }
                campo.window?.makeFirstResponder(campo)
                campo.setSelectedRange(NSRange(location: (campo.string as NSString).length, length: 0))
                campo.scrollRangeToVisible(campo.selectedRange())
            }
        }
    }

    // MARK: - Sugestões

    /// Olha o que está antes do cursor e abre (ou fecha) as sugestões.
    func procurarSugestao(_ antes: String) {
        pergunta?.cancel()
        guard let nucleo = app.nucleo, let gatilho = RegrasDaBarra.gatilho(antes) else {
            sugestao = nil
            return
        }
        let fim = (antes as NSString).length
        let sessao = self.sessao
        pergunta = Task {
            var nova: Sugestao?
            switch gatilho {
            case .comando(let busca):
                if comandos == nil { comandos = try? await nucleo.comandos(sessao) }
                let itens = RegrasDaBarra.filtrar(comandos ?? [], busca).map {
                    Sugestao.Item(rotulo: $0.nome, detalhe: $0.descricao.isEmpty ? $0.origem : $0.descricao, texto: $0.nome + " ", mono: true)
                }
                nova = Sugestao(inicio: 0, comando: true, itens: itens)
            case .nota(let busca):
                try? await Task.sleep(for: .milliseconds(90))  // digitando, não pergunta a cada letra
                if Task.isCancelled { return }
                if cofre == nil { cofre = try? await nucleo.pastaDoBrain() }
                let raiz = (cofre ?? "").hasSuffix("/") ? String((cofre ?? "").dropLast()) : cofre ?? ""
                let notas = (try? await nucleo.notas(busca)) ?? []
                nova = Sugestao(inicio: fim - (busca as NSString).length - 1, comando: false, itens: notas.map {
                    // O agente lê pelo caminho; o [[título]] deixa claro de que nota se trata.
                    .init(rotulo: $0.titulo, detalhe: [$0.tipo, $0.projeto].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                          texto: "a nota do Brain [[\($0.titulo)]] (\(raiz)/\($0.path)) ", mono: false)
                })
            }
            if Task.isCancelled { return }
            sugestao = nova.flatMap { $0.itens.isEmpty ? nil : $0 }
        }
    }

    func aceitar(_ item: Sugestao.Item) {
        guard let s = sugestao, let campo else { return }
        let cursor = campo.selectedRange().location
        let faixa = NSRange(location: s.inicio, length: max(0, cursor - s.inicio))
        sugestao = nil
        campo.window?.makeFirstResponder(campo)
        campo.insertText(item.texto, replacementRange: faixa)
        pergunta?.cancel()
        sugestao = nil
    }

    /// O botão Nota: põe o @ no cursor e abre a lista de notas do Brain (o mesmo de digitar @).
    func citarNota() {
        guard let campo else { return }
        campo.window?.makeFirstResponder(campo)
        let antes = (campo.string as NSString).substring(to: campo.selectedRange().location)
        campo.insertText(antes.isEmpty || antes.last?.isWhitespace == true ? "@" : " @", replacementRange: campo.selectedRange())
    }

    // MARK: - Anexos

    func escolherArquivos() {
        let painel = NSOpenPanel()
        painel.allowsMultipleSelection = true
        painel.canChooseDirectories = true
        painel.message = "O agente recebe o caminho de cada arquivo."
        if painel.runModal() == .OK { anexar(painel.urls.map(\.path)) }
    }

    /// Arquivos que já estão no Mac (arrastados, escolhidos, copiados no Finder): vão pelo caminho original.
    func anexar(_ caminhos: [String]) {
        erro = nil
        for caminho in caminhos where !anexos.contains(where: { $0.caminho == caminho }) {
            let nome = (caminho as NSString).lastPathComponent
            let novo = AnexoNaBarra(nome: nome, tipo: RegrasDaBarra.tipo(nome), caminho: caminho, estado: .pronto)
            anexos.append(novo)
            guard let nucleo = app.nucleo else { continue }
            Task {
                guard let info = try? await nucleo.anexo(caminho) else { return }  // sem informação, o caminho vai do mesmo jeito
                mudar(novo.id) { $0.nome = info.nome; $0.tipo = info.tipo; $0.tamanho = info.tamanho }
            }
        }
        focar()
    }

    /// Um print colado: sobe para a pasta de anexos do núcleo, com a prévia na hora.
    func anexarImagem(_ png: Data) {
        guard let nucleo = app.nucleo else { return }
        erro = nil
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        let grande = png.count > RegrasDaBarra.maximoDoAnexo
        let novo = AnexoNaBarra(nome: "print-\(f.string(from: Date())).png", tipo: "imagem", tamanho: png.count, local: NSImage(data: png),
                                estado: grande ? .erro("grande demais (\(RegrasDaBarra.tamanho(png.count)); máximo 50 MB)") : .enviando)
        anexos.append(novo)
        guard !grande else { return }
        Task {
            do {
                let info = try await nucleo.subir(png, nome: novo.nome)
                mudar(novo.id) { $0.caminho = info.caminho; $0.tipo = info.tipo; $0.tamanho = info.tamanho; $0.estado = .pronto }
            } catch {
                mudar(novo.id) { $0.estado = .erro("não subiu: \(error.localizedDescription)") }
            }
        }
    }

    private func mudar(_ id: UUID, _ f: (inout AnexoNaBarra) -> Void) {
        if let i = anexos.firstIndex(where: { $0.id == id }) { f(&anexos[i]) }
    }

    func tirar(_ id: UUID) {
        anexos.removeAll { $0.id == id }
        focar()
    }

    // MARK: - Enviar

    /// O agente acabou de abrir: a mensagem espera ele ficar pronto para receber.
    private var pronto: Bool {
        guard let s = dados, hospede?.situacao == .ligado else { return false }
        let idade = Date().timeIntervalSince1970 - (s.created_at ?? 0)
        return s.kind == "claude" ? s.status != "starting" || idade > 20 : idade > 2.5
    }

    func enviar(_ comEnter: Bool = true) {
        if vazia {
            fila = nil
            esperaMenu = false
            return
        }
        guard dados?.viva == true else { erro = "O agente saiu: reinicie para mandar."; return }
        if quebrada { erro = "Tire o anexo com problema (×) para enviar."; return }
        // Com um menu do agente na tela, a mensagem espera na barra: o Enter dela escolheria a opção marcada.
        let segura = hospede?.menuSegura == true
        if enviando || !pronto || aplicando != nil || segura {
            if segura, !esperaMenu { escolheuNoMenu = false }
            fila = comEnter
            esperaMenu = segura
            esperar()
            return
        }
        mandar(comEnter)
    }

    private func mandar(_ comEnter: Bool) {
        let mensagem = RegrasDaBarra.mensagem(texto, anexos: anexos.compactMap(\.caminho))
        guard let hospede else { return }
        if comEnter {
            hospede.submeter(mensagem)
            app.terminais.conversa(sessao).mandou(mensagem)
        } else {
            hospede.colar(mensagem)
            hospede.focar()
        }
        texto = ""
        anexos = []
        sugestao = nil
        fila = nil
        esperaMenu = false
        erro = nil
    }

    /// A mensagem pedida vai sozinha quando dá: o anexo subiu, o agente abriu, o menu fechou (de vez:
    /// a tela pisca enquanto o agente redesenha, então precisa estar fechado em duas conferidas).
    private func esperar() {
        guard espera == nil else { return }
        espera = Task {
            var fechado = 0
            while !Task.isCancelled, let comEnter = fila {
                try? await Task.sleep(for: .milliseconds(250))
                if vazia { fila = nil; esperaMenu = false; break }
                if quebrada { fila = nil; erro = "Um anexo não subiu: tire-o (×) e envie de novo."; break }
                if dados?.viva != true { fila = nil; esperaMenu = false; break }
                if hospede?.menuSegura == true {
                    fechado = 0
                    esperaMenu = true
                    continue
                }
                if esperaMenu {
                    fechado += 1
                    if fechado < 2 { continue }
                    esperaMenu = false
                }
                if !enviando, pronto, aplicando == nil { mandar(comEnter) }
            }
            espera = nil
        }
    }

    func desistirDaFila() {
        fila = nil
        esperaMenu = false
    }

    // MARK: - Teclas

    /// A tecla no campo. true: já foi tratada.
    func tecla(_ evento: NSEvent) -> Bool {
        let mods = evento.modifierFlags.intersection([.command, .shift, .option, .control])
        enum Tecla { case cima, baixo, enter, esc, tab, outra }
        let tecla: Tecla = switch evento.keyCode {
        case 126: .cima
        case 125: .baixo
        case 36, 76: .enter
        case 53: .esc
        case 48: .tab
        default: .outra
        }
        // Sugestões abertas: ↑↓ escolhem, ⏎ ou ⇥ aceitam, Esc fecha.
        if var s = sugestao {
            switch tecla {
            case .cima, .baixo:
                s.escolhida = (s.escolhida + (tecla == .baixo ? 1 : -1) + s.itens.count) % s.itens.count
                sugestao = s
                return true
            case .esc:
                sugestao = nil
                return true
            case .enter, .tab:
                let item = s.itens[min(s.escolhida, s.itens.count - 1)]
                // ⏎ com o comando já inteiro na barra envia, em vez de só acrescentar o espaço.
                if tecla == .enter, s.comando, texto.trimmingCharacters(in: .whitespacesAndNewlines) == item.rotulo { sugestao = nil } else if mods.isEmpty {
                    aceitar(item)
                    return true
                }
            case .outra: break
            }
        }
        guard let hospede else { return false }
        // Barra vazia: as teclas de menu vão para o agente (escolher, confirmar, interromper, trocar de
        // modo). Com um menu dele na tela, ↑↓ e Esc vão mesmo com texto na barra.
        let menuAgora = [.cima, .baixo, .esc].contains(tecla) && hospede.menuNaTela
        if (texto.isEmpty && anexos.isEmpty) || menuAgora {
            let sequencia: String? = switch tecla {
            case .tab where mods == .shift: "\u{1b}[Z"
            case .cima where mods.isEmpty: "\u{1b}[A"
            case .baixo where mods.isEmpty: "\u{1b}[B"
            case .enter where mods.isEmpty: "\r"
            case .esc where mods.isEmpty: "\u{1b}"
            case .outra where mods == .control && evento.charactersIgnoringModifiers?.lowercased() == "c": "\u{3}"
            default: nil
            }
            if let sequencia {
                hospede.digitar(sequencia)
                escolheuNoMenu = menuAgora && tecla != .esc
                return true
            }
        }
        // A mensagem espera o menu; depois de escolher com ↑↓ daqui, o ⏎ confirma a opção. Sem ter
        // mexido, um ⏎ a mais por hábito não escolhe a opção que veio marcada.
        if tecla == .enter, !mods.contains(.shift), esperaMenu, escolheuNoMenu, hospede.menuSegura {
            escolheuNoMenu = false
            hospede.digitar("\r")
            return true
        }
        if tecla == .enter, !mods.contains(.shift) {
            enviar(!mods.contains(.option))
            return true
        }
        return false
    }

    // MARK: - Ditado

    func alternarDitado() {
        switch ditado.fase {
        case .parado: ditar()
        case .gravando: pararDitado()
        default: break
        }
    }

    private func ditar() {
        guard let nucleo = app.nucleo else { return }
        erro = nil
        Task { try? await nucleo.prepararVoz() }  // o modelo carrega enquanto você fala
        Task {
            do { try await ditado.comecar { [weak self] in self?.pararDitado() } } catch { erro = error.localizedDescription }
        }
    }

    func pararDitado() {
        guard let nucleo = app.nucleo else { return ditado.descartar() }
        Task {
            do {
                let falado = try await ditado.parar(nucleo)
                if falado.isEmpty { erro = "Não deu para ouvir nada. Tente de novo mais perto do microfone." } else { inserir(falado) }
            } catch { erro = "Falha ao transcrever: \(error.localizedDescription)" }
        }
    }

    // MARK: - Modelo e força

    func lerModelos(atualizar: Bool = false) async {
        guard let nucleo = app.nucleo else { return }
        let id = sessao
        if let lidos = try? await nucleo.modelos(id, atualizar: atualizar), id == sessao { modelos = lidos }
    }

    /// Pergunta de novo à CLI quais versões ela tem (saiu uma nova).
    func atualizarModelos() {
        Task {
            await lerModelos(atualizar: true)
            app.avisarAqui(modelos?.da_cli == true ? "Lista de modelos atualizada." : "A CLI não informou os modelos: ficam os nomes gerais.")
        }
    }

    /// A versão em uso não é a escolhida, ou saiu da lista. Fechado, só volta se mudar.
    var avisoDoModelo: String? {
        guard let s = dados, let texto = RegrasDaBarra.avisoDoModelo(s, modelos), texto != avisoFechado else { return nil }
        return texto
    }
    func fecharAvisoDoModelo() { avisoFechado = avisoDoModelo }

    /// Por que não dá para trocar o modelo agora (nil: dá).
    var travaDoModelo: String? {
        guard let s = dados else { return "Abra um agente" }
        if let aplicando { return aplicando }
        if s.status == "working" { return "O agente está trabalhando: troque quando ele terminar a resposta" }
        if s.atencao == "pergunta" { return "O agente espera uma resposta sua: responda antes de trocar" }
        return s.viva ? nil : "O agente saiu"
    }

    func escolherModelo(_ id: String?) {
        // A força escolhida que o modelo novo não aceita volta ao padrão.
        let forca = dados?.esforco.flatMap { modelos?.forcas(id).contains($0) == true ? $0 : nil }
        ajustar(modelo: id, forca: forca, com: id.map { modelos?.nome($0) ?? $0 } ?? "o modelo padrão")
    }

    func escolherForca(_ id: String?) {
        ajustar(modelo: dados?.modelo, forca: id, com: id.map { "força \(RegrasDaBarra.nomeDaForca($0).lowercased())" } ?? "a força padrão")
    }

    private func ajustar(modelo: String?, forca: String?, com: String) {
        guard let nucleo = app.nucleo, let s = dados, travaDoModelo == nil else { return }
        aplicando = "Reabrindo o \(s.kind == "codex" ? "Codex" : "Claude") com \(com)…"
        erro = nil
        Task {
            do {
                let (nova, _) = try await nucleo.ajustar(s.id, modelo: modelo, esforco: forca)
                app.terminais.trocarSessao(s.id, por: nova)
                await lerModelos()
            } catch { erro = "Não deu para trocar: \(error.localizedDescription)" }
            aplicando = nil
        }
    }
}
