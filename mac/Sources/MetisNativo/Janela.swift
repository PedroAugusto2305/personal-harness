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
        .overlay(alignment: .bottom) { faixa }
    }

    @ViewBuilder
    private var detalhe: some View {
        if estado.nucleo == nil {
            Esperando(estado: estado)
        } else {
            switch estado.tela {
            case .terminal(let id): TerminalTela(estado: estado, id: id)
            case .projeto(let id): ProjetoTela(estado: estado, id: id)
            case .ajustes(let secao): AjustesView(estado: estado, secao: secao)
            case .inicio: InicioTela(estado: estado)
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
        }
    }
}

/// Sem núcleo ainda: procurando, subindo ou o motivo de não ter subido.
struct Esperando: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 14) {
            if let erro = estado.erro {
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
    @ViewBuilder var conteudo: Conteudo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { conteudo }
                .padding(.horizontal, 36).padding(.top, 44).padding(.bottom, 32)
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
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

/// O Início da base: quem está trabalhando agora e o núcleo. A ágora e a Entrada chegam na F3.
struct InicioTela: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        let vivas = estado.sessoesVivas
        let pedem = vivas.filter { $0.status == "waiting" }
        let trabalhando = vivas.filter { $0.status == "working" }
        Pagina {
            Cabecalho(titulo: "Início", texto: "A base da MÊTIS nativa: os terminais vivos no núcleo de uso, ao lado da MÊTIS atual. A ágora, a Entrada e as aprovações chegam na F3; por enquanto, elas seguem na MÊTIS atual.")
            HStack(spacing: 12) {
                Ladrilho(rotulo: "Pedem você", valor: "\(pedem.count)", rodape: pedem.first?.title ?? "ninguém esperando", mono: false)
                Ladrilho(rotulo: "Trabalhando", valor: "\(trabalhando.count)", rodape: "\(vivas.count) terminais abertos", mono: false)
                Ladrilho(rotulo: "Núcleo", valor: "v\(estado.versaoNucleo ?? "?")", rodape: estado.nucleo.map { Formato.caminhoCurto($0.runtime.url) } ?? "", mono: true)
            }
            .padding(.bottom, 22)
            Text("Terminais").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
            if vivas.isEmpty {
                Text("Nenhum terminal aberto no núcleo.").font(.metis(13)).foregroundStyle(tema.cor("mut"))
            } else {
                Cartao {
                    let ordem = pedem + trabalhando + vivas.filter { $0.status != "waiting" && $0.status != "working" }
                    ForEach(Array(ordem.enumerated()), id: \.element.id) { i, sessao in
                        LinhaDeSessao(estado: estado, sessao: sessao, ultima: i == ordem.count - 1)
                    }
                }
            }
        }
    }
}

/// Um projeto da barra lateral: os terminais abertos nele. Cartões de worktree e abas chegam na F2.
struct ProjetoTela: View {
    let estado: EstadoApp
    let id: String
    @Environment(\.tema) private var tema

    var body: some View {
        if let projeto = estado.projetos.first(where: { $0.id == id }) {
            let lista = estado.sessoesVivas.filter { $0.cwd == projeto.path || $0.cwd.hasPrefix(projeto.path + "/") || $0.cwd.contains("/\(projeto.name)/") }
            Pagina {
                Cabecalho(titulo: estado.barra.nomes[projeto.id] ?? projeto.name, texto: Formato.caminhoCurto(projeto.path))
                if lista.isEmpty {
                    Text("Nenhum terminal aberto neste projeto.").font(.metis(13)).foregroundStyle(tema.cor("mut")).padding(.bottom, 16)
                } else {
                    Cartao {
                        ForEach(Array(lista.enumerated()), id: \.element.id) { i, sessao in
                            LinhaDeSessao(estado: estado, sessao: sessao, ultima: i == lista.count - 1)
                        }
                    }
                }
                AvisoDeFase(texto: "Worktrees, abas, divisão da tela e a barra de entrada chegam na F2. Para abrir um terminal novo, use a MÊTIS atual.")
            }
        } else {
            TelaPorVir(estado: estado, tela: .projetos)
        }
    }
}

/// O terminal de uma sessão (o SwiftTerm da F0). As abas, a divisão e a barra de entrada chegam na F2.
struct TerminalTela: View {
    let estado: EstadoApp
    let id: String
    @Environment(\.tema) private var tema

    var body: some View {
        if let sessao = estado.sessoes[id], let nucleo = estado.nucleo {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    IconeDoTipo(tipo: sessao.kind)
                    Text(sessao.title).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                    Text(Formato.caminhoCurto(sessao.cwd)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    Spacer()
                    Text(EstadoSessao.rotulo(sessao.status)).font(.metis(12)).foregroundStyle(tema.cor(EstadoSessao.token(sessao.status)))
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
                TerminalPTY(runtime: nucleo.runtime, sessao: sessao, tema: estado.tema)
                    .id("\(sessao.id)-\(nucleo.runtime.token)")
                    .padding(10)
                    .background(tema.cor("term"))
            }
        } else {
            Pagina {
                Cabecalho(titulo: "Terminal fechado", texto: "A sessão \(id) não está mais aberta no núcleo.")
                Button("Voltar ao Início") { estado.tela = .inicio }.buttonStyle(BotaoMetis(papel: .normal))
            }
        }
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
