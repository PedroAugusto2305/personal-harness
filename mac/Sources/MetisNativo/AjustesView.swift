import AppKit
import MetisNucleo
import SwiftUI

/// Os Ajustes da base: as seções numa coluna à esquerda, a escolhida à direita (como o
/// `SettingsView.tsx`). Recursos é a tela da F0; as outras são as da F1.
struct AjustesView: View {
    @Bindable var estado: EstadoApp
    let secao: SecaoAjustes
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ajustes").font(.metisTitulo(18)).foregroundStyle(tema.cor("tx")).padding(.horizontal, 10).padding(.bottom, 12)
                ForEach(SecaoAjustes.allCases, id: \.self) { item in
                    ItemDaBarra(simbolo: item.simbolo, rotulo: item.rotulo, ligado: item == secao, recolhida: false) {
                        estado.tela = .ajustes(item)
                    }
                }
                Spacer()
            }
            .padding(.top, 44).padding(.horizontal, 12)
            .frame(width: 220)
            .overlay(alignment: .trailing) { Rectangle().fill(tema.hair).frame(width: 1) }
            Group {
                switch secao {
                case .nucleo: NucleoAjustes(estado: estado)
                case .aparencia: AparenciaAjustes(estado: estado)
                case .app: AppAjustes(estado: estado)
                case .navegador: NavegadorAjustes(estado: estado)
                case .sobre: SobreAjustes(estado: estado)
                case .recursos:
                    if let nucleo = estado.nucleo {
                        SistemaView(nucleo: nucleo) { id in estado.tela = .terminal(id) }
                            .padding(.top, 20)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - Núcleo e perfis

struct NucleoAjustes: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var confirmar: PerfilDoNucleo?

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Núcleo e perfis", texto: "O núcleo Python é o mesmo da MÊTIS atual: as duas janelas falam com ele ao mesmo tempo. Reiniciar mantém os agentes vivos no guardião; trocar de perfil fecha os terminais deste e abre o núcleo do outro.")
            Cartao {
                Linha(titulo: "Núcleo", detalhe: estado.nucleo.map { "v\(estado.versaoNucleo ?? "?") · \($0.runtime.url) · pid \($0.runtime.pid.map(String.init) ?? "?")" } ?? estado.conexao.rotulo) {
                    Chip(texto: estado.conexao.rotulo, ligado: estado.conexao == .noAr)
                }
                Linha(titulo: "Pasta de dados", detalhe: Formato.caminhoCurto(estado.perfil.pasta.path)) {
                    Button("Abrir") { NSWorkspace.shared.open(estado.perfil.pasta) }.buttonStyle(BotaoMetis(papel: .fantasma))
                }
                Linha(titulo: "Reiniciar o núcleo", detalhe: "Sobe o núcleo de novo no mesmo endereço: a MÊTIS atual se religa sozinha e os agentes seguem.", ultima: true) {
                    Button("Reiniciar") { estado.reiniciarNucleo() }.buttonStyle(BotaoMetis(papel: .normal))
                        .disabled(estado.nucleo == nil || estado.ocupado != nil)
                }
            }
            Text("Perfis").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
            if let perfis = estado.perfis {
                if perfis.travado {
                    AvisoDeFase(texto: "Este núcleo usa a pasta do HARNESS_HOME (MÊTIS de desenvolvimento): a troca de perfil fica desligada.").padding(.bottom, 12)
                }
                Cartao {
                    ForEach(Array(perfis.perfis.enumerated()), id: \.element.id) { i, perfil in
                        Linha(titulo: perfil.nome, detalhe: "\(Formato.caminhoCurto(perfil.pasta)) · porta \(perfil.porta)", ultima: i == perfis.perfis.count - 1) {
                            if perfil.id == perfis.atual {
                                Chip(texto: "em uso", ligado: true)
                            } else {
                                Button("Usar este") { confirmar = perfil }.buttonStyle(BotaoMetis(papel: .fantasma))
                                    .disabled(perfis.travado || estado.ocupado != nil)
                            }
                        }
                    }
                }
                Text("Criar, renomear e apagar perfis segue na MÊTIS atual até a F3.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            } else {
                Text("Lendo os perfis…").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            }
        }
        .onAppear(perform: pedidoDoMenu)
        .onChange(of: estado.perfilPedido) { pedidoDoMenu() }
        .alert(confirmar.map { "Trocar para o perfil \($0.nome)?" } ?? "", isPresented: Binding(get: { confirmar != nil }, set: { if !$0 { confirmar = nil } })) {
            Button("Cancelar", role: .cancel) { confirmar = nil }
            Button("Trocar") {
                if let alvo = confirmar { estado.trocarPerfil(alvo.id) }
                confirmar = nil
            }
        } message: {
            Text(estado.outrasJanelas
                 ? "Os terminais deste perfil fecham. A MÊTIS atual está aberta e segue presa ao núcleo deste perfil: feche-a ou troque por ela também."
                 : "Os terminais deste perfil fecham e o núcleo do outro abre.")
        }
    }

    private func pedidoDoMenu() {
        guard let id = estado.perfilPedido else { return }
        estado.perfilPedido = nil
        confirmar = estado.perfis?.perfis.first { $0.id == id }
    }
}

// MARK: - Aparência

struct AparenciaAjustes: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Aparência", texto: "O tema vale para as duas MÊTIS: ele mora no núcleo (o ajuste tema) e a troca aqui aparece na MÊTIS atual, e a de lá aparece aqui.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                ForEach(estado.opcoesDeTema, id: \.nome) { opcao in
                    let amostra = amostraDe(opcao.nome)
                    Button { estado.trocarTema(opcao.nome) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 4) {
                                ForEach(["bar", "bg", "acc", "run", "wait"], id: \.self) { chave in
                                    RoundedRectangle(cornerRadius: 4).fill(amostra.cor(chave)).frame(height: 22)
                                }
                            }
                            Text(opcao.rotulo).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx"))
                        }
                        .padding(12)
                        .background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12).stroke(estado.temaNome == opcao.nome ? tema.cor("acc") : tema.cor("line"), lineWidth: estado.temaNome == opcao.nome ? 2 : 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("As fontes são as da casa: Geist na interface, Geist Mono nos números e Bricolage Grotesque nos títulos.")
                .font(.metis(12)).foregroundStyle(tema.cor("fnt")).padding(.top, 16)
        }
    }

    private func amostraDe(_ nome: String) -> Tema {
        let id = nome.hasPrefix("tema:") ? String(nome.dropFirst(5)) : nome
        if let daCasa = Tema.daCasa.first(where: { $0.id == id }) { return daCasa }
        if let doNucleo = estado.temas.first(where: { $0.id == id }), let dados = try? JSONEncoder().encode(doNucleo) {
            return (try? Tema.doNucleo(dados)) ?? .dracula
        }
        return .dracula
    }
}

// MARK: - Este app

struct AppAjustes: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var situacao = "…"

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Este app", texto: "Até a troca (F5), os avisos do Mac e o ⌥Espaço são da MÊTIS atual. Ligue aqui só para testar: com as duas ligadas, o aviso sai em dobro, e o atalho fica com quem pediu primeiro.")
            Cartao {
                Linha(titulo: "Avisos do Mac", detalhe: "Agente que terminou ou espera você, aprovação pedida e versão nova, com a janela sem foco. Permissão: \(situacao).") {
                    Toggle("", isOn: $estado.avisosLigados).toggleStyle(.switch).labelsHidden()
                }
                Linha(titulo: "Mandar um aviso de teste", detalhe: "Aparece mesmo com a janela na frente.") {
                    Button("Testar") {
                        Avisos.pedirPermissao()
                        Avisos.mostrar(.init(titulo: "MÊTIS nativa", texto: "Os avisos deste app estão funcionando.", subtitulo: "Aviso de teste"))
                    }
                    .buttonStyle(BotaoMetis(papel: .fantasma))
                }
                Linha(titulo: "Captura rápida (⌥Espaço)", detalhe: Captura.compartilhada.problema ?? "Uma caixinha por cima de qualquer app: lembrete, tarefa, nota ou pedido ao Hermes.", ultima: true) {
                    Toggle("", isOn: $estado.capturaLigada).toggleStyle(.switch).labelsHidden()
                }
            }
        }
        .task { situacao = await Avisos.situacao() }
    }
}

// MARK: - Sobre

struct SobreAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var info: InfoVersao?
    @State private var motivos: [String] = []
    @State private var pedindo = false

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Sobre", texto: "A MÊTIS nativa é a MÊTIS nova em Swift, construída do zero ao lado da atual (docs/MIGRACAO-SWIFT.md). Ela troca de versão junto com a atual: quando a versão nova entra, este app é trocado também e abre de novo nas novidades.")
            Cartao {
                Linha(titulo: "Este app", detalhe: "v\(Versao.app) · \(Formato.caminhoCurto(Bundle.main.bundlePath))") { EmptyView() }
                Linha(titulo: "Núcleo", detalhe: info.map { "v\($0.versao)\($0.instalada ? " · instalada" : " · de desenvolvimento")" } ?? "…") { EmptyView() }
                Linha(titulo: "Versão nova", detalhe: textoDaNova, ultima: true) {
                    Button(pedindo ? "Pedindo…" : "Atualizar agora") {
                        pedindo = true
                        Task {
                            motivos = await estado.atualizarAgora()
                            info = try? await estado.nucleo?.versao()
                            pedindo = false
                        }
                    }
                    .buttonStyle(BotaoMetis(papel: info?.nova != nil ? .primario : .fantasma))
                    .disabled(info?.nova == nil || pedindo)
                }
            }
            if !motivos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ainda não dá para trocar:").font(.metis(12.5, .medium)).foregroundStyle(tema.cor("warn"))
                    ForEach(motivos, id: \.self) { Text("• \($0)").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
                    Button("Trocar mesmo assim") {
                        Task { motivos = await estado.atualizarAgora(forcar: true) }
                    }
                    .buttonStyle(BotaoMetis(papel: .perigo)).padding(.top, 6)
                }
                .padding(.bottom, 16)
            }
            if let aplicar = estado.aplicar, aplicar.estado != nil {
                Text("Última troca: \(Atualizacao.titulo(aplicar))").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            }
        }
        .task { info = try? await estado.nucleo?.versao() }
    }

    private var textoDaNova: String {
        guard let info else { return "…" }
        guard let nova = info.nova else { return "Nenhuma: você está na última." }
        if info.preparando == true { return "\(nova) sendo preparada em segundo plano" }
        return "\(nova) pronta · entra sozinha quando ninguém estiver trabalhando"
    }
}
