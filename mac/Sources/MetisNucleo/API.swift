import Foundation

// Os formatos do núcleo que a base do app usa, portados à mão de `app/src/types.ts` (F1). O
// OpenAPI do FastAPI não serve para gerar o cliente: das 335 rotas do núcleo, nenhuma declara o tipo
// da resposta (todas devolvem `dict`), então só os corpos de pedido sairiam tipados. Regra: cada tela
// porta só o que usa, com os campos novos opcionais, e o decodificador ignora o resto.

/// Um agente da galeria (`Agent`). A base mostra a Equipe: nome, cor e sprite.
public struct Agente: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var description: String?
    public var cli: String?
    public var color: String?
    public var sprite: Bool?
    public var updated_at: Double?
    /// `trabalho` ou `estudo` (v1.5.0).
    public var tipo: String?
    /// Os estados com pose pintada própria (v1.12.0) e a pasta em que ele abre.
    public var poses: [String]?
    public var folder: String?
    /// O modelo do agente (vazio: o padrão da CLI).
    public var model: String?
    /// As contas da central que ele usa: vazio, todas; `nenhum`; ou os ids separados por vírgula.
    public var connectors: String?
    /// Etapa 9a: a dor que ele resolve, a conta da CLI, o papel e o que vai na linha de comando.
    public var pain: String?
    public var account: String?
    public var prompt: String?
    public var args: String?
    public var env: String?
    public var command: String?
    /// Quadros da sprite antiga em pixel art (0 ou 1: um quadro só).
    public var sprite_frames: Int?
    /// Os efeitos vivos em volta da sprite (v1.13.0), a cor (vazia: automática) e a força.
    public var effects: [String]?
    public var effect_color: String?
    public var effect_strength: String?

    public init(id: String, name: String, color: String? = nil, sprite: Bool? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.sprite = sprite
    }
}

/// Um projeto da MÊTIS (`Project`): um repositório cadastrado.
public struct Projeto: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var path: String

    public init(id: String, name: String, path: String) {
        self.id = id
        self.name = name
        self.path = path
    }
}

/// Fixados, apelidos e cores da barra lateral (`SidebarState`, `~/.harness/barra.json`).
public struct BarraLateral: Codable, Sendable, Equatable {
    public var fixados: [String]
    public var nomes: [String: String]
    public var cores: [String: String]

    public init(fixados: [String] = [], nomes: [String: String] = [:], cores: [String: String] = [:]) {
        self.fixados = fixados
        self.nomes = nomes
        self.cores = cores
    }
}

/// Uma janela de uso do plano (`RateWindow`).
public struct JanelaDeUso: Codable, Sendable, Equatable {
    public var used_pct: Double?
    public var resets_at: Double?
}

/// Limites do plano de uma conta (`AccountLimits`).
public struct LimitesDaConta: Codable, Sendable, Equatable {
    public var five_hour: JanelaDeUso?
    public var seven_day: JanelaDeUso?
    public var plan: String?
    public var updated_at: Double?
}

/// Contas de uma CLI (`Accounts[provider]`): a em uso e a lista (a base só usa a em uso).
public struct ContasDaCLI: Codable, Sendable, Equatable {
    public var active: String
    public var accounts: [ContaDaCLI]?
}

/// Um perfil no registro (`MetisProfile`).
public struct PerfilDoNucleo: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var nome: String
    public var pasta: String
    public var porta: Int
    public var vault: String?
}

/// `GET /perfis` (`ProfilesState`): o ativo no registro, o deste núcleo e se a pasta veio do ambiente.
public struct EstadoDosPerfis: Codable, Sendable, Equatable {
    public var ativo: String
    public var atual: String
    public var perfis: [PerfilDoNucleo]
    public var travado: Bool
}

/// A4: uma entrada do CHANGELOG.md entre a versão em uso e a nova (`Novidade`).
public struct Novidade: Codable, Sendable, Equatable, Identifiable {
    public var versao: String
    public var titulo: String
    public var texto: String
    public var id: String { versao }

    public init(versao: String, titulo: String, texto: String) {
        self.versao = versao
        self.titulo = titulo
        self.texto = texto
    }
}

/// A4: a troca de versão (`Aplicar`, `<dados>/aplicar.json` e `GET /sistema/aplicar`).
public struct Aplicar: Codable, Sendable, Equatable {
    public struct Nativa: Codable, Sendable, Equatable {
        public var app: String?
        public var janela: Int?
        public var trocar: Bool?
        public var erro: String?
    }

    /// `aplicando`, `aplicada`, `voltou` ou `parou`.
    public var estado: String?
    /// `preparando`, `trocando`, `reiniciando`, `religando`, `abrindo`, `voltando` ou `pronta`.
    public var passo: String?
    /// `ocioso`, `abertura`, `agora` ou `voltar`.
    public var gatilho: String?
    public var de: String?
    public var para: String?
    public var voltar: Bool?
    public var erro: String?
    public var visto: Bool?
    public var novidades: [Novidade]?
    /// O pid da janela de hoje que o ajudante espera fechar.
    public var janela: Int?
    /// F1: o que a troca faz com a MÊTIS nativa (o app dela trocado ou não, a janela aberta).
    public var nativa: Nativa?
    /// Só no GET: um ajudante trabalhando agora, os minutos sem atividade e o que segura.
    public var rodando: Bool?
    public var ocioso_min: Int?
    public var segura: [String]?
    /// Só no GET, desde a F1: os clientes que o núcleo distingue (`nativa` quando ele separa a janela
    /// da MÊTIS nativa da do app atual). Sem `nativa`, a nativa não se apresenta nem pede troca.
    public var clientes: [String]?

    public init(estado: String? = nil, passo: String? = nil, gatilho: String? = nil, de: String? = nil, para: String? = nil,
                voltar: Bool? = nil, erro: String? = nil, visto: Bool? = nil, novidades: [Novidade]? = nil, nativa: Nativa? = nil) {
        self.estado = estado
        self.passo = passo
        self.gatilho = gatilho
        self.de = de
        self.para = para
        self.voltar = voltar
        self.erro = erro
        self.visto = visto
        self.novidades = novidades
        self.nativa = nativa
    }
}

/// A4: a resposta do `POST /sistema/aplicar`.
public struct RespostaAplicar: Codable, Sendable, Equatable {
    public var aplicando: Bool
    public var versao: String?
    public var motivos: [String]
    public var aplicar: Aplicar?
}

/// `GET /sistema/versao`: a versão em uso, se é a instalada, e a nova (com a preparação dela).
public struct InfoVersao: Codable, Sendable, Equatable {
    public struct Preparo: Codable, Sendable, Equatable {
        public var versao: String?
        public var estado: String?
        public var passo: String?
        public var erro: String?
        public var log: String?
    }
    public struct Anterior: Codable, Sendable, Equatable {
        public var versao: String
        public var pronta: Bool
    }
    public var versao: String
    public var instalada: Bool
    public var tag: String?
    public var nova: String?
    public var preparo: Preparo?
    public var preparando: Bool?
    public var anterior: Anterior?
    public var ocioso_min: Int?
    public var pasta: String?
    public var repositorio: String?
    public var ultima: String?
}

/// `GET /ajustes`: os ajustes que moram no núcleo e valem para os dois apps.
public struct Ajustes: Codable, Sendable, Equatable {
    public struct Avisos: Codable, Sendable, Equatable {
        public var terminou: Bool
        public var espera: Bool
        public var aprovacao: Bool
        public var erro: Bool
        public var som: Bool
        /// De 0 a 1 (o sino da janela).
        public var volume: Double?
        public var silencio: Bool
    }
    public var avisos: Avisos?
    public var tema: String?
    public var atualizar_ocioso_min: Int?
    /// F2: o tema do terminal (o do Ghostty), o mesmo da MÊTIS atual; nil: as cores do tema da janela.
    public var tema_terminal: TemaDoTerminal?
    /// Minutos parado até o agente hibernar (0: nunca).
    public var hibernar_min: Int?
    /// F2: quem atende o navegador dos agentes (`atual` ou `nativa`).
    public var navegador_app: String?
    /// Etapa 7c: as receitas do que o agente faz no git, quem abre quando não há agente e o editor externo.
    public var receita_commit: String?
    public var receita_commit_marcado: String?
    public var receita_pr: String?
    public var agente_git: String?
    public var editor_externo: String?
    /// Etapa 7d: como as CLIs abrem (`padrao`, `manual`, `auto` ou `yolo`), a confiança nas pastas da MÊTIS, o Mac
    /// acordado (`nunca`, `agente` ou `sempre`) e onde o agente abre (`conversa` ou `terminal`).
    public var permissao_claude: String?
    public var permissao_codex: String?
    public var confiar_pastas: Bool?
    public var manter_acordado: String?
    public var vista_agente: String?
}

/// Um tema feito por prompt ou importado (`GET /temas-app`).
public struct TemaDoNucleo: Codable, Sendable, Equatable {
    public var id: String
    public var nome: String
    public var base: String
    public var cores: [String: String?]
    /// `prompt`, `vscode` ou `obsidian`; de onde saiu; e o que a MÊTIS corrigiu no contraste.
    public var origem: String?
    public var fonte: String?
    public var ajustes: [String]?
}

/// O aviso do Mac pronto no núcleo (`MacNoticeText`, v1.16.0).
public struct TextoDoAviso: Codable, Sendable, Equatable {
    public var titulo: String
    public var subtitulo: String?
    public var texto: String?

    public init(titulo: String, subtitulo: String? = nil, texto: String? = nil) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        self.texto = texto
    }
}

/// Contas de uma CLI com a lista (`Accounts[provider]`): para retomar a conversa na conta dela.
public struct ContaDaCLI: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var dir: String?
}

/// Uma aprovação pendente (`Approval`): só o que o aviso usa.
public struct Aprovacao: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var tool: String?
    public var account: String?
    /// Etapa 7a: quem pede, de que sessão, o que vai fazer e quando pediu.
    public var session: String?
    public var who: String?
    public var summary: String?
    public var created: Double?

    public init(id: String, tool: String? = nil, account: String? = nil, session: String? = nil, who: String? = nil, summary: String? = nil, created: Double? = nil) {
        self.id = id
        self.tool = tool
        self.account = account
        self.session = session
        self.who = who
        self.summary = summary
        self.created = created
    }
}
