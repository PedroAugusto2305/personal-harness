import Foundation

/// O WebSocket do PTY de uma sessão (`/sessions/{id}/pty`), no mesmo protocolo da tela React:
/// do núcleo vêm bytes (o backlog primeiro, depois a saída) e um texto `{"type":"exit"}` no fim;
/// para o núcleo vão textos JSON `input`, `resize`, `submit`, `paste` e `menu`.
public final class ConexaoPTY: NSObject, @unchecked Sendable, URLSessionWebSocketDelegate {
    public typealias AoReceber = @Sendable (Data) -> Void
    public typealias AoFechar = @Sendable (String) -> Void

    private let endereco: URL
    private var tarefa: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private let fila = DispatchQueue(label: "metis.pty")
    /// Mensagens que esperam a conexão abrir (como a `outbox` da v1.8.0 da tela React).
    private var pendentes: [String] = []
    private var aberta = false
    private var tamanho: (cols: Int, rows: Int)?

    public var aoReceber: AoReceber?
    public var aoFechar: AoFechar?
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
        tarefa?.cancel(with: .normalClosure, reason: nil)
        urlSession?.invalidateAndCancel()
    }

    public func entrada(_ texto: String) { mandar(["type": "input", "data": texto]) }
    public func entrada(bytes: some Sequence<UInt8>) { entrada(String(decoding: Array(bytes), as: UTF8.self)) }

    public func redimensionar(cols: Int, rows: Int) {
        fila.async { self.tamanho = (cols, rows) }
        mandar(["type": "resize", "cols": cols, "rows": rows])
    }

    /// Mensagem da barra: quem entrega é o núcleo, que espera a CLI ficar pronta.
    public func submeter(_ texto: String) { mandar(["type": "submit", "text": texto]) }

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

    private func ler() {
        tarefa?.receive { [weak self] resultado in
            guard let self else { return }
            switch resultado {
            case .success(.data(let dados)):
                self.recebidos += dados.count
                self.aoReceber?(dados)
                self.ler()
            case .success(.string(let texto)):
                if texto.contains("\"exit\"") { self.aoFechar?("o processo do terminal terminou") }
                self.ler()
            case .success:
                self.ler()
            case .failure(let erro):
                self.aoFechar?(erro.localizedDescription)
            }
        }
    }

    public func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        fila.async {
            self.aberta = true
            for texto in self.pendentes { webSocketTask.send(.string(texto)) { _ in } }
            self.pendentes.removeAll()
        }
    }

    public func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                           didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        aoFechar?("conexão fechada (\(closeCode.rawValue))")
    }
}
