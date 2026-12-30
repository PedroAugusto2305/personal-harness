import MetisNucleo
import SwiftUI

/// O editor de um agente: o papel dele (os campos do arquivo) e o estúdio da sprite, cada um com a tela
/// inteira.
struct EditorDoAgente: View {
    let estado: EstadoApp
    @Bindable var editor: EditorEstado
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { editor.voltar() } label: { Label("Casa dos agentes", systemImage: "chevron.left").labelStyle(Junto()) }
                    .buttonStyle(BotaoMetis(papel: .fantasma)).keyboardShortcut("[", modifiers: .command).help("Voltar (⌘[)")
                Text(editor.rascunho.name.nadaSeVazio ?? "Novo agente").font(.metisTitulo(22)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                Segmentado(opcoes: [(EditorEstado.Aba.papel, "Papel"), (.sprite, Dots.ligados ? "Dot" : "Sprite")], escolhida: $editor.aba)
                Spacer(minLength: 0)
                if let r = editor.resultado { Text(r.erro ?? r.feito ?? "").font(.metis(12.5)).foregroundStyle(tema.cor(r.erro == nil ? "mut" : "err")).lineLimit(1).truncationMode(.tail).help(r.erro ?? "") }
                if editor.id == nil || editor.mudou, editor.rascunho.cli != "outra" {
                    Button("Testar sem salvar") { estado.casa.testar(editor.rascunho) }.buttonStyle(BotaoMetis(papel: .normal)).disabled(!editor.rascunho.testavel).help("Abre um terminal com este papel, sem salvar")
                } else if let a = editor.agente {
                    Button("Abrir a conversa") { estado.casa.chamar(a) }.buttonStyle(BotaoMetis(papel: .normal))
                }
                Button(editor.salvando ? "Salvando…" : editor.id == nil ? "Criar agente" : "Salvar") { editor.salvar() }
                    .buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut("s", modifiers: .command)
                    .disabled(editor.salvando || !editor.rascunho.pronto || (editor.id != nil && !editor.mudou)).help("⌘S")
            }
            .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 14)
            Rectangle().fill(tema.hair).frame(height: 1)
            switch editor.aba {
            case .papel: PapelDoAgente(estado: estado, editor: editor)
            case .sprite: EstudioView(estado: estado, editor: editor, estudio: editor.estudio).id(editor.estudio.visual)
            }
        }
    }
}

/// Um grupo de campos com o título à esquerda.
private struct Grupo<Conteudo: View>: View {
    let titulo: String
    var texto: String?
    var primeiro = false
    @ViewBuilder let conteudo: Conteudo
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 5) {
                Text(titulo).font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
                if let texto { Text(texto).font(.metis(12)).foregroundStyle(tema.cor("fnt")).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(width: 176, alignment: .leading)
            VStack(alignment: .leading, spacing: 14) { conteudo }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 22)
        .overlay(alignment: .top) { if !primeiro { Rectangle().fill(tema.hair).frame(height: 1) } }
    }
}

/// Um campo com o nome em cima e, se precisar, uma explicação embaixo.
struct Rotulado<Conteudo: View>: View {
    let rotulo: String
    var texto: String?
    @ViewBuilder let conteudo: Conteudo
    @Environment(\.tema) private var tema

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rotulo).font(.metis(12, .medium)).foregroundStyle(tema.cor("mut"))
            conteudo
            if let texto { Text(texto).font(.metis(11.5)).foregroundStyle(tema.cor("fnt")).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PapelDoAgente: View {
    let estado: EstadoApp
    @Bindable var editor: EditorEstado
    @Environment(\.tema) private var tema
    @State private var avancado = false

    static let cores = ["#82a0ff", "#007AFF", "#5AC8FA", "#8be9fd", "#bd93f9", "#AF52DE", "#FF2D55", "#FF3B30", "#d97757", "#a9aec9"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if editor.id == nil { descrever }
                quem
                onde
                papel
                if editor.rascunho.cli != "outra" { ferramentas }
                extras
                if let a = editor.agente {
                    HStack {
                        Text("~/.harness/agentes/\(a.id).md").font(.metisMono(11)).foregroundStyle(tema.cor("fnt")).textSelection(.enabled)
                        Spacer()
                        Button("Apagar…") { estado.casa.apagando = a }.buttonStyle(BotaoMetis(papel: .fantasma))
                    }
                    .padding(.vertical, 20).overlay(alignment: .top) { Rectangle().fill(tema.hair).frame(height: 1) }
                }
            }
            .padding(.horizontal, 36).padding(.bottom, 28).frame(maxWidth: 940).frame(maxWidth: .infinity)
        }
    }

    private var descrever: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Diga em uma frase o que ele faz e qual dor sua resolve").font(.metis(14, .semibold)).foregroundStyle(tema.cor("tx"))
            CampoLongo(dica: "Ex.: um agente que lê minhas capturas do dia toda noite e transforma em tarefas nos projetos certos", texto: $editor.descricao, altura: 48)
            HStack(spacing: 10) {
                Button(editor.rascunhando ? "Rascunhando…" : "Rascunhar com o Claude") { editor.rascunhar() }.buttonStyle(BotaoMetis(papel: .primario)).disabled(editor.rascunhando || editor.descricao.count < 8)
                if editor.rascunhando { ProgressView().controlSize(.small) }
                Text(editor.rascunhando ? "Leva de 20 a 60 segundos." : "O Claude preenche os campos abaixo e você revisa antes de criar.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
            }
        }
        .padding(18).background(tema.cor("acc").opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.vertical, 22)
    }

    private var quem: some View {
        Grupo(titulo: "Quem é", texto: "Um agente, uma tarefa: agente novo só com dor real.", primeiro: true) {
            HStack(alignment: .top, spacing: 14) {
                Rotulado(rotulo: "Nome") { LinhaDeTexto(dica: "Ex.: Revisor", texto: $editor.rascunho.name) }
                Rotulado(rotulo: "O que faz") { LinhaDeTexto(dica: "Ex.: Revisa o diff antes do PR", texto: $editor.rascunho.description) }
            }
            Rotulado(rotulo: "Qual dor resolve?") { LinhaDeTexto(dica: "O que te incomoda hoje e some com ele", texto: $editor.rascunho.pain) }
            Rotulado(rotulo: "Cor") {
                HStack(spacing: 9) {
                    ForEach(Self.cores, id: \.self) { cor in
                        let ligada = editor.rascunho.color.lowercased() == cor.lowercased()
                        Button { editor.rascunho.color = cor } label: {
                            Circle().fill(Tema.ns(cor).swiftUI).frame(width: 22, height: 22).overlay { if ligada { Circle().stroke(tema.cor("tx"), lineWidth: 2).padding(-3) } }
                        }
                        .buttonStyle(.plain).accessibilityLabel("Cor \(cor)").accessibilityAddTraits(ligada ? .isSelected : [])
                    }
                    EscolherCor(cor: $editor.rascunho.color)
                }
                .padding(.vertical, 3)
            }
        }
    }

    private var onde: some View {
        let cli = editor.rascunho.cli
        return Grupo(titulo: "Onde roda", texto: cli == "outra" ? "Roda num terminal comum, sem a central de conectores." : nil) {
            HStack(alignment: .top, spacing: 14) {
                Rotulado(rotulo: "CLI") {
                    Segmentado(opcoes: [("claude", "Claude Code"), ("codex", "Codex"), ("outra", "Outra")], escolhida: Binding(get: { cli }, set: { editor.rascunho.trocar(cli: $0) }))
                }
                Rotulado(rotulo: "Aberto pela Casa, vai para") {
                    Segmentado(opcoes: cli == "outra" ? [("trabalho", "Terminais")] : [("trabalho", "Terminais"), ("estudo", "Estudo")], escolhida: $editor.rascunho.tipo)
                }
            }
            if cli == "outra" {
                Rotulado(rotulo: "Comando", texto: "A CLI e os argumentos de sempre, como você digitaria no terminal.") { LinhaDeTexto(dica: "opencode, aider --model sonnet…", texto: $editor.rascunho.command, mono: true) }
            } else {
                HStack(alignment: .top, spacing: 14) {
                    Rotulado(rotulo: "Modelo") { CampoDeModelo(estado: estado, cli: cli, conta: editor.rascunho.account, dica: "o padrão da CLI", texto: $editor.rascunho.model) }
                    Rotulado(rotulo: "Conta") {
                        Picker("Conta", selection: $editor.rascunho.account) {
                            Text("a conta em uso").tag("")
                            ForEach(estado.contas[cli]?.accounts ?? []) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden().frame(maxWidth: .infinity, alignment: .leading).frame(height: 30)
                    }
                }
            }
            Rotulado(rotulo: "Pasta") {
                HStack(spacing: 8) {
                    LinhaDeTexto(dica: "vazia: abre na worktree escolhida", texto: $editor.rascunho.folder, mono: true)
                    Button("Escolher…") {
                        let painel = NSOpenPanel()
                        (painel.canChooseDirectories, painel.canChooseFiles) = (true, false)
                        if painel.runModal() == .OK, let url = painel.url { editor.rascunho.folder = Formato.caminhoCurto(url.path) }
                    }
                    .buttonStyle(BotaoMetis(papel: .normal))
                }
            }
        }
    }

    @ViewBuilder
    private var papel: some View {
        if editor.rascunho.cli != "outra" {
            Grupo(titulo: "Papel", texto: "Vai junto como instrução de sistema (\(editor.rascunho.cli == "claude" ? "--append-system-prompt" : "developer_instructions")).") {
                CampoLongo(dica: "Quem ele é, como trabalha, o que nunca faz e como entrega.", texto: $editor.rascunho.prompt, altura: 320, mono: true)
            }
        }
    }

    private var ferramentas: some View {
        let r = editor.rascunho
        return Grupo(titulo: "Conectores", texto: "O que ele pode usar pela central. O Brain e o kanban valem sempre.") {
            FlowDeAnexos {
                PilulaDeEscolha(rotulo: "Todas as contas", ligada: r.connectors.isEmpty) { editor.rascunho.connectors = "" } marca: { EmptyView() }
                PilulaDeEscolha(rotulo: "Nenhuma", ligada: r.connectors == "nenhum") { editor.rascunho.connectors = "nenhum" } marca: { EmptyView() }
                ForEach(estado.conectores) { c in
                    PilulaDeEscolha(rotulo: c.name, ligada: r.contasEscolhidas.contains(c.id)) { editor.rascunho.alternar(conta: c.id) } marca: { IconeDoTipo(tipo: c.kind) }
                }
            }
            if estado.conectores.isEmpty { Text("Nenhuma conta ligada ainda, na tela Conectores.").font(.metis(12)).foregroundStyle(tema.cor("fnt")) }
        }
    }

    private var extras: some View {
        Grupo(titulo: "Avançado", texto: avancado ? "Só deste agente. As variáveis da MÊTIS, a pasta da conta e o PATH não mudam." : nil) {
            if avancado || !editor.rascunho.args.isEmpty || !editor.rascunho.env.isEmpty {
                Rotulado(rotulo: "Argumentos extras") { LinhaDeTexto(dica: "--verbose --max-turns 30", texto: $editor.rascunho.args, mono: true) }
                Rotulado(rotulo: "Variáveis de ambiente", texto: "Uma por linha, CHAVE=valor.") { CampoLongo(dica: "CHAVE=valor", texto: $editor.rascunho.env, altura: 64, mono: true) }
            } else {
                BotaoDeTexto(texto: "Argumentos e variáveis de ambiente…") { avancado = true }
            }
        }
    }
}

/// O seletor de cor do sistema, ligado a um `#rrggbb`.
struct EscolherCor: View {
    @Binding var cor: String

    var body: some View {
        ColorPicker("Outra cor", selection: Binding(get: { Tema.rgb(cor) == nil ? .accentColor : Tema.ns(cor).swiftUI }, set: { nova in
            guard let c = NSColor(nova).usingColorSpace(.sRGB) else { return }
            cor = String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }), supportsOpacity: false)
        .labelsHidden().help("Outra cor")
    }
}
