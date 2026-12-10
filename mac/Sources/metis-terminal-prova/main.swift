// Prova de fidelidade do terminal (F0, critério 1 e 2 da seção 6.1 do docs/MIGRACAO-SWIFT.md).
//
//   metis-terminal-prova gravar --tipo claude|codex|shell [--cwd DIR] [--cols 120] [--rows 32]
//                               [--segundos 40] [--passo 8:texto] [--submeter 12:texto] [--manter]
//                               --saida BASE
//       Cria uma sessão real no núcleo em uso, liga o emulador do SwiftTerm (sem janela) ao
//       WebSocket do PTY, responde às perguntas do terminal como a janela faria, manda os passos
//       na hora marcada e grava BASE.bin (todos os bytes) e BASE.swiftterm.json (a tela no fim).
//       `--passo` vai como tecla crua (`input`); `--submeter` vai como a mensagem da barra
//       (`submit`, entregue pelo núcleo). Escapes aceitos: \r \n \t \e \xHH.
//       `--etapa 'TEXTO::ENVIO'` (repetível, em ordem): espera TEXTO aparecer na tela, aguarda
//       1 s e manda ENVIO (tecla crua, ou `submit:mensagem`); se TEXTO não aparecer em
//       `--limite-etapa` segundos (20), a etapa é pulada. É o jeito seguro: tecla mandada às
//       cegas por tempo cai no diálogo errado (o de atualização ou o de hooks do Codex).
//
//   metis-terminal-prova reproduzir BASE.bin --cols 120 --rows 32 [--vezes 1] [--ate N] [--saida tela.json]
//       Passa os bytes gravados pelo emulador e despeja a tela; com --vezes N mede a vazão.
import Foundation
import MetisNucleo
import SwiftTerm

// MARK: - Estado da tela em JSON (o mesmo formato do prova/xterm-headless.mjs)

func corJSON(_ cor: Attribute.Color) -> String {
    switch cor {
    case .defaultColor, .defaultInvertedColor: return "d"
    case .ansi256(let codigo): return "p\(codigo)"
    case .trueColor(let r, let g, let b): return String(format: "#%02x%02x%02x", r, g, b)
    }
}

func estilosJSON(_ estilo: CharacterStyle) -> String {
    var letras = ""
    if estilo.contains(.bold) { letras += "b" }
    if estilo.contains(.dim) { letras += "d" }
    if estilo.contains(.italic) { letras += "i" }
    if estilo.contains(.underline) { letras += "u" }
    if estilo.contains(.inverse) { letras += "r" }
    if estilo.contains(.crossedOut) { letras += "s" }
    return letras
}

func modoMouse(_ modo: Terminal.MouseMode) -> String {
    switch modo {
    case .off: return "none"
    case .x10: return "x10"
    case .vt200: return "vt200"
    case .buttonEventTracking: return "drag"
    case .anyEvent: return "any"
    @unknown default: return "\(modo)"
    }
}

/// A tela visível: texto de cada linha e as faixas de atributo (coluna onde começa, frente,
/// fundo, estilos), para comparar cor por cor com o xterm.js.
func despejar(_ t: Terminal) -> [String: Any] {
    var linhas: [String] = []
    var faixas: [[[Any]]] = []
    let topo = t.buffer.yDisp
    for y in 0..<t.rows {
        guard let linha = t.getLine(row: y) else { linhas.append(""); faixas.append([]); continue }
        linhas.append(linha.translateToString(trimRight: true, skipNullCellsFollowingWide: true))
        var daLinha: [[Any]] = []
        var ultima = ""
        for x in 0..<t.cols {
            let celula = linha[x]
            if celula.width == 0 { continue }  // metade de trás de um caractere largo
            let a = celula.attribute
            var estilo = a.style
            // Hiperlink OSC 8: o app usa linkHighlightMode = .always, que sublinha o link sempre
            // (como o xterm.js); o despejo mostra o que vai para a tela.
            if celula.hasPayload { estilo.insert(.underline) }
            let chave = "\(corJSON(a.fg))|\(corJSON(a.bg))|\(estilosJSON(estilo))"
            if chave != ultima {
                daLinha.append([x, corJSON(a.fg), corJSON(a.bg), estilosJSON(estilo)])
                ultima = chave
            }
        }
        faixas.append(daLinha)
    }
    let cursor = t.getCursorLocation()
    return [
        "emulador": "swiftterm",
        "cols": t.cols, "rows": t.rows,
        "alternada": t.isCurrentBufferAlternate,
        "cursor": ["x": cursor.x, "y": cursor.y],
        "colagem_entre_marcas": t.bracketedPasteMode,
        "mouse": modoMouse(t.mouseMode),
        "cursor_de_aplicacao": t.applicationCursor,
        "rolagem": topo,
        "linhas": linhas,
        "faixas": faixas,
    ]
}

func gravarJSON(_ objeto: [String: Any], em caminho: String) {
    let dados = try! JSONSerialization.data(withJSONObject: objeto, options: [.prettyPrinted, .sortedKeys])
    FileManager.default.createFile(atPath: caminho, contents: dados)
}

/// `\r`, `\n`, `\t`, `\e`, `\xHH` → bytes.
func desescapar(_ texto: String) -> String {
    var saida = ""
    var i = texto.startIndex
    while i < texto.endIndex {
        let c = texto[i]
        if c == "\\", texto.index(after: i) < texto.endIndex {
            let n = texto[texto.index(after: i)]
            switch n {
            case "r": saida.append("\r"); i = texto.index(i, offsetBy: 2); continue
            case "n": saida.append("\n"); i = texto.index(i, offsetBy: 2); continue
            case "t": saida.append("\t"); i = texto.index(i, offsetBy: 2); continue
            case "e": saida.append("\u{1b}"); i = texto.index(i, offsetBy: 2); continue
            case "x":
                let inicio = texto.index(i, offsetBy: 2)
                if let fim = texto.index(inicio, offsetBy: 2, limitedBy: texto.endIndex),
                   let valor = UInt8(texto[inicio..<fim], radix: 16) {
                    saida.append(Character(Unicode.Scalar(valor)))
                    i = fim
                    continue
                }
            default: break
            }
        }
        saida.append(c)
        i = texto.index(after: i)
    }
    return saida
}

// MARK: - Delegado do emulador sem janela

final class Ouvinte: TerminalDelegate {
    var aoResponder: (([UInt8]) -> Void)?
    var respostas = 0

    func send(source: Terminal, data: ArraySlice<UInt8>) {
        respostas += 1
        aoResponder?(Array(data))
    }
    func showCursor(source: Terminal) {}
    func hideCursor(source: Terminal) {}
    func setTerminalTitle(source: Terminal, title: String) {}
    func setTerminalIconTitle(source: Terminal, title: String) {}
    func windowCommand(source: Terminal, command: Terminal.WindowManipulationCommand) -> [UInt8]? { nil }
    func sizeChanged(source: Terminal) {}
    func bufferActivated(source: Terminal) {}
    func bell(source: Terminal) {}
    func selectionChanged(source: Terminal) {}
    func isProcessTrusted(source: Terminal) -> Bool { true }
    func cellSizeInPixels(source: Terminal) -> (width: Int, height: Int)? { (8, 16) }
    func synchronizedOutputChanged(source: Terminal, active: Bool) {}
    func scheduleSynchronizedOutputTimeout(source: Terminal, afterMilliseconds: UInt32) {}
}

// MARK: - Argumentos

var argumentos = Array(CommandLine.arguments.dropFirst())
guard let comando = argumentos.first else {
    print("uso: metis-terminal-prova gravar|reproduzir …")
    exit(2)
}
argumentos.removeFirst()

func valor(_ nome: String) -> String? {
    guard let i = argumentos.firstIndex(of: nome), i + 1 < argumentos.count else { return nil }
    return argumentos[i + 1]
}

func todos(_ nome: String) -> [String] {
    var achados: [String] = []
    for (i, a) in argumentos.enumerated() where a == nome && i + 1 < argumentos.count { achados.append(argumentos[i + 1]) }
    return achados
}

let cols = Int(valor("--cols") ?? "") ?? 120
let rows = Int(valor("--rows") ?? "") ?? 32
let opcoes = TerminalOptions(cols: cols, rows: rows, scrollback: 5000)

switch comando {
case "reproduzir":
    guard let arquivo = argumentos.first(where: { !$0.hasPrefix("--") }) else { exit(2) }
    var bytes = [UInt8](try Data(contentsOf: URL(fileURLWithPath: arquivo)))
    // --ate N: só os N primeiros bytes (a tela num momento do meio da gravação).
    if let ate = Int(valor("--ate") ?? ""), ate < bytes.count { bytes = Array(bytes[0..<ate]) }
    let vezes = Int(valor("--vezes") ?? "") ?? 1
    let ouvinte = Ouvinte()
    var terminal = Terminal(delegate: ouvinte, options: opcoes)
    let inicio = Date()
    for _ in 0..<vezes {
        terminal = Terminal(delegate: ouvinte, options: opcoes)
        // Em pedaços de 16 KB, como chegam do WebSocket.
        var i = 0
        while i < bytes.count {
            let fim = min(i + 16384, bytes.count)
            terminal.feed(buffer: bytes[i..<fim])
            i = fim
        }
    }
    let segundos = Date().timeIntervalSince(inicio)
    let mb = Double(bytes.count * vezes) / 1_048_576
    FileHandle.standardError.write(Data(String(format: "swiftterm: %.2f MB em %.3f s = %.1f MB/s\n", mb, segundos, mb / segundos).utf8))
    var tela = despejar(terminal)
    tela["vazao_mb_s"] = mb / segundos
    if let saida = valor("--saida") { gravarJSON(tela, em: saida) } else {
        print(String(data: try JSONSerialization.data(withJSONObject: tela, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!)
    }

case "gravar":
    guard let base = valor("--saida"), let tipo = valor("--tipo") else {
        print("faltam --tipo e --saida")
        exit(2)
    }
    let segundos = Double(valor("--segundos") ?? "") ?? 40
    let nucleo = try Nucleo.noAr()
    let fila = DispatchQueue(label: "prova")
    let ouvinte = Ouvinte()
    let terminal = Terminal(delegate: ouvinte, options: opcoes)
    var gravados = Data()
    var linhaDoTempo: [[Any]] = []
    let comeco = Date()

    let feito = DispatchSemaphore(value: 0)
    var sessao: Sessao?
    Task {
        do {
            sessao = try await nucleo.criarSessao(NovaSessao(kind: tipo, cwd: valor("--cwd"), cols: cols, rows: rows,
                                                             title: "Prova F0 · \(tipo)"))
        } catch {
            FileHandle.standardError.write(Data("não criou a sessão: \(error)\n".utf8))
        }
        feito.signal()
    }
    feito.wait()
    guard let sessao else { exit(1) }
    FileHandle.standardError.write(Data("sessão \(sessao.id) (\(tipo)) criada em \(sessao.cwd)\n".utf8))

    let conexao = ConexaoPTY(endereco: nucleo.runtime.enderecoPTY(sessao: sessao.id)!)
    ouvinte.aoResponder = { bytes in conexao.entrada(bytes: bytes) }
    conexao.aoReceber = { dados in
        fila.async {
            gravados.append(dados)
            linhaDoTempo.append([Date().timeIntervalSince(comeco), dados.count])
            terminal.feed(byteArray: [UInt8](dados))
        }
    }
    conexao.aoFechar = { motivo in FileHandle.standardError.write(Data("conexão: \(motivo)\n".utf8)) }
    conexao.abrir()
    conexao.redimensionar(cols: cols, rows: rows)

    for (nome, tipoDeEnvio) in [("--passo", "input"), ("--submeter", "submit")] {
        for passo in todos(nome) {
            let partes = passo.split(separator: ":", maxSplits: 1).map(String.init)
            guard partes.count == 2, let quando = Double(partes[0]) else { continue }
            let texto = desescapar(partes[1])
            fila.asyncAfter(deadline: .now() + quando) {
                FileHandle.standardError.write(Data("[\(Int(quando))s] \(tipoDeEnvio) \(partes[1])\n".utf8))
                if tipoDeEnvio == "submit" { conexao.submeter(texto) } else { conexao.entrada(texto) }
                linhaDoTempo.append([Date().timeIntervalSince(comeco), tipoDeEnvio, partes[1]])
            }
        }
    }

    // Etapas em ordem, cada uma esperando o próprio texto na tela.
    let etapas: [(texto: String, envio: String)] = todos("--etapa").compactMap { etapa in
        let partes = etapa.components(separatedBy: "::")
        return partes.count == 2 ? (partes[0], partes[1]) : nil
    }
    let limiteEtapa = Double(valor("--limite-etapa") ?? "") ?? 20
    var etapaAtual = 0
    var inicioDaEtapa = Date()
    func telaContem(_ texto: String) -> Bool {
        (0..<terminal.rows).contains { terminal.getLine(row: $0)?.translateToString(trimRight: true).contains(texto) == true }
    }
    func conferirEtapas() {
        guard etapaAtual < etapas.count else { return }
        let etapa = etapas[etapaAtual]
        if telaContem(etapa.texto) {
            etapaAtual += 1
            inicioDaEtapa = Date()
            fila.asyncAfter(deadline: .now() + 1) {
                let quando = Date().timeIntervalSince(comeco)
                FileHandle.standardError.write(Data("[\(Int(quando))s] viu \"\(etapa.texto)\" → \(etapa.envio)\n".utf8))
                if etapa.envio.hasPrefix("submit:") {
                    conexao.submeter(desescapar(String(etapa.envio.dropFirst(7))))
                } else {
                    conexao.entrada(desescapar(etapa.envio))
                }
                linhaDoTempo.append([quando, "etapa", etapa.texto, etapa.envio])
                conferirEtapas()
            }
        } else if Date().timeIntervalSince(inicioDaEtapa) > limiteEtapa {
            FileHandle.standardError.write(Data("etapa pulada (não apareceu): \(etapa.texto)\n".utf8))
            etapaAtual += 1
            inicioDaEtapa = Date()
            conferirEtapas()
        }
    }
    if !etapas.isEmpty {
        let relogio = DispatchSource.makeTimerSource(queue: fila)
        relogio.schedule(deadline: .now() + 0.5, repeating: 0.5)
        relogio.setEventHandler { conferirEtapas() }
        relogio.resume()
        objc_setAssociatedObject(conexao, "relogio", relogio, .OBJC_ASSOCIATION_RETAIN)
    }

    Thread.sleep(forTimeInterval: segundos)
    fila.sync {
        FileManager.default.createFile(atPath: base + ".bin", contents: gravados)
        var tela = despejar(terminal)
        tela["respostas_do_emulador"] = ouvinte.respostas
        tela["bytes"] = gravados.count
        tela["sessao"] = sessao.id
        gravarJSON(tela, em: base + ".swiftterm.json")
        gravarJSON(["linha_do_tempo": linhaDoTempo], em: base + ".tempos.json")
        FileHandle.standardError.write(Data("gravados \(gravados.count) bytes, \(ouvinte.respostas) respostas do emulador\n".utf8))
    }
    conexao.fechar()
    if !argumentos.contains("--manter") {
        let fechou = DispatchSemaphore(value: 0)
        Task {
            try? await nucleo.fecharSessao(sessao.id)
            fechou.signal()
        }
        fechou.wait()
        FileHandle.standardError.write(Data("sessão \(sessao.id) fechada\n".utf8))
    }

default:
    print("comando desconhecido: \(comando)")
    exit(2)
}
