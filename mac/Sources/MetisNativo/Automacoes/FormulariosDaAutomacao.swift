import MetisNucleo
import SwiftUI

/// Os parâmetros de cada tipo de passo. Todo campo escreve direto no rascunho.
struct FormularioDoPasso: View {
    let estado: EstadoApp
    let a: AutomacoesEstado
    let passo: PassoDaAutomacao
    let expressoes: [(passo: String, campos: [String])]
    @Environment(\.tema) private var tema
    @State private var saidas: [CampoDeSaida] = []
    @State private var escrevendo = false
    @State private var erroDoCodigo: String?

    private struct CampoDeSaida: Identifiable, Equatable { let id = UUID(); var campo: String; var tipo: String }

    var body: some View {
        switch passo.tipo {
        case .ferramenta: ferramenta
        case .agente: agente
        case .condicao: condicao
        case .aprovacao: aprovacao
        case .brain: brain
        case .esperar: numero("minutos", "Minutos", dica: "1", texto: "No teste, espera só 3 segundos.")
        case .codigo: codigo
        case .gatilho: EmptyView()
        }
    }

    // MARK: Campos

    private func liga(_ c: String) -> Binding<String> { Binding(get: { passo.texto(c) }, set: { v in a.mudar(passo: passo.id, c) { $0.por(c, texto: v) } }) }
    /// Uma escolha com valor padrão: aparece como padrão enquanto não estiver no arquivo.
    private func escolha(_ c: String, _ padrao: String) -> Binding<String> { Binding(get: { passo.texto(c).nadaSeVazio ?? padrao }, set: { v in a.mudar(passo: passo.id, c) { $0[c] = .texto(v) } }) }

    private func texto(_ c: String, _ rotulo: String, dica: String = "", texto t: String? = nil, altura: CGFloat? = nil, mono: Bool = false) -> some View {
        CampoComExpressao(rotulo: rotulo, texto: t, dica: dica, valor: liga(c), altura: altura, mono: mono, expressoes: expressoes)
    }
    private func numero(_ c: String, _ rotulo: String, dica: String, texto t: String? = nil) -> some View {
        Rotulado(rotulo: rotulo, texto: t) { CampoDeNumero(dica: dica, numero: Binding(get: { passo.numero(c) }, set: { v in a.mudar(passo: passo.id, c) { $0.por(c, numero: v) } })) }
    }
    private func nota(_ t: String) -> some View { Text(t).font(.metis(12)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true) }

    // MARK: Ferramenta

    @ViewBuilder
    private var ferramenta: some View {
        let nome = passo.texto("ferramenta"), f = a.catalogo?.ferramenta(nome), args = passo["argumentos"]?.campos ?? [:]
        Rotulado(rotulo: "Ferramenta", texto: f?.descricao.nadaSeVazio ?? (a.catalogo != nil && !nome.isEmpty && f == nil ? "Não está na central agora. A conta foi desligada em Conectores?" : nil)) {
            MenuDeFerramentas(a: a, rotulo: nome.isEmpty ? "Escolha a ferramenta" : f.map { "\($0.titulo) · \($0.grupo.nome)" } ?? nome) { a.escolherFerramenta(passo.id, $0.nome) }
        }
        if f?.pessoas == true { Label("Fala com outras pessoas: só envia depois da sua aprovação, e no teste vira ensaio na sua DM.", systemImage: "lock.fill").font(.metis(12.5)).foregroundStyle(tema.cor("warn")).fixedSize(horizontal: false, vertical: true) }
        if let f, !f.argumentos.isEmpty {
            ForEach(f.argumentos) { arg in ArgumentoView(argumento: arg, valor: args[arg.id], expressoes: expressoes) { v in a.mudar(passo: passo.id, "arg.\(arg.id)") { p in var c = p["argumentos"]?.campos ?? [:]; c[arg.id] = v; p["argumentos"] = .objeto(c) } } }
            let fora = args.chaves.filter { k in !f.argumentos.contains { $0.id == k } }
            if !fora.isEmpty { CaixaDeErro(texto: "Essa ferramenta não conhece: \(fora.joined(separator: ", "))") }
        } else if !nome.isEmpty {
            Rotulado(rotulo: "Argumentos", texto: "Um objeto JSON. Vale {{Passo.campo}} dentro dos textos.") { CampoDeJSON(valor: .objeto(args), soObjeto: true) { v in a.mudar(passo: passo.id, "argumentos") { $0["argumentos"] = v ?? .objeto([:]) } } }
        }
    }

    // MARK: Agente

    @ViewBuilder
    private var agente: some View {
        let quem = passo.texto("agente").nadaSeVazio, galeria = a.catalogo?.agentes ?? [], f = passo.nomes("ferramentas"), outra = passo.cli == "codex" ? "Claude" : "Codex"
        Rotulado(rotulo: "Quem") {
            Menu {
                Button("Claude Code") { trocarQuem(nil, "claude") }
                Button("Codex") { trocarQuem(nil, "codex") }
                if !galeria.isEmpty { Section("Seus agentes") { ForEach(galeria) { g in Button("\(g.nome) · \(g.cli)") { trocarQuem(g.id, g.cli) } } } }
            } label: {
                HStack(spacing: 9) { RostoDoPasso(estado: estado, passo: passo, tamanho: 24); Text(quem.map { id in galeria.first { $0.id == id }?.nome ?? "\(id) (não encontrado)" } ?? (passo.cli == "codex" ? "Codex" : "Claude Code")).font(.metis(13)).foregroundStyle(tema.cor("tx")); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(tema.cor("fnt")) }.campo(tema).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        }
        texto("pedido", "Pedido", dica: "Com {{Tarefas do dia}}, escreva um resumo de 5 linhas…", texto: "O que o agente faz com o que chega.", altura: 130)
        Rotulado(rotulo: "Ferramentas liberadas", texto: f.contains("*") ? "Todas as da central, como numa conversa comum." : "Só estas na central do terminal, mais a saída, por onde o resultado volta.") {
            VStack(alignment: .leading, spacing: 8) {
                if !f.isEmpty {
                    FlowDeAnexos(espaco: 6) {
                        ForEach(f, id: \.self) { nome in
                            HStack(spacing: 6) {
                                if nome != "*" { MarcaView(marca: FerramentaDoCatalogo.marca(nome), tamanho: 18) }
                                Text(nome == "*" ? "todas" : FerramentaDoCatalogo.titulo(nome)).font(.metis(12)).foregroundStyle(tema.cor("tx"))
                                BotaoDeSimbolo(simbolo: "xmark", ajuda: "Tirar", tamanho: 16) { a.mudar(passo: passo.id, "ferramentas") { $0.por("ferramentas", nomes: f.filter { $0 != nome }) } }
                            }
                            .padding(.leading, 7).padding(.trailing, 5).frame(height: 27).background(tema.cor("elev"), in: RoundedRectangle(cornerRadius: 8)).help(nome)
                        }
                    }
                }
                if !f.contains("*") { MenuDeFerramentas(a: a, rotulo: "Liberar uma ferramenta", menos: f) { nova in a.mudar(passo: passo.id, "ferramentas") { $0.por("ferramentas", nomes: f + [nova.nome]) } } }
            }
        }
        Rotulado(rotulo: "Saída combinada", texto: "Vazio: saída livre. Com campos, a MÊTIS confere e pede de novo se faltar algum.") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach($saidas) { $s in
                    HStack(spacing: 6) {
                        LinhaDeTexto(dica: "campo", texto: Binding(get: { s.campo }, set: { s.campo = $0.replacing(/\s+/, with: "_"); gravarSaidas() }), mono: true)
                        Picker("Tipo", selection: Binding(get: { s.tipo }, set: { s.tipo = $0; gravarSaidas() })) { ForEach(PassoDaAutomacao.tiposDeSaida, id: \.id) { Text($0.rotulo).tag($0.id) } }.labelsHidden().frame(width: 104)
                        BotaoDeSimbolo(simbolo: "xmark", ajuda: "Tirar o campo", tamanho: 20) { saidas.removeAll { $0.id == s.id }; gravarSaidas() }
                    }
                }
                Button { saidas.append(.init(campo: "", tipo: "texto")) } label: { Label("Campo", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal))
            }
        }
        .onAppear { saidas = passo.saida.map { .init(campo: $0.campo, tipo: $0.tipo) } }
        .onChange(of: passo.saida.map { "\($0.campo):\($0.tipo)" }) { _, novas in if novas != saidas.filter({ !$0.campo.isEmpty }).map({ "\($0.campo):\($0.tipo)" }) { saidas = passo.saida.map { .init(campo: $0.campo, tipo: $0.tipo) } } }
        Rotulado(rotulo: "Onde roda") { Segmentado(opcoes: [("segundo-plano", "Em segundo plano"), ("visivel", "Numa aba")], escolhida: escolha("onde", "segundo-plano")) }
        HStack(alignment: .top, spacing: 10) {
            Rotulado(rotulo: "Modelo") { CampoDeModelo(estado: estado, cli: passo.cli, dica: "padrão", texto: liga("modelo"), mono: true) }
            numero("tempo_limite_min", "Limite (min)", dica: "20")
        }
        Rotulado(rotulo: "Pasta") { LinhaDeTexto(dica: "a do agente ou a pessoal", texto: liga("pasta"), mono: true) }
        Toggle("Usar o \(outra) quando a janela de 5 h passar de 80%", isOn: Binding(get: { passo["troca_cota"]?.bool != false }, set: { v in a.mudar(passo: passo.id, "troca_cota") { $0["troca_cota"] = v ? nil : .bool(false) } })).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
    }

    private func trocarQuem(_ id: String?, _ cli: String) { a.mudar { $0.mudar(passo.id) { $0["agente"] = id.map(JSONEmOrdem.texto); $0["cli"] = .texto(cli) } } }
    private func gravarSaidas() { let s = saidas; a.mudar(passo: passo.id, "saida") { $0.saida = s.map { ($0.campo, $0.tipo) } } }

    // MARK: Lógica

    @ViewBuilder
    private var condicao: some View {
        texto("regra", "Regra", dica: "{{Tarefas do dia.total}} > 0", mono: true)
        nota("Verdadeira segue pelo sim; falsa, pelo não. Aceita comparações, e, ou, não, len(…), vazio(…) e contem(texto, 'parte').")
    }

    @ViewBuilder
    private var aprovacao: some View {
        texto("mensagem", "Mensagem", dica: "Mandar {{Escrever.resumo}} no #comercial?", texto: "Vazia: «Seguir com a automação?»", altura: 90)
        numero("prazo_min", "Prazo para responder (min)", dica: "60", texto: "Sem resposta no prazo, a automação para aqui.")
    }

    @ViewBuilder
    private var brain: some View {
        let acao = passo.texto("acao").nadaSeVazio ?? "buscar"
        Rotulado(rotulo: "Ação") { Picker("Ação", selection: escolha("acao", "buscar")) { ForEach(PassoDaAutomacao.acoesDoBrain, id: \.id) { Text($0.rotulo).tag($0.id) } }.labelsHidden() }
        switch acao {
        case "ler": texto("nota", "Título da nota", dica: "o título exato, como no Obsidian")
        case "precedentes": texto("projeto", "Projeto", dica: "o do momento"); texto("termos", "Assunto", dica: "uma frase; vazio é o momento do projeto")
        case "tarefas": texto("projeto", "Projeto", dica: "nome do projeto no Brain", texto: "As tarefas abertas do kanban dele.")
        case "diario": texto("texto", "Linha", dica: "o que registrar", texto: "Vai para o Registro de trabalho do diário de hoje. No teste, não grava.", altura: 80)
        default:
            texto("termos", "Termos", dica: "o que procurar")
            texto("tipos", "Tipos", dica: "decisao, incidente, aprendizado", texto: "Vazio: todos.")
            HStack(alignment: .top, spacing: 10) { texto("projeto", "Projeto", dica: "todos"); numero("limite", "Limite", dica: "10") }
        }
    }

    // MARK: Código

    @ViewBuilder
    private var codigo: some View {
        let lingua = passo.texto("linguagem").nadaSeVazio ?? "python", tem = !passo.texto("codigo").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        Segmentado(opcoes: [("python", "Python"), ("javascript", "JavaScript")], escolhida: escolha("linguagem", "python"))
        texto("descricao", "O que o código faz", dica: "Somar o valor de cada pedido de {{Pedidos}} e devolver o total e a média", altura: 76)
        HStack(spacing: 10) {
            Button(escrevendo ? "Escrevendo…" : tem ? "Reescrever com o Claude" : "Escrever com o Claude") { escrever(lingua) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(escrevendo || passo.texto("descricao").trimmingCharacters(in: .whitespaces).isEmpty)
            if escrevendo { ProgressView().controlSize(.small) }
        }
        if let erroDoCodigo { CaixaDeErro(texto: erroDoCodigo) }
        Rotulado(rotulo: "Código", texto: "Recebe entrada e passos; devolve em saida. O que ele imprime vira o log do passo.") {
            EditorDeCodigoCurto(texto: Binding(get: { passo.texto("codigo") }, set: { v in a.mudar(passo: passo.id, "codigo") { $0["codigo"] = .texto(v) } }), lingua: lingua, editavel: a.mexe).frame(height: 240)
        }
        numero("tempo_limite_s", "Tempo limite (s)", dica: "30")
        Toggle("Manda ou muda algo fora da MÊTIS: no teste não roda", isOn: Binding(get: { passo.ligado("escreve") }, set: { v in a.mudar(passo: passo.id, "escreve") { $0.por("escreve", ligado: v) } })).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
    }

    private func escrever(_ lingua: String) {
        guard let nucleo = estado.nucleo else { return }
        (escrevendo, erroDoCodigo) = (true, nil)
        let id = passo.id, d = passo.texto("descricao"), exemplo = a.doPainel?.passos[id]?.entrada
        Task { defer { escrevendo = false }; do { let c = try await nucleo.escreverCodigo(d, lingua, exemplo: exemplo); a.mudar { $0.mudar(id) { $0["codigo"] = .texto(c) } } } catch { erroDoCodigo = error.localizedDescription } }
    }
}

// MARK: - Gatilho

struct FormularioDoGatilho: View {
    let a: AutomacoesEstado
    let gatilho: GatilhoDaAutomacao
    @Environment(\.tema) private var tema

    private func mudar(_ c: String, _ f: @escaping (inout GatilhoDaAutomacao) -> Void) { a.mudar("gatilho.\(c)") { f(&$0.gatilho) } }
    private func liga(_ c: String) -> Binding<String> { Binding(get: { gatilho.texto(c) }, set: { v in mudar(c) { $0[c] = .texto(v) } }) }
    private func numero(_ c: String) -> Binding<Double?> { Binding(get: { gatilho.numero(c) }, set: { v in mudar(c) { $0.por(c, numero: v) } }) }

    var body: some View {
        Segmentado(opcoes: GatilhoDaAutomacao.Tipo.allCases.map { ($0, $0.rotulo) }, escolhida: Binding(get: { gatilho.tipo }, set: { t in a.mudar { $0.gatilho.trocar(para: t) } }))
        switch gatilho.tipo {
        case .manual: nota("Roda quando você manda: Rodar a publicada, o ⌘K ou metis rodar no terminal.")
        case .agendado: agendado
        case .evento: evento
        case .sondagem: sondagem
        }
        nota("Só roda com o Mac acordado. A MÊTIS não abre porta na internet, então não há webhook.")
    }

    private func nota(_ t: String) -> some View { Text(t).font(.metis(12)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder
    private var agendado: some View {
        Rotulado(rotulo: "Dias") {
            HStack(spacing: 4) {
                ForEach(Array(GatilhoDaAutomacao.dias.enumerated()), id: \.offset) { i, d in
                    let ligado = gatilho.dias.contains(i)
                    Button { mudar("dias") { $0.alternar(dia: i) } } label: {
                        Text(d).font(.metis(12, ligado ? .semibold : .regular)).foregroundStyle(tema.cor(ligado ? "onacc" : "mut")).frame(maxWidth: .infinity).frame(height: 30).background(ligado ? tema.cor("acc") : tema.realce, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(ligado && gatilho.dias.count == 1).accessibilityAddTraits(ligado ? .isSelected : [])
                }
            }
        }
        Rotulado(rotulo: "Hora") {
            DatePicker("Hora", selection: Binding(get: { hora }, set: { d in let c = Calendar.current.dateComponents([.hour, .minute], from: d); mudar("hora") { $0["hora"] = .texto(String(format: "%02d:%02d", c.hour!, c.minute!)) } }), displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.stepperField)
        }
        Rotulado(rotulo: "Se o Mac estiver dormindo", texto: "Roda ao acordar, até esse tanto de minutos depois da hora. Passou disso, pula.") { CampoDeNumero(dica: "60", numero: numero("recupera_min")) }
        Toggle("Avisar no Slack quando começa e quando dá erro", isOn: Binding(get: { gatilho.ligado("aviso") }, set: { v in mudar("aviso") { $0.por("aviso", ligado: v) } })).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
    }

    private var hora: Date {
        let p = gatilho.texto("hora").split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: p.first ?? 8, minute: p.count > 1 ? p[1] : 0)) ?? Date()
    }

    @ViewBuilder
    private var evento: some View {
        let atual = gatilho.texto("evento").nadaSeVazio ?? "agente.terminou"
        Rotulado(rotulo: "Qual evento") { Picker("Evento", selection: Binding(get: { atual }, set: { v in mudar("evento") { $0["evento"] = .texto(v) } })) { ForEach(GatilhoDaAutomacao.eventos, id: \.id) { Text($0.rotulo).tag($0.id) } }.labelsHidden() }
        Rotulado(rotulo: "Só quando", texto: "Uma linha campo=valor por vez; vazio é sempre. Campos: \(GatilhoDaAutomacao.eventos.first { $0.id == atual }?.campos ?? "")") { CampoDeFiltro(gatilho: gatilho) { v in mudar("filtro") { $0.filtro = v } } }
        HStack(spacing: 6) { Text("O que veio chega em").font(.metis(12)).foregroundStyle(tema.cor("fnt")); PecaDeExpressao(texto: "entrada") }
    }

    @ViewBuilder
    private var sondagem: some View {
        let nome = gatilho.texto("ferramenta"), f = a.catalogo?.ferramenta(nome)
        Rotulado(rotulo: "Ferramenta que lista as novidades", texto: "Só as de leitura.") { MenuDeFerramentas(a: a, rotulo: nome.isEmpty ? "Escolha a ferramenta" : f.map { "\($0.titulo) · \($0.grupo.nome)" } ?? nome, soLeitura: true) { nova in mudar("ferramenta") { $0["ferramenta"] = .texto(nova.nome) } } }
        Rotulado(rotulo: "Argumentos") { CampoDeJSON(valor: gatilho["argumentos"] ?? .objeto([:]), soObjeto: true) { v in mudar("argumentos") { $0["argumentos"] = v ?? .objeto([:]) } } }
        HStack(alignment: .top, spacing: 10) {
            Rotulado(rotulo: "A cada (min)") { CampoDeNumero(dica: "15", numero: numero("cada_min")) }
            Rotulado(rotulo: "Campo que identifica") { LinhaDeTexto(dica: "o item inteiro", texto: liga("chave"), mono: true) }
        }
        Rotulado(rotulo: "Onde está a lista", texto: "Vazio: a primeira lista da resposta.") { LinhaDeTexto(dica: "tasks", texto: liga("caminho"), mono: true) }
        nota("A primeira pergunta só anota o que já existe. Depois, os itens novos chegam em entrada.novos.")
    }
}

// MARK: - Peças

/// Um campo que aceita `{{Passo.campo}}`: o botão põe a expressão no fim, e embaixo ela aparece como peça.
struct CampoComExpressao: View {
    let rotulo: String
    var texto: String?
    var dica = ""
    @Binding var valor: String
    var altura: CGFloat?
    var mono = false
    var expressoes: [(passo: String, campos: [String])] = []
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(rotulo).font(.metis(12, .medium)).foregroundStyle(tema.cor("mut"))
                Spacer()
                if !expressoes.isEmpty {
                    Menu {
                        ForEach(expressoes, id: \.passo) { e in
                            if e.campos.isEmpty { Button(e.passo) { por(e.passo) } }
                            else { Menu(e.passo) { Button("Tudo") { por(e.passo) }; Divider(); ForEach(e.campos, id: \.self) { c in Button(c) { por("\(e.passo).\(c)") } } } }
                        }
                    } label: { Text("{{ }}").font(.metisMono(11, .medium)).foregroundStyle(tema.cor("ok")).padding(.horizontal, 5).contentShape(Rectangle()) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Usar um dado de outro passo")
                }
            }
            if let altura { CampoLongo(dica: dica, texto: $valor, altura: altura, mono: mono) } else { LinhaDeTexto(dica: dica, texto: $valor, mono: mono) }
            if Expressao.tem(valor) { FlowDeAnexos(espaco: 5) { ForEach(Array(Set(Expressao.pedacos(valor).filter(\.expressao).map(\.texto))).sorted(), id: \.self) { PecaDeExpressao(texto: $0) } } }
            if let texto { Text(texto).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func por(_ e: String) { valor += (valor.isEmpty || valor.last?.isWhitespace == true ? "" : " ") + "{{\(e)}}" }
}

/// Um número escrito à mão; o que não é número não muda nada.
struct CampoDeNumero: View {
    let dica: String
    @Binding var numero: Double?
    @State private var texto = ""
    @FocusState private var focado: Bool

    var body: some View {
        LinhaDeTexto(dica: dica, texto: $texto, mono: true).focused($focado)
            .onAppear { mostrar() }
            .onChange(of: numero) { if !focado { mostrar() } }
            .onChange(of: focado) { _, f in if !f { mostrar() } }
            .onChange(of: texto) { _, t in
                guard focado else { return }
                let limpo = t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
                if limpo.isEmpty { numero = nil } else if let n = Double(limpo), n.isFinite { numero = n }
            }
    }
    private func mostrar() { texto = numero.map { JSONEmOrdem.numero($0).corrido.replacingOccurrences(of: ".", with: ",") } ?? "" }
}

/// JSON escrito à mão: enquanto não for válido, avisa e não muda nada.
struct CampoDeJSON: View {
    let valor: JSONEmOrdem?
    var soObjeto = false
    let mudar: (JSONEmOrdem?) -> Void
    @State private var texto = ""
    @State private var erro = false
    @FocusState private var focado: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CampoLongo(dica: soObjeto ? "{ }" : "JSON", texto: $texto, altura: 96, mono: true).focused($focado)
            if erro { CaixaDeErro(texto: soObjeto ? "Ainda não é um objeto JSON válido; nada mudou." : "Ainda não é JSON válido; nada mudou.") }
        }
        .onAppear { mostrar() }
        .onChange(of: valor) { if !focado { mostrar() } }
        .onChange(of: texto) { _, t in
            guard focado else { return }
            if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { erro = false; mudar(soObjeto ? .objeto([:]) : nil); return }
            guard let v = JSONEmOrdem.ler(t), !soObjeto || v.campos != nil else { erro = true; return }
            erro = false
            mudar(v)
        }
    }
    private func mostrar() { texto = valor.map { $0 == .objeto([:]) ? "" : $0.escrever(identado: true) } ?? ""; erro = false }
}

/// O filtro do evento: a linha pela metade fica no campo enquanto você digita.
private struct CampoDeFiltro: View {
    let gatilho: GatilhoDaAutomacao
    let mudar: (String) -> Void
    @State private var texto = ""
    @FocusState private var focado: Bool
    var body: some View {
        CampoLongo(dica: "projeto=Loja", texto: $texto, altura: 66, mono: true).focused($focado)
            .onAppear { texto = gatilho.filtro }
            .onChange(of: gatilho.filtro) { _, f in if !focado { texto = f } }
            .onChange(of: texto) { _, t in if focado { mudar(t) } }
    }
}

/// Um argumento de ferramenta, pelo tipo que ela descreve.
private struct ArgumentoView: View {
    let argumento: FerramentaDoCatalogo.Argumento
    let valor: JSONEmOrdem?
    let expressoes: [(passo: String, campos: [String])]
    let mudar: (JSONEmOrdem?) -> Void

    private var rotulo: String { argumento.obrigatorio ? "\(argumento.id) *" : argumento.id }
    private var ajuda: String? { argumento.descricao.nadaSeVazio.map { $0.count > 180 ? $0.prefix(178) + "…" : $0 } }

    var body: some View {
        if !argumento.opcoes.isEmpty { escolha(argumento.opcoes.map { ($0, $0) }, valor?.corrido ?? "") { mudar($0.nadaSeVazio.map(JSONEmOrdem.texto)) } }
        else if argumento.tipo == "boolean" { escolha([("true", "sim"), ("false", "não")], valor?.bool.map { $0 ? "true" : "false" } ?? "") { mudar($0.nadaSeVazio.map { .bool($0 == "true") }) } }
        else if argumento.tipo == "object" || argumento.tipo == "array" { Rotulado(rotulo: rotulo, texto: ajuda) { CampoDeJSON(valor: valor, mudar: mudar) } }
        else {
            CampoComExpressao(rotulo: rotulo, texto: ajuda, dica: ["number", "integer"].contains(argumento.tipo) ? "número ou {{Passo.campo}}" : "", valor: Binding(get: { valor?.corrido ?? "" }, set: { t in
                // Um número vai como número; uma expressão, como texto.
                if ["number", "integer"].contains(argumento.tipo), let n = Double(t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")), n.isFinite, !t.hasSuffix("."), !t.hasSuffix(",") { mudar(.numero(n)) } else { mudar(t.nadaSeVazio.map(JSONEmOrdem.texto)) }
            }), altura: argumento.longo ? 76 : nil, expressoes: expressoes)
        }
    }

    private func escolha(_ opcoes: [(String, String)], _ atual: String, _ f: @escaping (String) -> Void) -> some View {
        Rotulado(rotulo: rotulo, texto: ajuda) { Picker(argumento.id, selection: Binding(get: { atual }, set: f)) { Text("—").tag(""); ForEach(opcoes, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden() }
    }
}

/// As ferramentas da central, por conta.
struct MenuDeFerramentas: View {
    let a: AutomacoesEstado
    let rotulo: String
    var menos: [String] = []
    var soLeitura = false
    let escolher: (FerramentaDoCatalogo) -> Void
    @Environment(\.tema) private var tema

    var body: some View {
        Menu {
            if a.catalogo == nil { Text(a.erroDoCatalogo ?? "Carregando as ferramentas…") }
            ForEach(FerramentaDoCatalogo.porConta((a.catalogo?.ferramentas ?? []).filter { !menos.contains($0.nome) && !(soLeitura && $0.pessoas) }), id: \.id) { g in
                Menu(g.nome) { ForEach(g.ferramentas) { f in Button { escolher(f) } label: { if f.pessoas { Label(f.titulo, systemImage: "lock") } else { Text(f.titulo) } }.help(f.descricao) } }
            }
        } label: {
            HStack { Text(rotulo).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(1); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(tema.cor("fnt")) }.campo(tema).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}
