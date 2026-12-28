import AVFoundation
import AppKit
import MetisNucleo
import SwiftUI

/// O sino da MÊTIS (etapa 7d): guarda os últimos avisos, conta os que faltam ler e leva cada um ao lugar dele. Com os
/// avisos deste app ligados (Ajustes → Este app), também toca com a janela em foco, avisa o Mac sem foco e põe o
/// número no Dock; até a troca, quem faz isso é a MÊTIS atual, e as duas juntas avisariam em dobro.
@MainActor @Observable
final class SinoEstado {
    private(set) var caixa: CaixaDeAvisos
    var aberto = false
    /// O aviso com o botão em andamento.
    private(set) var agindo: String?

    @ObservationIgnored private unowned let app: EstadoApp
    @ObservationIgnored private var toque: AVAudioPlayer?
    private static let chave = "avisos.caixa"

    init(app: EstadoApp) {
        self.app = app
        caixa = Preferencias.casa.data(forKey: Self.chave).flatMap { try? JSONDecoder().decode(CaixaDeAvisos.self, from: $0) } ?? CaixaDeAvisos()
        // Voltar à janela é ler o que o terminal em foco avisou.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vi() }
        }
    }

    private func mudar(_ f: (inout CaixaDeAvisos) -> Void) {
        var nova = caixa
        f(&nova)
        guard nova != caixa else { return }
        caixa = nova
        Preferencias.casa.set(try? JSONEncoder().encode(nova), forKey: Self.chave)
        numerar()
    }

    /// O número do Dock: os que faltam ler; nada em silêncio nem com os avisos deste app desligados.
    func numerar() {
        let conta = app.avisosLigados && app.ajustes?.avisos?.silencio != true ? caixa.porLer : 0
        NSApp?.dockTile.badgeLabel = conta > 0 ? "\(conta)" : nil
    }

    // MARK: - Chegar

    /// `mac`: o texto do aviso do Mac, quando ele diz mais que o do sino (de onde veio, no subtítulo).
    func avisar(_ aviso: AvisoDoSino, mac: TextoDoAviso? = nil) {
        let regras = app.ajustes?.avisos
        var entrou = false
        mudar { entrou = $0.receber(aviso, regras: regras) }
        guard entrou else { return }
        vi()
        guard app.avisosLigados, regras?.silencio != true else { return }
        let som = regras?.som != false
        if NSApp.isActive {
            if som { tocar(notas: aviso.notas, volume: regras?.volume ?? 0.6) }
        } else {
            Avisos.mostrar(.init(titulo: mac?.titulo ?? aviso.titulo, texto: mac?.texto ?? aviso.texto, subtitulo: mac?.subtitulo ?? "", som: som,
                                 alvo: aviso.alvo, grupo: aviso.sessao ?? aviso.tipo.rawValue))
        }
    }

    /// Só um aviso por erro: o nome da automação vem do núcleo, se ele responder.
    /// Com a automação aberta na frente, a faixa do canvas já conta o erro.
    func avisarAutomacao(_ id: String, erro: String) {
        if NSApp.isActive, app.tela == .automacoes, app.automacoes.aberta == id { return }
        Task {
            let nome = (try? await app.nucleo?.nomesDasAutomacoes())?[id] ?? id
            avisar(AvisoDoSino(.erro, "Automação \(nome) deu erro", erro.nadaSeVazio ?? "veja em Automações → Execuções", automacao: id),
                   mac: TextoDoAviso(titulo: "Automação “\(nome)” falhou", subtitulo: "Automações", texto: "\(erro.nadaSeVazio.map { "\($0) " } ?? "")Clique para ver em Automações."))
        }
    }

    /// `aoVivo`: o evento acabou de chegar. Relido ao religar, um erro velho não volta a avisar; o "Publicar" que ainda
    /// espera, sim.
    func lancamento(_ l: Lancamento, aoVivo: Bool) {
        if l.estado == "publicada", let v = l.versao { mudar { $0.resolver("publicar:\(v)") } }
        if aoVivo || l.estado == "publicar", let aviso = l.aviso { avisar(aviso) }
    }

    func resolver(_ chave: String) { mudar { $0.resolver(chave) } }

    /// O toque do sino, também no Testar dos Ajustes.
    func tocar(notas: Int, volume: Double) {
        let amostras = Toque.amostras(notas: notas, volume: volume)
        guard !amostras.isEmpty else { return }
        toque = try? AVAudioPlayer(data: WAV.montar(amostras, taxa: Int(Toque.taxa)))
        toque?.play()
    }

    // MARK: - Ler

    /// Com a janela em foco, ver o terminal é ler o que ele avisou.
    func vi() {
        guard NSApp?.isActive == true, app.tela == .terminais, let id = app.terminais.focada else { return }
        mudar { $0.ler(sessao: id) }
    }

    func lerTudo() { mudar { $0.lerTudo() } }
    func limpar() { mudar { $0.limpar() } }

    /// Abre o que o aviso avisou.
    func abrir(_ aviso: AvisoDoSino) {
        mudar { $0.ler(aviso.id) }
        aberto = false
        ir(aviso.alvo, sessao: aviso.sessao)
    }

    /// O clique no aviso do Mac: abre como o sino abriria.
    func abrir(alvo: String) {
        if let aviso = caixa.avisos.first(where: { !$0.lido && $0.alvo == alvo }) { return abrir(aviso) }
        ir(alvo, sessao: nil)
    }

    private func ir(_ alvo: String, sessao: String?) {
        let partes = alvo.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let id = partes.count > 1 ? partes[1] : ""
        switch partes[0] {
        case "sessao": app.verTerminal(id)
        // O cartão da aprovação aparece por cima dos Terminais: basta ir ao agente que pediu.
        case "aprovacao":
            if let sessao, app.sessoes[sessao] != nil, app.aprovacoes.contains(where: { $0.id == id }) { app.tela = .terminal(sessao) } else { app.tela = .conectores }
        case "automacao": app.tela = .automacoes; if !id.isEmpty { app.automacoes.mostrarErro(de: id) }
        case "kanban": app.tela = .kanban
        case "versao": app.tela = .ajustes(.sobre)
        case "estudo": app.tela = .estudo
        default: break
        }
    }

    /// O botão do aviso: publicar a versão lançada ou aplicar agora a que está pronta.
    func agir(_ aviso: AvisoDoSino) {
        guard agindo == nil, let acao = aviso.acao else { return }
        agindo = aviso.id
        Task {
            defer { agindo = nil }
            switch acao {
            case .atualizar(let versao):
                let motivos = await app.trocarVersao("agora")
                let chave = aviso.chave ?? "atualizar:\(versao)"
                if motivos.isEmpty { return resolver(chave) }
                if motivos.contains(where: { $0.contains("já é a versão em uso") || $0.contains("não há versão nova") }) { resolver(chave) }
                app.avisarAqui("Ainda não deu para atualizar: \(Texto.lista(motivos)). Para passar por cima, Ajustes → Sobre.")
            case .publicar(let versao):
                guard let nucleo = app.nucleo else { return app.avisarAqui("O núcleo está fora do ar.") }
                let chave = aviso.chave ?? "publicar:\(versao)"
                do {
                    let l = try await nucleo.publicarLancamento()
                    if l.estado == "publicada" {
                        resolver(chave)
                        app.avisarAqui("MÊTIS \(l.versao ?? versao) publicada: o main e a tag estão no GitHub.")
                    } else { app.avisarAqui("O push ainda não foi: \(l.push_erro?.nadaSeVazio ?? "tente de novo daqui a pouco").") }
                } catch {
                    if error.localizedDescription.contains("não há versão esperando") { resolver(chave) }
                    app.avisarAqui("Não deu para publicar: \(error.localizedDescription)")
                }
            }
        }
    }
}

// MARK: - Na tela

/// O sino no alto da barra lateral, com a lista num balão.
struct Sino: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        @Bindable var sino = estado.sino!
        let conta = sino.caixa.porLer
        Button { sino.aberto.toggle() } label: {
            Image(systemName: conta > 0 ? "bell.badge" : "bell").symbolRenderingMode(.palette).foregroundStyle(tema.cor(conta > 0 ? "wait" : "mut"), tema.cor("mut")).font(.system(size: 14))
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(conta > 0 ? Texto.plural(conta, "aviso sem ler", "avisos sem ler") : "Avisos dos agentes, aprovações e automações")\(teclas("avisos"))")
        .accessibilityLabel(conta > 0 ? "Avisos: \(conta) sem ler" : "Avisos")
        .popover(isPresented: $sino.aberto, arrowEdge: .bottom) { ListaDoSino(estado: estado).environment(\.tema, tema) }
    }
}

struct ListaDoSino: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        let sino = estado.sino!, avisos = sino.caixa.avisos
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Avisos").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer()
                if sino.caixa.porLer > 0 { BotaoDeTexto(texto: "Marcar tudo como lido") { sino.lerTudo() } } else if !avisos.isEmpty { BotaoDeTexto(texto: "Limpar") { sino.limpar() } }
            }
            .padding(.horizontal, 14).frame(height: 40)
            Rectangle().fill(tema.hair).frame(height: 1)
            if avisos.isEmpty {
                Text("Nada por aqui. Quando um agente terminar, esperar você, pedir aprovação ou uma automação der erro, o aviso aparece aqui.")
                    .font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(2).padding(16)
            } else {
                // Do tamanho da lista até onde cabe; daí em diante, rola.
                let lista = VStack(alignment: .leading, spacing: 1) { ForEach(avisos) { linha($0, sino) } }.padding(6)
                ViewThatFits(in: .vertical) { lista; ScrollView { lista } }.frame(maxHeight: 440)
            }
        }
        .frame(width: 380)
        .background(tema.cor("bg"))
    }

    private func linha(_ a: AvisoDoSino, _ sino: SinoEstado) -> some View {
        ComMouse { sobre in
            VStack(alignment: .leading, spacing: 8) {
                Button { sino.abrir(a) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: a.tipo.simbolo).font(.system(size: 12, weight: .semibold)).foregroundStyle(tema.cor(a.tipo.cor)).frame(width: 18).padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.titulo).font(.metis(12.5, a.lido ? .regular : .medium)).foregroundStyle(tema.cor(a.lido ? "mut" : "tx")).lineLimit(2)
                            if !a.texto.isEmpty { Text(a.texto).font(.metis(11.5)).foregroundStyle(tema.cor(a.lido ? "fnt" : "mut")).lineLimit(a.acao == nil ? 2 : 4) }
                        }
                        Spacer(minLength: 6)
                        Text(Formato.ha(a.quando)).font(.metisMono(10)).foregroundStyle(tema.cor("fnt")).padding(.top, 2)
                        Circle().fill(a.lido ? .clear : tema.cor("acc")).frame(width: 7, height: 7).padding(.top, 5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let acao = a.acao {
                    Button(rotulo(acao, andando: sino.agindo == a.id)) { sino.agir(a) }.buttonStyle(BotaoMetis(papel: .primario)).disabled(sino.agindo != nil).padding(.leading, 28)
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func rotulo(_ acao: AvisoDoSino.Acao, andando: Bool) -> String {
        switch acao {
        case .atualizar: andando ? "Começando…" : "Atualizar agora"
        case .publicar(let v): andando ? "Publicando…" : "Publicar \(v)"
        }
    }
}

extension AvisoDoSino.Tipo {
    var simbolo: String {
        switch self {
        case .terminou: "checkmark"
        case .espera: "questionmark"
        case .aprovacao: "hand.raised"
        case .erro: "exclamationmark"
        case .versao: "arrow.up"
        case .estudo: "timer"
        }
    }

    var cor: String {
        switch self {
        case .terminou: "ok"
        case .espera, .aprovacao: "wait"
        case .erro: "err"
        case .versao, .estudo: "acct"
        }
    }
}
