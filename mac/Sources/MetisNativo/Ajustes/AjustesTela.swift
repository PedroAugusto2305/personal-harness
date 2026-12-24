import MetisNucleo
import SwiftUI

/// Os Ajustes: a busca e as seções, em três grupos, numa coluna; a escolhida à direita (etapa 7d, `Settings.tsx`).
struct AjustesTela: View {
    @Bindable var estado: EstadoApp
    let secao: SecaoAjustes
    @Environment(\.tema) private var tema
    @State private var busca = ""
    @State private var marcado = 0
    @FocusState private var focado: Bool

    var body: some View {
        HStack(spacing: 0) {
            coluna.frame(width: 232).overlay(alignment: .trailing) { Rectangle().fill(tema.hair).frame(width: 1) }
            pagina.environment(\.ajusteAceso, estado.ajusteAceso).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear { if let texto = estado.pedido.buscar { busca = texto } }
    }

    @ViewBuilder
    private var pagina: some View {
        switch secao {
        case .contas: ContasAjustes(estado: estado)
        case .agentes: AgentesAjustes(estado: estado)
        case .git: GitAjustes(estado: estado)
        case .skills: SkillsAjustes(estado: estado)
        case .comandos: ComandosAjustes(estado: estado)
        case .aparencia: AparenciaAjustes(estado: estado)
        case .atalhos: AtalhosAjustes(estado: estado)
        case .voz: VozAjustes(estado: estado)
        case .navegador: NavegadorAjustes(estado: estado)
        case .perfis: PerfisAjustes(estado: estado)
        case .nucleo: NucleoAjustes(estado: estado)
        case .recursos: if let nucleo = estado.nucleo { SistemaView(nucleo: nucleo) { estado.tela = .terminal($0) } }
        case .app: AppAjustes(estado: estado)
        case .sobre: SobreAjustes(estado: estado)
        }
    }

    // MARK: - A coluna

    private var coluna: some View {
        let achados = BuscaNosAjustes.achar(busca, extras: BuscaNosAjustes.extras(comandos: estado.comandos))
        return VStack(alignment: .leading, spacing: 0) {
            Text("Ajustes").font(.metisTitulo(18)).foregroundStyle(tema.cor("tx")).padding(.horizontal, 10).padding(.bottom, 12)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(tema.cor("fnt"))
                TextField("Buscar um ajuste", text: $busca).textFieldStyle(.plain).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).focused($focado)
                    .onSubmit { abrir(achados, marcado) }
                if !busca.isEmpty { BotaoDeSimbolo(simbolo: "xmark.circle.fill", ajuda: "Limpar a busca", tamanho: 18) { busca = "" } }
            }
            .padding(.horizontal, 10).frame(height: 32).background(tema.cor("bg"), in: RoundedRectangle(cornerRadius: 9)).padding(.bottom, 10)
            .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in marcado = min(marcado + 1, max(0, achados.count - 1)); return .handled }
            .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in marcado = max(marcado - 1, 0); return .handled }
            .onExitCommand { busca = "" }
            .onChange(of: busca) { marcado = 0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    if busca.vazio { secoes } else { resultados(achados) }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
        }
        .padding(.top, 44).padding(.horizontal, 12)
    }

    @ViewBuilder
    private var secoes: some View {
        ForEach(SecaoAjustes.grupos, id: \.nome) { grupo in
            Text(grupo.nome).font(.metis(11.5, .medium)).foregroundStyle(tema.cor("fnt")).padding(.horizontal, 10).padding(.top, grupo.nome == "Trabalho" ? 0 : 14).padding(.bottom, 4)
            ForEach(grupo.secoes, id: \.self) { s in
                ItemDaBarra(simbolo: s.simbolo, rotulo: s.rotulo, ligado: s == secao, recolhida: false) { estado.tela = .ajustes(s) }
            }
        }
    }

    @ViewBuilder
    private func resultados(_ achados: [AjusteAchado]) -> some View {
        if achados.isEmpty { Text("Nenhum ajuste com “\(busca)”.").font(.metis(12.5)).foregroundStyle(tema.cor("mut")).padding(10) }
        ForEach(Array(achados.enumerated()), id: \.element.id) { i, a in
            Button { abrir(achados, i) } label: {
                HStack(spacing: 9) {
                    Image(systemName: a.secao.simbolo).font(.system(size: 12)).foregroundStyle(tema.cor("mut")).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.rotulo).font(.metis(12.5)).foregroundStyle(tema.cor("tx")).lineLimit(2).multilineTextAlignment(.leading)
                        Text(a.secao.rotulo).font(.metis(11)).foregroundStyle(tema.cor("fnt"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).padding(.vertical, 6).background(i == marcado ? tema.realce : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func abrir(_ achados: [AjusteAchado], _ i: Int) {
        guard i < achados.count else { return }
        marcado = i
        estado.abrirAjuste(achados[i])
    }
}
