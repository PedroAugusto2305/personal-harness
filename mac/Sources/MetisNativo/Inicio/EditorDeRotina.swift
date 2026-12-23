import MetisNucleo
import SwiftUI

/// Criar, editar e apagar uma rotina (um agente agendado).
struct EditorDeRotina: View {
    let estado: EstadoApp
    @State var rotina: Rotina
    @Environment(\.tema) private var tema
    @Environment(\.dismiss) private var fechar
    @State private var erro: String?
    @State private var apagando = false
    @State private var salvando = false

    var body: some View {
        let agente = estado.agentes.first { $0.id == rotina.agent }
        VStack(alignment: .leading, spacing: 16) {
            Text(rotina.id.isEmpty ? "Nova rotina" : rotina.name).font(.metisTitulo(19)).foregroundStyle(tema.cor("tx"))
            campo("Nome") { TextField("Check-in de estudo", text: $rotina.name).textFieldStyle(.plain).font(.metis(13)).campo(tema) }
            HStack(alignment: .top, spacing: 16) {
                campo("Agente") {
                    Picker("Agente", selection: $rotina.agent) {
                        Text("Nenhum (Claude ou Codex puro)").tag("")
                        ForEach(estado.agentes) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                }
                if agente == nil {
                    campo("CLI") {
                        Picker("CLI", selection: $rotina.cli) { Text("Claude Code").tag("claude"); Text("Codex").tag("codex") }.labelsHidden()
                    }
                }
            }
            campo("Dias") {
                HStack(spacing: 6) {
                    ForEach(Array(Rotina.dias.enumerated()), id: \.offset) { dia, rotulo in
                        let ligado = rotina.days.contains(dia)
                        Button { rotina.days = ligado ? rotina.days.filter { $0 != dia } : (rotina.days + [dia]).sorted() } label: { Chip(texto: rotulo, ligado: ligado) }.buttonStyle(.plain)
                    }
                }
            }
            HStack(alignment: .top, spacing: 16) {
                campo("Hora") { DatePicker("Hora", selection: hora, displayedComponents: .hourAndMinute).labelsHidden() }
                campo("Recuperar até (min)") {
                    Stepper(value: $rotina.catchup, in: 0...1440, step: 15) { Text("\(rotina.catchup)").font(.metisMono(13)).foregroundStyle(tema.cor("tx")) }
                }
                .help("Se o Mac estava dormindo na hora: roda se acordar até esse tempo depois; senão, pula")
            }
            campo("Pasta " + (agente?.folder.map { $0.isEmpty ? "(vazio = sua pasta pessoal)" : "(vazio = a do agente: \(Formato.caminhoCurto($0)))" } ?? "(vazio = sua pasta pessoal)")) {
                TextField("", text: $rotina.folder).textFieldStyle(.plain).font(.metisMono(12)).campo(tema)
            }
            campo("Pedido (a primeira mensagem para o agente)") {
                TextEditor(text: $rotina.prompt).font(.metis(13)).scrollContentBackground(.hidden).frame(height: 110).campo(tema)
            }
            Toggle("Avisar no Slack quando abrir (toca no iPhone)", isOn: $rotina.notify)
            Toggle("Ativa", isOn: $rotina.active)
            if let erro { CaixaDeErro(texto: erro) }
            HStack(spacing: 8) {
                if !rotina.id.isEmpty { Button("Apagar", role: .destructive) { apagando = true }.buttonStyle(BotaoMetis(papel: .fantasma)) }
                Spacer()
                Button("Cancelar") { fechar() }.buttonStyle(BotaoMetis(papel: .normal)).keyboardShortcut(.cancelAction)
                Button("Salvar", action: salvar).buttonStyle(BotaoMetis(papel: .primario)).keyboardShortcut(.defaultAction).disabled(!rotina.pronta || salvando)
            }
        }
        .font(.metis(13)).foregroundStyle(tema.cor("tx")).tint(tema.cor("acc"))
        .padding(24).frame(width: 520).background(tema.cor("bg"))
        .confirmationDialog("Apagar a rotina \"\(rotina.name)\"?", isPresented: $apagando) {
            Button("Apagar", role: .destructive) {
                fazer {
                    try await $0.apagarRotina(rotina.id)
                    estado.avisarAqui("Rotina \"\(rotina.name)\" foi para a lixeira.")
                }
            }
        }
    }

    private func campo<C: View>(_ rotulo: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(rotulo).font(.metis(12)).foregroundStyle(tema.cor("mut"))
            conteudo()
        }
    }

    private var hora: Binding<Date> {
        Binding {
            let p = rotina.time.split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: p.first ?? 9, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
        } set: { rotina.time = Texto.hora($0) }
    }

    private func salvar() {
        fazer {
            let salva = try await $0.gravar(rotina)
            estado.avisarAqui("Rotina \"\(salva.name)\" salva; próxima: \(Texto.quando(salva.next) ?? "sem próxima").")
        }
    }

    private func fazer(_ acao: @escaping @MainActor (Nucleo) async throws -> Void) {
        guard let nucleo = estado.nucleo else { return }
        salvando = true
        Task {
            defer { salvando = false }
            do {
                try await acao(nucleo)
                fechar()
            } catch { erro = error.localizedDescription }
        }
    }
}
