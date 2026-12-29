import MetisNucleo
import SwiftUI

/// Aparência: o tema (mora no núcleo), as letras e a densidade (deste Mac) e o tema do terminal.
struct AparenciaAjustes: View {
    @Bindable var estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var frase = ""
    @State private var gerando = false
    @State private var fontes: [FonteDeTema]?
    @State private var fonte = ""
    @State private var trazendo = false
    @State private var notas: [String] = []
    @State private var erro: String?
    /// A letra da interface enquanto o controle é arrastado: mudar a escala no meio tiraria o controle de baixo do ponteiro.
    @State private var escala: Double?

    var body: some View {
        Pagina {
            Cabecalho(titulo: "Aparência", texto: "O tema vale da barra lateral aos terminais, e fica guardado no núcleo. As letras e a densidade são deste Mac.")
            Bloco(titulo: "Tema") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 172, maximum: 240), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(Tema.daCasa, id: \.id) { t in cartao(t, nome: t.id, de: nil) }
                    ForEach(estado.temas, id: \.id) { t in cartao(amostra(t), nome: "tema:\(t.id)", de: t) }
                }
                criar.padding(.top, 16)
                if let erro { CaixaDeErro(texto: erro) }
                if !notas.isEmpty { Text("Ajustes de contraste: \(notas.joined(separator: "; ")).").font(.metis(12)).foregroundStyle(tema.cor("mut")).padding(.top, 8) }
                importar.padding(.top, 10)
            }
            Bloco(titulo: "Agentes") {
                Cartao {
                    Linha(titulo: "Visual dos agentes", detalhe: "Dots, desenhados pelo app, ou a arte pintada pelo GPT com o Templo. As artes ficam guardadas nos dois casos.", ultima: true) {
                        Segmentado(opcoes: [(true, "Dots"), (false, "Arte pintada")], escolhida: Bindable(VisualDosAgentes.casa).dots)
                    }
                }
            }
            Bloco(titulo: "Letras e tamanho") { letras }
            TemaDoTerminalAjustes(estado: estado)
        }
    }

    // MARK: - Tema

    private func amostra(_ t: TemaDoNucleo) -> Tema { (try? JSONEncoder().encode(t)).flatMap { try? Tema.doNucleo($0) } ?? .dracula }

    private func cartao(_ t: Tema, nome: String, de: TemaDoNucleo?) -> some View {
        let ligado = estado.temaNome == nome
        return Button { notas = []; estado.trocarTema(nome) } label: {
            VStack(alignment: .leading, spacing: 9) {
                Miniatura(tema: t)
                HStack(spacing: 6) {
                    Text(t.nome).font(.metis(13, .medium)).foregroundStyle(tema.cor("tx")).lineLimit(1)
                    Spacer(minLength: 0)
                    if ligado { Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(tema.cor("acc")) }
                }
                .frame(height: 18)
                if let de { Text(["prompt": "por prompt", "vscode": "do VS Code", "obsidian": "do Obsidian"][de.origem ?? ""] ?? "").font(.metis(11.5)).foregroundStyle(tema.cor("fnt")) }
            }
            .padding(9).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay { if ligado { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(tema.cor("acc"), lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(de?.fonte ?? t.nome).accessibilityAddTraits(ligado ? .isSelected : [])
        .overlay(alignment: .bottomTrailing) {
            if let de { BotaoConfirmado(rotulo: "Apagar", confirmar: "Apagar mesmo") { apagar(de) }.controlSize(.small).padding(6) }
        }
    }

    private func apagar(_ t: TemaDoNucleo) {
        if estado.temaNome == "tema:\(t.id)" { estado.trocarTema("dracula") }
        estado.pedir { try await $0.apagarTema(t.id) }
    }

    private var criar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LinhaDeTexto(dica: "Criar com uma frase: “noite em Atenas, mármore escuro com dourado e azul do Egeu”", texto: $frase, aoEnviar: gerar).disabled(gerando)
                Button(gerando ? "Gerando…" : "Gerar", action: gerar).buttonStyle(BotaoMetis(papel: .primario)).disabled(gerando || frase.trimmingCharacters(in: .whitespaces).count < 3)
            }
            Text(gerando ? "O Claude está escolhendo as cores. Leva perto de um minuto." : "O Claude gera o tema e a MÊTIS confere o contraste do texto, corrigindo o que precisar.").font(.metis(12)).foregroundStyle(tema.cor("fnt"))
        }
        .acende("Criar tema com prompt")
    }

    @ViewBuilder
    private var importar: some View {
        Group {
            if let fontes {
                if fontes.isEmpty { Text("Nenhum tema do VS Code, do Cursor ou do Obsidian neste Mac.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")) } else {
                    HStack(spacing: 8) {
                        Picker("Tema para importar", selection: $fonte) {
                            ForEach(["vscode", "obsidian"], id: \.self) { origem in
                                let daqui = fontes.filter { $0.origem == origem }
                                if !daqui.isEmpty { Section(origem == "vscode" ? "VS Code" : "Obsidian") { ForEach(daqui) { Text("\($0.nome) · \($0.base)\($0.em_uso == true ? " (em uso)" : "")").tag($0.id) } } }
                            }
                        }
                        .labelsHidden().fixedSize()
                        Button(trazendo ? "Importando…" : "Importar", action: trazer).buttonStyle(BotaoMetis(papel: .normal)).disabled(fonte.isEmpty || trazendo)
                    }
                }
            } else {
                BotaoDeTexto(texto: "Importar do VS Code ou do Obsidian") {
                    estado.pedir { nucleo in
                        let achadas = try await nucleo.fontesDeTema()
                        fonte = (achadas.first { $0.em_uso == true } ?? achadas.first)?.id ?? ""
                        fontes = achadas
                    }
                }
            }
        }
        .acende("Importar do VS Code ou do Obsidian")
    }

    private func gerar() {
        let pedido = frase.trimmingCharacters(in: .whitespaces)
        guard pedido.count >= 3, !gerando else { return }
        gerando = true
        fazer { try await $0.criarTema(String(pedido.prefix(400))) } fim: { deu in
            gerando = false
            if deu { frase = "" }
        }
    }

    private func trazer() {
        trazendo = true
        fazer { try await $0.importarTema(fonte) } fim: { _ in trazendo = false }
    }

    /// O tema novo entra na lista e já fica em uso.
    private func fazer(_ acao: @escaping @MainActor (Nucleo) async throws -> TemaDoNucleo, fim: @escaping @MainActor (Bool) -> Void) {
        guard let nucleo = estado.nucleo else { return fim(false) }
        erro = nil
        notas = []
        Task {
            do {
                let feito = try await acao(nucleo)
                estado.temas = estado.temas.filter { $0.id != feito.id } + [feito]
                estado.trocarTema("tema:\(feito.id)")
                notas = feito.ajustes ?? []
                fim(true)
            } catch {
                self.erro = error.localizedDescription
                fim(false)
            }
        }
    }

    // MARK: - Letras

    private var letras: some View {
        let t = estado.terminais!, mostrada = escala ?? estado.escala
        return Cartao {
            Linha(titulo: "Fonte da interface", detalhe: "Menus, cartões e conversa. Só aparecem as instaladas neste Mac.") {
                Escolha(nome: "Fonte da interface", opcoes: Fontes.instaladas(Fontes.daInterface), escolhida: $estado.aparencia.interface)
            }
            Linha(titulo: "Fonte do terminal e do código", detalhe: "Monoespaçada: terminais, editores e comparações.") {
                Escolha(nome: "Fonte do terminal e do código", opcoes: Fontes.instaladas(Fontes.doTerminal), escolhida: $estado.aparencia.mono)
            }
            Linha(titulo: "Letra do terminal", detalhe: "De 9 a 24. \(dicaDaLetra("com um terminal em foco"))") {
                HStack(spacing: 12) {
                    Slider(value: Binding(get: { Double(t.aparencia.tamanho) }, set: { t.mudarLetra(CGFloat($0.rounded())) }), in: 9...24, step: 1).frame(width: 180).tint(tema.cor("acc")).accessibilityLabel("Letra do terminal")
                    Text("\(Int(t.aparencia.tamanho))").font(.metisMono(12.5)).foregroundStyle(tema.cor("mut")).frame(width: 42, alignment: .trailing)
                }
            }
            Linha(titulo: "Letra da interface", detalhe: "De 90% a 130%. \(dicaDaLetra("fora dos terminais"))") {
                HStack(spacing: 12) {
                    Slider(value: Binding(get: { mostrada }, set: { escala = $0 }), in: 0.9...1.3, step: 0.05) { mexendo in
                        guard !mexendo, let nova = escala else { return }
                        estado.escala = nova
                        escala = nil
                    }
                    .frame(width: 180).tint(tema.cor("acc")).accessibilityLabel("Letra da interface")
                    Text("\(Int((mostrada * 100).rounded()))%").font(.metisMono(12.5)).foregroundStyle(tema.cor("mut")).frame(width: 42, alignment: .trailing)
                }
            }
            Linha(titulo: "Densidade", detalhe: "Quanto espaço entre as linhas das listas, das abas e da barra lateral.", ultima: true) {
                Segmentado(opcoes: Aparencia.Densidade.allCases.map { ($0, $0.rotulo) }, escolhida: $estado.aparencia.densidade)
            }
        }
    }

    private func dicaDaLetra(_ onde: String) -> String {
        let mais = AtalhosEstado.casa.rotulo("zoom.mais"), menos = AtalhosEstado.casa.rotulo("zoom.menos")
        return mais.isEmpty || menos.isEmpty ? "" : "\(mais) e \(menos) também mudam, \(onde)."
    }
}

/// Um tema em miniatura: a barra lateral, um título, um cartão e o botão no acento.
private struct Miniatura: View {
    let tema: Tema

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                risco("tx", 26)
                risco("fnt", 34)
                risco("fnt", 22)
                Spacer(minLength: 0)
            }
            .padding(9).frame(width: 54, alignment: .topLeading).frame(maxHeight: .infinity).background(tema.cor("bar"))
            VStack(alignment: .leading, spacing: 8) {
                risco("tx", 48)
                RoundedRectangle(cornerRadius: 5).fill(tema.cor("elev")).frame(height: 24)
                HStack(spacing: 5) {
                    Capsule().fill(tema.cor("acc")).frame(width: 30, height: 11)
                    ForEach(["ok", "wait", "err"], id: \.self) { Circle().fill(tema.cor($0)).frame(width: 7, height: 7) }
                }
            }
            .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(tema.cor("side"))
        }
        .frame(height: 88).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
    }

    private func risco(_ cor: String, _ largura: CGFloat) -> some View { Capsule().fill(tema.cor(cor)).frame(width: largura, height: 4) }
}

/// O tema do terminal, por cima das cores do tema da MÊTIS: do Ghostty, do Kitty ou do Warp, achado neste Mac ou colado.
/// Mora no núcleo (`tema_terminal`): vale para os dois apps.
private struct TemaDoTerminalAjustes: View {
    let estado: EstadoApp
    @Environment(\.tema) private var tema
    @State private var painel: Painel?
    @State private var achados: [TemaAchado]?
    @State private var busca = ""
    @State private var nome = ""
    @State private var colado = ""
    @State private var ocupado = false
    @State private var erro: String?

    private enum Painel { case importar, colar }

    var body: some View {
        let emUso = estado.ajustes?.tema_terminal
        Bloco(titulo: "Tema do terminal", texto: emUso.map { "Em uso: \($0.nome)." } ?? "As cores do tema da MÊTIS: mudam com o tema acima.") {
            HStack(alignment: .top, spacing: 18) {
                Amostra(tema: tema, terminal: emUso).frame(width: 380)
                VStack(alignment: .leading, spacing: 8) {
                    Button("Voltar às cores da MÊTIS") { usar { _ in nil } }.buttonStyle(BotaoMetis(papel: .normal)).disabled(emUso == nil || ocupado)
                    Button("Do Ghostty, do Kitty ou do Warp") { trocar(.importar) }.buttonStyle(BotaoMetis(papel: painel == .importar ? .primario : .normal))
                    Button("Colar um tema") { trocar(.colar) }.buttonStyle(BotaoMetis(papel: painel == .colar ? .primario : .normal))
                    if ocupado { ProgressView().controlSize(.small) }
                }
            }
            if let erro { CaixaDeErro(texto: erro) }
            if painel == .importar { importar.padding(.top, 14) }
            if painel == .colar { colar.padding(.top, 14) }
        }
    }

    private func trocar(_ p: Painel) {
        erro = nil
        painel = painel == p ? nil : p
        if painel == .importar, achados == nil {
            Task { do { achados = try await estado.nucleo?.temasDeTerminal() } catch { erro = error.localizedDescription } }
        }
    }

    private var importar: some View {
        let texto = Kanban.dobrar(busca), lista = (achados ?? []).filter { texto.isEmpty || Kanban.dobrar("\($0.nome) \($0.de)").contains(texto) }
        return Cartao {
            LinhaDeTexto(dica: achados.map { "Buscar entre \(Texto.plural($0.count, "tema", "temas"))" } ?? "Lendo os temas deste Mac…", texto: $busca).padding(.vertical, 10)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(lista) { t in
                        let ligado = estado.ajustes?.tema_terminal?.nome == t.nome
                        Button { usar { try await $0.temaDeTerminal(t) } } label: {
                            HStack {
                                Text(t.nome).font(.metis(12.5)).foregroundStyle(tema.cor("tx"))
                                Spacer()
                                Text(t.de).font(.metis(11.5)).foregroundStyle(tema.cor("fnt"))
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(tema.cor("acc")).opacity(ligado ? 1 : 0)
                            }
                            .padding(.horizontal, 10).frame(height: 30).background(ligado ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(ocupado)
                    }
                    if achados != nil, lista.isEmpty { Text("Nenhum tema com “\(busca)”.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(10) }
                }
            }
            .frame(height: 240).padding(.bottom, 8)
        }
    }

    private var colar: some View {
        Cartao {
            VStack(alignment: .leading, spacing: 10) {
                Text("Do Ghostty (palette = 0=#1d1f21), do Kitty (color0 #1d1f21) ou do Warp (YAML com terminal_colors): o formato é reconhecido sozinho.").font(.metis(12)).foregroundStyle(tema.cor("mut"))
                LinhaDeTexto(dica: "Nome (opcional)", texto: $nome).frame(maxWidth: 320)
                CampoLongo(dica: "background = #282c34\nforeground = #ffffff\npalette = 0=#1d1f21\npalette = 1=#cc6666\n…", texto: $colado, altura: 150, mono: true)
                Button(ocupado ? "Lendo…" : "Importar e usar") { usar { try await $0.lerTemaDeTerminal(colado, nome: nome) } }.buttonStyle(BotaoMetis(papel: .primario)).disabled(colado.vazio || ocupado)
            }
            .padding(.vertical, 12)
        }
    }

    private func usar(_ ler: @escaping @MainActor (Nucleo) async throws -> TemaDoTerminal?) {
        guard let nucleo = estado.nucleo else { return }
        ocupado = true
        erro = nil
        Task {
            defer { ocupado = false }
            do {
                try await nucleo.gravarTemaDoTerminal(try await ler(nucleo))
                await estado.lerAjustes()
                if painel == .colar { (painel, nome, colado) = (nil, "", "") }
            } catch { erro = error.localizedDescription }
        }
    }
}

/// Umas linhas de terminal nas cores do tema, com as 16 cores embaixo.
private struct Amostra: View {
    let tema: Tema
    let terminal: TemaDoTerminal?

    var body: some View {
        let ansi = terminal?.ansi(base: tema.ansi) ?? tema.ansi
        let frente = cor(terminal?.cores["foreground"] ?? tema["tx"])
        VStack(alignment: .leading, spacing: 7) {
            Text("\(pedaco("~/metis", ansi[4])) \(pedaco("main", ansi[5])) \(pedaco("❯", ansi[2])) git status").foregroundStyle(frente)
            Text("\(pedaco("  modificado:", ansi[3])) core/app.py").foregroundStyle(frente)
            Text("\(pedaco("  apagado:", ansi[1])) notas.txt").foregroundStyle(frente)
            Text("\(pedaco("✓ 42 testes passaram", ansi[10])) \(pedaco("em 3,1 s", ansi[8]))").foregroundStyle(frente)
            VStack(spacing: 4) {
                ForEach([0, 8], id: \.self) { inicio in
                    HStack(spacing: 4) { ForEach(inicio..<inicio + 8, id: \.self) { RoundedRectangle(cornerRadius: 3).fill(cor(ansi[$0])).frame(height: 14) } }
                }
            }
            .padding(.top, 6)
        }
        .font(.metisMono(12)).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(cor(terminal?.cores["background"] ?? tema["term"]), in: RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityLabel("Amostra do terminal")
    }

    private func cor(_ hex: String) -> Color { Tema.ns(hex).swiftUI }
    private func pedaco(_ texto: String, _ hex: String) -> Text { Text(texto).foregroundStyle(cor(hex)) }
}
