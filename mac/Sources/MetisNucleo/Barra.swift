import Foundation

// A barra de entrada (etapa 6): os tipos do núcleo e as regras sem tela, de `app/src/lib/composer.ts`
// e `lib/terminals.ts`.

/// A linha de estado que o Claude manda (`Statusline`): modelo, contexto, custo.
public struct LinhaDeEstado: Codable, Sendable, Hashable {
    public struct Contexto: Codable, Sendable, Hashable {
        public var used_pct: Double?
        public var size: Int?
        public var used_tokens: Int?
    }
    public var model: String?
    public var model_id: String?
    public var effort: String?
    public var context: Contexto?
    public var cost_usd: Double?
    public var transcript: String?
}

public struct InfoDoAnexo: Codable, Sendable, Equatable {
    public var caminho: String
    public var nome: String
    public var tamanho: Int?
    public var tipo: String
}

public struct ModeloDaBarra: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var nome: String
    public var esforcos: [String]
    public var esforco_padrao: String?
    /// Opus, Fable, Sonnet… (nil no Codex).
    public var familia: String?
    /// A versão não tem ajuste de força (o Haiku 4.5).
    public var sem_forca: Bool?
    /// Só no apelido (`opus`): a versão para a qual ele aponta hoje.
    public var resolve: String?

    /// O nome numa lista: "Opus 5.5" ou, no apelido, "Opus, sempre a mais nova (hoje 5.6)".
    public var rotulo: String {
        guard let resolve else { return nome }
        let hoje = RegrasDaBarra.nomeDoModelo(resolve)
        return "\(nome), sempre a mais nova (hoje \(hoje.hasPrefix(nome + " ") ? String(hoje.dropFirst(nome.count + 1)) : hoje))"
    }
}

/// Modelos e forças da conversa, o padrão da CLI (ou do agente) e o escolhido.
public struct ModelosDaSessao: Codable, Sendable, Equatable {
    public struct Escolha: Codable, Sendable, Equatable {
        public var modelo: String?
        public var esforco: String?
        public var do_agente: Bool?
    }
    public var cli: String
    public var modelos: [ModeloDaBarra]
    public var esforcos: [String]
    public var padrao: Escolha
    /// A escolha da conversa (nil na lista pedida fora de uma conversa).
    public var atual: Escolha?
    /// A lista é a que a CLI informou (dá para dizer que uma versão não está nela).
    public var da_cli: Bool?
    /// A versão desta conversa saiu da lista.
    public var aviso: String?

    public func achar(_ id: String?) -> ModeloDaBarra? {
        guard let id, !id.isEmpty else { return nil }
        return modelos.first { $0.id == id } ?? modelos.first { RegrasDaBarra.mesmoModelo($0.id, id) }
    }

    /// A versão por extenso: o apelido aparece com a versão de hoje.
    public func nome(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "" }
        guard let m = achar(id) else { return RegrasDaBarra.nomeDoModelo(id) }
        return m.resolve.map(RegrasDaBarra.nomeDoModelo) ?? m.nome
    }

    /// Os modelos por família, na ordem da CLI (o Codex vem num grupo só).
    public var familias: [[ModeloDaBarra]] {
        var grupos: [[ModeloDaBarra]] = []
        for m in modelos {
            if let ultimo = grupos.last?.first, ultimo.familia == m.familia { grupos[grupos.count - 1].append(m) } else { grupos.append([m]) }
        }
        return grupos
    }

    /// A versão não está na lista que a CLI informou. Um nome que ela resolve sozinha (`opusplan`, o de outro provedor) não conta.
    public func foraDaLista(_ id: String) -> Bool {
        guard da_cli == true, !id.isEmpty, achar(id) == nil else { return false }
        return cli == "claude" ? id.lowercased().hasPrefix("claude-") || RegrasDaBarra.apelidos.contains(id.lowercased()) : !id.contains("/")
    }

    /// As forças que valem para um modelo (nil: o padrão).
    public func forcas(_ modelo: String?) -> [String] {
        let achado = achar(modelo ?? padrao.modelo)
        if achado?.sem_forca == true { return [] }
        return achado.flatMap { $0.esforcos.isEmpty ? nil : $0.esforcos } ?? esforcos
    }
}

/// Um comando ou skill da CLI (`/clear`, `/model`…).
public struct ComandoDaBarra: Codable, Sendable, Equatable {
    public var nome: String
    public var descricao: String
    public var origem: String

    public init(nome: String, descricao: String, origem: String) {
        self.nome = nome
        self.descricao = descricao
        self.origem = origem
    }
}

public struct TituloDeNota: Codable, Sendable, Equatable {
    public var titulo: String
    public var path: String
    public var tipo: String?
    public var projeto: String?
}

public enum RegrasDaBarra {
    /// Acima disso o núcleo recusa o upload.
    public static let maximoDoAnexo = 50 * 1024 * 1024

    public static let forcas: [(id: String, nome: String, dica: String)] = [
        ("minimal", "Mínima", "responde quase sem pensar"), ("low", "Baixa", "rápida, pensa pouco"),
        ("medium", "Média", "equilíbrio para o dia a dia"), ("high", "Alta", "pensa mais nos problemas difíceis"),
        ("xhigh", "Extra alta", "ainda mais raciocínio"), ("max", "Máxima", "o máximo de raciocínio"),
        ("ultra", "Ultra", "o máximo, dividindo a tarefa em partes"),
    ]

    public static func nomeDaForca(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "" }
        return forcas.first { $0.id == id }?.nome ?? id
    }

    public static let apelidos = ["fable", "opus", "sonnet", "haiku"]

    /// `claude-opus-5-5` → "Opus 5.5"; `opus` → "Opus"; o resto fica como está.
    public static func nomeDoModelo(_ id: String) -> String {
        if apelidos.contains(id.lowercased()) { return id.capitalized }
        guard let r = id.wholeMatch(of: /claude-([a-z]+)-(\d+)(?:-(\d{1,2}))?(?:-\d{8})?/) else { return id }
        return "\(r.1.capitalized) \(r.2)" + (r.3.map { ".\($0)" } ?? "")
    }

    /// O mesmo modelo, sem contar maiúscula, a data do lançamento nem a variação de contexto (`[1m]`).
    public static func mesmoModelo(_ a: String, _ b: String) -> Bool {
        func base(_ id: String) -> String { id.lowercased().replacing(/\[[^\]]*\]$/, with: "").replacing(/-\d{8}$/, with: "") }
        return base(a) == base(b)
    }

    /// O que os botões mostram: o que a CLI diz que está em uso; antes disso, a escolha da conversa ou o padrão.
    public static func escolha(_ s: Sessao, _ m: ModelosDaSessao?) -> (modelo: String, forca: String) {
        let linha = s.kind == "claude" ? s.statusline : nil
        let modelo = linha?.model ?? s.modelo.map { m?.nome($0) ?? nomeDoModelo($0) } ?? m?.nome(m?.padrao.modelo) ?? ""
        let escolhido = s.modelo ?? m?.padrao.modelo
        if m?.achar(linha?.model_id ?? escolhido)?.sem_forca == true { return (modelo, "") }
        return (modelo, nomeDaForca(linha?.effort ?? s.esforco ?? m?.padrao.esforco))
    }

    /// A versão escolhida não é a que responde (a CLI troca uma aposentada pela mais nova sem dizer nada), ou saiu da lista.
    public static func avisoDoModelo(_ s: Sessao, _ m: ModelosDaSessao?) -> String? {
        guard let escolhido = s.modelo else { return nil }
        if s.kind == "claude", let usando = s.statusline?.model_id, escolhido.lowercased().hasPrefix("claude-"), !mesmoModelo(escolhido, usando) {
            return "Você escolheu o \(nomeDoModelo(escolhido)), mas quem está respondendo é o \(s.statusline?.model ?? nomeDoModelo(usando))."
        }
        // O aviso é da leitura feita com esta escolha: logo depois de uma troca ele ainda é o da anterior.
        return m?.atual?.modelo == escolhido ? m?.aviso : nil
    }

    private static let extensoes: [String: String] = {
        var mapa: [String: String] = [:]
        for (tipo, lista) in [
            "imagem": "png jpg jpeg gif webp svg avif bmp heic heif tif tiff ico", "video": "mp4 mov m4v webm mkv avi mpg mpeg 3gp",
            "audio": "mp3 m4a wav aac ogg oga flac aiff aif opus", "pdf": "pdf", "planilha": "xlsx xls csv tsv numbers ods",
            "apresentacao": "ppt pptx key odp", "documento": "doc docx pages rtf odt md markdown txt",
            "compactado": "zip tar gz tgz bz2 xz rar 7z dmg",
            "codigo": "py ts tsx js jsx mjs json html css scss sh zsh rs go java rb swift kt c cc cpp h hpp yaml yml toml sql ipynb",
        ] {
            for ext in lista.split(separator: " ") { mapa[String(ext)] = tipo }
        }
        return mapa
    }()

    /// O tipo pelo nome (a mesma tabela do núcleo).
    public static func tipo(_ nome: String) -> String {
        extensoes[(nome as NSString).pathExtension.lowercased()] ?? "arquivo"
    }

    public static func tamanho(_ bytes: Int?) -> String {
        guard let bytes else { return "" }
        if bytes < 1024 { return "\(bytes) B" }
        var valor = Double(bytes) / 1024
        var i = 0
        let unidades = ["KB", "MB", "GB"]
        while valor >= 1024, i < 2 {
            valor /= 1024
            i += 1
        }
        let numero = valor < 10 ? String(format: "%.1f", valor).replacingOccurrences(of: ".", with: ",") : String(Int(valor.rounded()))
        return "\(numero) \(unidades[i])"
    }

    /// Caminho pronto para o terminal: aspas simples só quando precisa.
    public static func citar(_ caminho: String) -> String {
        let livre = !caminho.isEmpty && caminho.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "@%+=:,./~-_".unicodeScalars.contains($0))
        }
        return livre ? caminho : "'" + caminho.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// O que vai para o agente: o texto e os caminhos dos anexos numa colagem só, os caminhos no fim.
    public static func mensagem(_ texto: String, anexos: [String]) -> String {
        [texto.trimmingCharacters(in: .whitespacesAndNewlines), anexos.map(citar).joined(separator: " ")]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Tira do balão os caminhos dos anexos que já aparecem como prévia: só os do fim e os do começo.
    /// Um caminho citado no meio da frase é parte do que você escreveu e fica.
    public static func semCaminhos(_ texto: String, _ caminhos: [String]) -> String {
        let formas = caminhos.filter { !$0.isEmpty }.flatMap { ["'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'", $0] }
        guard !formas.isEmpty else { return texto }
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        var saida = limpo
        var mudou = true
        while mudou, !saida.isEmpty {
            mudou = false
            for forma in formas {
                if saida == forma { saida = "" } else if saida.hasSuffix(forma), saida.dropLast(forma.count).last?.isWhitespace == true {
                    saida = String(saida.dropLast(forma.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if saida.hasPrefix(forma), saida.dropFirst(forma.count).first?.isWhitespace == true {
                    saida = String(saida.dropFirst(forma.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                } else { continue }
                mudou = true
            }
        }
        return saida == limpo ? texto : saida
    }

    /// O que está antes do cursor pede sugestão: `/` no começo (comando) ou `@` numa palavra (nota).
    public enum Gatilho: Equatable, Sendable { case comando(String), nota(String) }

    public static func gatilho(_ antes: String) -> Gatilho? {
        if antes.hasPrefix("/"), antes.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || "_:.-".contains($0) }) {
            return .comando(String(antes.dropFirst()))
        }
        let palavra = antes[(antes.lastIndex(where: \.isWhitespace).map(antes.index(after:)) ?? antes.startIndex)...]
        guard palavra.hasPrefix("@"), palavra.count <= 61, !palavra.dropFirst().contains("@") else { return nil }
        return .nota(String(palavra.dropFirst()))
    }

    /// O igual vem primeiro, depois quem começa com o digitado, depois quem só contém.
    public static func filtrar(_ comandos: [ComandoDaBarra], _ busca: String, maximo: Int = 10) -> [ComandoDaBarra] {
        let q = busca.lowercased()
        func posto(_ c: ComandoDaBarra) -> Int {
            let nome = c.nome.dropFirst().lowercased()
            return nome == q ? 0 : nome.hasPrefix(q) ? 1 : 2
        }
        return Array(comandos.filter { q.isEmpty || $0.nome.dropFirst().lowercased().contains(q) }.enumerated()
            .sorted { (posto($0.element), $0.offset) < (posto($1.element), $1.offset) }.map(\.element).prefix(maximo))
    }
}

/// O áudio do ditado: PCM em ponto flutuante → WAV de 16 bits, mono, o formato que o Whisper do núcleo lê.
public enum WAV {
    public static let taxa = 16_000

    public static func montar(_ amostras: [Float], taxa: Int = WAV.taxa) -> Data {
        var d = Data(capacity: 44 + amostras.count * 2)
        func texto(_ s: String) { d.append(contentsOf: s.utf8) }
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        texto("RIFF"); u32(36 + amostras.count * 2); texto("WAVEfmt "); u32(16); u16(1); u16(1)
        u32(taxa); u32(taxa * 2); u16(2); u16(16); texto("data"); u32(amostras.count * 2)
        for a in amostras {
            let s = max(-1, min(1, a))
            withUnsafeBytes(of: Int16(s < 0 ? s * 32768 : s * 32767).littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }
}

extension Formato {
    /// 950, 12,3k, 1,2M (o `tokens` do format.ts).
    public static func tokens(_ n: Int?) -> String {
        guard let n else { return "–" }
        for (corte, letra) in [(1_000_000_000, "B"), (1_000_000, "M"), (1_000, "k")] where n >= corte {
            let v = Double(n) / Double(corte)
            return (v >= 100 ? String(Int(v.rounded())) : umaCasa(v)) + letra
        }
        return "\(n)"
    }

    public static func dolar(_ v: Double) -> String {
        "US$ " + String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
    }
}

extension Nucleo {
    /// `atualizar`: pergunta de novo à CLI quais versões ela tem.
    public func modelos(_ id: String, atualizar: Bool = false) async throws -> ModelosDaSessao {
        try await get("/sessions/\(Nucleo.codificar(id))/modelos" + (atualizar ? "?atualizar=true" : ""))
    }

    /// Os modelos de uma CLI fora de uma conversa (conta vazia: a em uso).
    public func modelos(cli: String, conta: String = "") async throws -> ModelosDaSessao {
        try await get("/modelos/\(Nucleo.codificar(cli))" + (conta.isEmpty ? "" : "?conta=\(Nucleo.codificar(conta))"))
    }

    /// Troca o modelo e a força (nil: o padrão). O núcleo reabre a mesma conversa; a sessão nova toma o lugar desta.
    public func ajustar(_ id: String, modelo: String?, esforco: String?) async throws -> (sessao: Sessao, reabriu: Bool) {
        struct R: Decodable { var sessao: Sessao; var reabriu: Bool }
        let r = try await enviar("POST", "/sessions/\(Nucleo.codificar(id))/ajustes",
                                 json: ["modelo": modelo ?? NSNull(), "esforco": esforco ?? NSNull()], como: R.self)
        return (r.sessao, r.reabriu)
    }

    public func comandos(_ id: String) async throws -> [ComandoDaBarra] {
        struct R: Decodable { var comandos: [ComandoDaBarra] }
        return try await get("/sessions/\(Nucleo.codificar(id))/barra", como: R.self).comandos
    }

    public func notas(_ busca: String, limite: Int = 8) async throws -> [TituloDeNota] {
        var p = URLComponents()
        p.queryItems = [.init(name: "q", value: busca), .init(name: "limite", value: String(limite))]
        return try await get("/brain/titulos?\(p.percentEncodedQuery ?? "")")
    }

    public func pastaDoBrain() async throws -> String {
        struct R: Decodable { var vault: String }
        return try await get("/brain/status", como: R.self).vault
    }

    /// Sobe um anexo para a pasta de anexos do núcleo; o agente recebe o caminho.
    public func subir(_ dados: Data, nome: String) async throws -> InfoDoAnexo {
        var p = pedido("POST", "/attachments?name=\(Nucleo.codificar(nome))", corpo: dados)
        p.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        p.timeoutInterval = 60
        return try JSONDecoder().decode(InfoDoAnexo.self, from: try await enviar(p))
    }

    public func anexo(_ caminho: String) async throws -> InfoDoAnexo {
        var p = URLComponents()
        p.queryItems = [.init(name: "caminho", value: caminho)]
        return try await get("/anexos/info?\(p.percentEncodedQuery ?? "")")
    }

    public func miniatura(_ caminho: String, tamanho: Int = 192) -> URL? {
        endereco("/anexos/miniatura", query: ["caminho": caminho, "tamanho": String(tamanho)])
    }

    public func prepararVoz() async throws { try await enviar("POST", "/voice/prepare") }

    public func transcrever(_ wav: Data, lingua: String = "pt") async throws -> String {
        struct R: Decodable { var text: String }
        var p = pedido("POST", "/voice/transcribe?language=\(lingua)", corpo: wav)
        p.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        p.timeoutInterval = 300  // no i9, cinco minutos de fala levam um bom tempo
        return try JSONDecoder().decode(R.self, from: try await enviar(p)).text
    }
}
