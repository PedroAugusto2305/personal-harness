import AppKit
import MetisNucleo
import SwiftUI

/// Ajustes → Navegador (F2): quem atende os agentes, os perfis (cofres de cookies), a importação
/// do Chrome e o histórico. O mesmo que a seção Navegador dos Ajustes da MÊTIS atual.
struct NavegadorAjustes: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var nome = ""
    @State private var renomeando: (id: String, nome: String)?
    @State private var problema: String?
    @State private var feito: String?
    @State private var fontes: [FonteDeCookies]?
    @State private var fonte = ""
    @State private var alvo = "padrao"
    @State private var dominios = ""
    @State private var importando = false
    @State private var apagar: PerfilNavegador?

    var body: some View {
        let navegador = estado.navegador
        Pagina {
            Cabecalho(titulo: "Navegador", texto: "O navegador embutido fica ao lado da tela\(teclas("web.mostrar")), com abas por worktree. Cada perfil tem os próprios cookies, logins e armazenamento. Os cofres são deste app: os logins feitos na MÊTIS atual não passam para cá (importe do Chrome ou entre de novo).")

            Text("Comandos dos agentes").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
            Cartao {
                Linha(titulo: "Navegador dos agentes nesta MÊTIS",
                      detalhe: "Os comandos navegador_* e o metis web vêm para cá enquanto esta MÊTIS estiver aberta; fechada, voltam sozinhos para a MÊTIS atual. Vale para as duas: elas perguntam ao núcleo quem atende.") {
                    Toggle("Navegador dos agentes nesta MÊTIS", isOn: Binding(get: { navegador.dono?.ajuste == "nativa" }, set: { sim in Task { await navegador.atenderAgentes(sim) } }))
                        .toggleStyle(.switch).labelsHidden()
                        .disabled(navegador.dono == nil)
                }
                Linha(titulo: "Quem atende agora", detalhe: textoDoDono(navegador.dono), ultima: true) {
                    Chip(texto: navegador.dono.map { RegraDoNavegador.nativaAtende($0) ? "esta MÊTIS" : "MÊTIS atual" } ?? "…",
                         ligado: RegraDoNavegador.nativaAtende(navegador.dono))
                }
            }

            Text("Links").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
            Cartao {
                Linha(titulo: "Onde os links abrem", detalhe: "Os clicados nos terminais, na conversa e nos cartões. Com ⇧, sempre no navegador do Mac.", ultima: true) {
                    Segmentado(opcoes: [(false, "Na MÊTIS"), (true, "No navegador do Mac")], escolhida: $estado.linksNoMac)
                }
            }

            Text("Perfis").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).acende("Perfis").padding(.bottom, 8)
            Cartao {
                ForEach(navegador.perfis) { perfil in
                    let abertas = navegador.abas.filter { $0.perfil.id == perfil.id }.count
                    if let r = renomeando, r.id == perfil.id {
                        HStack {
                            LinhaDeTexto(dica: "Nome", texto: Binding(get: { renomeando?.nome ?? "" }, set: { renomeando?.nome = $0 }), aoEnviar: renomear).frame(maxWidth: 260)
                            Button("Salvar", action: renomear).buttonStyle(BotaoMetis(papel: .primario))
                            Button("Cancelar") { renomeando = nil }.buttonStyle(BotaoMetis(papel: .fantasma))
                            Spacer()
                        }
                        .frame(minHeight: 56)
                    } else {
                        Linha(titulo: perfil.nome,
                              detalhe: (perfil.identificador == nil ? "o cofre de sempre do navegador" : Texto.plural(abertas, "aba aberta", "abas abertas"))
                                + (navegador.perfilPadrao == perfil.id ? " · abas novas abrem nele" : "")) {
                            HStack(spacing: 6) {
                                if navegador.perfilPadrao != perfil.id {
                                    Button("Usar nas abas novas") { navegador.perfilPadrao = perfil.id }.buttonStyle(BotaoMetis(papel: .fantasma))
                                }
                                if perfil.identificador != nil {
                                    Button("Renomear") { renomeando = (perfil.id, perfil.nome) }.buttonStyle(BotaoMetis(papel: .fantasma))
                                    Button { apagar = perfil } label: { Image(systemName: "trash") }
                                        .buttonStyle(BotaoMetis(papel: .fantasma)).help("Apagar o perfil e os dados dele")
                                }
                            }
                        }
                    }
                }
                HStack {
                    LinhaDeTexto(dica: "Nome do perfil novo, ex.: Seller Pro", texto: $nome, aoEnviar: criar).frame(maxWidth: 320)
                    Button("Criar perfil", action: criar).buttonStyle(BotaoMetis(papel: .primario))
                        .disabled(nome.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                }
                .frame(minHeight: 56)
            }

            Text("Importar cookies do Chrome").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
            Cartao {
                Linha(titulo: "Entrar nos sites como no Chrome",
                      detalhe: "Lê os cookies de um perfil do Chrome (ou Brave, Edge, Arc) e grava num perfil daqui. O macOS pede licença ao núcleo para ler a chave do Chrome no Keychain; os cookies não saem do Mac.",
                      ultima: fontes == nil || fontes?.isEmpty == true) {
                    if fontes == nil {
                        Button("Procurar navegadores") { Task { await procurar() } }.buttonStyle(BotaoMetis(papel: .normal))
                    }
                }
                if let fontes, fontes.isEmpty {
                    Text("Nenhum Chrome, Brave, Edge ou Arc com cookies neste Mac.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(.vertical, 10)
                }
                if let fontes, !fontes.isEmpty {
                    HStack(alignment: .bottom, spacing: 12) {
                        Picker("De", selection: $fonte) {
                            ForEach(fontes) { f in Text("\(f.navegador) · \(f.perfil)").tag(f.id) }
                        }
                        .frame(maxWidth: 240)
                        Picker("Para o perfil", selection: $alvo) {
                            ForEach(navegador.perfis) { p in Text(p.nome).tag(p.id) }
                        }
                        .frame(maxWidth: 220)
                        LinhaDeTexto(dica: "Só destes sites (opcional): github.com, google.com", texto: $dominios)
                        Button(importando ? "Importando…" : "Importar") { Task { await importar() } }
                            .buttonStyle(BotaoMetis(papel: .primario)).disabled(importando || fonte.isEmpty)
                    }
                    .padding(.vertical, 12)
                }
            }

            Text("Histórico").font(.metisTitulo(17)).foregroundStyle(tema.cor("tx")).padding(.bottom, 8)
            Cartao {
                Linha(titulo: "Apagar o histórico do navegador", detalhe: "As páginas visitadas que o ⌘K sugere (o mesmo histórico das duas MÊTIS).", ultima: true) {
                    Button("Apagar") {
                        Task {
                            do {
                                try await estado.nucleo?.apagarHistoricoDoNavegador()
                                feito = "Histórico do navegador apagado."
                            } catch { problema = error.localizedDescription }
                        }
                    }
                    .buttonStyle(BotaoMetis(papel: .fantasma))
                }
            }
            if let problema { CaixaDeErro(texto: problema) }
            if let feito { Text(feito).font(.metis(12.5)).foregroundStyle(tema.cor("run")) }
        }
        .task {
            await navegador.carregarPerfis()
            await navegador.lerDono()
        }
        .alert(apagar.map { "Apagar o perfil \($0.nome)?" } ?? "", isPresented: Binding(get: { apagar != nil }, set: { if !$0 { apagar = nil } })) {
            Button("Cancelar", role: .cancel) { apagar = nil }
            Button("Apagar", role: .destructive) {
                if let perfil = apagar { Task { await remover(perfil) } }
                apagar = nil
            }
        } message: {
            Text("As abas dele fecham e os cookies, logins e dados dele somem deste app. O perfil sai também da MÊTIS atual.")
        }
    }

    private func textoDoDono(_ dono: DonoDoNavegador?) -> String {
        guard let dono else { return "Perguntando ao núcleo… (um núcleo antigo não sabe: a MÊTIS atual atende)" }
        if RegraDoNavegador.nativaAtende(dono) { return "Esta MÊTIS: as abas que os agentes abrem aparecem no painel ao lado." }
        if dono.ajuste == "nativa" { return "A MÊTIS atual, porque o núcleo não vê esta aberta." }
        return "A MÊTIS atual, o padrão até a troca."
    }

    private func criar() {
        let texto = nome.trimmingCharacters(in: .whitespaces)
        guard !texto.isEmpty, let nucleo = estado.nucleo else { return }
        problema = nil
        Task {
            do {
                _ = try await nucleo.criarPerfilDoNavegador(texto)
                nome = ""
                await estado.navegador.carregarPerfis()
            } catch { problema = error.localizedDescription }
        }
    }

    private func renomear() {
        guard let r = renomeando, let nucleo = estado.nucleo else { return }
        Task {
            do {
                try await nucleo.renomearPerfilDoNavegador(r.id, r.nome.trimmingCharacters(in: .whitespaces))
                renomeando = nil
                await estado.navegador.carregarPerfis()
            } catch { problema = error.localizedDescription }
        }
    }

    private func remover(_ perfil: PerfilNavegador) async {
        problema = nil
        do {
            try await estado.navegador.apagarCofre(perfil)
            try await estado.nucleo?.apagarPerfilDoNavegador(perfil.id)
            if estado.navegador.perfilPadrao == perfil.id { estado.navegador.perfilPadrao = "padrao" }
            await estado.navegador.carregarPerfis()
            feito = "Perfil \(perfil.nome) apagado, com os cookies e os dados dele."
        } catch { problema = error.localizedDescription }
    }

    private func procurar() async {
        do {
            fontes = try await estado.nucleo?.fontesDeCookies() ?? []
            fonte = fontes?.first?.id ?? ""
        } catch { problema = error.localizedDescription }
    }

    private func importar() async {
        guard let nucleo = estado.nucleo, !fonte.isEmpty else { return }
        importando = true
        problema = nil
        defer { importando = false }
        do {
            let lista = dominios.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
            let lidos = try await nucleo.lerCookies(fonte: fonte, dominios: lista)
            let querLocal = lista.contains { CookieImportado(nome: "", valor: "", dominio: $0).local }
            let cookies = lidos.cookies.filter { querLocal || !$0.local }
            let pulados = lidos.cookies.count - cookies.count
            let perfil = estado.navegador.perfil(alvo)
            let total = await estado.navegador.importar(cookies, para: perfil)
            let de = fontes?.first { $0.id == fonte }
            feito = "\(Texto.plural(total, "cookie", "cookies")) do \(de?.navegador ?? "Chrome") (\(de?.perfil ?? fonte)) no perfil \(perfil.nome)"
                + (lidos.ignorados > 0 ? "; \(lidos.ignorados) não decifraram" : "")
                + (pulados > 0 ? "; \(pulados) de localhost ficaram de fora" : "")
                + ". Recarregue as abas desse perfil."
        } catch { problema = error.localizedDescription }
    }
}
