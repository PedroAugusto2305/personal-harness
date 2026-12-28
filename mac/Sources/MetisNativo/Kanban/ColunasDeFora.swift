import MetisNucleo
import SwiftUI

/// As issues e os PRs abertos do repositório do projeto escolhido.
struct ColunaDoGitHub: View {
    let estado: EstadoApp
    let projeto: ProjetoDoQuadro
    let itens: ItensDoGitHub
    @Environment(\.tema) private var tema

    var body: some View {
        ColunaDoQuadro(titulo: "GitHub", simbolo: "arrow.triangle.branch", cor: tema.cor("fnt"), conta: itens.issues.count + itens.prs.count) {
            ForEach(itens.issues) { i in
                cartao("issue #\(i.numero)", i.titulo, i.url) {
                    if !i.rotulos.isEmpty { FlowDeAnexos(espaco: 5) { ForEach(i.rotulos.prefix(4), id: \.self) { Rotulo(nome: $0) } } }
                } fim: { BotaoDeSimbolo(simbolo: "play", ajuda: "Executar com agente: worktree da issue e o pedido na barra") { estado.kanban.executar(i, em: projeto) } }
            }
            ForEach(itens.prs) { p in
                cartao("PR #\(p.numero)", p.titulo, p.url) { Text(p.detalhe).font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1) } fim: { EmptyView() }
            }
        }
    }

    private func cartao<M: View, F: View>(_ numero: String, _ titulo: String, _ url: String, @ViewBuilder meio: () -> M, @ViewBuilder fim: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(numero).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
            Text(titulo).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx")).lineSpacing(2).lineLimit(3)
            meio()
            HStack {
                Button("abrir") { if let u = URL(string: url) { estado.abrirLink(u) } }.buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct"))
                Spacer(minLength: 0)
                fim()
            }
        }
        .modifier(FundoDeCartao())
    }
}

/// A lista do ClickUp ligada ao projeto: o status muda aqui e lá.
struct ColunaDoClickUp: View {
    let estado: EstadoApp
    let projeto: ProjetoDoQuadro
    @Environment(\.tema) private var tema
    @State private var quadro: QuadroDoClickUp?
    @State private var problema: String?
    @State private var ligando = false
    @State private var conta = ""
    @State private var listas: [QuadroDoClickUp.Lista]?
    @State private var lista = ""
    @State private var vez = 0
    /// O ClickUp recusou o token do login: pede o pessoal.
    @State private var pedeToken = false
    @State private var token = ""

    var body: some View {
        let contas = estado.conectores.filter { $0.kind == "clickup" }
        ColunaDoQuadro(titulo: "ClickUp", simbolo: "checkmark.circle", cor: Color(red: 0.48, green: 0.41, blue: 0.93), conta: quadro?.tarefas.count ?? 0) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(quadro?.ligacao?.nome ?? "Nenhuma lista ligada a este projeto.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if quadro != nil { link(ligando ? "cancelar" : quadro?.ligacao == nil ? "ligar" : "trocar") { ligando.toggle() } }
                }
                if ligando, !pedeToken { ligar(contas) }
                if pedeToken { pedirToken(contas) } else if let problema { Text(problema).font(.metis(12)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 4)
            ForEach(quadro?.tarefas ?? []) { cartao($0) }
        }
        .task(id: "\(vez)|\(estado.nucleo?.runtime.token ?? "")") { await ler() }
        .task(id: "\(ligando)|\(conta)|\(vez)") {
            if conta.isEmpty { conta = contas.first?.id ?? "" }
            guard ligando, !conta.isEmpty, let nucleo = estado.nucleo else { return }
            listas = nil
            do {
                listas = try await nucleo.listasDoClickup(conta)
                lista = listas?.first?.id ?? ""
            } catch { deuErrado(error) }
        }
    }

    private func deuErrado(_ erro: any Error) {
        guard !Task.isCancelled else { return }
        problema = erro.localizedDescription
        if case ErroNucleo.http(409, _) = erro { pedeToken = true }
    }

    private func pedirToken(_ contas: [ContaDeConector]) -> some View {
        let daqui = quadro?.ligacao?.conta ?? conta.nadaSeVazio ?? contas.first?.id ?? "", limpo = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 8) {
            if let problema { Text(problema).font(.metis(12)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true) }
            Text("Cole um token pessoal (no ClickUp: Configurações → Apps → API Token). Ele fica no Keychain do Mac.").font(.metis(12)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
            SecureField("pk_…", text: $token).textFieldStyle(.plain).font(.metisMono(12.5)).campo(tema)
            Button("Guardar o token") {
                estado.pedir { nucleo in
                    do { try await nucleo.guardarTokenDoClickup(daqui, limpo) } catch { problema = error.localizedDescription; return }
                    (token, pedeToken, problema) = ("", false, nil)
                    vez += 1
                }
            }
            .buttonStyle(BotaoMetis(papel: .primario)).disabled(limpo.count < 10 || daqui.isEmpty)
        }
    }

    private func ler() async {
        guard let nucleo = estado.nucleo else { return }
        do {
            quadro = try await nucleo.clickup(projeto.name)
            problema = nil
        } catch { deuErrado(error) }
    }

    private func link(_ texto: String, _ acao: @escaping () -> Void) -> some View {
        Button(texto, action: acao).buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(tema.cor("acct")).fixedSize()
    }

    @ViewBuilder
    private func ligar(_ contas: [ContaDeConector]) -> some View {
        if contas.count > 1 { Picker("Conta", selection: $conta) { ForEach(contas) { Text($0.name).tag($0.id) } }.labelsHidden() }
        if let listas {
            Picker("Lista", selection: $lista) { ForEach(listas) { Text($0.caminho).tag($0.id) } }.labelsHidden()
            HStack {
                Button("Ligar") {
                    guard let escolhida = listas.first(where: { $0.id == lista }) else { return }
                    mudar { try await $0.ligarClickup(projeto.name, conta: conta, lista: escolhida) }
                }
                .buttonStyle(BotaoMetis(papel: .primario)).disabled(lista.isEmpty)
                if quadro?.ligacao != nil { Button("Desligar") { mudar { try await $0.desligarClickup(projeto.name) } }.buttonStyle(BotaoMetis(papel: .fantasma)) }
            }
        } else if problema == nil {
            Text("Procurando as listas…").font(.metis(12)).foregroundStyle(tema.cor("mut"))
        }
    }

    private func mudar(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        estado.pedir { nucleo in
            try await acao(nucleo)
            ligando = false
            vez += 1
        }
    }

    private func cartao(_ t: QuadroDoClickUp.Tarefa) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(t.nome).font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx")).lineSpacing(2).lineLimit(3)
            HStack(spacing: 8) {
                Menu(t.status) {
                    ForEach(quadro?.status ?? [], id: \.nome) { s in
                        Button(s.nome) { if let c = quadro?.ligacao?.conta, s.nome != t.status { estado.pedir { try await $0.statusNoClickup(c, t.id, s.nome); vez += 1 } } }
                    }
                }
                .menuStyle(.button).buttonStyle(.plain).font(.metis(12, .medium)).foregroundStyle(t.cor.flatMap { Tema.rgb($0) != nil ? Color(nsColor: Tema.ns($0)) : nil } ?? tema.cor("mut")).fixedSize()
                if let p = t.prioridade { Text(p).font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
            }
            Text((t.responsaveis.isEmpty ? "sem responsável" : t.responsaveis.joined(separator: ", ")) + (t.prazo.map { " · prazo \(Kanban.diaMes(Kanban.dia(Date(timeIntervalSince1970: $0))))" } ?? ""))
                .font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            HStack(spacing: 12) {
                link("abrir") { if let u = URL(string: t.url) { estado.abrirLink(u) } }
                link("trazer") { estado.kanban.mudar { try await $0.novaTarefa(projeto.name, "\(t.nome) ([ClickUp](\(t.url)))") } }.help("Copia para as Próximas ações da nota do projeto")
                Spacer(minLength: 0)
                if !projeto.directory.isEmpty { BotaoDeSimbolo(simbolo: "play", ajuda: "Executar com agente: o pedido vai para a barra") { estado.kanban.executar(t, em: projeto) } }
            }
        }
        .modifier(FundoDeCartao())
    }
}
