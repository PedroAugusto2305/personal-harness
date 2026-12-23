import Foundation

/// O que o terminal do agente mostra agora, lido das linhas da tela: a caixa de entrada vazia do
/// Claude e os menus (permissão, pergunta, plano, confiar na pasta). É o que segura a mensagem da
/// barra: com um menu aberto, o Enter dela escolheria a opção marcada. Portado de `findInputBox` e
/// `findMenu` do `TerminalView.tsx`, com as lições da v1.7.0 e da v1.8.0.
public struct TelaDoAgente: Sendable, Equatable {
    /// Uma linha: o texto e o mesmo texto com o que está apagado (dim) trocado por espaço.
    public struct Linha: Sendable, Equatable {
        public var texto: String
        public var forte: String
        public init(_ texto: String, forte: String? = nil) {
            self.texto = texto
            self.forte = forte ?? texto
        }
    }

    /// A caixa de entrada vazia está na tela.
    public var caixa = false
    /// Há uma opção marcada (`❯ 1. Yes`).
    public var opcao = false
    /// Há a dica do menu embaixo ("Esc to cancel", "Press enter to confirm").
    public var dica = false
    /// A opção marcada é a de escrever a resposta: a mensagem da barra vai para ela.
    public var textoLivre = false

    public init(caixa: Bool = false, opcao: Bool = false, dica: Bool = false, textoLivre: Bool = false) {
        self.caixa = caixa
        self.opcao = opcao
        self.dica = dica
        self.textoLivre = textoLivre
    }

    /// O menu segura as mensagens da barra e as que o núcleo manda.
    public func segura(tipo: String) -> Bool { opcao && dica && !textoLivre && (tipo == "codex" || !caixa) }

    /// O menu troca a conversa pelo terminal. No Claude basta a caixa ter sumido depois de já ter
    /// aparecido (`caixaVista`); no Codex, só a opção podia ser uma mensagem sua que começa com "1.".
    public func menu(tipo: String, caixaVista: Bool) -> Bool {
        tipo == "claude" ? !caixa && (opcao || caixaVista) : opcao && dica
    }

    /// O menu mora no fim do que está escrito, e não no fim da tela: numa sessão nova num painel alto, a
    /// CLI desenha em cima e o resto das linhas fica em branco (o React olhava as 24 últimas da tela e
    /// não via esse menu).
    public static func ler(_ todas: [Linha]) -> TelaDoAgente {
        let escritas = todas.lastIndex { !$0.texto.allSatisfy(\.isWhitespace) }.map { $0 + 1 } ?? 0
        let linhas = Array(todas.prefix(escritas))
        var tela = TelaDoAgente()
        tela.caixa = temCaixaVazia(linhas)
        var ponteiro = ""
        var confirma = false
        for linha in linhas.suffix(24) {
            let texto = linha.texto, baixo = texto.lowercased()
            // A revisão de hooks do Codex não tem opção numerada, mas também espera você.
            if ["press t to trust all", "enter to review hooks", "space or enter to toggle"].contains(where: baixo.contains) {
                return TelaDoAgente(caixa: tela.caixa, opcao: true, dica: true)
            }
            let entra = ["confirm", "select", "submit", "continue"].contains { baixo.contains("enter to \($0)") }
            if let escolhida = marcada(texto, comNumero: true) {
                tela.opcao = true
                tela.textoLivre = ehTextoLivre(escolhida)
                continue
            }
            if tela.opcao, entra || temEsc(baixo) { tela.dica = true }
            // Menu sem número ("❯ No, exit"): só vale com o "Enter to confirm" embaixo; o "esc to
            // interrupt" do Claude trabalhando viria logo abaixo da sua mensagem.
            if let alvo = marcada(texto, comNumero: false) { ponteiro = alvo } else if !ponteiro.isEmpty, entra { confirma = true }
        }
        if !tela.opcao, !ponteiro.isEmpty, confirma {
            tela.opcao = true
            tela.dica = true
            tela.textoLivre = ehTextoLivre(ponteiro)
        }
        return tela
    }

    private static func ehTextoLivre(_ opcao: String) -> Bool {
        let baixo = opcao.lowercased()
        return ["type something", "something else", "digite", "outra resposta"].contains(where: baixo.contains)
    }

    /// "esc" como palavra ("Esc to cancel"), não dentro de outra ("escolha", "descreva").
    private static func temEsc(_ baixo: String) -> Bool {
        baixo.split { !$0.isLetter && !$0.isNumber && $0 != "_" }.contains("esc")
    }

    /// O texto da opção marcada: "❯ 1. Yes" (com número) ou "❯ Yes" (sem).
    private static func marcada(_ linha: String, comNumero: Bool) -> String? {
        let semEspaco = linha.drop { $0.isWhitespace }
        guard let marca = semEspaco.first, (comNumero ? "❯›>▶" : "❯›▶").contains(marca) else { return nil }
        let depois = semEspaco.dropFirst()
        let resto = depois.drop { $0.isWhitespace }
        guard comNumero else { return depois.first?.isWhitespace == true && !resto.isEmpty ? String(resto) : nil }
        let numero = resto.prefix { $0.isASCII && $0.isNumber }
        let ponto = resto.dropFirst(numero.count)
        guard !numero.isEmpty, let p = ponto.first, p == "." || p == ")", ponto.dropFirst().first?.isWhitespace == true else { return nil }
        let texto = ponto.dropFirst().drop { $0.isWhitespace }
        return texto.isEmpty ? nil : String(texto)
    }

    /// Linha de traços (a borda da caixa), mesmo com o nome da sessão no meio.
    private static func ehTraco(_ texto: String) -> Bool {
        let t = texto.trimmingCharacters(in: .whitespaces)
        guard t.count >= 8, t.hasPrefix("─") else { return false }
        return Double(t.count { $0 == "─" }) / Double(t.count) > 0.6
    }

    /// A caixa do Claude no fim da tela: traços, "❯" sem nada escrito (só a dica apagada), traços.
    private static func temCaixaVazia(_ linhas: [Linha]) -> Bool {
        guard linhas.count > 1 else { return false }
        for p in stride(from: linhas.count - 1, to: 0, by: -1) {
            guard linhas[p].texto.drop(while: \.isWhitespace).hasPrefix("❯") else { continue }
            let forte = linhas[p].forte
            let resto = forte.firstIndex(of: "❯").map { forte[forte.index(after: $0)...] } ?? forte[...]
            guard ehTraco(linhas[p - 1].texto), resto.allSatisfy(\.isWhitespace) else { return false }
            return linhas[(p + 1)...].prefix(4).contains { ehTraco($0.texto) }
        }
        return false
    }
}
