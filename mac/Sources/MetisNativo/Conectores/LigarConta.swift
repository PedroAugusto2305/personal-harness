import AppKit
import MetisNucleo
import SwiftUI

/// O formulário de conexão de cada serviço. `pronto` leva a conta nova (nil: cancelou).
struct LigarConta: View {
    let estado: EstadoApp
    let tipo: String
    let pronto: (String?) -> Void

    var body: some View {
        let servico = Conectores.servico(tipo)
        VStack(alignment: .leading, spacing: 18) {
            CabecaDaConta(marca: Marcas.de(tipo), nome: tipo == "mcp" ? "Conector personalizado" : "Conectar \(servico.nome)", como: servico.como)
            switch tipo {
            case "slack": LigarSlack(estado: estado, pronto: pronto)
            case "github": LigarGitHub(estado: estado, pronto: pronto)
            case "google": LigarGoogle(estado: estado, pronto: pronto)
            case "mcp": LigarMcp(estado: estado, pronto: pronto)
            default: LigarComLogin(estado: estado, servico: servico, pronto: pronto)
            }
            BotaoDeTexto(texto: "Cancelar", cor: "mut") { pronto(nil) }
        }
    }
}

/// O envio de um formulário: ocupado, erro e, no login pelo navegador, a espera da conta que chega sozinha.
@MainActor @Observable
private final class Envio {
    var ocupado = false
    var erro: String?
    private(set) var esperando = false
    private var antes: Set<String> = []

    func mandar(_ estado: EstadoApp, _ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo = estado.nucleo, !ocupado else { return }
        (ocupado, erro) = (true, nil)
        Task {
            defer { ocupado = false }
            do { try await acao(nucleo) } catch { erro = error.localizedDescription }
        }
    }

    /// O login é do serviço, no navegador padrão do Mac.
    func abrir(_ url: URL, _ estado: EstadoApp) {
        antes = Set(estado.conectores.map(\.id))
        esperando = true
        NSWorkspace.shared.open(url)
    }

    func chegou(_ contas: [ContaDeConector]) -> String? { esperando ? contas.first { !antes.contains($0.id) }?.id : nil }
}

/// O pé de todo formulário: o erro, o botão e a espera do login.
private struct Pe: View {
    let estado: EstadoApp
    let envio: Envio
    let rotulo: String
    var ocupado = "Conectando…"
    let pode: Bool
    let pronto: (String?) -> Void
    let mandar: () -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let erro = envio.erro { Text(erro).font(.metis(12.5)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            Button(envio.ocupado ? ocupado : rotulo, action: mandar).buttonStyle(BotaoMetis(papel: .primario)).disabled(!pode || envio.ocupado)
            if envio.esperando {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Termine o login no navegador. A conta aparece aqui sozinha.").font(.metis(12)).foregroundStyle(tema.cor("mut")) }
            }
        }
        .onChange(of: estado.conectores) { _, contas in if let nova = envio.chegou(contas) { pronto(nova) } }
    }
}

private struct Campo: View {
    let rotulo: String
    var dica = ""
    @Binding var texto: String
    var segredo = false
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(rotulo).font(.metis(12)).foregroundStyle(tema.cor("mut"))
            Group { if segredo { SecureField(dica, text: $texto) } else { TextField(dica, text: $texto) } }
                .textFieldStyle(.plain).font(.metis(13)).autocorrectionDisabled().campo(tema)
        }
    }
}

private struct Nota: View {
    let texto: String
    @Environment(\.tema) private var tema
    init(_ texto: String) { self.texto = texto }
    /// Markdown leve, com os links abrindo pelo app.
    var body: some View { Text(.init(texto)).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).tint(tema.cor("acct")).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
}

private struct Passos: View {
    let itens: [String]
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(itens.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 9) { Text("\(i + 1).").font(.metisMono(12)).foregroundStyle(tema.cor("fnt")); Nota(item) }
            }
        }
    }
}

private struct LigarSlack: View {
    let estado: EstadoApp
    let pronto: (String?) -> Void
    @State private var envio = Envio()
    @State private var manifesto = ""
    @State private var nome = "Slack pessoal"
    @State private var token = ""
    @State private var email = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Passos(itens: [
                "Copie o manifesto do app da MÊTIS.",
                "Em [api.slack.com/apps](https://api.slack.com/apps?new_app=1), escolha *Create New App → From a manifest*, o workspace, cole e crie. Depois, *Install to Workspace*.",
                "Em *OAuth & Permissions*, copie o *Bot User OAuth Token* (começa com `xoxb-`) e cole abaixo. Para outro workspace, repita com o mesmo manifesto.",
            ])
            Button("Copiar o manifesto") { copiar(manifesto); estado.avisarAqui("Manifesto copiado.") }.buttonStyle(BotaoMetis(papel: .normal)).disabled(manifesto.isEmpty)
            Campo(rotulo: "Nome da conta", texto: $nome)
            Campo(rotulo: "Token do bot", dica: "xoxb-…", texto: $token, segredo: true)
            Campo(rotulo: "Seu e-mail nesse workspace", texto: $email)
            Pe(estado: estado, envio: envio, rotulo: "Conectar", pode: !token.vazio && !email.vazio, pronto: pronto) {
                envio.mandar(estado) { nucleo in
                    let conta = try await nucleo.conectarSlack(nome, token: token, email: email)
                    token = ""
                    pronto(conta.id)
                }
            }
            Nota("O token vai para o Keychain do Mac; a MÊTIS não guarda em arquivo.")
        }
        .task { manifesto = (try? await estado.nucleo?.manifestoDoSlack()) ?? "" }
    }
}

private struct LigarGitHub: View {
    let estado: EstadoApp
    let pronto: (String?) -> Void
    @State private var envio = Envio()
    @State private var nome = "GitHub"
    @State private var token = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Nota("Usa o MCP oficial do GitHub (issues, PRs, código, Actions). Sem token, a MÊTIS usa o login do `gh` deste Mac; para outra conta, cole um token pessoal.")
            Campo(rotulo: "Nome da conta", texto: $nome)
            Campo(rotulo: "Token (opcional)", dica: "vazio: o login do gh", texto: $token, segredo: true)
            Pe(estado: estado, envio: envio, rotulo: "Conectar", pode: !nome.vazio, pronto: pronto) {
                envio.mandar(estado) { nucleo in
                    let conta = try await nucleo.conectarGitHub(nome, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
                    token = ""
                    pronto(conta.id)
                }
            }
        }
    }
}

private struct LigarComLogin: View {
    let estado: EstadoApp
    let servico: Conectores.Servico
    let pronto: (String?) -> Void
    @State private var envio = Envio()
    @State private var nome = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Nota("O login abre no navegador, direto no \(servico.nome). Para uma segunda conta, conecte de novo com outro nome e entre com ela.")
            Campo(rotulo: "Nome da conta", texto: $nome)
            Pe(estado: estado, envio: envio, rotulo: "Entrar no \(servico.nome)", ocupado: "Abrindo…", pode: !nome.vazio, pronto: pronto) {
                envio.mandar(estado) { envio.abrir(try await $0.entrar(servico.id, nome: nome), estado) }
            }
        }
        .onAppear { if nome.isEmpty { nome = "\(servico.nome) pessoal" } }
    }
}

private struct LigarGoogle: View {
    let estado: EstadoApp
    let pronto: (String?) -> Void
    @State private var envio = Envio()
    @State private var cliente: ClienteDoGoogle?
    @State private var trocando = false
    @State private var id = ""
    @State private var chave = ""
    @State private var nome = "Google pessoal"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let cliente, cliente.configurado, !trocando {
                HStack(spacing: 8) { Nota("Cliente OAuth configurado (…\(cliente.client_id_fim ?? ""))."); BotaoDeTexto(texto: "trocar") { trocando = true } }
                Campo(rotulo: "Nome da conta", texto: $nome)
                Pe(estado: estado, envio: envio, rotulo: "Entrar no Google", ocupado: "Abrindo…", pode: !nome.vazio, pronto: pronto) {
                    envio.mandar(estado) { envio.abrir(try await $0.entrarNoGoogle(nome), estado) }
                }
            } else if cliente != nil {
                Passos(itens: [
                    "No [Google Cloud → Credenciais](https://console.cloud.google.com/apis/credentials), crie um projeto e ative as APIs do Gmail, do Google Calendar e do Google Drive.",
                    "Em *Tela de permissão OAuth*: conta de empresa, *Interno*; Gmail pessoal, *Externo* e depois *Publicar o app*. Em modo de teste, o Google derruba o login a cada 7 dias. Ao entrar, ele avisa que o app não foi verificado: *Avançado → continuar* (o app é seu).",
                    "Crie um *ID do cliente OAuth* do tipo *App para computador* e cole o ID e a chave abaixo. Vale para todas as contas do Google que você conectar.",
                ])
                Campo(rotulo: "ID do cliente", dica: "….apps.googleusercontent.com", texto: $id)
                Campo(rotulo: "Chave secreta do cliente", dica: "GOCSPX-…", texto: $chave, segredo: true)
                Pe(estado: estado, envio: envio, rotulo: "Salvar o cliente", ocupado: "Salvando…", pode: !id.vazio && !chave.vazio, pronto: pronto) {
                    envio.mandar(estado) { nucleo in
                        cliente = try await nucleo.gravarClienteDoGoogle(id.trimmingCharacters(in: .whitespacesAndNewlines), chave.trimmingCharacters(in: .whitespacesAndNewlines))
                        (id, chave, trocando) = ("", "", false)
                    }
                }
            } else if let erro = envio.erro { CaixaDeErro(texto: erro) } else { ProgressView().controlSize(.small) }
            Nota("Ferramentas: buscar e ler e-mails, rascunho de e-mail, eventos da agenda, criar evento, buscar e ler arquivos do Drive. Rascunho e evento esperam a sua aprovação. A chave e os tokens ficam no Keychain.")
        }
        .task { do { cliente = try await estado.nucleo?.clienteDoGoogle() } catch { envio.erro = error.localizedDescription } }
    }
}

/// Qualquer servidor MCP, por endereço ou por comando, digitado ou achado no catálogo oficial.
private struct LigarMcp: View {
    let estado: EstadoApp
    let pronto: (String?) -> Void
    @Environment(\.tema) private var tema
    @State private var envio = Envio()
    @State private var novo = NovoMcp()
    @State private var busca = ""
    @State private var buscando = false
    @State private var achados: [ServidorDoCatalogo]?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField("Buscar no catálogo oficial (linear, sentry…)", text: $busca).textFieldStyle(.plain).font(.metis(13)).campo(tema).onSubmit(procurar)
                Button(buscando ? "Buscando…" : "Buscar", action: procurar).buttonStyle(BotaoMetis(papel: .normal)).disabled(buscando)
            }
            if let achados {
                VStack(alignment: .leading, spacing: 2) {
                    if achados.isEmpty { Nota("Nada com isso no catálogo.") }
                    ForEach(achados.prefix(20)) { s in
                        ComMouse { sobre in
                            Button { novo.usar(s); self.achados = nil } label: {
                                HStack(alignment: .top, spacing: 9) {
                                    MarcaView(marca: Marcas.de("mcp", pistas: [s.titulo, s.nome, s.remotos?.first?.url]), tamanho: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.chamado).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                                        if let d = s.descricao?.nadaSeVazio { Text(d).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).lineLimit(2) }
                                        Text(s.onde).font(.metisMono(10.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(8).background(sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Segmentado(opcoes: [(.http, "Endereço (http)"), (.stdio, "Comando (stdio)")], escolhida: $novo.transporte)
            Campo(rotulo: "Nome da conta", dica: "ex.: Linear", texto: $novo.nome)
            if novo.transporte == .http {
                Campo(rotulo: "Endereço do MCP", dica: "https://…/mcp", texto: $novo.url)
                Segmentado(opcoes: [(.oauth, "Login no navegador"), (.token, "Token"), (.nenhuma, "Nenhuma")], escolhida: $novo.entrada)
                if novo.entrada == .token { Campo(rotulo: "Token (vai como Bearer)", texto: $novo.token, segredo: true) }
            } else {
                Campo(rotulo: "Comando", dica: "npx -y @empresa/mcp-server", texto: $novo.comando)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Variáveis de ambiente, uma por linha (CHAVE=valor)").font(.metis(12)).foregroundStyle(tema.cor("mut"))
                    TextField("", text: $novo.ambiente, axis: .vertical).lineLimit(3...8).textFieldStyle(.plain).font(.metisMono(12)).campo(tema)
                }
            }
            Pe(estado: estado, envio: envio, rotulo: novo.transporte == .http && novo.entrada == .oauth ? "Entrar e conectar" : "Conectar", ocupado: "Conferindo…", pode: novo.pronto, pronto: pronto) {
                envio.mandar(estado) { nucleo in
                    switch try await nucleo.conectar(novo) {
                    case .pronta(let conta): pronto(conta.id)
                    case .login(let url): envio.abrir(url, estado)
                    }
                }
            }
            Nota("A MÊTIS confere se o servidor responde e lista as ferramentas antes de salvar. As variáveis e o token ficam no Keychain.")
        }
    }

    private func procurar() {
        guard let nucleo = estado.nucleo, !buscando else { return }
        buscando = true
        Task {
            defer { buscando = false }
            do { (achados, envio.erro) = (try await nucleo.catalogoDeMcp(busca.trimmingCharacters(in: .whitespaces)), nil) } catch { envio.erro = error.localizedDescription }
        }
    }
}
