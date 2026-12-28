import AppKit
import MetisNucleo
import SwiftUI

/// A janela: a barra lateral e, à direita, a tela escolhida; por cima, a capa da troca de versão.
struct Raiz: View {
    @Bindable var estado: EstadoApp
    @State private var capaDeTeste: Aplicar?

    var body: some View {
        Group {
            if let arquivo = estado.pedido.reproduzir {
                ReproducaoView(arquivo: URL(fileURLWithPath: arquivo), tema: estado.tema).padding(10).background(estado.tema.cor("term"))
            } else {
                janela
            }
        }
        .environment(\.tema, estado.tema)
        .environment(\.openURL, OpenURLAction { url in estado.abrirLink(url, fora: NSEvent.modifierFlags.contains(.shift)); return .handled })
        .preferredColorScheme(estado.tema.claro ? .light : .dark)
        .task {
            if let arquivo = estado.pedido.capa, let dados = try? Data(contentsOf: URL(fileURLWithPath: arquivo)) {
                capaDeTeste = try? JSONDecoder().decode(Aplicar.self, from: dados)
            }
            estado.iniciar()
        }
    }

    private var janela: some View {
        HStack(spacing: 0) {
            BarraLateralView(estado: estado)
            ZStack {
                estado.tema.cor("side")
                ComNavegador(estado: estado) { detalhe }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if let capa = capaDeTeste ?? estado.aplicar, Atualizacao.modo(capa) != .nada {
                CapaAtualizacao(estado: estado, aplicar: capa) {
                    if capaDeTeste != nil { capaDeTeste = nil } else { estado.fecharNovidades() }
                }
            }
        }
        // ⌘K e ⌘J em qualquer tela; o clique fora fecha.
        .overlay(alignment: .top) {
            if let modo = estado.terminais.paleta {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.18).contentShape(Rectangle()).onTapGesture { estado.terminais.paleta = nil }
                    Paleta(estado: estado, modo: modo).padding(.top, 84)
                }
                .ignoresSafeArea()
            }
        }
        .sheet(item: Bindable(estado.terminais).dialogo) { FolhaDeWorktree(estado: estado, dialogo: $0).environment(\.tema, estado.tema).preferredColorScheme(estado.tema.claro ? .light : .dark) }
        .overlay(alignment: .bottom) { faixa }
        // Um pedido de aprovação segue você por qualquer tela (no Início ele já está na Entrada, e em Conectores, no alto).
        // Em cima, para não tapar a barra de entrada.
        .overlay(alignment: .topTrailing) {
            if estado.tela != .inicio, estado.tela != .conectores, let pedido = estado.aprovacoes.first { CartaoDeAprovacao(estado: estado, pedido: pedido).padding(.trailing, 20).padding(.top, 96) }
        }
    }

    @ViewBuilder
    private var detalhe: some View {
        if estado.nucleo == nil {
            Esperando(estado: estado)
        } else {
            switch estado.tela {
            case .terminais, .terminal, .projeto: TerminaisTela(estado: estado)
            case .ajustes(let secao): AjustesTela(estado: estado, secao: secao)
            case .inicio: InicioTela(estado: estado)
            case .kanban: KanbanTela(estado: estado)
            case .projetos: ProjetosTela(estado: estado)
            case .artefatos: ArtefatosTela(estado: estado)
            case .conectores: ConectoresTela(estado: estado)
            case .agentes: AgentesTela(estado: estado)
            case .estudo: EstudoTela(estado: estado)
            case .brain: BrainTela(estado: estado)
            case .quadros: QuadrosTela(estado: estado)
            default: TelaPorVir(estado: estado, tela: estado.tela)
            }
        }
    }

    /// A faixa de baixo: o que está acontecendo (reiniciando, trocando de perfil) ou o erro.
    @ViewBuilder
    private var faixa: some View {
        let tema = estado.tema
        if let texto = estado.ocupado ?? (estado.nucleo != nil ? estado.erro : nil) {
            HStack(spacing: 10) {
                if estado.ocupado != nil { ProgressView().controlSize(.small) }
                Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor(estado.ocupado != nil ? "tx" : "err"))
                if estado.ocupado == nil {
                    Button("Fechar") { estado.erro = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(tema.cor("elev"), in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .padding(.bottom, 18)
        } else if let recado = estado.recado {
            Text(recado).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(3)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                .frame(maxWidth: 560)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Sem núcleo ainda: procurando, subindo ou o motivo de não ter subido.
struct Esperando: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 14) {
            if estado.desligado, estado.ocupado == nil {
                Image(systemName: "power").font(.system(size: 32)).foregroundStyle(tema.cor("mut"))
                Text("A MÊTIS está desligada").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
                Text("O núcleo e os terminais pararam. As automações, as rotinas e os lembretes voltam quando você ligar.").font(.metis(13)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 460)
                Button("Ligar de novo") { estado.ligarDeNovo() }.buttonStyle(BotaoMetis(papel: .primario))
            } else if let erro = estado.erro {
                Image(systemName: "bolt.horizontal.circle").font(.system(size: 34)).foregroundStyle(tema.cor("err"))
                Text("O núcleo da MÊTIS está fora do ar").font(.metisTitulo(20)).foregroundStyle(tema.cor("tx"))
                Text(erro).font(.metis(13)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 520)
                Button("Tentar de novo") { estado.religar() }.buttonStyle(BotaoMetis(papel: .primario))
            } else {
                ProgressView()
                Text(estado.conexao == .fora ? "Procurando o núcleo…" : "Ligando ao núcleo…").font(.metis(13)).foregroundStyle(tema.cor("mut"))
                Text(Formato.caminhoCurto(estado.perfil.pasta.path)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Telas da base

/// Cabeçalho de tela: título em Bricolage e a linha de apoio.
struct Cabecalho: View {
    @Environment(\.tema) private var tema
    let titulo: String
    var texto: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.metisTitulo(26)).foregroundStyle(tema.cor("tx"))
            if let texto {
                Text(texto).font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).frame(maxWidth: 720, alignment: .leading)
            }
        }
        .padding(.bottom, 20)
    }
}

/// Pagina com rolagem e as margens de sempre.
struct Pagina<Conteudo: View>: View {
    @Environment(\.ajusteAceso) private var aceso
    @ViewBuilder var conteudo: Conteudo

    var body: some View {
        ScrollViewReader { rolagem in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { conteudo }
                    .padding(.horizontal, 36).padding(.top, 44).padding(.bottom, 32)
                    .frame(maxWidth: 1000, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A busca dos Ajustes: rola até a linha achada (a tela pode ter acabado de abrir, e as listas dela, de chegar).
            .task(id: aceso) {
                guard let aceso else { return }
                for espera in [80, 500] {
                    try? await Task.sleep(for: .milliseconds(espera))
                    if Task.isCancelled { return }
                    withAnimation(.easeOut(duration: 0.2)) { rolagem.scrollTo(aceso, anchor: .center) }
                }
            }
        }
    }
}

/// Uma linha de sessão (terminal) com o estado e o lugar.
struct LinhaDeSessao: View {
    @Environment(\.tema) private var tema
    let estado: EstadoApp
    let sessao: Sessao
    var ultima = false

    var body: some View {
        Button { estado.tela = .terminal(sessao.id) } label: {
            HStack(spacing: 12) {
                IconeDoTipo(tipo: sessao.kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sessao.title).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Text(Formato.caminhoCurto(sessao.cwd)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                }
                Spacer()
                Text(EstadoSessao.rotulo(sessao.status)).font(.metis(12)).foregroundStyle(tema.cor(EstadoSessao.token(sessao.status)))
                Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(tema.cor("fnt"))
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { if !ultima { Rectangle().fill(tema.hair).frame(height: 1) } }
        }
        .buttonStyle(.plain)
    }
}

/// As telas que ainda não estão no app nativo: de que fase elas são e o atalho para a MÊTIS atual.
struct TelaPorVir: View {
    let estado: EstadoApp
    let tela: Tela
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 12) {
            Text(tela.rotulo).font(.metisTitulo(26)).foregroundStyle(tema.cor("tx"))
            Text("Esta tela chega ao app nativo na \(tela.fase) (docs/MIGRACAO-SWIFT.md, seção 6). Até lá, ela segue na MÊTIS atual, ligada ao mesmo núcleo.")
                .font(.metis(13.5)).foregroundStyle(tema.cor("mut")).multilineTextAlignment(.center).frame(maxWidth: 460)
            Button("Abrir a MÊTIS atual") { Janelas.abrirMetisAtual() }.buttonStyle(BotaoMetis(papel: .primario)).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AvisoDeFase: View {
    @Environment(\.tema) private var tema
    let texto: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hammer").font(.system(size: 12)).foregroundStyle(tema.cor("acc"))
            Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("acc").opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
