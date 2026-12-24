import AppKit
import MetisNucleo
import SwiftUI

/// A barra lateral da MÊTIS (o `AppSidebar.tsx` da v1.9.0, o protótipo aprovado em 2026-12-03): as
/// telas, a Equipe com quem está trabalhando, os Projetos, o uso dos planos, o perfil e os Ajustes.
struct BarraLateralView: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema

    /// Cores de projeto do Obsidian ("1" a "6") e o padrão por posição, como na tela React.
    static let obsidian = ["1": "#ff5555", "2": "#ffb86c", "3": "#f1fa8c", "4": "#50fa7b", "5": "#8be9fd", "6": "#bd93f9"]
    static let coresDeProjeto = ["#82a0ff", "#8be9fd", "#ff79c6", "#bd93f9", "#ffb86c", "#a9aec9"]

    private var recolhida: Bool { estado.barraRecolhida }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topo
            navegacao
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    equipe
                    projetos
                }
            }
            .scrollIndicators(.never)
            rodape
        }
        .frame(width: recolhida ? 68 : 248)
        .background(tema.cor("bar"))
        .overlay(alignment: .trailing) { Rectangle().fill(tema.hair).frame(width: 1) }
    }

    // MARK: - Topo e telas

    private var topo: some View {
        let arranjo = recolhida ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return arranjo {
            if !recolhida {
                Text("MÊTIS").font(.metisTitulo(15, .bold)).foregroundStyle(tema.cor("tx")).tracking(0.6)
                Text("nativa").font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt"))
            }
            if !recolhida { Spacer(minLength: 0) }
            Sino(estado: estado)
            Button { estado.barraRecolhida.toggle() } label: {
                Image(systemName: "sidebar.left").font(.system(size: 14)).foregroundStyle(tema.cor("mut"))
            }
            .buttonStyle(.plain)
            .help((recolhida ? "Abrir a barra" : "Recolher a barra") + teclas("barra.lateral"))
        }
        // Os botões da janela (fechar, minimizar) moram aqui em cima, na moldura escondida.
        .frame(maxWidth: .infinity)
        .padding(.top, 42).padding(.horizontal, 16).padding(.bottom, 10)
    }

    private var navegacao: some View {
        VStack(spacing: 1) {
            ForEach(Tela.navegacao, id: \.rotulo) { item in
                ItemDaBarra(simbolo: item.simbolo, rotulo: item.rotulo, ligado: estado.tela == item.tela, recolhida: recolhida, pedem: pedem(item.tela)) {
                    estado.tela = item.tela
                }
                .help(recolhida ? item.rotulo : "\(item.rotulo) (⌘\(item.atalho))")
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 8)
    }

    /// No Início, os pedidos e as conversas esperando resposta; em Conectores, as aprovações.
    private func pedem(_ tela: Tela) -> Int {
        switch tela {
        case .inicio: estado.aprovacoes.count + estado.sessoesVivas.count { $0.kind != "shell" && $0.status == "waiting" && $0.atencao != "terminou" }
        case .conectores: estado.aprovacoes.count
        default: 0
        }
    }

    // MARK: - Equipe

    /// Quem tem conversa aberta, na ordem do que mais pede você; o resto descansa.
    private var time: [(agente: Agente, sessao: Sessao?)] {
        let vivas = estado.sessoesVivas
        return estado.agentes.map { agente in
            let proprias = vivas.filter { $0.agent == agente.id }
            let principal = proprias.first { $0.status == "waiting" } ?? proprias.first { $0.status == "working" } ?? proprias.first
            return (agente, principal)
        }
        .sorted { a, b in
            let ordem = { (s: Sessao?) in s == nil ? 3 : s!.status == "waiting" ? 0 : s!.status == "working" ? 1 : 2 }
            return ordem(a.sessao) != ordem(b.sessao) ? ordem(a.sessao) < ordem(b.sessao)
                : a.agente.name.localizedCompare(b.agente.name) == .orderedAscending
        }
    }

    private var equipe: some View {
        let lista = time
        let ativos = lista.filter { $0.sessao != nil }
        let descansando = lista.filter { $0.sessao == nil }
        return VStack(alignment: .leading, spacing: 2) {
            TituloDeSecao(texto: "Equipe · \(estado.agentes.count)", recolhida: recolhida) { estado.tela = .agentes }
            ForEach(ativos, id: \.agente.id) { item in
                let sessao = item.sessao!
                let sub = sessao.status == "waiting" ? "pede você" : sessao.status == "working" ? sessao.title : "parado"
                Button { estado.tela = .terminal(sessao.id) } label: {
                    HStack(spacing: 10) {
                        Busto(agente: item.agente, estado: estado, tamanho: recolhida ? 32 : 34)
                            .overlay(alignment: .bottomTrailing) { PontoDeEstado(status: sessao.status).offset(x: 2, y: 2) }
                        if !recolhida {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.agente.name).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                                Text(sub).font(.metisMono(10.5)).lineLimit(1)
                                    .foregroundStyle(tema.cor(sessao.status == "waiting" ? "wait" : sessao.status == "working" ? "run" : "fnt"))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(estado.tela == .terminais && estado.terminais.focada == sessao.id ? tema.cor("elev") : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(item.agente.name) · \(sub)")
            }
            if !descansando.isEmpty {
                Button { estado.tela = .agentes } label: {
                    HStack(spacing: -6) {
                        ForEach(descansando.prefix(recolhida ? 1 : 4), id: \.agente.id) { item in
                            Busto(agente: item.agente, estado: estado, tamanho: 24, apagado: true)
                        }
                        if !recolhida {
                            Text(descansando.count == 1 ? "1 descansando" : "\(descansando.count) descansando")
                                .font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.leading, 14)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .help(descansando.map(\.agente.name).joined(separator: ", "))
            }
            if estado.agentes.isEmpty && !recolhida {
                Text("Nenhum agente ainda").font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 8)
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 10)
    }

    // MARK: - Projetos

    private func corDoProjeto(_ projeto: Projeto, _ indice: Int) -> String {
        if let valor = estado.barra.cores[projeto.id] {
            if Tema.rgb(valor) != nil { return valor }
            if let obsidian = Self.obsidian[valor] { return obsidian }
        }
        return Self.coresDeProjeto[indice % Self.coresDeProjeto.count]
    }

    private func sessoesEm(_ projeto: Projeto) -> Int {
        estado.sessoesVivas.filter { $0.cwd == projeto.path || $0.cwd.hasPrefix(projeto.path + "/") || $0.cwd.contains("/\(projeto.name)/") }.count
    }

    private var projetos: some View {
        VStack(alignment: .leading, spacing: 1) {
            TituloDeSecao(texto: "Projetos", recolhida: recolhida) { estado.tela = .projetos }
            ForEach(Array(estado.projetos.enumerated()), id: \.element.id) { indice, projeto in
                let ligado = estado.tela == .terminais && estado.terminais.lugarAtual?.projeto.id == projeto.id
                let n = sessoesEm(projeto)
                Button { estado.tela = .projeto(projeto.id) } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3).fill(Tema.ns(corDoProjeto(projeto, indice)).swiftUI).frame(width: 10, height: 10)
                        if !recolhida {
                            Text(estado.barra.nomes[projeto.id] ?? projeto.name).font(.metis(13)).lineLimit(1)
                                .foregroundStyle(tema.cor(ligado ? "tx" : "mut"))
                            Spacer(minLength: 0)
                            if n > 0 { Text("\(n)").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")) }
                        }
                    }
                    .padding(.horizontal, 10).frame(height: Aparencia.altura(30))
                    .background(ligado ? tema.cor("elev") : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(recolhida ? projeto.name : projeto.path)
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 12)
    }

    // MARK: - Rodapé

    private var rodape: some View {
        VStack(spacing: 8) {
            if !recolhida { CartaoDeUso(estado: estado) }
            HStack(spacing: 8) {
                Button { estado.tela = .ajustes(.nucleo) } label: {
                    HStack(spacing: 9) {
                        let nome = estado.perfis?.perfis.first { $0.id == estado.perfis?.atual }?.nome ?? "Pedro"
                        Text(String(nome.prefix(2)).uppercased()).font(.metis(11.5, .semibold)).foregroundStyle(tema.cor("onacc"))
                            .frame(width: 30, height: 30)
                            .background(tema.cor(estado.conexao == .noAr ? "acc" : estado.conexao == .fora ? "err" : "fnt"), in: RoundedRectangle(cornerRadius: 9))
                        if !recolhida {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(nome).font(.metis(12.5, .medium)).foregroundStyle(tema.cor("tx"))
                                Text("v\(Versao.app) · \(estado.conexao == .noAr ? "no ar" : estado.conexao.rotulo)").font(.metisMono(10)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Núcleo e perfis")
                if !recolhida {
                    Spacer(minLength: 0)
                    BotaoIcone(simbolo: "paintpalette", ajuda: "Tema: \(estado.tema.nome) (clique troca)") { estado.proximoTema() }
                    BotaoIcone(simbolo: estado.tela.ehAjustes ? "gearshape.fill" : "gearshape", ajuda: "Ajustes\(teclas("ajustes"))") {
                        estado.fazer("ajustes")
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(tema.hair).frame(height: 1) }
    }
}

extension Tela {
    var ehAjustes: Bool { if case .ajustes = self { true } else { false } }
}

enum Versao {
    /// A versão deste app (a do núcleo de onde ele foi montado).
    static var app: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
}

extension NSColor {
    var swiftUI: Color { Color(nsColor: self) }
}

// MARK: - Peças

struct ItemDaBarra: View {
    @Environment(\.tema) private var tema
    let simbolo: String
    let rotulo: String
    let ligado: Bool
    let recolhida: Bool
    /// Quantas coisas pedem você nessa tela.
    var pedem = 0
    let acao: () -> Void
    @State private var sobre = false

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 11) {
                // Nem todo símbolo tem a versão preenchida (server.rack): sem ela, fica o contorno.
                let cheio = simbolo + ".fill"
                Image(systemName: ligado && NSImage(systemSymbolName: cheio, accessibilityDescription: nil) != nil ? cheio : simbolo)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 14)).frame(width: 20)
                    .foregroundStyle(tema.cor(ligado ? "acc" : "mut"))
                if !recolhida {
                    Text(rotulo).font(.metis(13.5, ligado ? .medium : .regular)).foregroundStyle(tema.cor(ligado ? "tx" : "mut"))
                    Spacer(minLength: 0)
                    if pedem > 0 {
                        Text("\(pedem)").font(.metisMono(11, .medium)).foregroundStyle(tema.cor("wait")).padding(.horizontal, 6).background(tema.cor("wait").opacity(0.16), in: Capsule())
                    }
                }
            }
            .overlay(alignment: .topTrailing) { if recolhida && pedem > 0 { Circle().fill(tema.cor("wait")).frame(width: 7, height: 7).offset(x: 3, y: -3) } }
            .padding(.horizontal, 10).frame(height: Aparencia.altura(32))
            .background(ligado ? tema.cor(tema.claro ? "bg" : "elev") : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sobre = $0 }
    }
}

struct TituloDeSecao: View {
    @Environment(\.tema) private var tema
    let texto: String
    var recolhida = false
    let acao: () -> Void

    var body: some View {
        if recolhida {
            Rectangle().fill(tema.hair).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 8)
        } else {
            titulo
        }
    }

    private var titulo: some View {
        Button(action: acao) {
            Text(texto.uppercased()).font(.metis(10.5, .semibold)).tracking(0.8).foregroundStyle(tema.cor("fnt"))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 6)
    }
}

struct BotaoIcone: View {
    @Environment(\.tema) private var tema
    let simbolo: String
    let ajuda: String
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Image(systemName: simbolo).font(.system(size: 14)).foregroundStyle(tema.cor("mut")).frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(ajuda)
    }
}

struct PontoDeEstado: View {
    @Environment(\.tema) private var tema
    let status: String

    var body: some View {
        Circle().fill(tema.cor(EstadoSessao.token(status))).frame(width: 9, height: 9)
            .overlay { Circle().stroke(tema.cor("bar"), lineWidth: 2) }
    }
}

/// O busto do agente: a sprite pintada que o núcleo guarda; sem ela, as iniciais na cor dele.
struct Busto: View {
    @Environment(\.tema) private var tema
    let agente: Agente
    let estado: EstadoApp
    var tamanho: CGFloat = 34
    var apagado = false

    var body: some View {
        let cor = agente.color.flatMap { Tema.rgb($0) != nil ? Tema.ns($0).swiftUI : nil } ?? tema.cor("acc")
        ZStack {
            RoundedRectangle(cornerRadius: tamanho * 0.3).fill(cor.opacity(0.22))
            if let url = estado.nucleo?.sprite(agente: agente) {
                AsyncImage(url: url) { fase in
                    if let imagem = fase.image {
                        imagem.resizable().interpolation(.none).scaledToFill()
                    } else {
                        iniciais(cor)
                    }
                }
            } else {
                iniciais(cor)
            }
        }
        .frame(width: tamanho, height: tamanho)
        .clipShape(RoundedRectangle(cornerRadius: tamanho * 0.3))
        .overlay { RoundedRectangle(cornerRadius: tamanho * 0.3).stroke(tema.cor("bar"), lineWidth: apagado ? 2 : 0) }
        .opacity(apagado ? 0.55 : 1)
    }

    private func iniciais(_ cor: Color) -> some View {
        Text(String(agente.name.prefix(1)).uppercased()).font(.metisTitulo(tamanho * 0.45, .bold)).foregroundStyle(cor)
    }
}

/// Uso dos planos na janela de 5 horas, da conta em uso de cada CLI (o `UsageCard` da tela React).
struct CartaoDeUso: View {
    @Environment(\.tema) private var tema
    let estado: EstadoApp

    var body: some View {
        let linhas = [("claude", "Claude"), ("codex", "Codex")].map { provedor, nome in
            let conta = estado.contas[provedor]?.active ?? "padrao"
            return (provedor, nome, estado.uso[provedor]?[conta]?.five_hour)
        }
        let renova = linhas.compactMap { $0.2?.resets_at }.min()
        VStack(alignment: .leading, spacing: 6) {
                ForEach(linhas, id: \.0) { provedor, nome, janela in
                    let usado = janela?.used_pct
                    let quente = (usado ?? 0) >= 80
                    HStack(spacing: 8) {
                        Text(nome).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).frame(width: 46, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(tema.cor("line"))
                                Capsule().fill(tema.cor(quente ? "warn" : provedor == "claude" ? "acc" : "run"))
                                    .frame(width: g.size.width * min(1, max(0, (usado ?? 0) / 100)))
                            }
                        }
                        .frame(height: 5)
                        Text(usado.map { "\(Int($0.rounded()))%" } ?? "–").font(.metisMono(10.5))
                            .foregroundStyle(tema.cor(quente ? "warn" : "mut")).frame(width: 34, alignment: .trailing)
                    }
                }
                Text(renova.map { "janela de 5 h renova em \(Formato.falta(ate: $0))" } ?? "uso aparece na primeira resposta")
                    .font(.metisMono(10)).foregroundStyle(tema.cor("fnt"))
            }
        .padding(10)
        .background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 10))
        .help("Uso dos planos na janela de 5 horas: clique para ver as contas e o uso por modelo")
        .contentShape(Rectangle())
        .onTapGesture { estado.tela = .ajustes(.contas) }
        .accessibilityAddTraits(.isButton)
    }
}
