import AppKit
import SwiftUI

/// A rolagem de verdade (`NSScrollView`) por baixo da conversa. O SwiftUI não segura a tela quando entram mensagens
/// por cima; aqui ela anda a diferença exata na mesma passada em que a altura muda, e o que você lia não sai do lugar.
@MainActor
final class RolagemDoMac {
    fileprivate(set) weak var vista: NSScrollView?
    private var aviso: NSObjectProtocol?

    /// Dali até `soltar`, a distância até o fim do conteúdo não muda.
    func segurar() {
        soltar()
        guard let vista, let conteudo = vista.documentView else { return }
        let abaixo = conteudo.frame.height - vista.contentView.bounds.minY
        conteudo.postsFrameChangedNotifications = true
        aviso = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: conteudo, queue: nil) { [weak vista, weak conteudo] _ in
            MainActor.assumeIsolated {
                guard let vista, let conteudo else { return }
                vista.contentView.scroll(to: NSPoint(x: vista.contentView.bounds.minX, y: conteudo.frame.height - abaixo))
                vista.reflectScrolledClipView(vista.contentView)
            }
        }
    }

    func soltar() {
        if let aviso { NotificationCenter.default.removeObserver(aviso) }
        aviso = nil
    }
}

/// Dentro do conteúdo da rolagem: acha a `NSScrollView` dela.
struct AchaRolagem: NSViewRepresentable {
    let rolagem: RolagemDoMac

    final class Sonda: NSView {
        var rolagem: RolagemDoMac?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { rolagem?.vista = enclosingScrollView }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Sonda {
        let v = Sonda()
        v.rolagem = rolagem
        return v
    }

    func updateNSView(_ v: Sonda, context: Context) {
        v.rolagem = rolagem
        if v.window != nil { rolagem.vista = v.enclosingScrollView }
    }
}
