import AppKit
import MetisNucleo
import SwiftUI
import UniformTypeIdentifiers

/// Perfis e backup: cada perfil é uma pasta de dados com o próprio núcleo; o backup leva a configuração, sem segredos.
struct PerfisAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var confirmar: PerfilDoNucleo?
    @State private var renomeando: (id: String, nome: String)?
    @State private var nome = ""
    @State private var cofre = ""
    @State private var copiarConfig = true
    @State private var ocupado: String?
    @State private var resultado = Resultado()
    @State private var arquivo = ""
    @State private var conferencia: ConferenciaDoBackup?
    @State private var reiniciar = false

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Perfis e backup", texto: "Cada perfil é uma MÊTIS separada: projetos, agentes, automações, rotinas, conectores e ajustes próprios (ex.: Pessoal e Seller Pro). Trocar fecha os terminais deste perfil e abre o núcleo do outro.")
            FaixaDeResultado(resultado: resultado)
            Bloco(titulo: "Perfis") {
                if let p = estado.perfis {
                    if p.travado { AvisoDeFase(texto: "Esta MÊTIS foi aberta com uma pasta imposta (a de desenvolvimento): dá para ver e criar, não para trocar.").padding(.bottom, 12) }
                    Cartao {
                        ForEach(p.perfis) { linha($0, p) }
                        novo(p)
                    }
                } else { Text("Lendo os perfis…").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) }
            }
            Bloco(titulo: "Backup") { backup }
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
            let n = estado.sessoesVivas.count
            Text((n == 0 ? "O núcleo do outro perfil abre." : "\(Texto.plural(n, "terminal deste perfil fecha", "terminais deste perfil fecham")) e o núcleo do outro abre.")
                 + (estado.outrasJanelas ? " A MÊTIS atual está aberta e segue presa ao núcleo deste perfil: feche-a ou troque por ela também." : ""))
        }
    }

    // MARK: - Perfis

    @ViewBuilder
    private func linha(_ p: PerfilDoNucleo, _ todos: EstadoDosPerfis) -> some View {
        if renomeando?.id == p.id {
            HStack(spacing: 8) {
                LinhaDeTexto(dica: "Nome", texto: Binding(get: { renomeando?.nome ?? "" }, set: { renomeando?.nome = String($0.prefix(40)) }), aoEnviar: renomear).frame(maxWidth: 280)
                Button("Salvar", action: renomear).buttonStyle(BotaoMetis(papel: .primario)).disabled(renomeando?.nome.vazio != false)
                Button("Cancelar") { renomeando = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
                Spacer()
            }
            .frame(minHeight: 60).overlay(alignment: .bottom) { Rectangle().fill(tema.hair).frame(height: 1) }
            .onExitCommand { renomeando = nil }
        } else {
            Linha(titulo: p.nome, detalhe: "\(Formato.caminhoCurto(p.pasta)) · porta \(p.porta)\(p.vault?.nadaSeVazio.map { " · Brain em \(Formato.caminhoCurto($0))" } ?? "")") {
                HStack(spacing: 6) {
                    if p.id == todos.atual { Chip(texto: "em uso", ligado: true) } else {
                        Button("Usar este") { confirmar = p }.buttonStyle(BotaoMetis(papel: .normal)).disabled(todos.travado || estado.ocupado != nil)
                    }
                    Button("Renomear") { renomeando = (p.id, p.nome) }.buttonStyle(BotaoMetis(papel: .fantasma))
                    if p.id != "principal", p.id != todos.atual {
                        BotaoConfirmado(rotulo: "Apagar", confirmar: "Mandar a pasta para a Lixeira") { fazer("apagar") { try await $0.apagarPerfil(p.id); return "O perfil \(p.nome) foi para a Lixeira." } }
                    }
                }
            }
        }
    }

    private func novo(_ todos: EstadoDosPerfis) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                LinhaDeTexto(dica: "Nome do perfil novo, ex.: Seller Pro", texto: $nome, aoEnviar: { criar(todos) })
                LinhaDeTexto(dica: "Pasta do Brain (vazio: o de sempre)", texto: $cofre, mono: true)
                BotaoDeSimbolo(simbolo: "folder", ajuda: "Escolher a pasta do Brain", tamanho: 28) { escolher(pasta: true) { cofre = $0 } }
                Button(ocupado == "criar" ? "Criando…" : "Criar") { criar(todos) }.buttonStyle(BotaoMetis(papel: .primario)).disabled(nome.vazio || ocupado != nil)
            }
            Toggle("Começar com a configuração do perfil em uso", isOn: $copiarConfig).toggleStyle(.checkbox).font(.metis(12)).foregroundStyle(tema.cor("mut"))
        }
        .padding(.vertical, 12)
    }

    private func criar(_ todos: EstadoDosPerfis) {
        guard !nome.vazio, ocupado == nil else { return }
        let atual = todos.perfis.first { $0.id == todos.atual }?.nome ?? "agora", copia = copiarConfig
        fazer("criar") { nucleo in
            let feito = try await nucleo.criarPerfil(String(nome.trimmingCharacters(in: .whitespaces).prefix(40)), vault: cofre.trimmingCharacters(in: .whitespaces), copiar: copia)
            nome = ""
            cofre = ""
            return "Perfil \(feito.nome) criado\(copia ? " com a configuração de \(atual)" : " vazio")."
        }
    }

    private func renomear() {
        guard let r = renomeando, !r.nome.vazio else { return }
        fazer("renomear") { nucleo in
            try await nucleo.renomearPerfil(r.id, r.nome.trimmingCharacters(in: .whitespaces))
            renomeando = nil
            return nil
        }
    }

    private func pedidoDoMenu() {
        guard let id = estado.perfilPedido else { return }
        estado.perfilPedido = nil
        confirmar = estado.perfis?.perfis.first { $0.id == id }
    }

    // MARK: - Backup

    private var backup: some View {
        Cartao {
            Linha(titulo: "Exportar a configuração", detalhe: "Ajustes, atalhos, comandos, projetos, agentes (com as sprites), automações, rotinas, temas e o registro do estudo, num .zip em Downloads. Senhas e tokens nunca vão; as contas dos conectores voltam pedindo para conectar de novo.") {
                Button(ocupado == "exportar" ? "Exportando…" : "Exportar") {
                    fazer("exportar") { nucleo in
                        let zip = try await nucleo.exportarBackup()
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: zip)])
                        return "Backup em \(Formato.caminhoCurto(zip))."
                    }
                }
                .buttonStyle(BotaoMetis(papel: .normal)).disabled(ocupado != nil)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("Importar um backup").font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
                HStack(spacing: 8) {
                    LinhaDeTexto(dica: "~/Downloads/metis-backup-….zip", texto: $arquivo, mono: true, aoEnviar: conferir)
                    BotaoDeSimbolo(simbolo: "doc.zipper", ajuda: "Escolher o .zip", tamanho: 28) { escolher(pasta: false) { arquivo = $0; conferir() } }
                    Button(ocupado == "conferir" ? "Conferindo…" : "Conferir", action: conferir).buttonStyle(BotaoMetis(papel: .normal)).disabled(arquivo.vazio || ocupado != nil)
                }
                if let c = conferencia {
                    Text(c.resumo).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineSpacing(2).textSelection(.enabled)
                    Button(ocupado == "importar" ? "Importando…" : "Importar") { importar() }.buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado != nil)
                }
                if reiniciar {
                    HStack(spacing: 10) {
                        Text("Reinicie o núcleo para tudo valer. Os agentes seguem vivos.").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                        Button("Reiniciar o núcleo") { reiniciar = false; estado.reiniciarNucleo() }.buttonStyle(BotaoMetis(papel: .primario)).disabled(estado.ocupado != nil)
                    }
                }
            }
            .padding(.vertical, 12).acende("Importar um backup")
        }
        .onChange(of: arquivo) { conferencia = nil }
    }

    private func conferir() {
        guard !arquivo.vazio, ocupado == nil else { return }
        fazer("conferir") { conferencia = try await $0.conferirBackup(arquivo.trimmingCharacters(in: .whitespaces)); return nil }
    }

    private func importar() {
        fazer("importar") { nucleo in
            let r = try await nucleo.importarBackup(arquivo.trimmingCharacters(in: .whitespaces))
            conferencia = nil
            reiniciar = true
            return "\(Texto.plural(r.restaurados.count, "arquivo restaurado", "arquivos restaurados")); o estado de antes ficou em \(Formato.caminhoCurto(r.backup_anterior))."
                + (r.mantidos.isEmpty ? "" : " Ficaram como estavam, porque o do zip apagaria um segredo daqui: \(r.mantidos.joined(separator: ", ")).")
        }
    }

    private func escolher(pasta: Bool, _ usar: (String) -> Void) {
        let painel = NSOpenPanel()
        painel.canChooseDirectories = pasta
        painel.canChooseFiles = !pasta
        if !pasta { painel.allowedContentTypes = [.zip] }
        painel.prompt = "Escolher"
        if painel.runModal() == .OK, let url = painel.url { usar(Formato.caminhoCurto(url.path)) }
    }

    private func fazer(_ o: String, _ acao: @escaping @MainActor (Nucleo) async throws -> String?) {
        guard let nucleo = estado.nucleo else { return }
        ocupado = o
        resultado = Resultado()
        Task {
            do { resultado = Resultado(feito: try await acao(nucleo)) } catch { resultado = Resultado(erro: error.localizedDescription) }
            estado.perfis = (try? await nucleo.perfis()) ?? estado.perfis
            ocupado = nil
        }
    }
}
