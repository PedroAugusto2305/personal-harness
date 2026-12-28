import MetisNucleo
import SwiftUI

/// Uma nota do vault para ler: as propriedades, o texto com os callouts do Obsidian, os `[[links]]` que abrem
/// aqui e as perguntas do agente de estudo, que se respondem na própria nota.
struct NotaView: View {
    let estado: EstadoApp
    let nota: NotaDoBrain
    /// O que muda a cada leitura: a chave do que já foi montado.
    var vez = 0
    let abrir: (String) -> Void
    /// Nil: as perguntas só mostram a resposta.
    var responder: ((PerguntaDaNota, Int, Int, String) async -> Void)?
    var ajudaParaResponder = ""
    @Environment(\.tema) private var tema

    /// Campos internos: a tela mostra o domínio e a próxima revisão, não a conta por trás.
    private static let escondidas: Set = ["aliases", "cssclasses", "intervalo_dias", "sequencia", "confianca_media", "calibracao", "criado", "atualizado", "acertos", "erros"]

    /// As propriedades do vault são escritas sem acento.
    private static let nomes = ["dominio": "domínio", "proxima_revisao": "próxima revisão", "area": "área", "codigo": "código", "diretorio": "diretório", "revisar_em": "revisar em", "inicio": "início", "horas_semana": "horas por semana", "nivel": "nível", "plano_estudo": "plano de estudo", "estagio": "estágio"]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(nota.title).font(.metisTitulo(28)).foregroundStyle(tema.cor("tx")).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            propriedades
            ForEach(Array(Nota.pedacos(nota.body).enumerated()), id: \.offset) { i, pedaco in
                let chave = "\(nota.path)|\(vez)|\(i)"
                switch pedaco {
                case .markdown(let texto): MarkdownView(texto: Nota.preparar(texto), chave: chave, tamanho: 14.5)
                case .callout(let tipo, let titulo, let corpo): CalloutView(tipo: tipo, titulo: titulo, corpo: corpo, chave: chave)
                case .pergunta(let p): PerguntaView(pergunta: p, responder: responder.map { r in { await r(p, $0, $1, $2) } }, ajuda: ajudaParaResponder).id("\(chave)|\(p.respondida ?? -1)")
                }
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .environment(\.acoesDaConversa, acoes)
    }

    private var acoes: AcoesDaConversa {
        let a = AcoesDaConversa(), estado = self.estado, abrir = self.abrir
        a.abrirLink = { url, fora in if let titulo = Texto.nota(url) { abrir(titulo) } else { estado.abrirLink(url, fora: fora) } }
        a.abrirArquivo = { estado.terminais.abrirArquivo($0) }
        return a
    }

    @ViewBuilder
    private var propriedades: some View {
        let linhas = nota.meta.filter { !$0.value.isEmpty && !Self.escondidas.contains($0.key) }.sorted { $0.key < $1.key }
        if !linhas.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(linhas, id: \.key) { chave, valor in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(Self.nomes[chave] ?? chave.replacingOccurrences(of: "_", with: " ")).font(.metis(12.5)).foregroundStyle(tema.cor("fnt")).frame(width: 120, alignment: .leading)
                        self.valor(chave, valor)
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private func valor(_ chave: String, _ valor: String) -> some View {
        if chave == "tags" {
            FlowDeAnexos(espaco: 5) { ForEach(Nota.etiquetas(valor), id: \.self) { Etiqueta(texto: "#\($0)", cor: tema.cor("acct")) } }
        } else if chave == "dominio", let n = Int(valor), Conceito.dominios.indices.contains(n) {
            Text(Conceito.dominios[n] + (nota.meta["acertos"].flatMap(Int.init).map { ", com \(Texto.plural($0, "certa", "certas")) e \(Texto.plural(nota.meta["erros"].flatMap(Int.init) ?? 0, "errada", "erradas"))" } ?? "")).font(.metis(13)).foregroundStyle(tema.cor("tx"))
        } else if let titulo = Nota.alvo(valor) {
            BotaoDeTexto(texto: titulo) { abrir(titulo) }
        } else {
            Text(DiaIso.data(valor) == nil ? valor.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) : DiaIso.inteiro(valor)).font(.metis(13)).foregroundStyle(tema.cor("tx")).textSelection(.enabled)
        }
    }
}

/// Uma caixa do Obsidian (`> [!tip]`): a cor e o símbolo dizem o tipo.
private struct CalloutView: View {
    let tipo: String
    let titulo: String
    let corpo: String
    let chave: String
    @Environment(\.tema) private var tema

    private static let jeitos: [String: (simbolo: String, cor: String, rotulo: String)] = [
        "abstract": ("text.alignleft", "acct", "Resumo"), "summary": ("text.alignleft", "acct", "Resumo"), "tldr": ("text.alignleft", "acct", "Resumo"),
        "tip": ("lightbulb", "ok", "Dica"), "hint": ("lightbulb", "ok", "Dica"), "success": ("checkmark.circle", "ok", "Certo"), "check": ("checkmark.circle", "ok", "Certo"), "done": ("checkmark.circle", "ok", "Feito"),
        "warning": ("exclamationmark.triangle", "warn", "Atenção"), "caution": ("exclamationmark.triangle", "warn", "Cuidado"), "attention": ("exclamationmark.triangle", "warn", "Atenção"), "todo": ("circle.dashed", "warn", "A fazer"),
        "danger": ("flame", "err", "Perigo"), "error": ("xmark.octagon", "err", "Erro"), "bug": ("ladybug", "err", "Defeito"), "failure": ("xmark.octagon", "err", "Falhou"),
        "question": ("questionmark.circle", "wait", "Pergunta"), "faq": ("questionmark.circle", "wait", "Pergunta"), "example": ("list.bullet.rectangle", "wait", "Exemplo"), "quote": ("quote.opening", "mut", "Citação"), "cite": ("quote.opening", "mut", "Citação"),
    ]

    var body: some View {
        let j = Self.jeitos[tipo] ?? ("info.circle", "run", tipo.prefix(1).uppercased() + tipo.dropFirst())
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: j.simbolo).font(.system(size: 12, weight: .semibold))
                Text(Texto.emLinha(titulo.nadaSeVazio ?? j.rotulo)).font(.metis(14, .semibold))
            }
            .foregroundStyle(tema.cor(j.cor))
            if !corpo.isEmpty { MarkdownView(texto: Nota.preparar(corpo), chave: chave) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor(j.cor).opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A pergunta do agente de estudo: a alternativa, a confiança em cinco degraus e o raciocínio.
private struct PerguntaView: View {
    let pergunta: PerguntaDaNota
    let responder: ((Int, Int, String) async -> Void)?
    let ajuda: String
    @Environment(\.tema) private var tema
    @State private var escolha: Int?
    @State private var confianca = 50
    @State private var razao = ""
    @State private var mandando = false

    var body: some View {
        let feita = pergunta.respondida
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "target").font(.system(size: 13, weight: .semibold))
                Text(pergunta.titulo).font(.metis(13, .semibold))
            }
            .foregroundStyle(tema.cor("wait"))
            Text(Texto.emLinha(pergunta.pergunta)).font(.metis(15.5, .medium)).foregroundStyle(tema.cor("tx")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(pergunta.opcoes.enumerated()), id: \.offset) { i, o in
                    let ligada = (feita ?? escolha) == i
                    Button { escolha = i } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: ligada ? "largecircle.fill.circle" : "circle").font(.system(size: 13)).foregroundStyle(tema.cor(ligada ? "acc" : "fnt"))
                            Text(Texto.emLinha(o.texto)).font(.metis(14)).foregroundStyle(tema.cor(feita == nil || ligada ? "tx" : "mut")).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9).background(ligada ? tema.cor("acc").opacity(0.14) : tema.realce.opacity(0.6), in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(feita != nil).accessibilityAddTraits(ligada ? .isSelected : [])
                }
            }
            if feita != nil {
                Text("Respondida" + (pergunta.resposta.nadaSeVazio.map { ": \($0)" } ?? "")).font(.metis(12.5)).foregroundStyle(tema.cor("mut")).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 10) {
                    Text("Confiança").font(.metis(12.5)).foregroundStyle(tema.cor("mut"))
                    Segmentado(opcoes: Estudo.confiancas.map { ($0, "\($0)%") }, escolhida: $confianca)
                }
                CampoLongo(dica: "Seu raciocínio: por que essa resposta?", texto: $razao, altura: 40)
                HStack(spacing: 10) {
                    Text(responder == nil ? ajuda : "Vai para o agente de estudo e fica nesta nota.").font(.metis(12)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(mandando ? "Mandando…" : "Responder") {
                        guard let escolha, let responder else { return }
                        mandando = true
                        Task { await responder(escolha, confianca, razao); mandando = false }
                    }
                    .buttonStyle(BotaoMetis(papel: .primario)).disabled(escolha == nil || mandando || responder == nil)
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(tema.cor("wait").opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A árvore de pastas e notas do vault, com filtro. O que está aberto fica lembrado por `chave`.
struct ArvoreDoVault: View {
    let estado: EstadoApp
    /// Onde lembrar das pastas abertas.
    let chave: String
    /// As pastas abertas na primeira vez.
    var comeca: [String] = []
    let atual: String?
    /// No Brain a busca de cima já procura por nome.
    var comFiltro = true
    let abrir: (NoDoVault) -> Void
    @Environment(\.tema) private var tema
    @State private var nos: [NoDoVault]?
    @State private var abertas: Set<String> = []
    @State private var filtro = ""
    @State private var erro: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if comFiltro { HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(tema.cor("fnt"))
                TextField("Filtrar notas", text: $filtro).textFieldStyle(.plain).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).onExitCommand { filtro = "" }
            }
            .padding(.horizontal, 9).frame(height: 28).background(tema.realce, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 12) }
            if let erro { Text(erro).font(.metis(12)).foregroundStyle(tema.cor("err")).padding(.horizontal, 14) }
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(aVista(NoDoVault.filtrar(nos ?? [], filtro), 0), id: \.no.id) { linha($0.no, $0.nivel).id($0.no.id) }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 16)
                }
                .onChange(of: atual) { _, novo in mostrar(novo); if let novo { DispatchQueue.main.async { rolagem.scrollTo(novo) } } }
            }
        }
        .task(id: estado.mudancas[.brain]) {
            do { nos = try await estado.nucleo?.arvoreDoVault() ?? nos; erro = nil } catch { if !Task.isCancelled { erro = error.localizedDescription } }
        }
        .onAppear {
            abertas = Set(Preferencias.casa.stringArray(forKey: chave) ?? comeca)
            mostrar(atual)
        }
        .onChange(of: abertas) { Preferencias.casa.set(Array(abertas), forKey: chave) }
    }

    /// Abre as pastas até a nota.
    private func mostrar(_ caminho: String?) {
        guard let caminho else { return }
        var pasta = ""
        for parte in caminho.split(separator: "/").dropLast() { pasta += (pasta.isEmpty ? "" : "/") + parte; abertas.insert(pasta) }
    }

    private func aVista(_ lista: [NoDoVault], _ nivel: Int) -> [(no: NoDoVault, nivel: Int)] {
        let filtrando = !filtro.trimmingCharacters(in: .whitespaces).isEmpty
        return lista.flatMap { no in [(no, nivel)] + (no.pasta && (filtrando || abertas.contains(no.caminho)) ? aVista(no.filhos ?? [], nivel + 1) : []) }
    }

    private func linha(_ no: NoDoVault, _ nivel: Int) -> some View {
        let aberta = abertas.contains(no.caminho) || !filtro.isEmpty, aqui = no.caminho == atual
        return ComMouse { sobre in
            Button { if no.pasta { if abertas.contains(no.caminho) { abertas.remove(no.caminho) } else { abertas.insert(no.caminho) } } else { abrir(no) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(tema.cor("fnt")).rotationEffect(.degrees(aberta ? 90 : 0)).opacity(no.pasta ? 1 : 0).frame(width: 10)
                    Text(no.nome).font(.metis(12.5, aqui ? .medium : .regular)).foregroundStyle(tema.cor(aqui || !no.pasta ? "tx" : "mut")).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 6 + CGFloat(nivel) * 12).padding(.trailing, 6).frame(height: 25)
                .background(aqui ? tema.cor("acc").opacity(0.18) : sobre ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(no.nome).accessibilityAddTraits(aqui ? .isSelected : [])
            .contextMenu { if !no.pasta { Button("Abrir no Obsidian") { estado.pedir { try await $0.abrirNoObsidian(no.caminho) } } } }
        }
    }
}
