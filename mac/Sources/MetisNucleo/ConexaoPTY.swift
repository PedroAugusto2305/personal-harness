import Foundation

/// O WebSocket do PTY de uma sessão (`/sessions/{id}/pty`), no mesmo protocolo da tela React:
/// do núcleo vêm bytes (o backlog primeiro, depois a saída) e textos JSON de controle (`exit` no fim;
/// desde a F2, `ocupada` e `levada` quando a sessão está aberta no outro app); para o núcleo vão
/// textos JSON `input`, `resize`, `submit`, `paste` e `menu`.
///
/// Uma conexão só: quem religa depois de uma queda (o núcleo reiniciando, A5) é quem a usa, abrindo
/// outra. Os avisos (`aoAbrir`, `aoReceber`, `aoSair`, `aoRecusar`, `aoCair`) chegam na fila do
/// WebSocket, cada um no máximo uma vez por conexão (menos o `aoReceber`).
public final class ConexaoPTY: NSObject, @unchecked Sendable, URLSessionWebSocketDelegate {
    public typealias AoReceber = @Sendable (Data) -> Void
    public typealias AoFechar = @Sendable (String) -> Void

    /// Fechamentos do núcleo: token errado, sessão que não existe mais, sessão aberta no outro app.
    public static let tokenErrado = 4401
    public static let semSessao = 4404
    public static let noOutroApp = 4409

    private let endereco: URL
    private var tarefa: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private let fila = DispatchQueue(label: "metis.pty")
    /// Mensagens que esperam a conexão abrir (como a `outbox` da v1.8.0 da tela React).
    private var pendentes: [String] = []
    private var aberta = false
    private var acabou = false
    private var fechadaPorMim = false

    public var aoReceber: AoReceber?
    /// Compatível com a F0: um texto curto quando a conexão acaba (saída do processo ou queda).
    public var aoFechar: AoFechar?
    public var aoAbrir: (@Sendable () -> Void)?
    /// O processo do terminal terminou (com o código de saída, se o núcleo mandou).
    public var aoSair: (@Sendable (Int?) -> Void)?
    /// F2: a sessão está aberta no outro app (`janela` ou `nativa`): ao ligar ou porque ele a tomou.
    public var aoRecusar: (@Sendable (String) -> Void)?
    /// A conexão caiu (o código de fechamento do WebSocket; 1006 quando caiu sem fechar).
    public var aoCair: (@Sendable (Int) -> Void)?
    /// Bytes recebidos desde a abertura (para medir vazão).
    public private(set) var recebidos = 0

    public init(endereco: URL) {
        self.endereco = endereco
    }

    public func abrir() {
        let urlSession = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        let tarefa = urlSession.webSocketTask(with: endereco)
        tarefa.maximumMessageSize = 16 * 1024 * 1024  // o backlog chega de uma vez (até 2 MB)
        self.urlSession = urlSession
        self.tarefa = tarefa
        tarefa.resume()
        ler()
    }

    public func fechar() {
        fila.sync { fechadaPorMim = true }
        tarefa?.cancel(with: .normalClosure, reason: nil)
        urlSession?.invalidateAndCancel()
    }

    public func entrada(_ texto: String) { mandar(["type": "input", "data": texto]) }
    public func entrada(bytes: some Sequence<UInt8>) { entrada(String(decoding: Array(bytes), as: UTF8.self)) }

    public func redimensionar(cols: Int, rows: Int) {
        mandar(["type": "resize", "cols": cols, "rows": rows])
    }

    /// Mensagem da barra: quem entrega é o núcleo, que espera a CLI ficar pronta.
    public func submeter(_ texto: String) { mandar(["type": "submit", "text": texto]) }

    /// Colagem (um caminho arrastado, um texto): o núcleo cola como colagem de verdade, sem Enter.
    public func colar(_ texto: String) { mandar(["type": "paste", "text": texto]) }

    /// Um menu do agente está na tela: o núcleo segura as mensagens até ele fechar.
    public func menu(aberto: Bool) { mandar(["type": "menu", "open": aberto]) }

    private func mandar(_ mensagem: [String: Any]) {
        guard let dados = try? JSONSerialization.data(withJSONObject: mensagem),
              let texto = String(data: dados, encoding: .utf8) else { return }
        fila.async {
            if self.aberta {
                self.tarefa?.send(.string(texto)) { _ in }
            } else if self.pendentes.count < 2000 {
                self.pendentes.append(texto)
            }
        }
    }

    /// O controle em texto do núcleo: `exit`, `ocupada` e `levada`.
    static func controle(_ texto: String) -> (tipo: String, codigo: Int?, dono: String?)? {
        struct Controle: Decodable { var type: String; var code: Int?; var dono: String?; var para: String? }
        guard let c = try? JSONDecoder().decode(Controle.self, from: Data(texto.utf8)) else { return nil }
        return (c.type, c.code, c.dono ?? c.para)
    }

    private func ler() {
        tarefa?.receive { [weak self] resultado in
            guard let self else { return }
            switch resultado {
            case .success(.data(let dados)):
                self.recebidos += dados.count
                self.aoReceber?(dados)
                self.ler()
            case .success(.string(let texto)):
                if let c = ConexaoPTY.controle(texto) {
                    switch c.tipo {
                    case "exit":
                        self.fila.sync { self.acabou = true }
                        self.aoSair?(c.codigo)
                        self.aoFechar?("o processo do terminal terminou")
                    case "ocupada", "levada":
                        self.fila.sync { self.acabou = true }
                        self.aoRecusar?(c.dono ?? "janela")
                    default: break
                    }
                }
                self.ler()
            case .success:
                self.ler()
            case .failure(let erro):
                self.caiu(codigo: self.tarefa?.closeCode.rawValue ?? 1006, motivo: erro.localizedDescription)
            }
        }
    }

    /// Avisa a queda uma vez, e só quando ela não foi pedida nem esperada (fim do processo, outro app).
    private func caiu(codigo: Int, motivo: String) {
        let avisar = fila.sync { () -> Bool in
            defer { aberta = false; acabou = true }
            return !acabou && !fechadaPorMim
        }
        guard avisar else { return }
        aoCair?(codigo == 0 ? 1006 : codigo)
        aoFechar?(motivo)
    }

    public func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        fila.async {
            self.aberta = true
            for texto in self.pendentes { webSocketTask.send(.string(texto)) { _ in } }
            self.pendentes.removeAll()
        }
        aoAbrir?()
    }

    public func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                           didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        caiu(codigo: closeCode.rawValue, motivo: "conexão fechada (\(closeCode.rawValue))")
    }
}
