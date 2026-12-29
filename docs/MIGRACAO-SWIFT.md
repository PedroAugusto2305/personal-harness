# MÊTIS em Swift e SwiftUI: viabilidade e plano de migração

> Tarefa do kanban do Pedro (id 3b1a1870, coluna Auto): analisar se vale migrar a MÊTIS para Swift e SwiftUI, como e em que ordem. **Atualizado em:** 2026-12-09, sobre a `v1.15.0`.
> Só análise e plano: nenhum código do app mudou.
> **Decidido pelo Pedro (2026-12-09):**
> - **Estratégia:** a MÊTIS atual continua em uso e recebendo atualizações na arquitetura de hoje, cada uma registrada neste plano (seção 9), enquanto uma MÊTIS nova em Swift e SwiftUI é construída do zero, em paralelo, sobre o mesmo núcleo.
> - **Atualização:** a versão nova é lançada sem mão, preparada em segundo plano e aplicada sozinha quando nenhum agente está trabalhando ou na próxima abertura, com uma tela de novidades, e os terminais sobrevivem ao reinício do núcleo (seção 10).
> - **Build:** no próprio Mac enquanto só o Pedro usa; o build pelo GitHub fica no radar (seção 10.6).

---

> **A troca (F5) foi feita na v2.0.0, em 2026-12-29.** A MÊTIS é o app em Swift de [`mac/`](../mac/README.md); o Tauri, o Rust e a tela React saíram do repositório. O que ficou diferente deste plano: não há ilhas web (o editor, a conversa e o editor do Brain são nativos; a F6 deixa de existir), o app é montado pelo SwiftPM (`mac/scripts/montar.sh`) e não pelo `xcodebuild`, e a regra dos dois apps abertos (dono da sessão e do navegador) saiu junto com o app antigo. O Pedro escolheu trocar já e testar no uso, sem a semana com os dois lado a lado; a 1.21.3, a última em Tauri, fica montada para a volta em Ajustes → Sobre. O núcleo em Swift (F7) segue como decisão separada. O texto abaixo é o plano como foi escrito.

## 0. Resumo para decidir

**Plano: duas MÊTIS em paralelo sobre o mesmo núcleo.** A atual (Tauri + React) segue sendo a do dia a dia e continua evoluindo. A nova nasce do zero em Swift e SwiftUI como outro cliente do mesmo núcleo Python, tela por tela, e assume o lugar da atual quando cobrir o uso de todo dia. **O "do zero" vale para o app, não para o núcleo:** o núcleo continua em Python e compartilhado, e migrar o núcleo é outra decisão, só depois da troca. Antes de tudo, uma prova de 2 a 4 dias decide se segue (F0).

| Pergunta | Resposta curta |
|---|---|
| Dá para fazer? | Sim. Quase tudo tem equivalente nativo ou biblioteca Swift madura. Cinco peças não têm (seção 3) e ficam como "ilhas web" num `WKWebView` ou no núcleo |
| Vale a pena? | Sim para a casca e as telas: a tela web é hoje quem mais gasta memória e CPU (seção 1.4), e boa parte dos incidentes do projeto são manias do WebKit dentro do Tauri. Não agora para o núcleo: seriam 33 mil linhas reescritas sem ganho de arquitetura |
| Completa ou por etapas? | O app novo é construído por etapas, em paralelo, e a troca acontece de uma vez, quando ele cobrir o uso (F5). A MÊTIS atual nunca para |
| Por que o núcleo fica compartilhado? | Porque é o que torna o paralelo possível: o que cada atualização põe no núcleo já chega pronto para o app novo, e só a parte visual se repete. Com o núcleo refeito junto, o Swift perseguiria um alvo que anda mais rápido que ele |
| O que fica fora do Swift? | O núcleo em Python (por enquanto), o editor de código (Monaco), o editor de notas, o Mermaid e os artefatos, que são web por natureza. As CLIs dos agentes (Claude Code em Node, Codex em Rust) e o `notebooklm-py` nunca foram e nunca serão Swift |
| Quanto custa? | Fases 0 a 5 (app novo inteiro e troca, núcleo em Python): **26 a 48 dias de trabalho ativo**, mais **20 a 40%** de trabalho repetido pelas atualizações que entrarem na MÊTIS atual durante o paralelo: **cerca de 30 a 65 dias ativos, 3 a 5,5 meses** no ritmo de dezembro. Somada a trilha de atualização (7 a 12 dias, seção 10): **37 a 77 dias ativos, cerca de 3,5 a 6,5 meses**. O núcleo em Swift, se um dia for decidido: mais 15 a 30 dias |
| Como a MÊTIS atual segue no ar? | Ela não é tocada: continua instalada, em uso e recebendo atualizações. O app novo é instalado ao lado, com outro nome, e se liga ao mesmo núcleo, aos mesmos dados (`~/.harness`) e aos mesmos terminais (seção 5) |
| E a atualização da MÊTIS? | Passa a ser sem mão: a versão nova é lançada, montada e testada em segundo plano e se aplica sozinha quando nenhum agente está trabalhando ou na próxima abertura, com uma tela de novidades; os terminais sobrevivem ao reinício do núcleo. É uma trilha à parte, de 7 a 12 dias ativos, que entra já na MÊTIS atual (seção 10) |

**"100% Apple" de verdade não existe aqui**, e vale saber disso antes de decidir: as CLIs dos agentes, o git, o `notebooklm-py` e o conteúdo dos artefatos continuam fora do mundo Swift em qualquer cenário. O ganho real é trocar três linguagens e três cadeias de build (TypeScript/npm, Rust/cargo, Python/uv) por duas (Swift/Xcode e Python/uv), com a tela nativa.

---

## 1. Como a MÊTIS é hoje

### 1.1 Peças e tamanho

```mermaid
flowchart LR
  subgraph App["MÊTIS.app (Tauri 2)"]
    R["Casca em Rust<br/>1,4 mil linhas<br/>janela, navegador, avisos, atalho"]
    W["Tela React 19 + TS no WKWebView<br/>49 mil linhas, 93 componentes<br/>xterm.js, Monaco, CodeMirror, Mermaid, d3-force"]
  end
  subgraph Core["Núcleo Python (FastAPI, processo próprio)"]
    API["322 rotas HTTP + 1 WebSocket (PTY)<br/>33 mil linhas, 68 módulos"]
    PTY["Terminais PTY<br/>claude · codex · qualquer CLI"]
    MCP["Central de MCP<br/>(JSON-RPC por HTTP, aprovação)"]
    BR["Motor do Brain<br/>SQLite + model2vec"]
    VOZ["Whisper local"]
  end
  CLI["comando metis<br/>(Python, fala com o núcleo por HTTP)"]
  HK["hooks e statusline<br/>relay.sh (curl)"]
  W -- "HTTP/WS 127.0.0.1 + token" --> API
  R -- "sobe e acha o núcleo<br/>runtime.json" --> API
  CLI --> API
  HK --> API
  PTY --> AG["Claude Code / Codex"]
  AG -- "MCP por HTTP" --> MCP
  BR --> V[("~/Documents/Brain")]
```

| Camada | Tecnologia | Tamanho | O que faz |
|---|---|---|---|
| Casca nativa | Tauri 2 + Rust (`objc2` para falar com o AppKit e o WebKit) | 1.425 linhas | Janela com moldura transparente, sobe ou acha o núcleo, PATH do shell de login, atalho global ⌥Espaço (captura), navegador embutido (WebKit filho da janela: foto, cookies por perfil, user agent, zoom, downloads, modo de design por `metis://`), avisos pela Central de Notificações (e o `harness --aviso` com a janela fechada), seletor de pasta, menu Editar nativo (colar), troca de perfil |
| Tela | React 19, TypeScript, Vite, React Aria, xterm.js 6, Monaco, CodeMirror 6, Mermaid 12, d3-force, marked + DOMPurify | 49.001 linhas | Todas as telas: Início, Projetos, Kanban (cartão, lote), Quadros, Brain (notas, grafo, editor), Agentes (Templo, sprites, efeitos vivos, estúdio), Estudo, Automações (canvas), Conectores, Ajustes, Terminais (abas, divisão, conversa desenhada, barra de entrada), Git, Artefatos, captura rápida, ⌘K |
| Núcleo | Python 3.12+, FastAPI, uvicorn, httpx, keyring, Pillow, faster-whisper, model2vec | 33.223 linhas, 322 rotas | Dono dos terminais (sobrevive à janela), sessões e hibernação, conversa lida do transcript, statusline e hooks, contas e cota, uso dos modelos, central de MCP e conectores (OAuth, Keychain, ClickUp, Slack, Google), Brain (índice, busca por significado, precedentes, sugestões), kanban e coluna Auto com lote, rotinas e automações (motor, importação do n8n), estudo e NotebookLM, sprites pelo Codex, git e GitHub, artefatos, perfis e backup, temas, voz |
| Comando `metis` | Python (mesmo pacote) | 801 linhas | O que os agentes e o Pedro usam no terminal; fala com o núcleo por HTTP |
| Build e instalação | `instalar.sh`: uv + Node 22 + Rust + Xcode CLT | — | Compila tudo a partir do git; cópia por versão em `~/.harness/versoes`; `metis atualizar` |
| Testes | pytest (68 arquivos no núcleo), um teste de Node no app | — | O núcleo é bem coberto; a tela quase não tem teste automático |

### 1.2 Onde está o "remendo"

O diagnóstico do Pedro (parece remendado) tem base, mas a costura não está onde parece:

- **A fronteira tela ↔ núcleo é limpa.** HTTP e WebSocket em `127.0.0.1` com token, núcleo em processo próprio. Essa separação **não é remendo, é requisito**: é ela que deixa os agentes vivos com a janela fechada, e é por ela que o `metis`, os hooks e a central de MCP falam com a MÊTIS. Num app 100% Swift ela continuaria existindo (app + processo de fundo + CLI), só que em Swift.
- **O remendo de verdade está na tela dentro do WebKit.** O Brain registra uma série de manias do WKWebView que custaram tempo: colar só funciona pelo comando nativo e não pelo JavaScript; print colado que chega em AVIF com nome de PNG; o menu de contexto do WebKit que teve de ser substituído; o `<select>` que abre por baixo do navegador embutido (a página dele é uma janela do macOS por cima da tela); a aba do NotebookLM em branco por causa do rótulo do webview; o app que fechava sozinho com `panic = abort` no protocolo do Tauri; o fundo preto do xterm 6. O navegador embutido depende do recurso `unstable` do Tauri e de pontes `objc2` escritas à mão.
- **Três linguagens e três cadeias de build** para instalar: a primeira instalação compila Rust e o pacote web e "demora vários minutos num Mac Intel".

### 1.3 Restrições que pesam na decisão

- **Mac Intel.** O Mac do Pedro é um i9 (x86_64, 32 GB) no macOS 26.7.1. O macOS 26 Tahoe é o último que roda em Intel; o 27 só em Apple Silicon ([TechRadar](https://www.techradar.com/computing/mac-os/its-official-your-intel-mac-wont-get-macos-27-with-macos-tahoe-26-marking-the-end-of-an-era)). Consequências: alvo mínimo macOS 26 serve (é a única máquina), o app em Swift roda igual quando ele trocar de Mac, mas recursos de IA da Apple que exigem Apple Silicon (WhisperKit, Foundation Models) não servem hoje.
- **Quem programa são os agentes.** O app inteiro (82 mil linhas) foi feito entre 07/11 e 09/12, em cerca de 14 dias com commits. Esse ritmo depende de os agentes serem muito bons em TypeScript/React e Python e de validarem a tela no Chrome (`dev-web.sh`, `medir:telas`). Em SwiftUI no macOS eles são mais fracos, cada ciclo passa por compilação (lenta no Intel) e a tela não abre no Chrome.
- **A revisão do Pedro é pelo Chrome**, na tela em `127.0.0.1` (pedido dele, registrado também na tarefa dos artefatos). Tela nativa não abre no Chrome. **Essa é a maior troca de hábito da migração** e precisa do OK dele (seção 8).
- **Uma pessoa mantém.** Menos peças móveis vale mais que a arquitetura ideal.

### 1.4 Medida rápida (2026-12-09, MÊTIS 1.15.0 aberta, com este agente rodando num terminal dela)

| Processo | Memória | CPU (amostra de 6 s) |
|---|---|---|
| WebKit da tela (WebContent) | 430 a 700 MB | ~18% |
| WebKit GPU | 107 a 355 MB | ~5% |
| Casca Tauri (`harness`) | 47 a 120 MB | ~5% |
| Núcleo Python | 106 a 219 MB | ~2% |

**Leitura:** quem pesa é a tela web, não o núcleo. Mas é **uma amostra só**, e parte desse custo pode ser animação (efeitos vivos das sprites, balões) ou o xterm desenhando a saída deste agente, que também custariam em SwiftUI se feitas do mesmo jeito. Antes de usar desempenho como argumento, a fase 0 mede com o Instrumentos e com o painel de tempo do Safari quem gasta (seção 6, F0).

---

## 2. Mapa: cada parte e o equivalente em Swift/SwiftUI

Legenda: ✅ nativo direto (framework da Apple) · 📦 biblioteca Swift madura · 🧩 sem equivalente direto (ver seção 3) · 🐍 fica no núcleo Python

### 2.1 Casca e integração com o macOS

| Parte de hoje | Equivalente em Swift | Tipo | Observação |
|---|---|---|---|
| Janela Tauri com moldura transparente e botões do sistema | `NSWindow` com `titlebarAppearsTransparent` + SwiftUI (`WindowGroup`, `.windowStyle(.hiddenTitleBar)`) | ✅ | Mais simples que hoje |
| Subir/achar o núcleo, `runtime.json`, token, reiniciar, PATH do shell de login | `Process`, `FileManager`, `URLSession` | ✅ | Porta direta das ~300 linhas de Rust |
| Atalho global ⌥Espaço e janela de captura | `NSPanel` flutuante + atalho global (Carbon `RegisterEventHotKey` ou o pacote KeyboardShortcuts) | ✅/📦 | Pode virar também item na barra de menus (`MenuBarExtra`) |
| Avisos nativos e `--aviso` com a janela fechada | `UserNotifications` | ✅ | Hoje é `objc2` dentro do Rust; em Swift é o caminho natural |
| Seletor de pasta | `NSOpenPanel` / `.fileImporter` | ✅ | |
| Menu Editar, colar, menu de contexto | Menus do AppKit/SwiftUI (`.commands`, `.contextMenu`) | ✅ | Some a classe inteira de problemas de colar do WebKit |
| Zoom da janela | Escala por fonte dinâmica dos tokens | ✅ | |
| Navegador embutido (abas, foto, cookies por perfil, user agent, zoom, downloads, modo de design) | `WKWebView` (ou `WebView`/`WebPage` do WebKit para SwiftUI, novo no macOS 26), `WKWebsiteDataStore(forIdentifier:)` por perfil, `takeSnapshot`, `WKDownloadDelegate`. Feito na F2 com o `WKWebView` do AppKit e o mesmo `browser.js` da casca Tauri, que segue falando por `metis://` (a aba cancela a navegação e lê o pedido): um `WKScriptMessageHandler` exporia uma porta a toda página e obrigaria a manter dois scripts | ✅ | **Ganho grande:** deixa de ser uma janela por cima da tela; vira uma view normal no layout, e o problema do menu que abre por baixo acaba |
| Ponte do navegador para os agentes (`navegador_*` do MCP) | `evaluateJavaScript`, `callAsyncJavaScript` | ✅ | O núcleo continua dono do protocolo (`browser_bridge.py`); o app só executa |
| Captura rápida, ⌘K | SwiftUI + `NSPanel` | ✅ | |
| Instalação e atualização | `xcodebuild` no lugar de `cargo` + `npm`, dentro da atualização sem mão da seção 10 | ✅ | Remove Rust da instalação; Node só enquanto houver ilha web |

### 2.2 Telas

| Tela / peça | Equivalente | Tipo | Observação |
|---|---|---|---|
| Barra lateral, Equipe, navegação | `NavigationSplitView`, `List`, `@Observable` | ✅ | |
| Tema por tokens e **tema criado por prompt** | Tokens em JSON lidos pelo app (cores, raios, espaços, fontes) num `Environment` | ✅ | O agente passa a gerar JSON de tokens em vez de variáveis CSS; a checagem de contraste vai para Swift ou fica no núcleo |
| Fontes (Geist, Geist Mono, Bricolage, Pixelify) | Fontes no bundle (`ATSApplicationFontsPath`) | ✅ | |
| Ícones Phosphor | Phosphor tem pacote Swift; ou SF Symbols | 📦/✅ | Trocar para SF Symbols muda a cara; decidir com o Pedro |
| Início (ágora, Entrada com aprovações e perguntas) | `List`, `ScrollView`, `Grid` | ✅ | |
| Kanban, cartão aberto estilo ClickUp, lote, ⌘K | `LazyHStack` de colunas, `.draggable`/`.dropDestination`, `Form`, `Inspector` | ✅ | Arrastar-e-soltar é nativo e melhor que no web |
| Projetos e roadmap | `List`, `TextEditor` | ✅ | |
| Conectores, Ajustes, Contas e uso (com gráfico) | `Form`, `Table`, Swift Charts | ✅ | Swift Charts substitui os gráficos à mão |
| Agentes: Templo, sprites animadas por estado, câmera, ficha | SwiftUI `Canvas` + `TimelineView`, ou SpriteKit (`SpriteView`) | ✅ | |
| Efeitos vivos (raios, aura, faíscas, brilho pelo contorno) | Shaders Metal no SwiftUI (`.layerEffect`, `.colorEffect`, macOS 14+) ou partículas do SpriteKit | ✅ | Provável ganho visual e de CPU; é reescrever 750 linhas de efeitos |
| Estúdio da sprite e chat do GPT | SwiftUI + o mesmo endpoint do núcleo | ✅ | |
| Estudo (cronograma, aula, "o que você sabe", Pomodoro) | SwiftUI | ✅ | A aba do NotebookLM é um `WKWebView` |
| Brain: árvore, nota, vizinhança | `OutlineGroup`, `List` | ✅ | |
| Brain: **grafo** (d3-force) | Pacote Grape (grafo de forças em SwiftUI) ou simulação própria num `Canvas` | 📦 | Grape existe em dois repositórios e a manutenção não está clara; a simulação de forças é pequena para escrever à mão |
| Brain: **editor de nota** (CodeMirror com `[[links]]`, callouts, prévia viva) | — | 🧩 | Seção 3 |
| Quadros e **Automações** (canvas de nós com ligações, pan e zoom) | SwiftUI `Canvas` + gestos, feito à mão | 🧩 | Seção 3 |
| Terminais: abas, divisão, layouts, terminal flutuante, hibernação | `HSplitView`/`VSplitView` ou divisão própria, `TabView` | ✅ | |
| **Terminal** (xterm.js) | SwiftTerm ou libghostty | 📦/🧩 | Seção 3, o ponto mais crítico |
| **Conversa desenhada** (Markdown, código colorido, Mermaid, diffs, imagens, ferramentas agrupadas) | Textual / MarkdownUI + ilha web para Mermaid | 🧩 | Seção 3 |
| Barra de entrada (voz, anexo com prévia, modelo e força, `@nota`, `/comando`) | `TextEditor`, `.onDrop`, `NSPasteboard`, `QuickLookThumbnailing` | ✅ | Colar imagem do sistema vira nativo (acaba o AVIF com nome de PNG) |
| Barra de status | SwiftUI | ✅ | |
| Git (diff com notas por linha, commit, PR) | SwiftUI `List` com linhas do diff | ✅ | O diff vem pronto do núcleo |
| **Editor de código** (Monaco) | — | 🧩 | Seção 3 |
| Visualizador de PDF, imagem, Markdown | PDFKit, `Image`, Quick Look | ✅ | |
| **Artefatos** (HTML rodando isolado) | `WKWebView` com `WKWebsiteDataStore.nonPersistent()` | ✅ (é web por natureza) | Mais isolado que o iframe de hoje |

### 2.3 Núcleo (se um dia for para Swift)

| Parte | Equivalente em Swift | Tipo | Observação |
|---|---|---|---|
| Servidor HTTP + WebSocket (FastAPI/uvicorn, 322 rotas) | Hummingbird 2 + hummingbird-websocket, ou Vapor (ambos sobre o SwiftNIO, que é da Apple) | 📦 | Não há servidor HTTP de alto nível nos frameworks da Apple |
| PTY por sessão (`subprocess` + `TIOCSCTTY`, modos DEC, colagem entre marcas, backlog de 2 MB) | `posix_spawn` + `openpty` + `DispatchSource` | ✅ | Porta de 310 linhas, mas com todo o aprendizado embutido (TCSAFLUSH, corte em 1024 bytes, modo cru). Risco de regressão alto |
| Conversa lida do transcript JSONL | `Codable` + leitura incremental | ✅ | 1.000 linhas de regras sobre o formato das CLIs |
| Central de MCP (JSON-RPC escrito à mão) | Porta direta ou o SDK oficial `modelcontextprotocol/swift-sdk` (0.12.x, antes da 1.0) | ✅/📦 | |
| Conectores, OAuth, Keychain | `URLSession`, `ASWebAuthenticationSession`, `Security` | ✅ | O Keychain fica mais natural que pelo `keyring` |
| Brain: índice e SQLite | GRDB.swift ou SQLite3 direto | 📦/✅ | |
| Brain: busca por significado (model2vec, potion-multilingual) | Sem pacote Swift; reimplementar (tokenizador + tabela de vetores + média) ou `NLContextualEmbedding` | 🧩 | Trocar de modelo obriga a refazer os vetores e muda a qualidade das sugestões |
| Voz (faster-whisper "small") | `SpeechTranscriber` (macOS 26, português na lista de estreia; **rodar no Intel não está confirmado**) ou whisper.cpp por um pacote Swift | 🧩 | WhisperKit não roda em Intel |
| Sprites: recorte com Pillow | Core Image / vImage | ✅ | |
| Cookies do Chrome (já usa CommonCrypto) | `CommonCrypto`, `Security` | ✅ | |
| Motor de automações, importação do n8n, kanban Auto, lote, rotinas, estudo, git | Lógica pura | ✅ | Muito volume, nenhuma dificuldade técnica; tudo depende de reescrever os 68 arquivos de teste |
| NotebookLM (`notebooklm-py`) | Continua um processo externo em Python | 🐍 | Nunca será Swift |
| Comando `metis` | Swift Argument Parser | 📦 | |

---

## 3. Pontos sem equivalente nativo direto

| # | Peça | Alternativa | Risco | Proposta |
|---|---|---|---|---|
| 1 | **Terminal embutido** (xterm.js 6) | **SwiftTerm**: emulador VT100/xterm em Swift, com front-end para macOS, desenho por Metal e busca ([repo](https://github.com/migueldeicaza/SwiftTerm); a versão mais nova vista é a 1.15, a confirmar). **libghostty-vt**: o motor do Ghostty virou biblioteca C estável (1.0 em novembro de 2026, segundo fontes de terceiros), mas só faz o parse e o estado; o desenho e a janela ficam por nossa conta ([anúncio](https://mitchellh.com/writing/libghostty-is-coming)) | **Alto.** O Claude Code e o Codex usam tela alternativa, mouse, colagem entre marcas e muitas cores; qualquer diferença aparece no uso de todo dia (a tela mais usada no Orca: 500 a 999 abas). Hoje o núcleo acompanha os modos do terminal para quem se liga depois, e o emulador novo tem de aceitar a reposição do backlog de 2 MB | **SwiftTerm**, ligado ao mesmo WebSocket do PTY de hoje. A fase 0 testa com Claude Code e Codex reais. libghostty fica como plano B, se o SwiftTerm falhar em fidelidade ou velocidade |
| 2 | **Conversa desenhada** (Markdown com código, Mermaid, diffs, imagens, listas longas) | Markdown nativo: MarkdownUI está em modo de manutenção e o autor passou a trabalhar no **Textual** (0.x, novo) ([repo](https://github.com/gonzalezreal/swift-markdown-ui)). Mermaid **não tem** renderizador nativo | **Médio.** Listas longas de texto rico são um ponto fraco conhecido do SwiftUI; o Mermaid obriga um WebKit de qualquer jeito | **Ilha web primeiro**: a `ChatView` atual num `WKWebView` dentro da tela nativa de Terminais. Migrar para nativo só na F6, se a ilha incomodar |
| 3 | **Editor de código** (Monaco) | CodeEditSourceEditor (tree-sitter) se declara "não pronto para produção"; STTextView é só a caixa de texto, sem cor de sintaxe ([CodeEdit](https://github.com/CodeEditApp/CodeEditSourceEditor), [STTextView](https://github.com/krzyzanowskim/STTextView)) | Baixo (uso pouco frequente) | **Fica o Monaco numa ilha web.** Reavaliar quando o CodeEditSourceEditor chegar a uma versão estável |
| 4 | **Editor de notas do Brain** (CodeMirror 6 com prévia viva, `[[links]]`, callouts) | TextKit 2 escrito à mão | Médio (trabalho grande para pouco ganho) | **Fica o CodeMirror numa ilha web.** A leitura da nota pode ser nativa; só a edição fica web |
| 5 | **Canvas de Automações e Quadros** (nós, ligações, pan, zoom, minimapa) | Não há equivalente do React Flow em SwiftUI; feito à mão com `Canvas` + gestos | Médio (1.500+ linhas de interação para refazer) | Nativo na F4, depois das telas simples. Se apertar o prazo, fica como ilha web por mais tempo |
| 6 | **Mermaid e diagramas** | Só existe em JavaScript | Baixo | Ilha web pequena e reaproveitável (um `WKWebView` que só desenha diagramas) |
| 7 | **Busca por significado** (model2vec) | Reimplementar o modelo estático em Swift, ou `NLContextualEmbedding` da Apple | Médio, só se o núcleo for para Swift | Fica no núcleo Python |
| 8 | **Voz** (Whisper local) | `SpeechTranscriber` (sem confirmação no Intel), whisper.cpp | Médio, só se o núcleo for para Swift | Fica no núcleo Python; a fase 0 pode testar o `SpeechTranscriber` em português no Intel, de curiosidade |
| 9 | **Validação da tela pelos agentes e pelo Pedro no Chrome** | Rodar o app e tirar foto da tela (`screencapture`, uso do computador), testes de interface (XCUITest), Previews do Xcode (que os agentes não dirigem bem) | **Alto para o ritmo.** É o que hoje deixa os agentes conferirem a própria tela e o Pedro revisar sem abrir o app | Definir o novo jeito de revisar na fase 0, com o Pedro. Sem isso resolvido, não seguir |
| 10 | **Projeto do Xcode e o lote em paralelo** | O `.pbxproj` dá conflito de merge quando várias worktrees mexem nele ao mesmo tempo | Médio (o lote da coluna Auto integra por merge) | Código todo num pacote SwiftPM e o alvo do app descrito em texto (XcodeGen ou `Package.swift` + script que monta o `.app`); decidir na fase 0 |

**Ilhas web**, para ficar claro: um `WKWebView` dentro da tela nativa, carregando só uma peça (editor, conversa, diagrama), sem a casca React inteira. É o que apps nativos fazem quando o conteúdo é web por natureza. A diferença para hoje é que a moldura, a navegação, os menus, o teclado e o arrastar passam a ser do macOS.

---

## 4. Estratégia de migração

### 4.1 Opções

| Opção | Como | A favor | Contra | Fica? |
|---|---|---|---|---|
| A. Tudo de uma vez, núcleo junto | Reescrever app e núcleo em Swift, trocar no fim, com a MÊTIS atual congelada | Uma linguagem no fim | 82 mil linhas reescritas com a MÊTIS parada; a ferramenta que constrói a MÊTIS para de evoluir | Não |
| B. Casca Swift com o React dentro, tela por tela | Trocar o Tauri por um app Swift que carrega a tela React num `WKWebView` e substituir as telas uma a uma no mesmo app | Ganho a cada fase; pouco trabalho repetido | Período longo com um app misto (telas nativas e React juntas); a MÊTIS do dia a dia muda logo na primeira fase | Não (era a recomendação da primeira versão deste plano) |
| C. Núcleo primeiro | Reescrever o núcleo em Swift atrás da mesma API, a tela React continua | Testes do núcleo (pytest) viram a régua | Ataca a parte que não tem problema, sem ganho visível; o PTY é a parte mais sensível | Não |
| D. Não migrar | Continuar em Tauri e atacar as dores pontuais | Zero custo de reescrita; mantém o Chrome como lugar de revisão | Continua com as manias do WebKit, três cadeias de build e a tela web pesada | Volta a valer se a F0 falhar |
| **E. Duas MÊTIS em paralelo, núcleo compartilhado** | A atual segue em uso e evoluindo; a nova nasce do zero em Swift como outro cliente do mesmo núcleo e assume quando cobrir o uso | Zero risco para a ferramenta do dia a dia; app novo limpo desde o início, sem período misto; dá para usar o app novo cedo, tela por tela, ao lado do atual | Toda tela nova sai duas vezes (React e depois Swift); perigo de o app novo nunca alcançar o atual | **Sim (escolha do Pedro)** |

### 4.2 A estratégia escolhida (E), em detalhe

1. **O núcleo é a costura.** O app novo fala com a mesma API HTTP/WS de hoje, como a tela React. Nenhum dado migra: `~/.harness`, o Brain, os agentes, as automações e os terminais vivos continuam onde estão, e os dois apps os enxergam ao mesmo tempo.
2. **O app novo nasce do zero, já nativo.** Não carrega a tela React dentro. Onde não há equivalente nativo (seção 3), entra uma ilha web pequena (só o editor, só a conversa, só o diagrama), nunca a casca React inteira.
3. **A MÊTIS atual continua evoluindo**, com quatro regras para o paralelo não virar perseguição sem fim:
   - **Lógica nova vai para o núcleo, e a tela fica fina.** Quanto menos regra morar no React, menos coisa precisa ser refeita em Swift. Regra que hoje mora na tela e é tocada por uma atualização desce para o núcleo, quando der.
   - **Toda atualização é registrada na seção 9**, com a parte que fica pronta no núcleo e a parte de tela que falta no Swift.
   - **A API do núcleo só cresce.** Rota nova pode entrar; rota existente não muda de formato nem some. Assim os dois apps funcionam com qualquer núcleo da vez.
   - **Momento de corte combinado desde já:** quando o app novo cobrir Terminais, navegador, Kanban e Início (fim da F3), a MÊTIS atual passa a receber só correções, e funcionalidade nova entra só no Swift.
4. **Usar o app novo cedo, por tela.** A partir da F2, os terminais passam a ser usados no app novo, com a MÊTIS atual aberta ao lado para o resto. Cada leva de telas amplia o que se usa no novo.
5. **A troca é uma fase própria (F5):** o app novo vira a `MÊTIS.app`, o `instalar.sh` passa a compilar o Swift e o Tauri, o Rust e a tela React saem.
6. **Núcleo: decisão separada, depois da troca.** Se um dia for para Swift, o caminho é um núcleo Swift na frente, que atende as rotas já portadas e repassa as outras ao Python, módulo por módulo, com os testes do pytest reescritos como testes de contrato da API.

### 4.3 O que continua fora do Swift

| Peça | Por quê | Até quando |
|---|---|---|
| Núcleo Python (terminais, MCP, Brain, conectores, automações, estudo, voz, sprites) | Funciona, tem 68 arquivos de teste, não é onde dói; e compartilhado é o que torna o paralelo possível | Até decisão própria depois da troca (F7) |
| Comando `metis` | Mora no pacote do núcleo | Junto com o núcleo |
| Monaco, editor de notas, Mermaid | Sem equivalente nativo pronto | Reavaliar na F6 |
| Artefatos | O conteúdo é HTML | Sempre |
| Claude Code, Codex, git, `gh`, `notebooklm-py` | Ferramentas de terceiros | Sempre |

---

## 5. Como a MÊTIS atual continua funcionando

- **Ela não é tocada.** Continua em `/Applications/MÊTIS.app`, recebendo funcionalidade até o corte (fim da F3) e correção até a troca (F5). As atualizações dela passam a seguir a trilha da seção 10 conforme os itens entram (até lá, o `instalar.sh` e o `metis atualizar` de sempre).
- **O app novo mora ao lado.** Outro identificador (ex.: `dev.pedroaquino.metis.nativo`) e outro nome na pasta de Aplicativos até a troca. Ele se liga ao núcleo que estiver no ar pelo `runtime.json`, do mesmo jeito que a MÊTIS atual; se não houver núcleo, sobe um.
- **Mesmos terminais nos dois apps.** O WebSocket do PTY já aceita mais de uma janela ligada à mesma sessão (cada uma é um `viewer`). Cuidado conhecido: duas janelas na mesma sessão com tamanhos diferentes brigam pelo tamanho do PTY; abrir cada sessão em um app de cada vez.
- **Coisas que só um app pode fazer:** o atalho global ⌥Espaço e os avisos com a janela fechada (`--aviso`) ficam com a MÊTIS atual até a troca; o app novo liga os dele por um ajuste, para testar.
- **Núcleo: uma versão só, para os dois.** Como a API só cresce, a MÊTIS atual e o app novo funcionam com a versão do núcleo que estiver instalada. O app novo que precisar de rota nova pede essa rota ao núcleo, e ela entra no núcleo da MÊTIS atual como atualização normal (registrada na seção 9).
- **Atualização aplicada sozinha vale para os dois.** Ao aplicar uma versão, o núcleo reinicia para os dois apps: o app novo se religa sozinho e mostra a mesma tela de novidades. O gatilho "nenhum agente trabalhando" é decidido pelo núcleo, então conta as sessões abertas nos dois apps.
- **A coluna Auto continua rodando.** Os agentes seguem usando o núcleo, o `metis` e o MCP de sempre; tarefa do app novo é tarefa como outra qualquer, na pasta dele.
- **Voltar depois da troca:** Ajustes → Sobre (ou `metis atualizar <versão>`) para a última versão Tauri, que fica guardada entre as duas cópias mais novas; a volta automática da seção 10.3 cobre o caso de o núcleo novo não subir. Com o guardião dos terminais (A5), os agentes seguem vivos na volta.

---

## 6. Plano em fases

Estimativas em **dias de trabalho ativo** do Pedro com agentes, a partir do ritmo do próprio projeto (82 mil linhas em cerca de 14 dias com commits, entre 07/11 e 09/12), com desconto por Swift: compilação mais lenta no Intel, agentes menos fluentes em SwiftUI no macOS e a exigência de paridade com o que já existe. A conversão para calendário usa o ritmo de novembro e dezembro (cerca de 4 dias ativos em 10). **Os números de cada fase não contam o trabalho repetido** pelas atualizações que entrarem na MÊTIS atual durante o paralelo; esse custo vem à parte, em 6.2.

```mermaid
flowchart LR
  F0["F0 Prova<br/>2–4 dias<br/>decide se segue"] --> F1["F1 Base do app novo<br/>3–6 dias"]
  F1 --> F2["F2 Terminais e navegador<br/>6–11 dias<br/>primeiro uso diario"]
  F2 --> F3["F3 Telas de lista e formulario<br/>6–10 dias<br/>corte no fim"]
  F3 --> F4["F4 Telas ricas<br/>8–14 dias"]
  F4 --> F5["F5 Troca<br/>1–3 dias<br/>sai o Tauri"]
  F5 -.-> F6["F6 Ilhas web<br/>opcional<br/>3–8 dias"]
  F5 -.-> F7["F7 Nucleo em Swift<br/>decisao separada<br/>15–30 dias"]
  A["Trilha de atualizacao A1 a A5<br/>7–12 dias, na MÊTIS atual<br/>pode comecar ja"] -. A5 guardiao antes da F2 .-> F2
```

| Fase | Entrega | O que entra | Esforço | Riscos | Ganho | Pronto quando |
|---|---|---|---|---|---|---|
| **F0 Prova (decide se segue)** — feita em 2026-12-10, ver 6.1 | O esqueleto do app novo, ao lado da MÊTIS (`mac/`) | Projeto SwiftPM montado por script; janela ligada ao núcleo de uso; um terminal **SwiftTerm** ligado ao WebSocket do PTY de uma sessão real do Claude Code e uma do Codex; uma tela simples nativa (Ajustes → Sistema) com os tokens do tema; medidas | 2–4 dias | Terminal não ficar fiel; build lento demais; agente não acertar SwiftUI sem várias voltas | Resposta com dado, não com opinião | Os critérios da seção 6.1 batem. Se não, opção D |
| **F1 Base do app novo** | Um app que abre, acha o núcleo e navega | Janela e moldura; achar, subir e reiniciar o núcleo (`runtime.json`, token, PATH do shell de login); perfis; cliente da API com os tipos de `app/src/types.ts` portados à mão (decidido na F1: o OpenAPI do FastAPI não declara o tipo de nenhuma resposta); tokens do tema e fontes; barra lateral com Equipe e Projetos; avisos; captura e ⌥Espaço atrás de um ajuste; menus nativos; tela de carregamento com novidades e troca de si mesmo ao aplicar uma versão (seção 10.5); o app novo entra na preparação em segundo plano, montado ao lado da MÊTIS atual | 3–6 dias | Tipos da API divergirem do React; assinatura ad-hoc e permissão de avisos | Base onde cada tela nova só pluga | O app novo abre, troca de perfil e mostra o núcleo da MÊTIS de uso sem atrapalhar a atual |
| **F2 Terminais e navegador** | A parte mais usada, já no dia a dia | Terminais (cartões de worktree, abas, divisão, layouts, terminal flutuante, ⌘J/⌘K, hibernação, histórico); **SwiftTerm** com tema do Ghostty e Fira Code/Geist Mono; barra de entrada (voz, anexo com prévia, modelo e força, `@nota`, `/comando`) entregando pelo núcleo como hoje; barra de status; **conversa como ilha web**; **navegador embutido nativo** como view do layout (perfis de cookies, foto, user agent, downloads, modo de design, comandos `navegador_*` dos agentes) | 6–11 dias | Fidelidade do terminal em sessão longa; foco e teclado entre terminal e ilha web; os comandos do navegador chegarem ao app certo com os dois abertos | Terminal desenhado por Metal; colar imagem nativo; navegador sem a janela por cima | Uma semana usando os terminais e o navegador só no app novo, sem mensagem da barra perdida (os testes `test_v180_terminal` e `test_v100_navegador` do núcleo seguem verdes) |
| **F3 Telas de lista e formulário** | As telas "de dados"; **no fim, o corte** | Início e Entrada (aprovações, perguntas, entregas), Kanban (colunas, arrastar, cartão aberto, lote, coluna Auto), Projetos e roadmap, Conectores (galeria, contas, permissões, aprovação), Ajustes (todas as seções, Contas e uso com Swift Charts), Artefatos (`WKWebView` isolado), Git (diff com notas), ⌘K | 6–10 dias | Volume; o cartão do kanban é grande (1.160 linhas hoje) | Arrastar e teclado nativos | Cada tela passa no checklist de paridade (seção 9) e o Pedro aprova; daí em diante a MÊTIS atual só recebe correção |
| **F4 Telas ricas** | O que tem desenho e animação | Agentes (Templo de dia e de noite, sprites por estado, câmera, ficha), **efeitos vivos** em shaders Metal, estúdio da sprite e chat; Estudo (com o NotebookLM em `WKWebView`); Brain (árvore, nota, grafo de forças; editor como ilha web); **Quadros e Automações** (canvas próprio) | 8–14 dias | Canvas das automações é o maior pedaço sem equivalente; os efeitos vivos podem não ficar iguais | Animações na GPU | Toda linha da seção 9 está "pronta no Swift" ou foi descartada pelo Pedro |
| **F5 Troca** | O app novo vira a MÊTIS | O app novo assume o identificador, o nome e o lugar em `/Applications`; a preparação em segundo plano (seção 10) passa a montar só o app Swift, com `xcodebuild`; ⌥Espaço e `--aviso` passam para ele; saem o Tauri, o Rust e a tela React (Node só para montar as ilhas web); versão `v2.0.0` | 1–3 dias | Algo do dia a dia que só existia no app antigo e ninguém registrou | Uma linguagem a menos; instalação sem Rust | Uso de uma semana sem abrir o app antigo |
| **F6 Ilhas web (opcional)** | Menos WebKit | Conversa em Textual nativo, se a ilha incomodar; editor de nota em TextKit 2, se valer; Monaco fica | 3–8 dias | Listas longas de texto rico no SwiftUI | Menos memória | Decisão caso a caso, com medida |
| **F7 Núcleo em Swift (opcional, decisão separada)** | Uma linguagem só para o código próprio | Núcleo Swift na frente (Hummingbird), portando módulo por módulo e repassando o resto ao Python; PTY por último; voz e significado com troca de modelo | 15–30 dias | Regressão no PTY e na entrega de mensagens; refazer os vetores do Brain; reescrever 68 arquivos de teste | Sai o Python e o `uv`; um processo a menos | Só faz sentido se, depois da troca, o Python ainda incomodar na prática |

**Total das fases 0 a 5: 26 a 48 dias ativos, mais o trabalho repetido (6.2): cerca de 30 a 65 dias ativos, 3 a 5,5 meses de calendário.** Com a trilha de atualização (seção 10, 7 a 12 dias): **37 a 77 dias ativos, cerca de 3,5 a 6,5 meses**. Com a F6: mais 3 a 8. Com a F7: mais 15 a 30 dias ativos (1,5 a 3 meses).

**Caminho crítico:** F0 → F1 → F2. O terminal é o risco que decide tudo, por isso entra já na prova e é a primeira tela de uso diário. O guardião dos terminais (A5, seção 10.4) precisa estar pronto antes da F2.

### 6.1 Critérios para seguir depois da F0

1. **Terminal fiel:** Claude Code e Codex reais funcionam no SwiftTerm sem diferença visível para o xterm.js: tela alternativa, menus do agente, mouse, colagem entre marcas, cores, redimensionar, reposição do backlog de uma sessão longa, busca e links.
2. **Velocidade do terminal:** rolar uma saída longa (ex.: `cat` de um arquivo grande) sem travar a janela, com CPU igual ou menor que o xterm.js medido no mesmo Mac.
3. **Build:** compilação incremental de uma mudança numa tela em até ~30 s no i9 (a confirmar na prova); instalação limpa sem Rust.
4. **Agente produtivo em SwiftUI:** a tela de teste fica pronta em poucas voltas, conferida por foto do app, sem o Pedro ter de abrir o Xcode.
5. **Revisão do Pedro:** o novo jeito de revisar (foto da tela pelo agente, app de desenvolvimento aberto ao lado, ou outro) está combinado e funciona.
6. **Medida de memória e CPU** da tela de teste contra a mesma tela em React, para saber se o ganho de desempenho é real.

Se 1, 4 ou 5 falharem, a recomendação muda para a opção D (seção 4.1).

**Resultado da F0 (2026-12-10, relatório em [`F0-PROVA-SWIFT.md`](F0-PROVA-SWIFT.md)):** passaram os seis; o 5 (o jeito de revisar) foi aprovado pelo Pedro no mesmo dia. **Recomendação: seguir para a F1** (lote 2 da seção 11).

| # | Dado |
|---|---|
| 1 | Os mesmos bytes deram a mesma tela no SwiftTerm 1.99.6 e no xterm.js 6.0.0: shell 29/29, Claude Code 71/71, Codex 284/299 (as diferenças são de um único caractere, o U+200A). Redimensionar, backlog de 1,9 MB e busca funcionam; o mouse não foi exercitado (nenhuma CLI o liga) |
| 2 | 8 MB de saída: 0,14 s com Metal (CPU 0,27 s) contra 1,08 s do xterm.js no WebKit (CPU cerca de 2,4 s) |
| 3 | Mudança numa tela: 2,4 a 3,2 s em debug; do zero: 62 s; sem Rust |
| 4 | Tela de Recursos pronta em poucas voltas, conferida por foto e sem abrir o Xcode |
| 5 | Foto da própria janela pelo app (`--foto`, sem permissão do Mac) + app de desenvolvimento em `~/Applications`. Aprovado pelo Pedro em 2026-12-10 |
| 6 | Recursos: 57 MB e cerca de 1% de CPU parado no Swift, contra cerca de 485 MB e 8% no React com WebKit |

### 6.2 O custo do paralelo

Cada atualização que entra na MÊTIS atual antes do corte tem uma parte no núcleo (pronta para os dois apps) e uma parte de tela (que se repete no Swift). A conta para o paralelo terminar é simples: **o app novo precisa fechar linhas da seção 9 mais rápido do que a MÊTIS atual abre.**

- **Estimativa:** de 20 a 40% a mais sobre as F1 a F4, conforme o volume de atualizações. No ritmo de dezembro (várias versões por semana), fica perto dos 40%; com o corte no fim da F3, o custo para de crescer.
- **Como baixar:** lógica no núcleo e tela fina (4.2); atualização de tela que pode esperar a versão Swift, espera; tela que já está pronta no Swift recebe a novidade primeiro no Swift.
- **Sinal de alerta:** se, em duas semanas seguidas, a seção 9 ganhar mais linhas abertas do que fechadas, antecipar o corte.

---

## 7. Ganhos, custos e riscos

### 7.1 Ganhos esperados

| Ganho | Tamanho | Base |
|---|---|---|
| A ferramenta do dia a dia nunca para nem quebra durante a migração | **Grande** | A MÊTIS atual não é tocada até a troca |
| Atualização sem passo manual e sem perder os agentes | **Grande** | Vale já na MÊTIS atual, antes do Swift (seção 10) |
| Integração com o macOS (menus, colar, arrastar, Quick Look, barra de menus, Atalhos e App Intents, avisos, teclado) | **Grande** | Vários incidentes e aprendizados do Brain são manias do WebKit que somem com AppKit/SwiftUI |
| Navegador embutido como view normal | Grande | Acaba a janela por cima da tela, o `unstable` do Tauri e as pontes `objc2` |
| Manutenção: duas cadeias de build em vez de três; instalação sem Rust | Médio | Hoje: uv + Node + Rust + Xcode CLT |
| Desempenho da tela e dos terminais | **Médio, a confirmar** | A tela web é o processo mais pesado (seção 1.4), mas a amostra é uma só e pode ser animação |
| App pronto para o Mac com Apple Silicon e para recursos novos do macOS | Médio | O Swift é a linguagem de primeira classe da plataforma |

### 7.2 Custos e o que se perde

- **Trabalho repetido:** toda tela nova antes do corte sai duas vezes (6.2).
- **Revisão pelo Chrome deixa de existir** para o app novo. É a troca mais sensível para o Pedro e para os agentes.
- **O ganho só chega de verdade na troca.** Até lá, há dois apps para manter, e o app novo só substitui o atual nas telas já prontas.
- **Agentes menos fluentes** em SwiftUI no macOS do que em React; mais voltas por tela.
- **A atualização se aplica sozinha:** o Pedro deixa de decidir a hora de cada versão (fica o botão "Atualizar agora" e a volta em Ajustes → Sobre).
- **Duas linguagens para sempre** se o núcleo ficar em Python (e é a recomendação).
- **Decisões de mão única:** começar o app novo é fácil de abandonar (a MÊTIS atual segue intacta); o **corte** (fim da F3) é o ponto em que voltar ao React fica caro, porque ele deixa de receber funcionalidade; a F7 é a mais difícil de desfazer.

### 7.3 Riscos

| Risco | Probabilidade | Impacto | Como tratar |
|---|---|---|---|
| O app novo nunca alcançar a MÊTIS atual | **Média** | Alto | Registro na seção 9, corte combinado no fim da F3, sinal de alerta de 6.2 |
| Duas fontes de verdade para a mesma regra (uma no React, outra no Swift) | Média | Médio | Regra vai para o núcleo; a tela só mostra |
| SwiftTerm não reproduzir fielmente as TUIs do Claude Code e do Codex | Média | Alto | Testado na F0; plano B libghostty-vt com desenho próprio; plano C terminal como ilha web (xterm.js num `WKWebView`) |
| Agentes rendendo pouco em SwiftUI | Média | Alto | F0 mede; telas pequenas primeiro; um guia de estilo SwiftUI da MÊTIS (tokens, componentes base) para os agentes copiarem |
| Os dois apps disputando a mesma coisa (tamanho do PTY, ⌥Espaço, avisos, comandos do navegador) | Alta | Baixo | Seção 5: cada coisa tem um dono até a troca |
| Mudança no núcleo pedida por um app quebrar o outro | Média | Médio | API só cresce; os testes do núcleo seguem como régua |
| Compilação lenta no Mac Intel atrasar cada ciclo | Média | Médio | Código em módulos SwiftPM pequenos; medir na F0 |
| Conflito do projeto do Xcode no lote em paralelo | Alta se usar `.pbxproj` | Médio | Projeto descrito em texto (SwiftPM/XcodeGen) |
| Paridade: função esquecida na troca | Alta | Médio | Checklist da seção 9 a partir da `INTERFACE.md` e da `PARIDADE-ORCA.md`; o Pedro aprova cada leva |
| Separar o guardião dos terminais quebrar a entrega de mensagens ou o backlog | Média | Alto | A5 com os testes de terminal de hoje como régua (`test_pty_session`, `test_v180_terminal`) e os do guardião (`test_a5_guardiao`: reinício com agentes trabalhando, mensagem da barra durante o reinício, histórico longo); o paliativo A2 fica de reserva quando o guardião não está de pé |
| O guardião precisar mudar e não poder ser trocado sem fechar os terminais | Baixa | Médio | Guardião mínimo, protocolo com versão; troca só sem terminais abertos ou no próximo login |
| Versão aplicada sozinha chegar quebrada | Baixa | Alto | Teste rápido antes de ficar "pronta" (10.3, item 3) e volta automática se o núcleo novo não subir (item 8) |
| macOS 26 ser o último no Intel | Certa | Baixo | O app funciona igual no próximo Mac; não usar recursos que exigem Apple Silicon |
| Bibliotecas jovens (Textual 0.x, SDK de MCP em Swift 0.x, Grape sem manutenção clara) | Média | Baixo | Ficam fora do caminho crítico; ilha web ou código próprio onde não houver biblioteca estável |

---

## 8. Recomendação

1. **Fazer a F0 (2 a 4 dias)** antes de começar o app novo de verdade. Ela responde as três perguntas que decidem tudo: o terminal fica fiel, os agentes rendem em SwiftUI e como o Pedro passa a revisar.
2. **Se a F0 passar, construir a MÊTIS nova em paralelo (F1 a F4), sobre o mesmo núcleo**, com a MÊTIS atual seguindo em uso e evoluindo pelas regras de 4.2, e trocar na F5.
3. **Não refazer o núcleo agora.** Reabrir a pergunta depois da troca, com a experiência do Swift no projeto e com um motivo concreto (não o de "uma linguagem só").
4. **Começar já a trilha de atualização (seção 10)**, pelo A1 (lançar sem mão) e pelo A2 (conversas reabertas depois de reiniciar). Ela não depende da F0, vale para a MÊTIS atual mesmo se a migração parar, e o A5 (guardião) tem de estar pronto antes da F2.
5. **Se a F0 falhar, não migrar** e atacar as dores pontuais no Tauri: medir o que gasta a CPU da tela (efeitos vivos, xterm), considerar o desenho do xterm por WebGL, e reduzir as manias do WebKit uma a uma.

### Perguntas para o Pedro (último item do checklist)

Já respondidas em 2026-12-09: a estratégia (duas MÊTIS em paralelo, seção 4) e a atualização (aplicar com os agentes parados ou na abertura, build no Mac, GitHub no radar, seção 10). Faltam:

1. ~~**Revisão:** aceita trocar a revisão pelo Chrome por foto da tela tirada pelo agente e pelo app de desenvolvimento aberto ao lado?~~ Aprovado em 2026-12-10 para as telas nativas.
2. **Corte:** Terminais, navegador, Kanban e Início cobertos (fim da F3) é o momento certo para a MÊTIS atual passar a receber só correções, ou outro conjunto de telas?
3. **Núcleo:** "100% Apple" é o objetivo mesmo com o núcleo em Python como motor sem tela, ou o núcleo em Swift é condição? (Muda o custo de 3–5,5 para 4,5–8,5 meses.)
4. **Ilhas web:** aceita que Monaco, editor de nota, Mermaid e a conversa (no começo) continuem como WebKit dentro da tela nativa?
5. **Ícones e cara:** manter Phosphor e o visual atual, ou aproveitar para SF Symbols e o visual do macOS 26?
6. **Quando:** fazer a F0 já, ou depois de alguma entrega em andamento?

---

> **2026-12-23.** O Pedro pediu a nativa "100% em Swift", em branches separadas. A pergunta 4 fica respondida como "não": sem ilha web para conversa, código e nota. As perguntas 2, 3 e 5 seguem abertas. Ver [`ANALISE-NATIVA.md`](ANALISE-NATIVA.md).

## 9. Registro de paridade (atualizações durante o paralelo)

É aqui que a MÊTIS atual e a nova se encontram. Duas tabelas: a das telas, que diz o que o app novo já cobre, e a das atualizações, que diz o que entrou na MÊTIS atual depois da `v1.15.0` e ainda falta no Swift.

**Como registrar:** quem fizer uma atualização na MÊTIS atual (o Pedro ou o agente da tarefa) acrescenta uma linha na tabela 9.2 no mesmo commit, dizendo o que ficou no núcleo e o que é tela. Quem levar a tela para o Swift marca a linha como pronta. O `CHANGELOG.md` continua sendo a lista completa; aqui fica só o que importa para o app novo. Os itens da trilha de atualização (A1 a A5, seção 10.4) também entram aqui quando forem lançados.

**Situações:** `falta` · `em andamento` · `pronta` · `descartada` (o Pedro decidiu não levar).

### 9.1 Telas

A lista de funções de cada tela está em [`INTERFACE.md`](INTERFACE.md) (seção 4) e em [`PARIDADE-ORCA.md`](PARIDADE-ORCA.md); a tela só fica `pronta` quando cobre todas, ou quando o Pedro descarta o que faltar.

| Tela | Fase | Situação no Swift | Observação |
|---|---|---|---|
| Base (janela, núcleo, perfis, barra lateral, tema, avisos, menus) | F1 | pronta | v1.20.0. Os perfis, o sino e os atalhos remapeáveis chegaram na etapa 7d; os avisos do Mac seguem atrás de Ajustes → Este app até a troca ([`mac/README.md`](../mac/README.md)) |
| Terminais (abas, divisão, layouts, flutuante, histórico, barra de entrada, barra de status) | F2 | pronta, falta o Pedro usar | Tarefa 22e36179 (2026-12-12): tela de Terminais com cartões de worktree, abas, divisão (a mesma árvore e o mesmo JSON do `layout.ts`, por worktree), terminal flutuante (⌃\`), ⌘K e ⌘J, hibernação, Retomar uma conversa, tema do terminal pelo Ghostty e SwiftTerm ligado ao PTY com o backlog e a religação; a sessão fica aberta num app só (regra do dono, abaixo). Etapa 6 (2026-12-23, `nativa/conversa`): a barra de entrada, a barra de status e a **conversa nativa em Swift**, sem ilha web. Etapa 7e (2026-12-28, `nativa/worktrees`): criar (branch novo, existente ou commit), apagar, apelidar e fixar worktree, cor e scripts do projeto, adicionar projeto (pasta, clone, novo). Paridade (2026-12-28, `nativa/paridade`): passar o trabalho Claude ↔ Codex, menu do botão direito, copiar da conversa e o ⌘K com arquivos, notas, conversas, endereços, portas e contas. Falta a conferência com Claude Code e Codex reais, o ditado e a troca de modelo |
| Navegador embutido (e comandos `navegador_*`) | F2 | pronta | Painel ao lado da tela (⌘⌥B), abas por worktree, perfis e importação do Chrome em Ajustes → Navegador. Com as duas abertas, quem atende os agentes é decidido pelo núcleo (`GET /navegador/dono`, ajuste `navegador_app`, padrão a atual até a F5). Os cofres de cookies são de cada app: logins da MÊTIS atual não passam para a nativa ([`mac/README.md`](../mac/README.md)) |
| Início e Entrada | F3 | pronta, falta o Pedro usar | Etapa 7a (2026-12-23, `nativa/inicio`): ágora, Entrada com J/K, resposta e aprovação, projetos por estágio, grafo, rotinas, uso e conectores; o pedido de aprovação flutua nas outras telas. Os efeitos vivos das sprites vêm com Agentes (F4), e a nota abre no Obsidian até o Brain ser portado |
| Kanban (cartão aberto, lote, coluna Auto) e ⌘K | F3 | pronta, falta o Pedro usar | Etapa 7b (2026-12-23, `nativa/kanban`): tarefas, projetos por estágio e agentes; coluna Auto com fila e lotes; cartão aberto com tudo o que mora na nota, anexos, atividade e comentários; colunas do GitHub e do ClickUp; setas, ⏎, ⌫ e / no quadro; ⌘K e ⌘J em qualquer tela, com as tarefas (também pelo rótulo), os agentes, os ajustes e os temas. As rotas foram provadas contra um núcleo isolado (`mac/scripts/ao-vivo.sh Kanban`). Diferença de propósito: **Executar agora** usa o jeito guardado (agente, modelo e lugar) e não sempre o Claude padrão. Não conferidos: ClickUp e GitHub com conta real e um lote até o fim com agentes de verdade |
| Projetos e roadmap | F3 | pronta, falta o Pedro usar | Etapa 7c (2026-12-23, `nativa/projetos`): projetos por estágio com busca por nome e objetivo; cabeçalho com estágio (muda ali mesmo), prazo, objetivo e contagens; as quatro seções do roadmap editáveis uma a uma (⌘⏎ grava só a seção); Gerente e Arquiteto com o agente de cada papel, e **Acionar** abre a conversa com o pedido na barra; projeto novo com nota, roadmap e repositório. As rotas foram provadas num núcleo isolado (`mac/scripts/ao-vivo.sh Projetos`) |
| Conectores e aprovações | F3 | pronta, falta o Pedro usar | Etapa 7d (2026-12-24, `nativa/conectores`): contas, Catálogo, Permissões por agente (a coluna dos agentes fica parada e as contas rolam) e Atividade; painel da conta com as ferramentas, o modo de cada uma, escrita com aprovação, teste, lembrete do Slack e desconectar; ligar Slack, GitHub, Google, ClickUp, Notion e qualquer MCP por endereço, comando ou catálogo oficial; MCPs do Claude e do Codex com copiar de um para o outro. O login abre no navegador do Mac e a conta entra sozinha na lista. As rotas foram provadas num núcleo isolado com cofre em arquivo e um servidor MCP de mentira (`mac/scripts/ao-vivo.sh Conectores`). Não conferidos: logins reais (Slack, Google, ClickUp, Notion, GitHub) e o catálogo oficial pela rede |
| Ajustes (todas as seções, Contas e uso) | F3 | pronta, falta o Pedro usar | Etapa 7d (2026-12-24, `nativa/conectores`): as 14 seções, com busca que acende a linha achada. Contas com o gráfico por família em Swift Charts, permissões das CLIs, avisos, receitas do git, skills, comandos salvos (⌘⇧K), temas por prompt e importados, tema do terminal (Ghostty, Kitty, Warp ou colado), letras e densidade, atalhos remapeáveis no mesmo arquivo da MÊTIS atual, voz, navegador, perfis, backup, desligar tudo, recursos e a troca de versão. As rotas foram provadas num núcleo isolado (`mac/scripts/ao-vivo.sh Ajustes`). Diferenças de propósito: no lugar do **zoom da janela**, a **letra da interface** cresce de 90% a 130%; as letras e a densidade são de cada app; os atalhos que só existem na nativa vão no mesmo arquivo, e a MÊTIS atual os tira se gravar os dela. Não conferidos: tema por prompt (gasta o plano), a troca de versão a partir da tela e o ditado |
| Artefatos | F3 | pronta, falta o Pedro usar | Etapa 7c (2026-12-23, `nativa/projetos`): a lista das cópias com busca, os avisos do que faltou e a página num `WKWebView` sem dados guardados, sem o token e presa à própria pasta; link para fora abre no navegador da MÊTIS. Artefato ao lado do terminal que o publicou: ver a linha do painel da worktree |
| Painel da worktree: git (diff com notas, commit, PR), arquivos, portas, Brain e contexto; editor de arquivo | F3 | pronta, falta o Pedro usar | Etapa 7c (2026-12-23, `nativa/projetos`): painel à direita dos Terminais (⌘⇧B) com Mudanças (marcar e descartar por arquivo, trecho ou linha, notas que vão ao agente, commit, publicar, PR, comparar com outro branch, merge parado), Arquivos (⌘P), Portas, Brain da pasta e Contexto. Diff, conflito, arquivo e artefato abrem como aba ao lado do terminal. **Editor próprio** sobre o `NSTextView` no lugar do Monaco: cores, recuo, busca, salvar com aviso de mudança no disco, e o não salvo volta na próxima abertura; prévia de Markdown, CSV, HTML sem script e imagem. Sem autocompletar nem erro de tipo ao digitar. As rotas de git foram provadas num repositório de teste com remoto local (`mac/scripts/ao-vivo.sh Git`). Não conferidos: PR com GitHub real e o artefato que entra sozinho ao lado do terminal |
| Agentes (Templo, sprites, efeitos vivos, estúdio) | F4 | pronta, falta o Pedro usar | Etapa 9a (2026-12-28, `nativa/agentes`): Templo com câmera e arrastar, lista, ficha, editor e estúdio (desenho, rascunhos, poses, efeitos). Efeitos em Core Animation, sem Metal nem SpriteKit. O lugar de cada um no Templo recomeça do padrão: o da tela React mora no WebKit dela. Falta um desenho com o Codex real |
| Estudo (planos, aula, NotebookLM, Pomodoro) | F4 | pronta, falta o Pedro usar | Etapa 9b (2026-12-28, `nativa/estudo`): Hoje, mapa, planos com a revisão da proposta, notas com perguntas, conversa ao lado, NotebookLM no WebKit e Pomodoro em qualquer tela. Falta a conferência com o agente real e com uma conta do NotebookLM |
| Brain (árvore, nota, grafo, editor) | F4 | pronta, falta o Pedro usar | Etapa 9c (2026-12-28, `nativa/brain`): grafo em forças próprio, busca, árvore, nota com callouts e links, editor nativo (não a ilha web do plano) e a conversa com o Hermes. O editor mostra o Markdown colorido, sem a edição visual do CodeMirror |
| Quadros | F4 | pronta, falta o Pedro usar | Etapa 9d (2026-12-28, `nativa/quadros`): canvas próprio com dois dedos e pinça, cartões vivos (conversa com resposta, nota, tarefa, link, texto, anexo, grupo), ligações com rótulo e contexto, "Neste quadro", adicionar por busca. Novo: desfazer e refazer. Provado no núcleo isolado (`mac/scripts/ao-vivo.sh Quadros`). Falta arrastar com o mouse de verdade |
| Automações | F4 | pronta, falta o Pedro usar | Etapa 9e (2026-12-28, `nativa/automacoes`): canvas próprio, passo aberto com entrada e saída, teste ao vivo (inteiro ou só um passo), repetir daqui, execuções, versões com a diferença, publicar de novo, ativar, proposta por frase, n8n e estratégias. Novo: desfazer e refazer, inserir dados de outro passo pelo botão `{{ }}`, erro resumido na causa. Os campos e a ordem do YAML voltam como estavam. Provado no núcleo isolado (`mac/scripts/ao-vivo.sh Automacoes`). Falta um passo de agente, uma proposta e um conector de verdade |
| Captura rápida (⌥Espaço) | F1/F5 | pronta, falta o Pedro usar | Pronta na v1.20.0 e ligada por padrão na MÊTIS instalada desde a v2.0.0 |
| Atualização (tela de carregamento com novidades, Ajustes → Sobre, aviso de versão no sino) | F1 | pronta, falta o Pedro usar | v1.20.0: a tela com os passos e as novidades, a troca de si mesmo, o gatilho da abertura e o Atualizar agora em Ajustes → Sobre. Na etapa 7d entraram o aviso no sino, o Voltar para vY, o Tentar de novo e o tempo do Entrar sozinha; falta usar numa troca de verdade. O resto da trilha (seção 10) mora no núcleo e serve aos dois |

### 9.2 Atualizações na MÊTIS atual depois da `v1.15.0`

| Versão | Data | O que mudou | Parte no núcleo (pronta para os dois) | Parte de tela (falta no Swift) | Situação no Swift |
|---|---|---|---|---|---|
| v1.17.0 | 2026-12-09 | **A1:** lançar sem passos à mão (`metis lancar`, chamado sozinho no fim do lote do repositório da MÊTIS) e repositório fixo | Tudo: `lancar.py` (main verde e por fast-forward, versão pelo SemVer, CHANGELOG, tag, push), rotas `/sistema/lancamento*` e evento `lancamento`, `on_land` do lote, `updates.find_repo` e o `instalar.sh` no repositório principal | O aviso com botão **Publicar vX** no sino (aviso com ação, `releaseNotice` em `app/src/lib/lancamento.ts`) | falta |
| v1.17.0 | 2026-12-10 | **A2:** conversas dos agentes voltam depois de reiniciar o núcleo (`--resume`, mesmo id, mesma pasta, aba e painel; shells vazios; turno do meio perdido com aviso) | Tudo: `reabrir.py`, `POST /sistema/reabrir/guardar` (antes de reiniciar), reabertura ao subir, `POST /sistema/reabrir` (lista de núcleo velho), `reaberta` na sessão | O reinício pede para guardar antes de trocar o núcleo e não tira painel da divisão enquanto as sessões fecham e voltam (`restartCore`); texto da faixa de versão | falta |
| v1.18.0 | 2026-12-10 | **A3:** a versão nova é preparada em segundo plano (cópia, `uv sync`, `npm ci` e build com prioridade baixa) e passa por um teste rápido do núcleo antes de ser oferecida; só a **pronta** é oferecida, a **com erro** fica com o log | Tudo: `preparar.py` (checagem ao subir, logo depois de lançar e a cada 2 h; estados `preparando`, `pronta`, `erro`; teste rápido com HOME, dados, Brain e porta à parte e `METIS_TESTE_RAPIDO=1` sem agendador), `instalar.sh --preparar` (app pronto em `<cópia>/.pronta`, trava `versoes/.montando`; a instalação normal pula o build da versão preparada e testada), `POST /sistema/preparar`, `POST /sistema/preparo/avisar`, `preparo` no `GET /sistema/versao`, evento `preparo`, `atualizacao` só com a versão pronta, `metis preparar` | Ajustes → Sobre mostra preparando, pronta ou com erro (com o registro e **Tentar de novo**) e só oferece **Atualizar** à pronta (`updateText` em `Settings.tsx`); o sino avisa "vX pronta" e "vX com erro" (evento `preparo` em `useHarness.ts`) | falta |
| v1.18.0 | 2026-12-10 | **A5:** guardião dos terminais: reiniciar o núcleo não derruba os agentes, a tela se religa aos terminais vivos e a mensagem da barra que esperava a vez sai depois | Tudo: `guardiao.py` (processo à parte, protocolo 1 por socket Unix), `guardiao_cliente.py` (`PtyRemota`, religar, regra de troca), `Historico` em `pty_session.py`, a fila e a `meta` das sessões em `sessions.py`, `/desligar?terminais=`, `GET /sistema/guardiao`, `nucleo.env` e as novas tentativas no `relay.sh`, a tarefa da coluna Auto que volta a "rodando" | Nenhuma na janela de hoje, que já religa sozinha (limpa a tela, recebe o histórico de novo, reenvia o menu e o que esperava na fila). No Swift: o terminal religar o WebSocket quando a ligação cair, do mesmo jeito | pronta (F2: `HospedeDoTerminal` religa com espera crescente até 5 s, limpa a tela e recebe o histórico de novo) |
| v1.19.0 | 2026-12-10 | **A4:** a versão pronta entra sozinha (ninguém trabalhando há 5 min com a janela aberta, ao abrir a MÊTIS ou pelo **Atualizar agora**), com a tela que cobre a janela mostrando o passo e "O que há de novo" do `CHANGELOG.md`; um ajudante troca o app sem ⌘Q, reinicia o núcleo com os terminais vivos e volta sozinho para a anterior se o núcleo novo não responder em 60 s | Tudo o que decide e troca: `aplicar.py` (gatilhos e o que segura cada um, `novidades` do CHANGELOG, o ajudante `python -m harness_core.aplicar` com a troca do app, o reinício, a volta e a marca "com erro"), o ajuste `atualizar_ocioso_min`, `GET`/`POST /sistema/aplicar`, `POST /sistema/aplicar/visto`, `POST /sistema/janela`, `POST /sistema/atividade`, o evento `aplicar`, `anterior` e `ocioso_min` no `GET /sistema/versao`, o aviso do Mac da volta com a janela fechada | **A tela de carregamento com as novidades** (`UpdateCover.tsx`, `lib/aplicar.ts`); a janela se apresenta (pid e executável) e conta tecla e clique como atividade; o gatilho da abertura; o **Atualizar agora** no sino e em Ajustes → Sobre, com **Entrar sozinha** (o tempo) e **Voltar para vY**; na casca, `app_identity`, `update_progress`, `app_quit` e `core_reconnect`. No Swift: a janela se apresenta ao núcleo, lê o passo de `aplicar.json`, fecha sozinha no passo `abrindo` e mostra a mesma tela | em andamento (v1.20.0: tudo menos o sino e o Voltar) |
| (F2, sem versão) | 2026-12-12 | **Sessão aberta num app só e tema do terminal no núcleo** (tarefa 22e36179): com a MÊTIS atual e a nativa abertas, cada terminal fica num app por vez; o outro mostra "Aberto na MÊTIS nativa" com **Trazer para cá**. O tema do terminal escolhido em qualquer um dos dois vale para os dois | Tudo o que decide: `dono` da sessão em `sessions.py` (`entrar`/`sair`, folga de 3 s, dono guardado na `meta` e mantido 20 s depois de reiniciar o núcleo), `?cliente=janela\|nativa&tomar=1` no WebSocket do PTY, os textos `{"type":"ocupada"}` e `{"type":"levada"}` antes do fechamento 4409, o evento `session.dono`; o ajuste `tema_terminal` (`{nome, cores}` com as chaves do xterm) | Na MÊTIS atual: o véu do `TerminalView.tsx`, que não religa depois de 4409 e volta sozinho quando a nativa larga; o `termTheme` do `localStorage` sincronizado com `tema_terminal` (`App.tsx`) | pronta (nativa: véu no painel, **Devolver à MÊTIS atual**, Ajustes → Aparência → Terminal) |

---

## 10. Atualização da MÊTIS

Trilha à parte das fases: entra já na MÊTIS atual (quase tudo mora no núcleo, que é compartilhado) e o app novo herda. Cada item, ao entrar, é registrado na tabela 9.2 como qualquer atualização.

### 10.1 Como é hoje

```mermaid
flowchart LR
  A["lote termina"] --> B["main por fast-forward<br/>a mao"]
  B --> C["tag e push<br/>a mao, push as vezes bloqueado"]
  C --> D["metis atualizar<br/>num terminal"]
  D --> E["uv sync, npm ci, build do Rust<br/>3 a 4 min no Intel, esperando"]
  E --> F["fechar e abrir<br/>a mao"]
  F --> G["reiniciar o nucleo<br/>fecha todos os terminais"]
```

| Dor | De onde vem |
|---|---|
| **Passos manuais** do lote até a versão nova rodando (main, tag, push, atualizar, fechar e abrir, reiniciar) | `scripts/instalar.sh`, `metis atualizar` (`core/src/harness_core/updates.py`) e o fluxo de lançamento feito à mão a cada versão |
| **Reiniciar o núcleo fecha os terminais e os agentes**, então a janela nova acaba rodando com o núcleo velho até haver uma hora em que dá para perder tudo | O núcleo é dono dos PTYs (`pty_session.py`); o terminal morre com o processo |
| Espera do build na hora de atualizar, mesmo quando a mudança foi só no Python | `instalar.sh` compila a cópia inteira no momento em que é chamado |
| Cadeia frágil: a cópia instalada procura a versão nova na pasta de onde o instalador rodou | Incidente "metis atualizar não achava a v1.9.0 porque a cópia instalada apontava para uma worktree apagada" |

### 10.2 O que o Pedro quer (2026-12-09)

1. **Acabar com os passos manuais** e **não perder os terminais ao reiniciar** (as duas dores maiores).
2. **Aplicar sozinha**: quando nenhum agente estiver trabalhando, ou da próxima vez que a MÊTIS abrir, com uma tela de carregamento e as novidades da versão.
3. **Build no próprio Mac** enquanto só ele usa; o build pelo GitHub fica no radar (10.6).

### 10.3 Como fica

```mermaid
flowchart LR
  A["lote termina<br/>ou metis lancar"] --> B["Lancar<br/>main, versao, changelog, tag, push"]
  B --> C["Preparar em segundo plano<br/>copia, build, teste rapido"]
  C --> D{"pronta"}
  D -- "nenhum agente trabalhando" --> E["Aplicar"]
  D -- "MÊTIS abre" --> E
  D -- "Atualizar agora" --> E
  E --> F["tela de carregamento<br/>com as novidades"]
  F --> G["app trocado e aberto de novo<br/>nucleo reiniciado<br/>terminais vivos"]
  G -- "nucleo novo nao sobe" --> H["volta sozinha<br/>para a versao anterior"]
```

1. **Lançar (sem mão).** Um comando, `metis lancar` (nome definido na v1.17.0), que o fim do lote chama sozinho e que também roda à mão: confere que o main está verde, sobe o main por fast-forward, propõe a versão pelo SemVer a partir dos commits (`feat:` sobe a menor, `fix:` a correção), escreve a entrada do `CHANGELOG.md`, cria a tag e faz o push. Se o push for bloqueado (a proteção automática dos agentes), a versão fica pronta e o sino mostra "publicar vX" com um botão, que o Pedro aperta.
2. **Repositório fixo.** A MÊTIS guarda o caminho do repositório principal (o `git rev-parse --git-common-dir`, nunca a worktree de onde algo rodou) e procura a versão nova só nele. Fecha o buraco do incidente da worktree apagada.
3. **Preparar em segundo plano.** Ao ver a tag nova (logo depois de lançar e a cada poucas horas), o núcleo monta a cópia em `~/.harness/versoes/<tag>` com prioridade baixa (`uv sync`, `npm ci`, build), enquanto o Pedro trabalha. Depois faz um **teste rápido**: sobe o núcleo novo numa porta à parte com uma pasta de dados temporária (para não rodar rotinas e automações em dobro) e confere se ele responde. Só então a versão fica **pronta**; se algo falhar, ela fica **com erro**, com o log, e a versão em uso segue intacta.
   **Feito na v1.18.0 (`core/src/harness_core/preparar.py`):** a checagem roda ao subir o núcleo, logo depois de um lançamento (`metis lancar` ou o fim do lote) e a cada **2 horas** (antes, a busca de versão era a cada 6 h). A montagem é o `instalar.sh --preparar` da própria versão nova, com `nice` e `taskpolicy -b`; o app pronto fica em `~/.harness/versoes/<tag>/.pronta/MÊTIS.app`. O teste rápido sobe o executável do `.venv` da cópia com `HOME`, pasta de dados, Brain, pastas de projeto e `.claude.json` temporários e `METIS_TESTE_RAPIDO=1` (sem agendador), então nenhuma rotina, automação ou tarefa da coluna Auto roda em dobro, e confere `/health` (com a versão certa) e `/sessions`. Estados: `preparando`, `pronta` e `erro` (em `~/.harness/preparo.json`, registro em `~/.harness/preparo/<tag>.log`). Só a pronta é oferecida (o aviso "vX pronta" sai quando ela fica pronta); a com erro não é tentada de novo sozinha, só pelo **Tentar de novo** em Ajustes → Sobre ou pelo `metis preparar`. Enquanto a A4 não chega, aplicar continua sendo o **Atualizar** de hoje, que agora pula o `npm ci` e o build quando acha a versão preparada e testada.
4. **Aplicar sozinha**, por um destes gatilhos, o que vier primeiro:
   - **Nenhum agente trabalhando:** nenhuma sessão em "trabalhando", nenhum lote ou tarefa da coluna Auto rodando, nenhuma automação em execução, nada digitado nos últimos minutos (5 min de partida, ajustável);
   - **Na abertura:** a janela abre e há versão pronta;
   - **Atualizar agora:** o botão no sino ou em Ajustes → Sobre.
   Se a versão ainda não estiver pronta, nenhum gatilho espera o build na frente do Pedro: ela continua preparando e aplica no próximo gatilho.
5. **Tela de carregamento com as novidades.** Na hora de aplicar, uma tela cobre a janela com o passo atual (trocando o app, reiniciando o núcleo, religando os terminais) e **"O que há de novo"**: as entradas do `CHANGELOG.md` entre a versão em uso e a nova, já em português do jeito que o changelog é escrito. A tela some sozinha quando a MÊTIS nova está de pé.
6. **A janela se troca sozinha.** Um ajudante espera a MÊTIS fechar, troca o `MÊTIS.app`, abre de novo e passa à janela nova que deve mostrar a tela das novidades. Sem ⌘Q.
7. **Terminais vivos ao reiniciar o núcleo:**
   - **Paliativo, primeiro (A2, feito em 2026-12-10, `core/src/harness_core/reabrir.py`):** ao reiniciar, o núcleo reabre as conversas do Claude e do Codex que estavam abertas, cada uma com `--resume` na mesma pasta, aba e lugar da divisão (a MÊTIS já sabe retomar uma sessão). Perde-se só o turno que estivesse no meio, e o gatilho do item 4 já evita isso. Terminais de shell comum voltam vazios na mesma pasta.
   - **Definitivo: o guardião dos terminais (A5, feito em 2026-12-10, `core/src/harness_core/guardiao.py`).** Um processo pequeno, separado do núcleo, que só segura os PTYs (abre, guarda o backlog, repassa entrada e saída) e fala com o núcleo por um socket local. O núcleo pode reiniciar quantas vezes quiser e se liga de novo aos terminais vivos. O guardião quase nunca muda: o protocolo dele tem versão, e ele só é trocado quando nenhum terminal está aberto (ou no próximo login).
     - **Como ficou:** `python -m harness_core.guardiao --home <pasta>`, subido pelo núcleo solto dele (sessão própria), com o mesmo Python da cópia instalada. Socket `~/.harness/guardiao.sock` (0600) e chave `~/.harness/guardiao.chave` na primeira mensagem. Cada perfil e a MÊTIS de desenvolvimento têm o próprio guardião, porque cada um tem a própria pasta.
     - **Protocolo 1** (tabela completa na docstring de `guardiao.py`): quadros `>II` com cabeçalho JSON e corpo cru (a saída e a entrada do terminal vão sem base64). O `ola` é fixo para sempre; depois dele, o protocolo só cresce, e mensagem desconhecida volta como `erro`. No `ola`, o guardião manda o estado de cada terminal, com a `meta` da sessão (tipo, título, conta, estado, conversa, token da central de MCP) e as mensagens da barra que esperavam a vez; em seguida, o histórico de cada um.
     - **No núcleo** (`guardiao_cliente.py`): `PtyRemota`, com a mesma interface do `PtySession` e um espelho do histórico. A espera da entrega da mensagem da barra continua no núcleo (CLI pronta, menu fechado); quando chega a vez, colagem, espera e Enter vão ao guardião de uma vez (`entregar`), então o Enter sai mesmo que o núcleo reinicie no meio. A mensagem que ainda espera fica guardada no guardião (`fila_mais`) e o núcleo seguinte a entrega.
     - **Reiniciar:** a janela de hoje já pede `/sistema/reabrir/guardar` antes de `/desligar`; o núcleo trata o `/desligar` que vem até 2 minutos depois como reinício e se solta do guardião em vez de fechar os terminais (`/desligar?terminais=manter|fechar` para dizer explicitamente). SIGTERM de fora também mantém os terminais. Desligar de vez (`metis desligar`, Ajustes, trocar de perfil) fecha os terminais e o guardião. O relay dos hooks lê o endereço e o token do núcleo de agora em `~/.harness/nucleo.env` e tenta de novo por até 15 s quando o núcleo está reiniciando (menos o `UserPromptSubmit`, que seguraria a mensagem). Os tokens da central de MCP das sessões religadas continuam valendo. A tarefa da coluna Auto cujo terminal seguiu vivo volta a "rodando". O A2 fica como reserva: quando o guardião não está de pé, a reabertura com `--resume` segue valendo.
     - **Troca:** a versão do guardião é a impressão do código dele (`guardiao.py`, `pty_session.py`, `ptyexec.py`). Um núcleo que acha um guardião de outra versão segue com ele enquanto houver terminal vivo e o troca quando o último fecha; sem terminais, troca na hora. No próximo login não há guardião, e o primeiro núcleo sobe o da versão instalada.
     - **Limites conhecidos:** se a porta do núcleo mudar no reinício (a de sempre ocupada), a central de MCP das sessões religadas fica fora até a sessão reabrir, porque o endereço vai na linha de comando da CLI. O lote da coluna Auto que rodava ainda volta "esperando" (o orquestrador religado segue trabalhando, mas a espera do lote era do núcleo antigo). O `/recursos` passa a contar a memória dos terminais nas sessões, e não mais no núcleo.
8. **Voltar.** Se o núcleo novo não responder em alguns segundos depois de aplicar, a MÊTIS volta sozinha para a cópia anterior e avisa. Voltar de propósito continua sendo um clique em Ajustes → Sobre (as duas cópias mais novas ficam guardadas).

   **Itens 4, 5, 6 e 8 feitos na v1.19.0 (A4, `core/src/harness_core/aplicar.py`):**
   - **Gatilhos e tempo:** "nenhum agente trabalhando" vale só com a janela aberta (o núcleo confere a cada 30 s) e conta **5 minutos** sem atividade (ajuste `atualizar_ocioso_min`: 5, 10, 15, 30 ou 0, "só ao abrir", em Ajustes → Sobre → Entrar sozinha). Atividade é tecla nos terminais, tecla ou clique na janela (a janela manda no máximo um aviso a cada 20 s) e sessão que mudou de estado (um agente que acabou de terminar conta). Seguram também tarefa da coluna Auto, lote, automação rodando ou esperando aprovação, preparação e lançamento no meio. Com a janela fechada, a versão espera a abertura, para o Pedro ver as novidades.
   - **Na abertura e no Atualizar agora**, o agente no meio do turno não segura, porque o guardião (A5) o mantém vivo; seguram só o lote, a automação, a preparação e o lançamento (e, sem o guardião, a sessão trabalhando). O Atualizar agora de Ajustes → Sobre mostra o que segura e oferece **Atualizar mesmo assim**.
   - **O ajudante** roda o código da versão **em uso** (a que sabe voltar), solto do núcleo: guarda o app em uso em `versoes/<anterior>/.pronta` (pronto e testado, então voltar não tem build), troca o `MÊTIS.app`, desliga o núcleo como reinício (guarda as sessões e mantém os terminais), sobe o da cópia nova com o mesmo ambiente e um token novo e espera **60 s** pelo `/health` com a versão certa e o `/sessions`. Só então grava "aplicada", pede à janela para fechar (ela lê o passo `abrindo` em `aplicar.json`; se não fechar em 20 s, recebe SIGTERM) e abre o app novo, que se liga ao núcleo já de pé.
   - **Volta:** núcleo novo sem resposta (ou qualquer falha na troca) derruba o núcleo novo, devolve o app anterior, sobe o núcleo anterior e marca a versão nova como **com erro** no `preparo.json` (tira o `.pronta/testada`): ela não entra de novo sozinha. A janela, que é a do app anterior, se religa (`core_reconnect`) e mostra o aviso; com ela fechada, o núcleo avisa pelo Mac ao subir.
   - **Voltar de propósito:** **Voltar para vY** em Ajustes → Sobre usa a mesma troca quando o app da anterior ficou guardado; cópia de antes da A4 volta pelo terminal com o `instalar.sh`, como antes.
   - **Limites conhecidos:** a tela some ao fechar a janela velha e só volta quando a nova abre (alguns segundos sem tela, no passo `abrindo`). O lote da coluna Auto que fica "esperando" depois de um reinício (limite da A5) segura a aplicação sozinha até o Pedro tratá-lo; o Atualizar mesmo assim passa por cima.
   - **Voltar segura a versão deixada (v1.19.2):** na prova no Mac (2026-12-11), o Voltar da v1.19.1 para a v1.19.0 trocou certo, mas a janela da v1.19.0 abriu e o gatilho da abertura aplicou a v1.19.1 de novo em 7 s. Agora o Voltar grava a versão deixada em `~/.harness/aplicar-segura` e a abertura e o ocioso a pulam; ela entra pelo Atualizar agora, e uma versão mais nova que ela entra normalmente. Como quem respeita a trava é o núcleo da versão para onde se volta, ela vale ao voltar para a v1.19.2 ou mais nova.
9. **A MÊTIS de desenvolvimento não muda:** continua rodando do repositório, em `~/.harness-dev`, sem se atualizar sozinha.

### 10.4 Ordem e esforço

Pela prioridade do Pedro (passos manuais e terminais), nesta ordem:

| # | Item | Onde mora | Esforço | Depende de |
|---|---|---|---|---|
| A1 | Lançar sem mão + repositório fixo (itens 1 e 2) · **feito na v1.17.0** | Núcleo e `metis` | 1 a 1,5 dia | — |
| A2 | Conversas reabertas com `--resume` depois de reiniciar (item 7, paliativo) · **feito na v1.17.0** | Núcleo | 0,5 a 1 dia | — |
| A3 | Preparar em segundo plano com teste rápido (item 3) · **feito na v1.18.0** | Núcleo e `instalar.sh` | 1 a 2 dias | A1 |
| A4 | Aplicar sozinha, tela de carregamento com novidades, troca da janela e volta automática (itens 4, 5, 6 e 8) · **feito na v1.19.0** | Núcleo, casca e tela (a tela registrada em 9.2 como "falta no Swift") | 1,5 a 2,5 dias | A2, A3 |
| A5 | Guardião dos terminais (item 7, definitivo) · **feito na v1.18.0** | Processo novo, no pacote do núcleo | 3 a 5 dias | — |

**Total: 7 a 12 dias ativos**, na MÊTIS atual, antes ou junto da F0. O A5 precisa estar pronto **antes da F2**, porque é a partir dela que os terminais passam a ser usados no app novo, e os dois apps reiniciando o mesmo núcleo não podem derrubar os agentes. O A5 mexe no PTY, a parte mais sensível do núcleo: entra com os testes de terminal de hoje (`test_pty_session`, `test_v180_terminal`) como régua.

### 10.5 No app em Swift

- **F1:** o app novo já nasce com a tela de carregamento e a troca de si mesmo; a parte de núcleo (lançar, preparar, gatilhos, guardião) é a mesma e não se repete.
- **Durante o paralelo:** a preparação monta as duas coisas, a MÊTIS atual e o app novo (`mac/scripts/montar.sh release`, SwiftPM), na mesma cópia da versão, e o ajudante da A4 troca os dois apps; o app novo só é montado quando está instalado, e a falha dele não segura a versão (feito na F1).
- **F5:** o `instalar.sh` passa a montar só o app Swift; sem Rust e sem o pacote React, o build da versão fica mais curto (o tempo do `xcodebuild` de release no i9 é medido na F0).
- **Sparkle** (o atualizador padrão de apps de Mac) **não entra**: ele serve para distribuir um app pronto a outras pessoas; aqui é um Mac e um usuário, e o build é local.

### 10.6 No radar

- **Build pelo GitHub:** a cada tag, um runner macOS do GitHub Actions monta o app e a MÊTIS só baixa a versão pronta. Mais rápido para o Pedro e sem ferramentas de build no Mac de uso. Custo: minutos de máquina macOS num repositório privado, que contam em dobro ou mais no plano do GitHub (a verificar), e a assinatura passa a importar (app baixado da internet). Vale quando houver outra pessoa usando, ou se o build local incomodar.
- **Assinatura e notarização da Apple** (conta de desenvolvedor paga, a verificar): só se a MÊTIS for para outras pessoas; aí o Sparkle volta a fazer sentido.

---

## 11. Tarefas para o kanban

> **Situação (2026-12-09):** as 20 tarefas dos cinco lotes abaixo já estão no kanban do Personal Harness. A ordem de execução, em 10 etapas para montar os lotes da coluna Auto, está em [`ETAPAS-MIGRACAO-SWIFT.md`](ETAPAS-MIGRACAO-SWIFT.md). Os blocos abaixo ficam como registro do que foi lançado: não lance de novo.

Para pôr o plano em prática. Cada bloco abaixo é um **lote** no formato de entrada do agente **Gerente de Projetos** (Tarefa, Prazo, Prioridade, Contexto), com as tarefas separadas por `---`. É só copiar o bloco inteiro do lote para a barra de entrada do Gerente.

**Lance um lote de cada vez**, só quando a condição dele se cumprir, para o kanban não encher de tarefa que ainda não pode andar. Prazos ficam "sem prazo definido": ponha a data antes de mandar, se quiser. O kanban não tem campo de dependência, então ela vai escrita no Contexto ("Depende de").

| Lote | Quando lançar | Tarefas | Esforço somado |
|---|---|---|---|
| 1 | Agora | Trilha de atualização (A1 a A5) e a prova (F0) | 9 a 16 dias ativos |
| 2 | Quando a F0 passar nos critérios da seção 6.1 | Base do app novo (F1) e Terminais e navegador (F2) | 9 a 17 dias |
| 3 | Quando os terminais do app novo estiverem no uso diário | Telas de lista e formulário (F3) e o corte | 6 a 10 dias |
| 4 | Depois do corte | Telas ricas (F4) | 8 a 14 dias |
| 5 | Quando toda linha da seção 9 estiver pronta ou descartada | Troca (F5) | 1 a 3 dias |

As fases opcionais (F6 ilhas web, F7 núcleo em Swift) não viram tarefa agora: são decisões para depois da troca.

### Lote 1: lançar agora

```text
Lance estas tarefas no projeto Personal Harness. O plano é o docs/MIGRACAO-SWIFT.md do repositório da MÊTIS.

Tarefa: Lançar versão nova da MÊTIS sem passos manuais (A1)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: Hoje, do lote terminado até a versão nova rodando, tudo é à mão: subir o main, criar a tag, fazer o push (às vezes bloqueado), rodar metis atualizar, fechar e abrir. E a cópia instalada procura versão nova na pasta de onde o instalador rodou, o que já quebrou quando uma worktree foi apagada. Plano na seção 10.3, itens 1 e 2, do docs/MIGRACAO-SWIFT.md. Escopo: um comando (ex.: metis lancar) que o fim do lote chama sozinho e que também roda à mão: confere o main verde, sobe por fast-forward, propõe a versão pelo SemVer a partir dos commits feat/fix, escreve a entrada do CHANGELOG.md, cria a tag e faz o push; se o push for bloqueado, a versão fica pronta e o sino mostra "publicar vX" com um botão. A MÊTIS passa a guardar o caminho do repositório principal (git rev-parse --git-common-dir) e procurar versão nova só nele. Definir o nome do comando. Critério: lançar uma versão de teste sem nenhum passo à mão além de aprovar o push; a instalação e o metis atualizar de hoje continuam funcionando; a linha entra na tabela 9.2 do plano.

---

Tarefa: Reabrir as conversas dos agentes depois de reiniciar o núcleo da MÊTIS (A2)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: Reiniciar o núcleo fecha todos os terminais e agentes, porque o núcleo é dono dos PTYs. Isso faz a janela nova rodar com o núcleo velho até haver uma hora em que dá para perder tudo. É o paliativo até o guardião dos terminais (A5). Plano na seção 10.3, item 7. Escopo: ao reiniciar, o núcleo reabre as conversas do Claude e do Codex que estavam abertas, cada uma com --resume na mesma pasta, aba e lugar da divisão; terminais de shell comum voltam vazios na mesma pasta; definir o que acontece com sessão que estava no meio de um turno. Critério: reiniciar o núcleo com 3 conversas abertas (Claude e Codex) e as 3 voltarem com o histórico; os testes de sessão do núcleo seguem verdes; a linha entra na tabela 9.2 do plano.

---

Tarefa: Preparar a versão nova da MÊTIS em segundo plano com teste rápido (A3)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Hoje o build da versão (uv sync, npm ci, 3 a 4 minutos de Rust no Intel) acontece na frente do Pedro, na hora de atualizar. Plano na seção 10.3, item 3. Depende de: A1. Escopo: ao ver tag nova no repositório principal (logo depois de lançar e a cada poucas horas), o núcleo monta a cópia em ~/.harness/versoes/<tag> com prioridade baixa; depois sobe o núcleo novo numa porta à parte com uma pasta de dados temporária (para não rodar rotinas e automações em dobro) e confere se ele responde; a versão fica "pronta" ou "com erro" com o log, e a versão em uso segue intacta. Critério: tag nova vira "pronta" sem o Pedro fazer nada; uma versão com o núcleo quebrado de propósito fica "com erro" e não é oferecida; a linha entra na tabela 9.2 do plano.

---

Tarefa: Aplicar a versão nova da MÊTIS sozinha com tela de novidades (A4)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: O Pedro escolheu que a versão pronta se aplique sozinha quando nenhum agente estiver trabalhando ou na próxima vez que a MÊTIS abrir, com uma tela de carregamento mostrando as novidades. Plano na seção 10.3, itens 4, 5, 6 e 8. Depende de: A2 e A3. Escopo: gatilhos (nenhuma sessão trabalhando, nenhum lote ou automação rodando e nada digitado por alguns minutos, 5 de partida; abertura da janela; botão Atualizar agora no sino e em Ajustes → Sobre); se a versão não estiver pronta, nenhum gatilho espera o build; tela que cobre a janela com o passo atual e "O que há de novo" tirado do CHANGELOG.md entre a versão em uso e a nova; ajudante que espera a MÊTIS fechar, troca o app e abre de novo, sem ⌘Q; volta sozinha para a versão anterior se o núcleo novo não responder. Definir quantos minutos sem atividade contam. Critério: uma versão de teste se aplica sozinha com os agentes parados e mostra as novidades; outra se aplica na abertura; uma quebrada volta sozinha para a anterior; voltar por Ajustes → Sobre continua funcionando; a linha entra na tabela 9.2 do plano, com a tela marcada como "falta no Swift".

---

Tarefa: Separar o guardião dos terminais do núcleo da MÊTIS (A5)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: Para o núcleo reiniciar sem derrubar os agentes, os terminais precisam morar fora dele. Plano na seção 10.3, item 7, e risco na seção 7.3. Tem de estar pronto antes da F2 da migração para Swift, quando os dois apps passam a usar os mesmos terminais. Escopo: um processo pequeno, no pacote do núcleo, que só segura os PTYs (abre, guarda o backlog, repassa entrada e saída) e fala com o núcleo por um socket local com protocolo versionado; o núcleo se liga de novo aos terminais vivos depois de reiniciar; a entrega da mensagem da barra continua no núcleo; o guardião só é trocado sem terminais abertos ou no próximo login. Definir o protocolo entre núcleo e guardião. Critério: reiniciar o núcleo com agentes trabalhando e eles seguirem trabalhando, com a tela religada; nenhuma mensagem da barra perdida; os testes test_pty_session e test_v180_terminal seguem verdes; a linha entra na tabela 9.2 do plano.

---

Tarefa: Provar a MÊTIS em Swift com terminal e tela nativos antes de migrar (F0)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: A migração para Swift e SwiftUI só segue se uma prova de 2 a 4 dias passar. Plano na seção 6 (F0) e critérios na seção 6.1 do docs/MIGRACAO-SWIFT.md. Escopo: esqueleto do app novo (SwiftPM ou XcodeGen montado por script, nunca .pbxproj solto) ao lado da MÊTIS atual, com outro identificador; janela ligada ao núcleo de uso; um terminal SwiftTerm ligado ao WebSocket do PTY de uma sessão real do Claude Code e uma do Codex; uma tela nativa simples (Ajustes → Sistema) com os tokens do tema; medidas de memória, CPU e tempo de build contra a tela React. Definir onde o app novo mora (pasta no repositório, ex.: mac/, ou repositório próprio) e o novo jeito de o Pedro revisar telas nativas (foto da tela pelo agente, app de desenvolvimento aberto ao lado). Fora do escopo: qualquer tela além da de teste. Critério: relatório com os 6 critérios da seção 6.1 respondidos com dado; recomendação de seguir ou parar (opção D); a MÊTIS atual não foi alterada.
```

### Lote 2: quando a F0 passar

```text
Lance estas tarefas no projeto Personal Harness. O plano é o docs/MIGRACAO-SWIFT.md do repositório da MÊTIS.

Tarefa: Montar a base da MÊTIS nova em Swift ligada ao núcleo (F1)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: Primeira fase do app novo, que nasce do zero em Swift e SwiftUI como outro cliente do mesmo núcleo Python, ao lado da MÊTIS atual. Plano nas seções 4.2 e 6 (F1). Depende de: F0 aprovada. Escopo: janela e moldura; achar, subir e reiniciar o núcleo (runtime.json, token, PATH do shell de login); perfis; cliente da API com os tipos de app/src/types.ts (portados ou gerados do OpenAPI do FastAPI, definir qual); tokens do tema e fontes; barra lateral com Equipe e Projetos; avisos; captura e ⌥Espaço atrás de um ajuste; menus nativos; tela de carregamento com novidades e troca de si mesmo ao aplicar uma versão; o app novo entra na preparação em segundo plano (A3). Critério: o app novo abre, troca de perfil e mostra o núcleo de uso sem atrapalhar a MÊTIS atual; a linha Base da tabela 9.1 vira "pronta".

---

Tarefa: Levar os terminais da MÊTIS para o app em Swift com SwiftTerm (F2)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: A tela de terminais é a mais usada e a primeira a ir para o uso diário no app novo. Plano na seção 6 (F2) e ponto 1 da seção 3. Depende de: F1 e A5 (guardião dos terminais). Escopo: cartões de worktree com as sessões, abas, divisão, layouts salvos, terminal flutuante, ⌘J/⌘K, hibernação e histórico; terminal SwiftTerm com o tema do Ghostty e as fontes da MÊTIS; ligação ao WebSocket do PTY de hoje com a reposição do backlog (partir do mac/Sources/MetisNativo/TerminalPTY.swift da F0: Metal, 5.000 linhas de histórico, links sempre sublinhados); conferir com dado o que a F0 não exercitou (mouse com vim ou htop, clique em link, rolagem até o resultado da busca, o U+200A depois do ✨ do Codex). Fora do escopo: barra de entrada, conversa e navegador (outras tarefas). Critério: Claude Code e Codex reais sem diferença visível para o xterm.js (tela alternativa, menus, mouse, colagem, cores, redimensionar, busca, links); a mesma sessão não é aberta nos dois apps ao mesmo tempo; a linha Terminais da tabela 9.1 vira "em andamento".

---

Tarefa: Levar a barra de entrada, a barra de status e a conversa para o app em Swift (F2)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: Completa a tela de terminais do app novo. Plano na seção 6 (F2) e ponto 2 da seção 3 (a conversa desenhada entra como ilha web num WKWebView, não nativa). Depende de: terminais no app em Swift. Escopo: barra de entrada com voz, anexo com prévia (arrastar, colar, clipe), modelo e força, @nota e /comando, mandando pelo núcleo (submit e paste) como hoje, com a detecção de menu e caixa do TerminalView.tsx (noteHold, findInputBox, aviso {"type":"menu"}) portada, porque sem ela a F0 viu o submit cair dentro de um diálogo do Codex; colar imagem pelo sistema; barra de status com contexto, custo e cota; conversa desenhada como ilha web; foco e teclado entre terminal, barra e ilha. Critério: uma semana usando os terminais só no app novo sem mensagem da barra perdida; o teste test_v180_terminal segue verde; a linha Terminais da tabela 9.1 vira "pronta".

---

Tarefa: Levar o navegador embutido da MÊTIS para o app em Swift (F2)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: O navegador embutido é muito usado e hoje é uma janela do macOS por cima da tela, sobre um recurso instável do Tauri. No app novo vira uma view normal do layout. Plano na seção 2.1 e na seção 6 (F2). Depende de: F1. Escopo: abas com WKWebView ao lado dos terminais; cofre de cookies por perfil (WKWebsiteDataStore), importação do Chrome, foto da página, user agent e zoom, downloads em ~/Downloads, modo de design mandando HTML e estilo para a barra; comandos navegador_* dos agentes chegando ao app certo com os dois abertos (definir a regra). Critério: os comandos dos agentes funcionam no app novo; o teste test_v100_navegador do núcleo segue verde; menus e seleções não abrem mais por baixo da página; a linha Navegador da tabela 9.1 vira "pronta".
```

### Lote 3: quando os terminais do app novo estiverem no uso diário

```text
Lance estas tarefas no projeto Personal Harness. O plano é o docs/MIGRACAO-SWIFT.md do repositório da MÊTIS.

Tarefa: Levar o Início e a Entrada para o app em Swift (F3)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas de dados do app novo, na F3 do plano (seção 6). Depende de: F1. Escopo: Início com a ágora e os agentes em ação; Entrada com aprovações, perguntas, entregas, erros, rotinas e precedentes, filtros, J/K e o item aberto ao lado (aprovar, responder, aceitar precedente, rodar rotina). A lista de funções está na seção 4 do docs/INTERFACE.md. Critério: todas as funções do Início e da Entrada de hoje existem no app novo ou foram descartadas pelo Pedro; a linha da tabela 9.1 vira "pronta".

---

Tarefa: Levar o Kanban e o ⌘K para o app em Swift (F3)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas de dados do app novo, na F3 do plano (seção 6). Depende de: F1. Escopo: colunas com arrastar e soltar nativos; cartões com busto, subtarefas e Revisar; cartão aberto no jeito do ClickUp (status, prioridade, datas, descrição, checklist, anexos, agente e modelo, atividade e comentários); lote e coluna Auto com o painel do lote; rótulos, nota e excluir no menu do cartão; paleta ⌘K. Critério: todas as funções do Kanban de hoje existem no app novo ou foram descartadas pelo Pedro; os testes de kanban do núcleo seguem verdes; a linha da tabela 9.1 vira "pronta".

---

Tarefa: Levar Projetos, Git e Artefatos para o app em Swift (F3)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas de dados do app novo, na F3 do plano (seção 6). Depende de: F1. Escopo: aba Projetos com o roadmap editável, os agentes de apoio e a criação de projeto novo; painel Git com o diff, notas por linha que voltam ao agente, commit e PR; Artefatos com a lista e o artefato rodando isolado num WKWebView sem dados persistentes. Critério: todas as funções dessas telas de hoje existem no app novo ou foram descartadas pelo Pedro; as linhas da tabela 9.1 viram "pronta".

---

Tarefa: Levar Conectores e Ajustes para o app em Swift (F3)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas de dados do app novo, na F3 do plano (seção 6). Depende de: F1. Escopo: Conectores (galeria, contas, permissões por agente com os bustos, aprovação, painel da conta); Ajustes em todas as seções (aparência e temas, terminal, sistema, perfis e backup, Git) e Contas e uso com gráfico em Swift Charts; o tema criado por prompt passa a gerar tokens em JSON que o app novo lê (definir o formato). Critério: todas as funções dessas telas de hoje existem no app novo ou foram descartadas pelo Pedro; as linhas da tabela 9.1 viram "pronta".

---

Tarefa: Aplicar o corte da MÊTIS atual para só correções (F3)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: O plano combina um corte: quando o app novo cobrir Terminais, navegador, Kanban e Início, a MÊTIS atual passa a receber só correções e funcionalidade nova entra só no Swift. Plano nas seções 4.2 e 7.2. Depende de: as tarefas de Terminais, navegador, Início e Kanban no app em Swift prontas. Escopo: conferir a tabela 9.1 e a 9.2; registrar no plano e no Brain a data do corte; avisar nas regras do projeto (docs e instruções dos agentes) que tela React não recebe funcionalidade nova. Critério: a data do corte está no plano; nenhuma linha da 9.2 aberta depois dela é de funcionalidade nova no React.
```

### Lote 4: depois do corte

```text
Lance estas tarefas no projeto Personal Harness. O plano é o docs/MIGRACAO-SWIFT.md do repositório da MÊTIS.

Tarefa: Levar os Agentes, o Templo e os efeitos vivos para o app em Swift (F4)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas ricas do app novo, na F4 do plano (seção 6). Depende de: o corte aplicado. Escopo: Templo de dia e de noite com cada agente no posto, sprites por estado, câmera que aproxima e ficha; efeitos vivos (raios, aura, faíscas, brilho pelo contorno) em shaders Metal ou SpriteKit (definir qual); estúdio da sprite com o chat do GPT; Novo agente e Editar. Critério: todas as funções dessas telas de hoje existem no app novo ou foram descartadas pelo Pedro; CPU da tela do Templo medida e igual ou menor que a de hoje; a linha da tabela 9.1 vira "pronta".

---

Tarefa: Levar o Estudo para o app em Swift (F4)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas ricas do app novo, na F4 do plano (seção 6). Depende de: o corte aplicado. Escopo: planos de estudo com o cronograma e a proposta do agente, aula com a sprite do professor, O que você sabe, confiança em cinco botões, Pomodoro, aba do NotebookLM num WKWebView. Critério: todas as funções do Estudo de hoje existem no app novo ou foram descartadas pelo Pedro; os testes de estudo do núcleo seguem verdes; a linha da tabela 9.1 vira "pronta".

---

Tarefa: Levar o Brain para o app em Swift (F4)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: Telas ricas do app novo, na F4 do plano (seção 6) e ponto 4 da seção 3 (o editor de notas fica como ilha web com o CodeMirror). Depende de: o corte aplicado. Escopo: coluna com contadores por tipo e árvore; leitura da nota nativa com etiquetas, vizinhança e quem leu; grafo de forças em tela cheia (Grape ou simulação própria num Canvas, definir qual); editor de nota como ilha web. Critério: todas as funções do Brain de hoje existem no app novo ou foram descartadas pelo Pedro; a linha da tabela 9.1 vira "pronta".

---

Tarefa: Levar Quadros e Automações para o app em Swift com canvas próprio (F4)
Prazo: sem prazo definido
Prioridade: Normal
Contexto: O maior pedaço sem equivalente nativo: o canvas de nós com ligações, pan, zoom e minimapa é feito à mão. Plano na seção 6 (F4) e ponto 5 da seção 3. Depende de: o corte aplicado. Escopo: canvas próprio em SwiftUI para os Quadros e para as Automações; painel do passo, versões, ensaio, aprovação e execuções das Automações. Se o prazo apertar, definir com o Pedro se alguma das duas fica como ilha web por mais tempo. Critério: todas as funções dessas telas de hoje existem no app novo ou foram descartadas pelo Pedro; os testes de automações do núcleo seguem verdes; as linhas da tabela 9.1 viram "pronta".
```

### Lote 5: quando toda linha da seção 9 estiver pronta ou descartada

```text
Lance esta tarefa no projeto Personal Harness. O plano é o docs/MIGRACAO-SWIFT.md do repositório da MÊTIS.

Tarefa: Trocar a MÊTIS atual pelo app em Swift (F5)
Prazo: sem prazo definido
Prioridade: Alta
Contexto: Última fase obrigatória: o app novo vira a MÊTIS. Plano na seção 6 (F5) e na seção 10.5. Depende de: todas as linhas das tabelas 9.1 e 9.2 prontas ou descartadas pelo Pedro. Escopo: o app novo assume o identificador, o nome e o lugar em /Applications; a preparação em segundo plano passa a montar só o app Swift com xcodebuild; ⌥Espaço e avisos com a janela fechada passam para ele; saem o Tauri, o Rust e a tela React (Node só para as ilhas web); versão v2.0.0; a última versão Tauri fica guardada para voltar. Critério: uma semana de uso sem abrir o app antigo; instalação limpa sem Rust; voltar para a última versão Tauri por Ajustes → Sobre funciona.
```

| v1.20.0 | 2026-12-11 | **F1:** a base da MÊTIS nativa ligada ao núcleo, ao lado da atual; o tema passa a morar no núcleo; a troca de versão leva o app nativo junto | O ajuste `tema` (as duas MÊTIS seguem o mesmo); a janela nativa à parte da do app atual (`cliente: nativa` em `POST /sistema/janela` e `POST /sistema/aplicar`, `clientes` no `GET /sistema/aplicar`); o ajudante da A4 troca a `MÊTIS nativa.app` quando a versão traz uma pronta, espera ela fechar e a abre de novo (e a traz de volta se a versão voltar); o `instalar.sh` monta a nativa na preparação e na instalação, só quando ela está instalada | Na tela React, o tema lido e gravado no núcleo (`App.tsx`) | pronta (a tela nativa é a própria F1) |
---

## Premissas, pontos em aberto e próximo passo

**Premissas**
- O Mac de uso continua o i9 com macOS 26 durante a migração; o alvo mínimo do app novo é macOS 26.
- O núcleo continua em Python e compartilhado pelos dois apps até a troca; a API só cresce.
- O ritmo de trabalho segue parecido com o de novembro e dezembro.
- As versões são montadas no próprio Mac enquanto só o Pedro usa a MÊTIS.
- As versões de bibliotecas citadas vieram de pesquisa em 09/12/2026 e algumas são de fontes de terceiros; confirmar na F0: SwiftTerm (**confirmado: 1.99.6**, usado na prova), libghostty-vt 1.0, swift-sdk de MCP 0.12.x, Textual 0.x, Hummingbird 2.

**Em aberto**
- Se o `SpeechTranscriber` roda em português no Intel (só importa se o núcleo for para Swift).
- Se a CPU da tela web vem da tecnologia ou das animações. A F0 mediu uma tela sem animação (Recursos) e o React gastou cerca de 8% parado contra cerca de 1% no Swift, então uma parte vem da tecnologia.
- ~~Se o OpenAPI que o FastAPI gera é bom o bastante para gerar o cliente Swift~~: decidido na F1. Das 335 rotas do núcleo, nenhuma declara o tipo da resposta (todas devolvem `dict`) e os 118 esquemas são só de corpos de pedido; o gerador sairia com respostas sem tipo. Os tipos são **portados à mão** do `app/src/types.ts`, cada tela porta só o que usa, campos novos entram opcionais e o decodificador ignora o resto (`mac/Sources/MetisNucleo/API.swift`).
- Detalhes da trilha de atualização: ~~o nome do comando de lançar~~ (decidido na v1.17.0: `metis lancar`), quantos minutos sem atividade contam como "nenhum agente trabalhando" (5 de partida) e o protocolo entre o núcleo e o guardião dos terminais.
- ~~Formato do projeto e onde o app mora~~: decidido na F0. É SwiftPM puro, montado por `mac/scripts/montar.sh`, e mora na pasta `mac/` deste repositório, com o identificador `dev.pedroaquino.metis.nativo` ([`F0-PROVA-SWIFT.md`](F0-PROVA-SWIFT.md)).
- ~~O tema escolhido na tela React fica no `localStorage` do WebKit~~: na F1 a escolha foi para o núcleo (ajuste `tema`); a tela React grava nele e segue o que a nativa gravar, e o `localStorage` só vale até o núcleo responder.

**Próximo passo sugerido:** a etapa 1 do [`ETAPAS-MIGRACAO-SWIFT.md`](ETAPAS-MIGRACAO-SWIFT.md) (A1, A2 e F0) foi integrada no lote a0138050, na v1.17.0, e a F0 passou nos seis critérios (seção 6.1). Agora: a etapa 2 (A3 e A5) e as perguntas da seção 8 que faltam (a da revisão já foi respondida). As outras etapas entram quando a condição de cada uma se cumprir.

## Fontes consultadas (09/12/2026)

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) · [libghostty is coming](https://mitchellh.com/writing/libghostty-is-coming) · [awesome-libghostty](https://github.com/Uzaaft/awesome-libghostty)
- [MarkdownUI (modo de manutenção, aponta para o Textual)](https://github.com/gonzalezreal/swift-markdown-ui)
- [CodeEditSourceEditor](https://github.com/CodeEditApp/CodeEditSourceEditor) · [STTextView](https://github.com/krzyzanowskim/STTextView)
- [Grape (SwiftGraphs)](https://github.com/SwiftGraphs/Grape)
- [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk)
- [Hummingbird 2](https://hummingbird.codes/news/hummingbird-2)
- [WebKit para SwiftUI (WWDC25)](https://developer.apple.com/videos/play/wwdc2025/231/)
- [SpeechAnalyzer (WWDC25)](https://developer.apple.com/videos/play/wwdc2025/277/) · [visão geral com idiomas](https://blog.addpipe.com/apple-speechanalyzer-api/)
- [WhisperKit só em Apple Silicon (MacWhisper)](https://macwhisper.helpscoutdocs.com/article/29-switching-to-a-whisperkit-model)
- [macOS 26 é o último para Intel](https://www.techradar.com/computing/mac-os/its-official-your-intel-mac-wont-get-macos-27-with-macos-tahoe-26-marking-the-end-of-an-era)
