import MetisNucleo
import SwiftUI

/// Ajustes → Recursos (a "Sistema" do plano), a mesma tela do `ResourcesSection` do
/// `SettingsSystem.tsx`: memória e CPU do núcleo e de cada terminal, a cada 3 segundos.
struct SistemaView: View {
    let nucleo: Nucleo
    var aoAbrir: (String) -> Void = { _ in }

    @Environment(\.tema) private var tema
    @State private var dados: Recursos?
    @State private var erro: String?
    @State private var confirmar: String?
    @State private var fechando: String?

    private static let rotuloModelo = ["ausente": "não baixado", "baixando": "baixando…", "carregando": "carregando…",
                                       "pronto": "pronto", "parado": "parado (carrega quando precisar)", "erro": "com erro"]
    private static let rotuloAcordado = ["nunca": "nunca", "agente": "só com agente trabalhando", "sempre": "sempre"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Recursos").font(.system(size: 20, weight: .semibold)).foregroundStyle(tema.cor("tx"))
                    .padding(.bottom, 4)
                Text("Memória e CPU do núcleo e de cada terminal, contando os processos filhos (servidores, testes, builds). Atualiza a cada 3 segundos.")
                    .font(.system(size: 13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3)
                    .frame(maxWidth: 720, alignment: .leading).padding(.bottom, 18)
                if let erro { CaixaDeErro(texto: erro) }
                if dados == nil && erro == nil {
                    Text("Medindo…").font(.system(size: 12)).foregroundStyle(tema.cor("mut"))
                }
                if let dados { conteudo(dados) }
            }
            .padding(.horizontal, 32).padding(.vertical, 28)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(tema.cor("side"))
        .task {
            while !Task.isCancelled {
                await ler()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func ler() async {
        do {
            let novo = try await nucleo.recursos()
            dados = novo
            erro = nil
        } catch {
            erro = error.localizedDescription
        }
    }

    @ViewBuilder
    private func conteudo(_ dados: Recursos) -> some View {
        HStack(spacing: 12) {
            Ladrilho(rotulo: "Núcleo", valor: Formato.megabytes(dados.nucleo.mb), rodape: "CPU \(Formato.cpu(dados.nucleo.cpu))", mono: true)
            Ladrilho(rotulo: "Com todas as sessões", valor: Formato.megabytes(dados.nucleo.com_sessoes_mb),
                     rodape: "\(dados.sessoes.count) sess\(dados.sessoes.count == 1 ? "ão" : "ões")", mono: true)
            Ladrilho(rotulo: "Janelas ligadas", valor: "\(dados.janelas)", rodape: "ao núcleo agora", mono: false)
        }
        .padding(.bottom, 16)

        Cartao {
            Linha(titulo: "Modelo de significado",
                  detalhe: dados.modelo.model + (dados.modelo.disk_mb.map { " · \(Formato.megabytes($0)) no disco" } ?? "")) {
                Chip(texto: Self.rotuloModelo[dados.modelo.state] ?? dados.modelo.state, ligado: dados.modelo.state == "pronto")
            }
            if let erroModelo = dados.modelo.error, !erroModelo.isEmpty { CaixaDeErro(texto: erroModelo) }
            Linha(titulo: "Mac acordado",
                  detalhe: "Modo: \(Self.rotuloAcordado[dados.acordado.modo] ?? dados.acordado.modo) (muda em Agentes e avisos)",
                  ultima: true) {
                Chip(texto: dados.acordado.ativo ? "ativo agora" : "inativo", ligado: dados.acordado.ativo)
            }
        }

        Text("Sessões").font(.system(size: 20, weight: .semibold)).foregroundStyle(tema.cor("tx"))
            .padding(.top, 30).padding(.bottom, 12)
        let sessoes = dados.sessoes.sorted { $0.mb > $1.mb }
        if sessoes.isEmpty {
            Text("Nenhum terminal aberto.").font(.system(size: 12)).foregroundStyle(tema.cor("mut"))
        } else {
            Cartao {
                ForEach(Array(sessoes.enumerated()), id: \.element.id) { indice, sessao in
                    linhaDeSessao(sessao, ultima: indice == sessoes.count - 1)
                }
            }
        }
    }

    private func linhaDeSessao(_ s: Recursos.SessaoUso, ultima: Bool) -> some View {
        HStack(spacing: 14) {
            Button { aoAbrir(s.id) } label: {
                HStack(spacing: 8) {
                    IconeDoTipo(tipo: s.kind)
                    Text(s.title).font(.system(size: 13, weight: .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(tema.cor(EstadoSessao.token(s.status))).frame(width: 7, height: 7)
                        Text(EstadoSessao.rotulo(s.status))
                    }
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(tema.cor("mut"))
                }
            }
            .buttonStyle(.plain)
            .help("Ir para \(s.title) · \(Formato.caminhoCurto(s.cwd))")
            Spacer(minLength: 8)
            Text(Formato.megabytes(s.mb)).font(.system(size: 13, design: .monospaced)).foregroundStyle(tema.cor("tx"))
                .help("Memória (com os processos filhos)")
            Text(Formato.cpu(s.cpu)).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(tema.cor("mut"))
                .frame(minWidth: 34, alignment: .trailing).help("CPU")
            Text("\(s.processos) proc.").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(tema.cor("mut"))
                .help("Processos")
            HStack(spacing: 4) {
                ForEach(Array(s.comandos.prefix(4).enumerated()), id: \.offset) { _, comando in
                    Text(comando).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(tema.cor("elev"), in: Capsule()).foregroundStyle(tema.cor("mut"))
                        .frame(maxWidth: 120).help(comando)
                }
            }
            if confirmar == s.id {
                Button(fechando == s.id ? "Fechando…" : "Fechar mesmo") { Task { await fechar(s.id) } }
                    .buttonStyle(BotaoMetis(papel: .perigo)).disabled(fechando == s.id)
                Button("Cancelar") { confirmar = nil }.buttonStyle(BotaoMetis(papel: .normal)).disabled(fechando == s.id)
            } else {
                Button("Fechar") { confirmar = s.id }.buttonStyle(BotaoMetis(papel: .fantasma))
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { if !ultima { Rectangle().fill(tema.hair).frame(height: 1) } }
    }

    private func fechar(_ id: String) async {
        fechando = id
        try? await nucleo.fecharSessao(id)
        fechando = nil
        confirmar = nil
        dados?.sessoes.removeAll { $0.id == id }
    }
}

// MARK: - Peças da base (o equivalente de `.card`, `.setting-row`, `.chip`, `.btn`)

struct Cartao<Conteudo: View>: View {
    @Environment(\.tema) private var tema
    @ViewBuilder var conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { conteudo }
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.bottom, 16)
    }
}

struct Linha<Fim: View>: View {
    @Environment(\.tema) private var tema
    let titulo: String
    let detalhe: String
    var ultima = false
    @ViewBuilder var fim: Fim

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.system(size: 13.5, weight: .medium)).foregroundStyle(tema.cor("tx"))
                Text(detalhe).font(.system(size: 12)).foregroundStyle(tema.cor("mut"))
            }
            Spacer()
            fim
        }
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { if !ultima { Rectangle().fill(tema.hair).frame(height: 1) } }
    }
}

struct Ladrilho: View {
    @Environment(\.tema) private var tema
    let rotulo: String
    let valor: String
    let rodape: String
    let mono: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rotulo).font(.system(size: 12)).foregroundStyle(tema.cor("mut"))
            Text(valor).font(.system(size: 28, weight: .semibold, design: .rounded)).foregroundStyle(tema.cor("tx"))
                .padding(.top, 8).padding(.bottom, 4)
            Text(rodape).font(.system(size: 12, design: mono ? .monospaced : .default)).foregroundStyle(tema.cor("mut"))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct Chip: View {
    @Environment(\.tema) private var tema
    let texto: String
    let ligado: Bool

    var body: some View {
        Text(texto).font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(ligado ? tema.cor("acct") : tema.cor("mut"))
            .background(ligado ? tema.cor("acc").opacity(0.16) : tema.cor("elev"), in: Capsule())
    }
}

struct CaixaDeErro: View {
    @Environment(\.tema) private var tema
    let texto: String

    var body: some View {
        Text(texto).font(.system(size: 12.5)).foregroundStyle(tema.cor("err"))
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(tema.cor("err").opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .padding(.vertical, 6)
    }
}

struct IconeDoTipo: View {
    @Environment(\.tema) private var tema
    let tipo: String

    var body: some View {
        let (simbolo, cor) = switch tipo {
        case "claude": ("sparkle", "warn")
        case "codex": ("hexagon", "run")
        default: ("terminal", "mut")
        }
        Image(systemName: simbolo).font(.system(size: 12, weight: .semibold)).foregroundStyle(tema.cor(cor))
            .frame(width: 16)
    }
}

struct BotaoMetis: ButtonStyle {
    enum Papel { case normal, primario, perigo, fantasma }
    @Environment(\.tema) private var tema
    @Environment(\.isEnabled) private var habilitado
    let papel: Papel

    func makeBody(configuration: Configuration) -> some View {
        let fundo: Color = switch papel {
        case .normal: tema.realce
        case .primario: tema.cor("acc")
        case .perigo: tema.cor("err")
        case .fantasma: .clear
        }
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .foregroundStyle(papel == .perigo || papel == .primario ? tema.cor("onacc") : tema.cor("tx"))
            .background(fundo.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
            .overlay { if papel == .fantasma { Capsule().stroke(tema.cor("line2"), lineWidth: 1) } }
            .opacity(habilitado ? 1 : 0.45)
    }
}
