import MetisNucleo
import SwiftUI

/// A aba Brain: o projeto desta pasta, o que outros projetos já decidiram, os pedidos de aprovação, as sugestões
/// e as tarefas abertas.
struct BrainDaPasta: View {
    let estado: EstadoApp
    let raiz: String
    @Environment(\.tema) private var tema
    @State private var lugar: LugarNoBrain?
    @State private var erro: String?

    var body: some View {
        Group {
            if let erro { ColunaVazia(simbolo: "brain", texto: "Não deu para ler o Brain: \(erro)").frame(maxHeight: .infinity, alignment: .top) }
            else if let lugar {
                if let projeto = lugar.project { ScrollView { conteudo(lugar, projeto) } } else { semProjeto }
            } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: Chave(estado, .brain)) {
            guard let nucleo = estado.nucleo else { return }
            do { (lugar, erro) = (try await nucleo.lugarNoBrain(raiz), nil) } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
        .task(id: Chave(estado, .precedentes)) { await estado.inicio.lerPrecedentes(estado.nucleo) }
    }

    private var semProjeto: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Esta pasta não é de nenhum projeto do Brain.").font(.metis(13.5, .medium)).foregroundStyle(tema.cor("tx"))
            Text("Para ligar, ponha isto no topo da nota do projeto:").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
            let linha = "diretorio: \"\(Formato.caminhoCurto(raiz))\""
            HStack {
                Text(linha).font(.metisMono(12)).foregroundStyle(tema.cor("acct")).textSelection(.enabled)
                Spacer(minLength: 4)
                BotaoCopiar(texto: linha)
            }
            .campo(tema)
            Spacer()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func conteudo(_ l: LugarNoBrain, _ projeto: ProjetoDoQuadro) -> some View {
        let precedentes = l.precedents ?? [], abertas = l.abertas
        let sugestoes = estado.inicio.precedentes.filter { $0.target_project == projeto.name }
        return LazyVStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { estado.abrirNota(projeto.name) } label: { Text(projeto.name).font(.metisTitulo(18)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.leading) }.buttonStyle(.plain).help("Abrir a nota do projeto")
                Spacer(minLength: 4)
                if !projeto.stage.isEmpty { Text(projeto.stage).font(.metis(11.5)).foregroundStyle(tema.cor("mut")).padding(.horizontal, 8).padding(.vertical, 3).background(tema.realce, in: Capsule()) }
            }
            .padding(.horizontal, 14).padding(.top, 14)
            ForEach(estado.aprovacoes) { aprovacao($0) }
            CabecaDeSecao(titulo: "Tarefas abertas", conta: abertas.count) { BotaoDeTexto(texto: "ver no kanban") { estado.kanban.abrir(projeto: projeto.name) } }
            ForEach(abertas.prefix(10)) { tarefa($0, projeto.name) }
            if abertas.isEmpty { nada("Nenhuma tarefa aberta nas Próximas ações.") }
            if !sugestoes.isEmpty {
                CabecaDeSecao(titulo: "Sugestões de outros projetos", conta: sugestoes.count)
                ForEach(sugestoes) { s in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(s.title).font(.metis(13.5, .semibold)).foregroundStyle(tema.cor("tx")).fixedSize(horizontal: false, vertical: true)
                        CartaoDePrecedente(estado: estado, item: s)
                    }
                    .padding(12).background(tema.cor("side"), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
            CabecaDeSecao(titulo: "Precedentes de outros projetos")
            ForEach(precedentes.prefix(6)) { precedente($0) }
            if precedentes.isEmpty { nada("Nada de outro projeto bateu com o momento deste.") } else {
                GrafoLocal(centro: projeto.name, outros: precedentes.reduce(into: [String]()) { r, p in if !p.projeto.isEmpty, p.projeto != projeto.name, !r.contains(p.projeto) { r.append(p.projeto) } }.prefix(6).map { $0 })
                Text("Achados por significado e por palavra: confira antes de seguir. Os agentes recebem esta lista ao abrir.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(3).padding(.horizontal, 14).padding(.top, 6)
            }
        }
        .padding(.bottom, 24)
    }

    private func nada(_ texto: String) -> some View { Text(texto).font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 14).padding(.vertical, 4) }

    private func aprovacao(_ a: Aprovacao) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(a.who ?? "Um agente") pede aprovação").font(.metis(13, .semibold)).foregroundStyle(tema.cor("tx"))
            Text("\(a.account ?? "") · \(a.tool ?? "")").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
            if let resumo = a.summary, !resumo.isEmpty { Text(resumo).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).lineLimit(6).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Button("Aprovar") { estado.decidir(a, aprovar: true) }.buttonStyle(BotaoMetis(papel: .primario))
                Button("Recusar") { estado.decidir(a, aprovar: false) }.buttonStyle(BotaoMetis(papel: .normal))
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(tema.cor("wait").opacity(0.12), in: RoundedRectangle(cornerRadius: 11)).padding(.horizontal, 12).padding(.top, 12)
    }

    private func tarefa(_ t: LugarNoBrain.Aberta, _ projeto: String) -> some View {
        Button { estado.kanban.abrir(projeto: projeto); estado.kanban.aberta = "\(projeto)::\(t.id)" } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Circle().fill(tema.cor(t.state.cor)).frame(width: 7, height: 7).help(t.state.rotulo)
                Text(EmLinha.ler(t.titulo)).font(.metis(13)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 5).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Abrir o cartão no kanban")
    }

    private func precedente(_ p: AchadoDoBrain) -> some View {
        Button { estado.abrirNota(p.title) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: p.simbolo).font(.system(size: 13)).foregroundStyle(tema.cor("acct")).frame(width: 18).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.title).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(3).multilineTextAlignment(.leading)
                    Text("\(p.projeto) · \(p.familia)" + (p.status.isEmpty ? "" : " · \(p.status)")).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).lineLimit(1)
                    if !p.trecho.isEmpty { Text(p.trecho).font(.metis(12)).foregroundStyle(tema.cor("mut")).lineSpacing(2).lineLimit(3).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 7).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(p.via.map { "achado por \($0.joined(separator: " e "))" } ?? "")
    }
}

/// O projeto no meio e, em volta, os projetos de onde vêm os precedentes.
private struct GrafoLocal: View {
    let centro: String
    let outros: [String]
    @Environment(\.tema) private var tema

    var body: some View {
        GeometryReader { g in
            let meio = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let pontos = outros.enumerated().map { i, nome in
                let a = Double(i) / Double(max(1, outros.count)) * 2 * .pi - .pi / 2
                return (nome, CGPoint(x: meio.x + cos(a) * (g.size.width / 2 - 62), y: meio.y + sin(a) * (g.size.height / 2 - 24)))
            }
            Path { p in for (_, ponto) in pontos { p.move(to: meio); p.addLine(to: ponto) } }.stroke(tema.cor("line2"), lineWidth: 1)
            ForEach(pontos, id: \.0) { nome, ponto in no(nome, tema.matiz(nome), 8).position(x: ponto.x, y: ponto.y + 7) }
            no(centro, tema.cor("acc"), 12).position(x: meio.x, y: meio.y + 8)
        }
        .frame(height: 170).padding(.horizontal, 8)
        .accessibilityElement(children: .ignore).accessibilityLabel("Grafo local: \(centro) ligado a \(outros.joined(separator: ", "))")
    }

    private func no(_ nome: String, _ cor: Color, _ tamanho: CGFloat) -> some View {
        VStack(spacing: 3) {
            Circle().fill(cor).frame(width: tamanho, height: tamanho)
            Text(nome).font(.metis(11)).foregroundStyle(tema.cor("mut")).lineLimit(1).padding(.horizontal, 3).background(tema.cor("bg")).frame(maxWidth: 116)
        }
    }
}
