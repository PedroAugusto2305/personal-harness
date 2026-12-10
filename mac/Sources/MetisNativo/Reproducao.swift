import AppKit
import MetisNucleo
import SwiftTerm
import SwiftUI

/// Medida do terminal (F0, critério 2): passa um arquivo gravado pelo SwiftTerm com janela, em
/// pedaços de 16 KB entregues um por vez à thread principal (como chegam do WebSocket), e mede
/// o tempo até o fim e o maior engasgo da thread principal (um relógio de 10 ms que deveria
/// bater sempre). Imprime uma linha `reproducao: {json}` e fecha o app.
struct ReproducaoView: NSViewRepresentable {
    let arquivo: URL
    let tema: Tema

    func makeNSView(context: Context) -> TerminalView {
        let vista = TerminalView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        vista.font = NSFont(name: "SF Mono", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
        vista.nativeBackgroundColor = tema.nsCor("term")
        vista.nativeForegroundColor = tema.nsCor("tx")
        if ProcessInfo.processInfo.environment["METIS_METAL"] == "1" { try? vista.setUseMetal(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Self.comecar(vista: vista, arquivo: arquivo) }
        return vista
    }

    func updateNSView(_ vista: TerminalView, context: Context) {}

    @MainActor
    static func comecar(vista: TerminalView, arquivo: URL) {
        guard let dados = try? Data(contentsOf: arquivo) else { return }
        let bytes = [UInt8](dados)
        var indice = 0
        var maiorEngasgo = 0.0
        var ultimaBatida = CACurrentMediaTime()
        let relogio = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            let agora = CACurrentMediaTime()
            maiorEngasgo = max(maiorEngasgo, agora - ultimaBatida)
            ultimaBatida = agora
        }
        var usoAntes = rusage()
        getrusage(RUSAGE_SELF, &usoAntes)
        let inicio = CACurrentMediaTime()
        func proximo() {
            if indice >= bytes.count {
                let fim = CACurrentMediaTime()
                // Mais um instante para o último quadro ser desenhado.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    relogio.invalidate()
                    var usoDepois = rusage()
                    getrusage(RUSAGE_SELF, &usoDepois)
                    let cpu = segundos(usoDepois.ru_utime) + segundos(usoDepois.ru_stime)
                        - segundos(usoAntes.ru_utime) - segundos(usoAntes.ru_stime)
                    let mb = Double(bytes.count) / 1_048_576
                    let tempo = fim - inicio
                    print(String(format: "reproducao: {\"emulador\":\"swiftterm-janela\",\"metal\":%@,\"mb\":%.2f,\"segundos\":%.3f,\"mb_s\":%.1f,\"maior_engasgo_ms\":%.0f,\"cpu_s\":%.2f}",
                                 ProcessInfo.processInfo.environment["METIS_METAL"] == "1" ? "true" : "false",
                                 mb, tempo, mb / tempo, maiorEngasgo * 1000, cpu))
                    fflush(stdout)
                    // Com --foto, quem fecha o app é a foto (depois de --espera segundos).
                    if !CommandLine.arguments.contains("--foto") { NSApp.terminate(nil) }
                }
                return
            }
            let fimDoPedaco = min(indice + 16384, bytes.count)
            vista.feed(byteArray: bytes[indice..<fimDoPedaco])
            indice = fimDoPedaco
            DispatchQueue.main.async { proximo() }
        }
        proximo()
    }

    private static func segundos(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
}
