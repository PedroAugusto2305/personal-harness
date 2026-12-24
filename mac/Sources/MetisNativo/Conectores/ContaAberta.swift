import MetisNucleo
import SwiftUI

struct CabecaDaConta: View {
    let marca: String
    let nome: String
    let como: String
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 12) {
            MarcaView(marca: marca, tamanho: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(nome).font(.metisTitulo(18)).foregroundStyle(tema.cor("tx")).lineLimit(2)
                Text(como).font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            }
        }
    }
}

/// O painel da conta: as contas do mesmo serviço, o que ela pode fazer sozinha, o modo de cada ferramenta, o teste e as
/// últimas chamadas.
struct ContaAberta: View {
    let estado: EstadoApp
    let conta: ContaDeConector
    let chamadas: [ChamadaDaCentral]
    let abrir: (String) -> Void
    let ligar: (String) -> Void
    @Environment(\.tema) private var tema
    @State private var ferramentas: [FerramentaDeConector]?
    @State private var problema: String?
    @State private var todas = false
    @State private var busca = ""
    @State private var testando = false
    @State private var teste: TesteDeConexao?
    @State private var lembrete = false

    private static let primeiras = 10

    var body: some View {
        let servico = Conectores.servico(conta.kind)
        VStack(alignment: .leading, spacing: 22) {
            CabecaDaConta(marca: conta.marca, nome: conta.kind == "mcp" ? conta.name : servico.nome, como: servico.como)
            contas
            VStack(alignment: .leading, spacing: 12) {
                chave("Escrita pede aprovação", "o padrão das ferramentas sem modo escolhido", ligada: conta.escritaPedeAprovacao) { v in estado.pedir { try await $0.mudarConta(conta.id, escritaPede: v) } }
                if conta.kind == "slack" {
                    chave("Usar para os lembretes", "tocam no iPhone na hora marcada", ligada: conta.reminders == true) { v in estado.pedir { try await $0.mudarConta(conta.id, lembretes: v) } }
                }
            }
            lista
            acoes
            ultimas
            Text("O token fica no Keychain do macOS. Credencial da Anthropic e da OpenAI nunca passa por aqui.").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineSpacing(3)
            BotaoConfirmado(rotulo: "Desconectar", confirmar: "Tirar \(conta.name) da MÊTIS") {
                estado.pedir {
                    try await $0.desconectar(conta.id)
                    estado.avisarAqui("\(conta.name) desconectado.")
                }
            }
        }
        // O padrão das ferramentas segue "escrita pede aprovação": mudou, a lista relê.
        .task(id: "\(estado.nucleo?.runtime.token ?? "")|\(conta.escritaPedeAprovacao)") {
            guard let nucleo = estado.nucleo else { return }
            do { (ferramentas, problema) = (try await nucleo.ferramentas(conta.id), nil) } catch { if !Task.isCancelled { problema = error.localizedDescription } }
        }
    }

    private func titulo(_ texto: String) -> some View { Text(texto).font(.metis(12, .semibold)).foregroundStyle(tema.cor("mut")) }

    private func chave(_ nome: String, _ dica: String, ligada: Bool, mudar: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(nome).font(.metis(13)).foregroundStyle(tema.cor("tx"))
                Text(dica).font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
            }
            Spacer(minLength: 6)
            Toggle(nome, isOn: Binding(get: { ligada }, set: mudar)).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    private var contas: some View {
        VStack(alignment: .leading, spacing: 3) {
            titulo("Contas").padding(.bottom, 4)
            ForEach(estado.conectores.filter { $0.kind == conta.kind }) { c in
                Button { abrir(c.id) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(tema.cor("ok")).frame(width: 6, height: 6)
                        Text(c.name).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 10).frame(height: 30).background(c.id == conta.id ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(c.id == conta.id ? .isSelected : [])
            }
            BotaoDeTexto(texto: "Adicionar conta") { ligar(conta.kind) }.padding(.horizontal, 10).padding(.top, 4)
        }
    }

    // MARK: - Ferramentas

    @ViewBuilder
    private var lista: some View {
        let achadas = (ferramentas ?? []).filter { busca.vazio || $0.nome.localizedCaseInsensitiveContains(busca) || ($0.descricao ?? "").localizedCaseInsensitiveContains(busca) }
        VStack(alignment: .leading, spacing: 9) {
            titulo("Ferramentas" + (ferramentas.map { " · \($0.count)" } ?? ""))
            if let problema { Text("Não deu para listar: \(problema)").font(.metis(12.5)).foregroundStyle(tema.cor("err")).fixedSize(horizontal: false, vertical: true) }
            else if ferramentas == nil { Text("Lendo as ferramentas…").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
            if (ferramentas?.count ?? 0) > Self.primeiras { TextField("Filtrar ferramentas", text: $busca).textFieldStyle(.plain).font(.metis(12.5)).campo(tema) }
            ForEach(todas || !busca.vazio ? achadas : Array(achadas.prefix(Self.primeiras))) { linha($0) }
            if achadas.count > Self.primeiras, busca.vazio { BotaoDeTexto(texto: todas ? "mostrar menos" : "mostrar as \(achadas.count)") { todas.toggle() } }
        }
    }

    private func linha(_ f: FerramentaDeConector) -> some View {
        let desligada = f.modo == .desligada
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("Ligar \(f.curto)", isOn: Binding(get: { !desligada }, set: { mudar(f, $0 ? nil : .desligada) })).toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text(f.curto).font(.metisMono(12)).foregroundStyle(tema.cor("tx")).lineLimit(1).truncationMode(.middle)
                if let d = f.descricao?.nadaSeVazio { Text(d).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1) }
            }
            .opacity(desligada ? 0.5 : 1)
            Spacer(minLength: 4)
            Menu {
                Picker("Modo", selection: Binding(get: { f.escolhido ? f.modo : nil }, set: { mudar(f, $0) })) {
                    Text("Padrão da conta (\(f.padrao(conta).rotulo))").tag(ModoDaFerramenta?.none)
                    ForEach(ModoDaFerramenta.allCases, id: \.self) { Text($0.rotulo).tag(ModoDaFerramenta?.some($0)) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                Text(f.modo.rotulo).font(.metis(11.5, f.escolhido ? .medium : .regular)).foregroundStyle(tema.cor(f.modo == .aprovacao ? "wait" : f.modo == .livre && f.escolhido ? "ok" : "mut"))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(f.escolhido ? "Modo escolhido para esta ferramenta" : "Segue o padrão da conta")
        }
        .help(f.descricao ?? f.nome)
    }

    private func mudar(_ f: FerramentaDeConector, _ modo: ModoDaFerramenta?) {
        guard let nucleo = estado.nucleo, let i = ferramentas?.firstIndex(where: { $0.nome == f.nome }) else { return }
        ferramentas?[i] = f.com(modo, conta)
        Task {
            do { try await nucleo.modo(conta.id, f.nome, modo) } catch {
                if let j = ferramentas?.firstIndex(where: { $0.nome == f.nome }) { ferramentas?[j] = f }
                estado.avisarAqui(error.localizedDescription)
            }
        }
    }

    // MARK: - Testar e lembrar

    private var acoes: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button(testando ? "Testando…" : "Testar conexão") { testar() }.buttonStyle(BotaoMetis(papel: .normal)).disabled(testando)
                if conta.kind == "slack" { Button("Agendar um lembrete") { lembrete.toggle() }.buttonStyle(BotaoMetis(papel: .fantasma)) }
            }
            if let teste {
                Label(teste.frase, systemImage: teste.ok ? "checkmark.circle.fill" : "xmark.circle.fill").labelStyle(Junto()).font(.metis(12)).foregroundStyle(tema.cor(teste.ok ? "ok" : "err")).fixedSize(horizontal: false, vertical: true)
            }
            if lembrete { Lembrete(estado: estado) }
        }
    }

    private func testar() {
        guard let nucleo = estado.nucleo else { return }
        (testando, teste) = (true, nil)
        Task {
            defer { testando = false }
            do { teste = try await nucleo.testar(conta.id) } catch { estado.avisarAqui(error.localizedDescription) }
        }
    }

    @ViewBuilder
    private var ultimas: some View {
        let minhas = chamadas.filter { $0.account == conta.id }.prefix(5)
        if !minhas.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                titulo("Últimas chamadas")
                ForEach(Array(minhas)) { c in
                    HStack(spacing: 8) {
                        if let a = estado.agentes.first(where: { $0.name == c.who }) { Busto(agente: a, estado: estado, tamanho: 20) }
                        Text(c.tool.components(separatedBy: "__").last ?? c.tool).font(.metisMono(11.5)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                        Spacer(minLength: 4)
                        SituacaoDaChamada(chamada: c)
                        Text(Formato.momento(c.ts)).font(.metisMono(11)).foregroundStyle(tema.cor("fnt"))
                    }
                    .help("\(c.who ?? "") · \(c.argumentos)")
                }
            }
        }
    }
}

private struct Lembrete: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var texto = "Teste da MÊTIS: este lembrete tocou no iPhone?"
    @State private var quando = "em 2 min"
    @State private var mandando = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("O que lembrar", text: $texto, axis: .vertical).lineLimit(1...3).textFieldStyle(.plain).font(.metis(12.5)).campo(tema)
            HStack(spacing: 8) {
                TextField("Quando", text: $quando).textFieldStyle(.plain).font(.metis(12.5)).campo(tema)
                Button("Agendar") {
                    guard let nucleo = estado.nucleo else { return }
                    mandando = true
                    Task {
                        defer { mandando = false }
                        do { estado.avisarAqui(try await nucleo.lembrar(texto, quando)) } catch { estado.avisarAqui(error.localizedDescription) }
                    }
                }
                .buttonStyle(BotaoMetis(papel: .primario)).disabled(mandando || texto.vazio || quando.vazio)
            }
            Text("\"sexta 9h\", \"amanhã 14:30\", \"13/11 9h\" ou \"em 20 min\". O bot manda na sua DM do Slack na hora, mesmo com o Mac dormindo.").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineSpacing(3)
        }
    }
}
