import AVFoundation
import MetisNucleo
import SwiftUI

/// O ditado: grava pelo microfone do Mac em mono, 16 kHz, e o núcleo transcreve aqui mesmo (Whisper
/// local). Para sozinho em cinco minutos.
@MainActor @Observable
final class Ditado {
    enum Fase: Equatable { case parado, abrindo, gravando, transcrevendo }

    private(set) var fase: Fase = .parado
    /// O volume dos últimos instantes, para a onda (0 a 1).
    private(set) var niveis: [Float] = []
    private(set) var comecou = Date()

    static let maximo: Double = 300
    /// Os idiomas do ditado (Ajustes → Voz).
    static let linguas = [("pt", "Português"), ("en", "Inglês"), ("es", "Espanhol")]
    static let chaveDaLingua = "ditado.lingua"
    static var lingua: String { Preferencias.casa.string(forKey: chaveDaLingua) ?? "pt" }
    static let barras = 56

    @ObservationIgnored private var motor: AVAudioEngine?
    @ObservationIgnored private var gravador: Gravador?
    @ObservationIgnored private var limite: Task<Void, Never>?

    enum Falha: LocalizedError {
        case semPermissao, semMicrofone, foraDoApp
        var errorDescription: String? {
            switch self {
            case .semPermissao: "O microfone está bloqueado para a MÊTIS nativa. Libere em Ajustes do Sistema → Privacidade e Segurança → Microfone."
            case .semMicrofone: "Não achei nenhum microfone."
            case .foraDoApp: "O ditado só funciona no app montado (mac/scripts/montar.sh)."
            }
        }
    }

    func comecar(aoLimite: @escaping @MainActor () -> Void) async throws {
        guard fase == .parado else { return }
        // Sem a frase de permissão no Info.plist, o macOS derruba o processo que pede o microfone.
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else { throw Falha.foraDoApp }
        fase = .abrindo
        do {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Falha.semPermissao }
            let motor = AVAudioEngine()
            let formato = motor.inputNode.outputFormat(forBus: 0)
            guard formato.sampleRate > 0, formato.channelCount > 0, let gravador = Gravador(entrada: formato) else { throw Falha.semMicrofone }
            gravador.aoMedir = { [weak self] nivel in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.medir(nivel) } }
            }
            motor.inputNode.installTap(onBus: 0, bufferSize: 2048, format: formato, block: gravador.toque)
            motor.prepare()
            try motor.start()
            self.motor = motor
            self.gravador = gravador
            niveis = []
            comecou = Date()
            fase = .gravando
            limite = Task {
                try? await Task.sleep(for: .seconds(Self.maximo))
                if !Task.isCancelled { aoLimite() }
            }
        } catch {
            fase = .parado
            throw error
        }
    }

    private func medir(_ nivel: Float) {
        guard fase == .gravando else { return }
        niveis.append(nivel)
        if niveis.count > Self.barras { niveis.removeFirst(niveis.count - Self.barras) }
    }

    private func fechar() -> [Float] {
        limite?.cancel()
        motor?.inputNode.removeTap(onBus: 0)
        motor?.stop()
        motor = nil
        defer { gravador = nil }
        return gravador?.terminar() ?? []
    }

    /// Para e devolve o texto falado ("" quando não deu para ouvir nada).
    func parar(_ nucleo: Nucleo) async throws -> String {
        guard fase == .gravando else { return "" }
        let amostras = fechar()
        fase = .transcrevendo
        defer { fase = .parado }
        guard amostras.count > WAV.taxa / 5 else { return "" }
        let wav = await Task.detached { WAV.montar(amostras) }.value
        return try await nucleo.transcrever(wav, lingua: Self.lingua).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func descartar() {
        guard fase == .gravando else { return }
        _ = fechar()
        fase = .parado
    }
}

/// O lado de fora da thread principal: recebe o áudio do microfone, converte e guarda.
private final class Gravador: @unchecked Sendable {
    private let conversor: AVAudioConverter
    private let saida: AVAudioFormat
    private let trava = NSLock()
    private var amostras: [Float] = []
    var aoMedir: (@Sendable (Float) -> Void)?

    init?(entrada: AVAudioFormat) {
        guard let saida = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(WAV.taxa), channels: 1, interleaved: false),
              let conversor = AVAudioConverter(from: entrada, to: saida) else { return nil }
        self.saida = saida
        self.conversor = conversor
    }

    /// O bloco do microfone roda na thread do áudio: não pode herdar o MainActor de quem o criou.
    var toque: AVAudioNodeTapBlock {
        { @Sendable [self] buffer, _ in receber(buffer) }
    }

    private func receber(_ buffer: AVAudioPCMBuffer) {
        let capacidade = AVAudioFrameCount(Double(buffer.frameLength) * saida.sampleRate / buffer.format.sampleRate) + 32
        guard let pronto = AVAudioPCMBuffer(pcmFormat: saida, frameCapacity: capacidade) else { return }
        nonisolated(unsafe) var entregue = false
        nonisolated(unsafe) let origem = buffer
        var erro: NSError?
        conversor.convert(to: pronto, error: &erro) { _, estado in
            estado.pointee = entregue ? .noDataNow : .haveData
            defer { entregue = true }
            return entregue ? nil : origem
        }
        guard erro == nil, let canal = pronto.floatChannelData?[0], pronto.frameLength > 0 else { return }
        let novas = Array(UnsafeBufferPointer(start: canal, count: Int(pronto.frameLength)))
        trava.withLock { amostras += novas }
        let media = (novas.reduce(0) { $0 + $1 * $1 } / Float(novas.count)).squareRoot()
        aoMedir?(min(1, media * 7))
    }

    func terminar() -> [Float] { trava.withLock { amostras } }
}

/// A onda da gravação, no lugar do campo de texto.
struct OndaDoDitado: View {
    let ditado: Ditado
    @Environment(\.tema) private var tema

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2.5) {
                ForEach(0..<Ditado.barras, id: \.self) { i in
                    let falta = Ditado.barras - ditado.niveis.count
                    let nivel = i >= falta ? CGFloat(ditado.niveis[i - falta]) : 0
                    Capsule().fill(tema.cor(nivel > 0.04 ? "acc" : "line2")).frame(width: 3, height: 3 + nivel * 23)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 28)
            .animation(.linear(duration: 0.08), value: ditado.niveis)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let s = Int(Date().timeIntervalSince(ditado.comecou))
                Text(String(format: "%d:%02d", s / 60, s % 60)).font(.metisMono(12)).foregroundStyle(tema.cor("mut"))
            }
        }
        .accessibilityLabel("Gravando")
    }
}
