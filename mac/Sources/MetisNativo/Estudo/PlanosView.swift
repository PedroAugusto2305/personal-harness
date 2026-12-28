import MetisNucleo
import SwiftUI

/// Os planos de estudo: a lista à esquerda, o cronograma do escolhido à direita. O agente de estudo propõe; nada
/// entra no plano sem você aplicar.
struct PlanosDeEstudo: View {
    let estado: EstadoApp
    @Bindable var estudo: EstudoEstado
    @Environment(\.tema) private var tema
    @State private var planos: [PlanoDeEstudo]?
    @State private var foco = ""
    @State private var escolhido: String?
    @State private var plano: PlanoDeEstudo?
    @State private var situacao: SituacaoDaProposta?
    @State private var revisao: RevisaoDaProposta?
    /// As semanas em edição à mão.
    @State private var semanas: [SemanaEmEdicao]?
    @State private var folha: Folha?
    @State private var erro: String?
    @State private var ocupado = false

    fileprivate enum Folha: Identifiable {
        case novo, editar(PlanoDeEstudo), pedir(PlanoDeEstudo), reiniciar(PlanoDeEstudo), excluir(PlanoDeEstudo)
        var id: String { switch self { case .novo: "novo"; case .editar(let p): "e\(p.nome)"; case .pedir(let p): "p\(p.nome)"; case .reiniciar(let p): "r\(p.nome)"; case .excluir(let p): "x\(p.nome)" } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("Planos").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx"))
                    Spacer()
                    Button { folha = .novo } label: { Label("Novo plano", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .primario))
                }
                if let erro { CaixaDeErro(texto: erro) }
                if let planos {
                    if planos.isEmpty { vazio } else {
                        VStack(spacing: 4) { ForEach(planos) { linha($0) } }
                        if let plano { detalhe(plano) }
                    }
                } else if erro == nil { ProgressView().controlSize(.small) }
            }
            .padding(28).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        .task(id: "\(estado.mudancas[.estudo] ?? 0)|\(escolhido ?? "")") { await ler() }
        .onChange(of: estudo.novoPlano, initial: true) { _, pediu in if pediu { folha = .novo; estudo.novoPlano = false } }
        .sheet(item: $folha) { f in
            switch f {
            case .novo: FormularioDoPlano(estado: estado, estudo: estudo, plano: nil) { nome in semanas = nil; escolhido = nome }
            case .editar(let p): FormularioDoPlano(estado: estado, estudo: estudo, plano: p) { _ in Task { await ler() } }
            case .pedir(let p): PedirProposta(estado: estado, estudo: estudo, plano: p, espera: situacao?.pronta != nil) { situacao = $0 }
            case .reiniciar(let p): ReiniciarPlano(estado: estado, plano: p) { r in escolhido = r.nome; semanas = nil; estado.avisarAqui(r.recado); Task { await ler() } }
            case .excluir(let p): ExcluirPlano(estado: estado, plano: p) { escolhido = nil; Task { await ler() } }
            }
        }
    }

    private var vazio: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nenhum plano ainda").font(.metis(15, .semibold)).foregroundStyle(tema.cor("tx"))
            Text("Um plano vira um projeto no Brain, com as semanas do período e uma nota por conceito. O agente de estudo ajuda a montar o foco e a entrega de cada semana.").font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).frame(maxWidth: 520, alignment: .leading)
            Button("Criar o primeiro plano") { folha = .novo }.buttonStyle(BotaoMetis(papel: .primario))
        }
    }

    // MARK: A lista

    private func linha(_ p: PlanoDeEstudo) -> some View {
        let ligada = p.nome == escolhido
        return ComMouse { sobre in
            HStack(spacing: 14) {
                Button { if p.nome != escolhido { semanas = nil; revisao = nil; escolhido = p.nome } } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                Text(p.nome).font(.metis(14, .semibold)).foregroundStyle(tema.cor(p.ativo ? "tx" : "mut"))
                                if p.nome == foco { Etiqueta(texto: "em foco", cor: tema.cor("acct")) }
                                if !p.ativo { Etiqueta(texto: "pausado", cor: tema.cor("mut")) }
                                if let s = p.proposta?.nadaSeVazio { Etiqueta(texto: s == "pronta" ? "proposta para revisar" : "montando proposta", cor: tema.cor("wait")) }
                            }
                            Text(p.semana_atual.map { "Semana \($0.numero) de \(p.semanas): \($0.foco.nadaSeVazio ?? "sem foco escrito")" } ?? (p.semanas > 0 ? "Fora do cronograma hoje" : "Cronograma vazio")).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(DiaIso.curto(p.inicio)) a \(DiaIso.curto(p.fim))").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                            Text([Texto.plural(p.conceitos ?? 0, "conceito", "conceitos"), (p.vencidos ?? 0) > 0 ? "\(p.vencidos!) para revisar" : nil].compactMap { $0 }.joined(separator: ", ")).font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                        }
                        .fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(ligada ? .isSelected : [])
                MenuDeSimbolo(simbolo: "ellipsis", ajuda: "Ações do plano", tamanho: 26) {
                    if p.ativo, p.nome != foco { Button("Pôr em foco") { estudo.focar(p.nome) } }
                    Button("Editar…") { folha = .editar(p) }
                    Button("Abrir a nota") { estudo.abrir(titulo: p.nome) }
                    Button(p.ativo ? "Pausar" : "Reativar") { fazer { try await $0.ativarPlano(p.nome, !p.ativo) } }
                    Divider()
                    Button("Reiniciar do zero…") { folha = .reiniciar(p) }
                    Button("Excluir…", role: .destructive) { folha = .excluir(p) }
                }
            }
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 10)
            .background(ligada ? tema.cor(tema.claro ? "bg" : "elev") : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: O cronograma

    @ViewBuilder
    private func detalhe(_ p: PlanoDeEstudo) -> some View {
        let tem = (p.semanas_com_foco ?? 0) > 0, tutor = estudo.tutor?.name
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Cronograma").font(.metis(16, .semibold)).foregroundStyle(tema.cor("tx"))
                Spacer(minLength: 0)
                if semanas == nil, revisao == nil {
                    Button("Editar à mão") { semanas = (p.cronograma ?? []).map(SemanaEmEdicao.init) }.buttonStyle(BotaoMetis(papel: .normal))
                    if let tutor {
                        Button("Conversar com \(tutor)") { estudo.estudar(.planejar, plano: p.nome) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(estudo.abrindo != nil)
                        Button(tem ? "Reorganizar com \(tutor)…" : "Gerar com \(tutor)…") { folha = .pedir(p) }.buttonStyle(BotaoMetis(papel: tem ? .normal : .primario)).disabled(situacao?.estado == "gerando")
                    }
                }
            }
            if let o = p.objetivo?.nadaSeVazio { Text(Texto.emLinha(o)).font(.metis(13.5)).foregroundStyle(tema.cor("mut")).lineSpacing(3).frame(maxWidth: 720, alignment: .leading).tint(tema.cor("acct")) }
            if situacao?.estado == "gerando" {
                HStack(spacing: 9) { ProgressView().controlSize(.small); Text("\(tutor ?? "O agente") está montando a proposta. Leva de meio minuto a alguns minutos e aparece aqui sozinha.").font(.metis(13)).foregroundStyle(tema.cor("mut")) }
            } else if situacao?.estado == "erro" {
                CaixaDeErro(texto: "A proposta não veio: \(situacao?.erro ?? "sem detalhe")")
            }
            if let revisao, let proposta = situacao?.pronta { revisar(revisao, proposta, p) } else if semanas != nil { editar(p) } else { ver(p) }
        }
        .padding(.top, 6)
    }

    private func ver(_ p: PlanoDeEstudo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if (p.cronograma ?? []).isEmpty { Text("Sem semanas ainda.").font(.metis(13.5)).foregroundStyle(tema.cor("mut")) }
            ForEach(p.cronograma ?? []) { s in
                let agora = s.atual == true
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("\(s.numero)").font(.metisMono(12, .medium)).foregroundStyle(tema.cor(agora ? "acct" : "fnt")).frame(width: 22, alignment: .trailing)
                    Text("\(DiaIso.curto(s.inicio)) a \(DiaIso.curto(s.fim))").font(.metis(12.5)).monospacedDigit().foregroundStyle(tema.cor("fnt")).frame(width: 92, alignment: .leading)
                    Text(s.foco.nadaSeVazio ?? "sem foco escrito").font(.metis(13.5, agora ? .semibold : .regular)).foregroundStyle(tema.cor(s.foco.isEmpty ? "fnt" : "tx")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(s.entrega ?? "").font(.metis(13)).foregroundStyle(tema.cor("mut")).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(agora ? tema.cor("acc").opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .top) { if !agora { Rectangle().fill(tema.hair).frame(height: 1) } }
            }
        }
    }

    private func editar(_ p: PlanoDeEstudo) -> some View {
        let lista = Binding(get: { semanas ?? [] }, set: { semanas = $0 })
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(lista.wrappedValue.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    CamposDaSemana(semana: Binding(get: { lista.wrappedValue.indices.contains(i) ? lista.wrappedValue[i] : SemanaEmEdicao(inicio: "", fim: "") }, set: { nova in if lista.wrappedValue.indices.contains(i) { lista.wrappedValue[i] = nova } }))
                    BotaoDeSimbolo(simbolo: "minus.circle", ajuda: "Tirar a semana \(i + 1)", tamanho: 26) { lista.wrappedValue.remove(at: i) }
                }
            }
            HStack(spacing: 8) {
                Button { lista.wrappedValue.append(.seguinte(lista.wrappedValue, inicioDoPlano: p.inicio)) } label: { Label("Semana", systemImage: "plus").labelStyle(Junto()) }.buttonStyle(BotaoMetis(papel: .normal))
                Text("Ao salvar, as semanas ficam em ordem de data e a nota do plano é atualizada.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                Spacer(minLength: 0)
                Button("Cancelar") { semanas = nil }.buttonStyle(BotaoMetis(papel: .normal))
                Button(ocupado ? "Salvando…" : "Salvar") { fazer { try await $0.gravarCronograma(p.nome, lista.wrappedValue); semanas = nil } }.buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado)
            }
            .padding(.top, 6)
        }
    }

    private func revisar(_ r: RevisaoDaProposta, _ proposta: PropostaDeCronograma, _ p: PlanoDeEstudo) -> some View {
        let entram = r.entram.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 11) {
                if let a = estado.agentes.first(where: { $0.name == proposta.autor }) { Busto(agente: a, estado: estado, tamanho: 34) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("A proposta de \(proposta.autor.nadaSeVazio ?? "o agente de estudo")").font(.metis(14.5, .semibold)).foregroundStyle(tema.cor("tx"))
                    if !proposta.resumo.isEmpty { Text(proposta.resumo).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
                    if !proposta.pedido.isEmpty { Text("Seu pedido: \(proposta.pedido)").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")) }
                }
                Spacer(minLength: 0)
                BotaoDeTexto(texto: entram == r.linhas.count ? "Desmarcar todas" : "Marcar todas") { revisao?.marcar(entram != r.linhas.count) }
            }
            ForEach(r.linhas.indices, id: \.self) { i in
                let linha = r.linhas[i]
                HStack(alignment: .top, spacing: 10) {
                    Toggle("Usar esta semana", isOn: Binding(get: { linha.entra }, set: { revisao?.linhas[i].entra = $0 })).toggleStyle(.checkbox).labelsHidden().padding(.top, 8)
                    VStack(alignment: .leading, spacing: 5) {
                        CamposDaSemana(semana: Binding(get: { revisao?.linhas[i].semana ?? linha.semana }, set: { revisao?.linhas[i].semana = $0 }))
                        if let hoje = linha.hoje {
                            Text([linha.origem.do_pedro ? "Você escreveu esta semana à mão." : nil, linha.origem.mudou_depois ? "O plano mudou depois da proposta." : nil, hoje].compactMap { $0 }.joined(separator: " "))
                                .font(.metis(12)).foregroundStyle(tema.cor(linha.origem.do_pedro || linha.origem.mudou_depois ? "warn" : "fnt")).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .opacity(linha.entra ? 1 : 0.6)
            }
            if !proposta.sobram.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Semanas que a proposta não cobre: ficam, a não ser que você marque para tirar.").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                    ForEach(proposta.sobram, id: \.inicio) { s in
                        Toggle("Tirar \(DiaIso.curto(s.inicio)) a \(DiaIso.curto(s.fim)): \(s.foco.nadaSeVazio ?? "sem foco")\(s.do_pedro ? " (escrita por você)" : "")", isOn: Binding(get: { r.tirar.contains(s.inicio) }, set: { liga in if liga { revisao?.tirar.insert(s.inicio) } else { revisao?.tirar.remove(s.inicio) } }))
                            .toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
                    }
                }
            }
            HStack(spacing: 8) {
                Text("Depois de aplicar, o plano continua editável, e a nota de antes fica guardada.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
                Spacer(minLength: 0)
                BotaoConfirmado(rotulo: "Descartar", confirmar: "Descartar a proposta?") { fazer { try await $0.descartarProposta(p.nome); revisao = nil } }
                Button(ocupado ? "Aplicando…" : "Aplicar \(Texto.plural(entram, "semana", "semanas"))") { fazer { if let r = revisao { try await $0.aplicar(r, plano: p.nome); revisao = nil } } }.buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado || !r.aplicavel)
            }
        }
        .padding(18).background(tema.cor("acc").opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Núcleo

    private func ler() async {
        guard let nucleo = estado.nucleo else { return }
        do {
            let r = try await nucleo.planosDeEstudo()
            (planos, foco) = (r.planos, r.foco)
            if escolhido.map({ e in !r.planos.contains { $0.nome == e } }) ?? true { escolhido = r.foco.nadaSeVazio ?? r.planos.first?.nome }
            guard let nome = escolhido else { plano = nil; return }
            let lido = try await nucleo.planoDeEstudo(nome), s = try? await nucleo.proposta(nome)
            guard !Task.isCancelled, nome == escolhido else { return }
            (plano, situacao) = (lido, s)
            // As suas edições na revisão ficam enquanto a proposta for a mesma.
            if let pronta = s?.pronta { if revisao?.chave != pronta.chave { revisao = RevisaoDaProposta(pronta) } } else { revisao = nil }
            erro = nil
        } catch { if !Task.isCancelled { erro = error.localizedDescription } }
    }

    private func fazer(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo = estado.nucleo, !ocupado else { return }
        ocupado = true
        Task {
            defer { ocupado = false }
            do { try await acao(nucleo); erro = nil } catch { erro = error.localizedDescription }
            await ler()
        }
    }
}

/// O começo, o fim, o foco e a entrega de uma semana.
private struct CamposDaSemana: View {
    @Binding var semana: SemanaEmEdicao
    @Environment(\.tema) private var tema

    var body: some View {
        // Sem largura para tudo numa linha, as datas sobem: o foco e a entrega são o que se lê.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { dias; textos(220) }
            VStack(alignment: .leading, spacing: 6) { dias; textos(nil) }
        }
    }

    private var dias: some View {
        HStack(spacing: 6) {
            Dia(iso: $semana.inicio, nome: "Início")
            Text("a").font(.metis(12.5)).foregroundStyle(tema.cor("fnt"))
            Dia(iso: $semana.fim, nome: "Fim")
        }
    }

    private func textos(_ minimo: CGFloat?) -> some View {
        HStack(spacing: 8) {
            LinhaDeTexto(dica: "Foco da semana", texto: $semana.foco).frame(minWidth: minimo)
            LinhaDeTexto(dica: "Entrega que dá para mostrar", texto: $semana.entrega).frame(minWidth: minimo)
        }
    }
}

/// Um dia (`AAAA-MM-DD`) no calendário do sistema, em português.
private struct Dia: View {
    @Binding var iso: String
    let nome: String

    var body: some View {
        DatePicker(nome, selection: Binding(get: { DiaIso.data(iso) ?? Date() }, set: { iso = DiaIso.iso($0) }), displayedComponents: .date)
            .labelsHidden().datePickerStyle(.compact).environment(\.locale, Locale(identifier: "pt_BR")).fixedSize()
    }
}

/// A moldura das folhas do Estudo.
private struct FolhaDoEstudo<Conteudo: View, Botoes: View>: View {
    let titulo: String
    var texto: String?
    var erro: String?
    @ViewBuilder let conteudo: Conteudo
    @ViewBuilder let botoes: Botoes
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(titulo).font(.metisTitulo(20)).foregroundStyle(tema.cor("tx")).fixedSize(horizontal: false, vertical: true)
                if let texto { Text(texto).font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
            }
            conteudo
            if let erro { CaixaDeErro(texto: erro) }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                botoes
            }
        }
        .padding(26).frame(width: 520).background(tema.cor("side"))
    }
}

private struct FormularioDoPlano: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    /// Nil: plano novo.
    let plano: PlanoDeEstudo?
    let feito: (String) -> Void
    @Environment(\.dismiss) private var fechar
    @Environment(\.tema) private var tema
    @State private var r = RascunhoDePlano()
    @State private var comAgente = true
    @State private var ocupado = false
    @State private var erro: String?

    var body: some View {
        FolhaDoEstudo(titulo: plano.map { "Editar \($0.nome)" } ?? "Novo plano de estudos", texto: plano == nil ? "Vira um projeto no Brain, com as semanas do período e os conceitos numa pasta própria." : "Para mudar o nome, renomeie a nota no Obsidian: ele atualiza os links.", erro: erro) {
            if plano == nil { Rotulado(rotulo: "Nome") { LinhaDeTexto(dica: "Ex.: Inglês para entrevistas", texto: $r.nome) } }
            Rotulado(rotulo: "Tema") { LinhaDeTexto(dica: "Ex.: conversação técnica em inglês", texto: $r.tema) }
            HStack(spacing: 14) {
                Rotulado(rotulo: "Começa") { Dia(iso: $r.inicio, nome: "Começa") }
                Rotulado(rotulo: "Termina") { Dia(iso: $r.fim, nome: "Termina") }
                Rotulado(rotulo: "Horas por semana") { LinhaDeTexto(dica: "5", texto: $r.horas) }
            }
            Rotulado(rotulo: "Objetivo") { CampoLongo(dica: "O resultado do plano, numa ou duas frases.", texto: $r.objetivo, altura: 60) }
            Rotulado(rotulo: "O que você já sabe") { LinhaDeTexto(dica: "Ex.: leio bem, travo para falar", texto: $r.nivel) }
            if plano == nil, let t = estudo.tutor { Toggle("Pedir a \(t.name) uma proposta de cronograma", isOn: $comAgente).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx")) }
        } botoes: {
            Button(ocupado ? "Gravando…" : plano == nil ? "Criar plano" : "Salvar", action: gravar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.return, modifiers: .command).disabled(ocupado || !r.pronto)
        }
        .onAppear { if let plano { r = RascunhoDePlano(plano) } }
    }

    private func gravar() {
        guard let nucleo = estado.nucleo else { return }
        ocupado = true
        Task {
            defer { ocupado = false }
            do {
                let p = plano == nil ? try await nucleo.criar(r) : try await nucleo.gravar(r)
                if plano == nil, comAgente, estudo.tutor != nil { _ = try? await nucleo.pedirProposta(p.nome, pedido: "") }
                feito(p.nome)
                fechar()
            } catch { erro = error.localizedDescription }
        }
    }
}

private struct PedirProposta: View {
    let estado: EstadoApp
    let estudo: EstudoEstado
    let plano: PlanoDeEstudo
    /// Há uma proposta esperando revisão: a nova troca essa.
    let espera: Bool
    let feito: (SituacaoDaProposta) -> Void
    @Environment(\.dismiss) private var fechar
    @Environment(\.tema) private var tema
    @State private var pedido = ""
    @State private var ocupado = false
    @State private var erro: String?

    var body: some View {
        let quem = estudo.tutor?.name ?? "o agente", tem = (plano.semanas_com_foco ?? 0) > 0
        FolhaDoEstudo(titulo: tem ? "Reorganizar com \(quem)" : "Gerar o cronograma com \(quem)", texto: "\(quem) recebe o tema, o período, o objetivo e as horas por semana\(tem ? ", e o cronograma de hoje com o que você escreveu à mão marcado para ele preservar" : ""). Nada entra no plano sem você aplicar.", erro: erro) {
            Rotulado(rotulo: "O que levar em conta") { CampoLongo(dica: tem ? "Ex.: puxe testes para antes da API e deixe a última semana para revisão" : "Ex.: foco em entrevista de emprego; não posso estudar aos sábados", texto: $pedido, altura: 64) }
            if (plano.nivel ?? "").isEmpty || (plano.horas_semana ?? "").isEmpty { Text("Com o que você já sabe e as horas por semana preenchidos no plano, a proposta cabe melhor no seu tempo.").font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true) }
            if espera { Text("A proposta que espera revisão será trocada pela nova.").font(.metis(12.5)).foregroundStyle(tema.cor("warn")) }
        } botoes: {
            Button(ocupado ? "Pedindo…" : "Pedir a proposta") {
                guard let nucleo = estado.nucleo else { return }
                ocupado = true
                Task {
                    defer { ocupado = false }
                    do { feito(try await nucleo.pedirProposta(plano.nome, pedido: pedido.trimmingCharacters(in: .whitespacesAndNewlines))); fechar() } catch { erro = error.localizedDescription }
                }
            }
            .buttonStyle(BotaoMetis(papel: .primario)).disabled(ocupado || estudo.tutor == nil)
        }
    }
}

private struct ReiniciarPlano: View {
    let estado: EstadoApp
    let plano: PlanoDeEstudo
    let feito: (ReinicioDoPlano) -> Void
    @Environment(\.dismiss) private var fechar
    @Environment(\.tema) private var tema
    @State private var datas = true
    @State private var ocupado = false
    @State private var erro: String?

    var body: some View {
        let estudados = plano.estudados ?? 0, conversas = plano.conversas ?? 0
        FolhaDoEstudo(titulo: "Reiniciar \(plano.nome) do zero?", erro: erro) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sai do plano").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
                Text("O progresso dos conceitos\(estudados > 0 ? " (\(Texto.plural(estudados, "já estudado", "já estudados")))" : ""), as perguntas nas notas e os minutos do Pomodoro contados nele." + (conversas > 0 ? " \(conversas == 1 ? "A conversa de estudo aberta é encerrada" : "As \(conversas) conversas de estudo abertas são encerradas")." : ""))
                Text("Fica").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx")).padding(.top, 4)
                Text("O tema, o objetivo, o cronograma e as notas dos conceitos. O que havia vai para uma nota de histórico na pasta do plano.")
            }
            .font(.metis(13)).foregroundStyle(tema.cor("mut")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if plano.podeRecomecar() { Toggle("Recomeçar as datas: a semana 1 passa a ser esta", isOn: $datas).toggleStyle(.checkbox).font(.metis(12.5)).foregroundStyle(tema.cor("tx")) }
        } botoes: {
            Button(ocupado ? "Reiniciando…" : "Reiniciar") {
                guard let nucleo = estado.nucleo else { return }
                ocupado = true
                Task {
                    defer { ocupado = false }
                    do { feito(try await nucleo.reiniciarPlano(plano.nome, datas: datas && plano.podeRecomecar())); fechar() } catch { erro = error.localizedDescription }
                }
            }
            .buttonStyle(BotaoMetis(papel: .perigo)).disabled(ocupado)
        }
    }
}

private struct ExcluirPlano: View {
    let estado: EstadoApp
    let plano: PlanoDeEstudo
    let feito: () -> Void
    @Environment(\.dismiss) private var fechar
    @State private var ocupado = false
    @State private var erro: String?

    var body: some View {
        FolhaDoEstudo(titulo: "Excluir \(plano.nome)?", texto: "A pasta do plano no Brain, com \(Texto.plural(plano.conceitos ?? 0, "conceito", "conceitos")), vai para 04-ARQUIVO. Nada é apagado. Para só parar por um tempo, use Pausar.\(plano.em_foco ? " O foco passa para outro plano ativo." : "")", erro: erro) { EmptyView() } botoes: {
            Button(ocupado ? "Excluindo…" : "Excluir") {
                guard let nucleo = estado.nucleo else { return }
                ocupado = true
                Task {
                    defer { ocupado = false }
                    do { try await nucleo.excluirPlano(plano.nome); feito(); fechar() } catch { erro = error.localizedDescription }
                }
            }
            .buttonStyle(BotaoMetis(papel: .perigo)).disabled(ocupado)
        }
    }
}
