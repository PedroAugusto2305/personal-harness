# MÊTIS em Swift e SwiftUI: viabilidade e plano de migração

> Tarefa do kanban do Pedro (id 3b1a1870, coluna Auto): analisar se vale migrar a MÊTIS para Swift e SwiftUI, como e em que ordem. **Atualizado em:** 2026-12-09, sobre a `v1.15.0`.
> Só análise e plano: nenhum código do app mudou. A decisão é do Pedro (último item do checklist).

---

## 0. Resumo para decidir

**Recomendação: migrar, mas por etapas e só a parte do app (casca e telas). O núcleo em Python continua como motor sem tela, e migrar o núcleo é outra decisão, a tomar só depois da fase 4.** Antes de qualquer compromisso, uma prova de 2 a 4 dias decide se segue (fase 0).

| Pergunta | Resposta curta |
|---|---|
| Dá para fazer? | Sim. Quase tudo tem equivalente nativo ou biblioteca Swift madura. Cinco peças não têm (seção 3) e ficam como "ilhas web" num `WKWebView` ou no núcleo |
| Vale a pena? | Sim para a casca e as telas: a tela web é hoje quem mais gasta memória e CPU (seção 1.4), e boa parte dos incidentes do projeto são manias do WebKit dentro do Tauri. Não agora para o núcleo: seriam 33 mil linhas reescritas sem ganho de arquitetura |
| Completa ou por etapas? | Por etapas. A MÊTIS é a ferramenta com que a própria MÊTIS é construída; não pode parar meses |
| O que fica fora do Swift? | O núcleo em Python (por enquanto), o editor de código (Monaco), o editor de notas, o Mermaid e os artefatos, que são web por natureza. As CLIs dos agentes (Claude Code em Node, Codex em Rust) e o `notebooklm-py` nunca foram e nunca serão Swift |
| Quanto custa? | Fases 0 a 4 (app inteiro em Swift, núcleo em Python): **24 a 43 dias de trabalho ativo**, cerca de 2 a 4 meses no ritmo de dezembro. O núcleo em Swift, se um dia for decidido: mais 15 a 30 dias |
| Como a MÊTIS atual segue no ar? | O núcleo, os dados (`~/.harness`) e a API são os mesmos o tempo todo. O app novo é só outro cliente do mesmo núcleo; voltar é abrir o app antigo ou `metis atualizar v1.15.0` |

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
| Navegador embutido (abas, foto, cookies por perfil, user agent, zoom, downloads, modo de design) | `WKWebView` (ou `WebView`/`WebPage` do WebKit para SwiftUI, novo no macOS 26), `WKWebsiteDataStore(forIdentifier:)` por perfil, `WKScriptMessageHandler` no lugar do `metis://`, `takeSnapshot`, `WKDownloadDelegate` | ✅ | **Ganho grande:** deixa de ser uma janela por cima da tela; vira uma view normal no layout, e o problema do menu que abre por baixo acaba |
| Ponte do navegador para os agentes (`navegador_*` do MCP) | `evaluateJavaScript`, `callAsyncJavaScript` | ✅ | O núcleo continua dono do protocolo (`browser_bridge.py`); o app só executa |
| Captura rápida, ⌘K | SwiftUI + `NSPanel` | ✅ | |
| Instalação e `metis atualizar` | `xcodebuild` no lugar de `cargo` + `npm` | ✅ | Remove Rust da instalação; Node só enquanto houver ilha web |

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
| 2 | **Conversa desenhada** (Markdown com código, Mermaid, diffs, imagens, listas longas) | Markdown nativo: MarkdownUI está em modo de manutenção e o autor passou a trabalhar no **Textual** (0.x, novo) ([repo](https://github.com/gonzalezreal/swift-markdown-ui)). Mermaid **não tem** renderizador nativo | **Médio.** Listas longas de texto rico são um ponto fraco conhecido do SwiftUI; o Mermaid obriga um WebKit de qualquer jeito | **Ilha web primeiro**: a `ChatView` atual num `WKWebView` dentro da tela nativa de Terminais. Migrar para nativo só na fase 5, se a ilha incomodar |
| 3 | **Editor de código** (Monaco) | CodeEditSourceEditor (tree-sitter) se declara "não pronto para produção"; STTextView é só a caixa de texto, sem cor de sintaxe ([CodeEdit](https://github.com/CodeEditApp/CodeEditSourceEditor), [STTextView](https://github.com/krzyzanowskim/STTextView)) | Baixo (uso pouco frequente) | **Fica o Monaco numa ilha web.** Reavaliar quando o CodeEditSourceEditor chegar a uma versão estável |
| 4 | **Editor de notas do Brain** (CodeMirror 6 com prévia viva, `[[links]]`, callouts) | TextKit 2 escrito à mão | Médio (trabalho grande para pouco ganho) | **Fica o CodeMirror numa ilha web.** A leitura da nota pode ser nativa; só a edição fica web |
| 5 | **Canvas de Automações e Quadros** (nós, ligações, pan, zoom, minimapa) | Não há equivalente do React Flow em SwiftUI; feito à mão com `Canvas` + gestos | Médio (1.500+ linhas de interação para refazer) | Nativo na fase 4, depois das telas simples. Se apertar o prazo, fica como ilha web por mais tempo |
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
| A. Tudo de uma vez | Reescrever app e núcleo em Swift, trocar no fim | Uma linguagem no fim; sem período misto | 82 mil linhas reescritas com a MÊTIS congelada; a ferramenta que constrói a MÊTIS para de evoluir; um erro de fidelidade no terminal só aparece no fim | Não |
| **B. Por etapas, de fora para dentro, núcleo em Python** | Casca Swift primeiro (com a tela React dentro), depois tela por tela; o núcleo e a API não mudam | Cada fase vai para o uso sozinha e dá para voltar; dados e núcleo iguais; o risco maior (terminal) é testado cedo | Período misto (telas nativas e React no mesmo app); duas linguagens para sempre se o núcleo ficar | **Sim** |
| C. Núcleo primeiro | Reescrever o núcleo em Swift atrás da mesma API, a tela React continua | Testes do núcleo (pytest) viram a régua | Ataca a parte que não tem problema, sem ganho visível; o PTY é a parte mais sensível e foi a mais difícil de acertar | Não |
| D. Não migrar | Continuar em Tauri e atacar as dores pontuais | Zero custo de reescrita; mantém o Chrome como lugar de revisão | Continua com as manias do WebKit, três cadeias de build e a tela web pesada | Volta a valer se a fase 0 falhar |

### 4.2 A estratégia escolhida (B), em detalhe

1. **O núcleo é a costura.** O app em Swift é só outro cliente da mesma API HTTP/WS, como a tela React é hoje. Nenhum dado migra: `~/.harness`, o Brain, os agentes, as automações e os terminais vivos continuam onde estão.
2. **Casca Swift com a tela React dentro.** A primeira entrega troca o Tauri por um app Swift que carrega o mesmo pacote React num `WKWebView` (é isso que o Tauri faz por baixo). Os cinco comandos nativos (`core_info`, `core_restart`, `profile_switch`, `notify_native`, `capture_open`, mais o navegador e o menu Editar) viram uma ponte por `WKScriptMessageHandler`. A MÊTIS fica igual na tela, e o Rust sai.
3. **Tela por tela.** A barra lateral vira nativa; cada tela migrada passa a ser SwiftUI, e as que faltam continuam abrindo no `WKWebView` da tela React, por rota (o mesmo truque do `?captura=1` de hoje). Uma tela só tem um dono: ao começar a migrar, ela congela no React.
4. **Núcleo: decisão separada, depois da fase 4.** Se um dia for para Swift, o caminho é um núcleo Swift na frente, que atende as rotas já portadas e repassa as outras ao Python, módulo por módulo, com os testes do pytest reescritos como testes de contrato da API. Não antes de a tela estar toda nativa.

### 4.3 O que continua fora do Swift

| Peça | Por quê | Até quando |
|---|---|---|
| Núcleo Python (terminais, MCP, Brain, conectores, automações, estudo, voz, sprites) | Funciona, tem 68 arquivos de teste, não é onde dói; reescrever não muda a arquitetura | Até decisão própria depois da fase 4 |
| Comando `metis` | Mora no pacote do núcleo | Junto com o núcleo |
| Monaco, editor de notas, Mermaid | Sem equivalente nativo pronto | Reavaliar na fase 5 |
| Artefatos | O conteúdo é HTML | Sempre |
| Claude Code, Codex, git, `gh`, `notebooklm-py` | Ferramentas de terceiros | Sempre |

---

## 5. Como a MÊTIS atual continua funcionando

- **Mesmo núcleo, mesmos dados.** O app Swift e o app Tauri se ligam ao mesmo núcleo pelo `runtime.json`. O WebSocket do PTY já aceita mais de uma janela ligada à mesma sessão (cada uma é um `viewer`), então os dois apps podem abrir os mesmos terminais.
- **Lado a lado na fase 0 e na fase 1.** O app Swift entra com outro identificador (ex.: `dev.pedroaquino.metis.nativo`) e outro nome na pasta de Aplicativos até passar no checklist de paridade da fase 1; o ⌥Espaço fica num só (ajuste). Cuidado conhecido: duas janelas no mesmo terminal com tamanhos diferentes brigam pelo tamanho do PTY; na transição, abrir cada sessão em um app só.
- **Uma versão por fase.** Cada fase sai como versão marcada (`v2.0.0` para a casca Swift, porque muda a instalação; menores para cada leva de telas). O `instalar.sh` já guarda as duas cópias mais novas: **voltar é `metis atualizar v1.15.0`** (ou a última versão boa) e abrir o app de novo; os terminais seguem vivos porque o núcleo não cai.
- **API do núcleo só cresce.** Durante a transição, rota nova pode entrar, rota existente não muda de forma. Assim qualquer versão do app (Tauri, Swift misto, Swift) fala com o núcleo da vez.
- **Regra de funcionalidade nova.** Tela ainda em React recebe funcionalidade normalmente; tela em migração congela; tela migrada só evolui em Swift. Evita fazer a mesma coisa duas vezes.
- **A coluna Auto continua rodando.** Os agentes seguem usando o núcleo, o `metis` e o MCP de sempre; só a tela muda.

---

## 6. Plano em fases

Estimativas em **dias de trabalho ativo** do Pedro com agentes, a partir do ritmo do próprio projeto (82 mil linhas em cerca de 14 dias com commits, entre 07/11 e 09/12), com desconto por Swift: compilação mais lenta no Intel, agentes menos fluentes em SwiftUI no macOS e a exigência de paridade com o que já existe. A conversão para calendário usa o ritmo de novembro e dezembro (cerca de 4 dias ativos em 10).

```mermaid
flowchart LR
  F0["F0 Prova<br/>2–4 dias<br/>decide se segue"] --> F1["F1 Casca Swift<br/>3–6 dias<br/>sai o Tauri"]
  F1 --> F2["F2 Terminais nativos<br/>5–9 dias"]
  F2 --> F3["F3 Telas de lista e formulário<br/>6–10 dias"]
  F3 --> F4["F4 Telas ricas<br/>8–14 dias"]
  F4 --> F5["F5 Ilhas web (opcional)<br/>3–8 dias"]
  F4 -.-> F6["F6 Núcleo em Swift<br/>(decisão separada)<br/>15–30 dias"]
```

| Fase | Entrega | O que entra | Esforço | Riscos | Ganho | Pronto quando |
|---|---|---|---|---|---|---|
| **F0 Prova (decide se segue)** | Um app Swift de teste, ao lado da MÊTIS | Projeto SwiftPM/XcodeGen montado por script; janela com a tela React no `WKWebView` ligada ao núcleo de uso; um terminal **SwiftTerm** ligado ao WebSocket do PTY de uma sessão real do Claude Code e uma do Codex; uma tela simples nativa (Ajustes → Sistema) com os tokens do tema; medidas | 2–4 dias | Terminal não ficar fiel; build lento demais; agente não acertar SwiftUI sem várias voltas | Resposta com dado, não com opinião | Os critérios da seção 6.1 batem. Se não, opção D |
| **F1 Casca Swift** (`v2.0.0`) | A MÊTIS abre por um app Swift, com a tela de sempre | Janela e moldura; subir, achar e reiniciar o núcleo; PATH do shell; perfis; avisos e `--aviso`; ⌥Espaço e captura; seletor de pasta; menu Editar e de contexto nativos; zoom; **navegador embutido nativo** como view do layout (perfis de cookies, foto, user agent, downloads, modo de design, comandos dos agentes); `instalar.sh` e `metis atualizar` com `xcodebuild`; sai o Rust | 3–6 dias | Ponte JS ↔ Swift perder algum comando; assinatura ad-hoc e permissão de avisos | Uma linguagem a menos; navegador sem a janela por cima; colar e menus nativos | Checklist de paridade da casca (cada comando do Tauri tem o seu, o navegador passa nos testes `test_v100_navegador` do lado do núcleo), uso de 3 dias sem voltar ao Tauri |
| **F2 Terminais nativos** | A tela mais usada vira nativa | Barra lateral nativa; Terminais (cartões de worktree, abas, divisão, layouts, terminal flutuante, ⌘J/⌘K); **SwiftTerm** com tema do Ghostty e Fira Code/Geist Mono; barra de entrada (voz, anexo com prévia, modelo e força, `@nota`, `/comando`) entregando pelo núcleo como hoje; barra de status; **conversa como ilha web** | 5–9 dias | Fidelidade do terminal em sessão longa; foco e teclado entre terminal e ilha web | Desenho do terminal por Metal; colar imagem nativo; menos CPU com muitos terminais (a medir) | Uma semana de uso diário só pelos terminais nativos; nenhuma mensagem da barra perdida (os testes `test_v180_terminal` do núcleo seguem verdes) |
| **F3 Telas de lista e formulário** | As telas "de dados" | Ajustes (todas as seções, Contas e uso com Swift Charts), Conectores (galeria, contas, permissões, aprovação), Início e Entrada, Kanban (colunas, arrastar, cartão aberto, lote, coluna Auto), Projetos e roadmap, Artefatos (`WKWebView` isolado), Git (diff com notas), ⌘K | 6–10 dias | Volume; o cartão do kanban é grande (1.160 linhas hoje) | Arrastar e teclado nativos; menos manias do WebKit | Cada tela passa no checklist de paridade da `INTERFACE.md` (nenhuma função perdida) e o Pedro aprova pela foto ou pelo app |
| **F4 Telas ricas** | O que tem desenho e animação | Agentes (Templo de dia e de noite, sprites por estado, câmera, ficha), **efeitos vivos** em shaders Metal, estúdio da sprite e chat; Estudo (com o NotebookLM em `WKWebView`); Brain (árvore, nota, grafo de forças; editor como ilha web); **Quadros e Automações** (canvas próprio) | 8–14 dias | Canvas das automações é o maior pedaço sem equivalente; os efeitos vivos podem não ficar iguais | Animações na GPU; sai o React (fica só nas ilhas) | O pacote React some; Node só para montar as ilhas |
| **F5 Ilhas web (opcional)** | Menos WebKit | Conversa em Textual nativo, se a ilha incomodar; editor de nota em TextKit 2, se valer; Monaco fica | 3–8 dias | Listas longas de texto rico no SwiftUI | Menos memória | Decisão caso a caso, com medida |
| **F6 Núcleo em Swift (opcional, decisão separada)** | Uma linguagem só para o código próprio | Núcleo Swift na frente (Hummingbird), portando módulo por módulo e repassando o resto ao Python; PTY por último; voz e significado com troca de modelo | 15–30 dias | Regressão no PTY e na entrega de mensagens; refazer os vetores do Brain; reescrever 68 arquivos de teste | Sai o Python e o `uv`; um processo a menos | Só faz sentido se, depois da F4, o Python ainda incomodar na prática |

**Total das fases 0 a 4: 24 a 43 dias ativos, cerca de 2 a 4 meses de calendário.** Com a F5: 27 a 51. Com a F6: mais 15 a 30 dias ativos (1,5 a 3 meses).

**Caminho crítico:** F0 → F1 → F2. O terminal é o risco que decide tudo, por isso entra já na prova e é a primeira tela de verdade.

### 6.1 Critérios para seguir depois da F0

1. **Terminal fiel:** Claude Code e Codex reais funcionam no SwiftTerm sem diferença visível para o xterm.js: tela alternativa, menus do agente, mouse, colagem entre marcas, cores, redimensionar, reposição do backlog de uma sessão longa, busca e links.
2. **Velocidade do terminal:** rolar uma saída longa (ex.: `cat` de um arquivo grande) sem travar a janela, com CPU igual ou menor que o xterm.js medido no mesmo Mac.
3. **Build:** compilação incremental de uma mudança numa tela em até ~30 s no i9 (a confirmar na prova); instalação limpa sem Rust.
4. **Agente produtivo em SwiftUI:** a tela de teste fica pronta em poucas voltas, conferida por foto do app, sem o Pedro ter de abrir o Xcode.
5. **Revisão do Pedro:** o novo jeito de revisar (foto da tela pelo agente, app de desenvolvimento aberto ao lado, ou outro) está combinado e funciona.
6. **Medida de memória e CPU** da tela de teste contra a mesma tela em React, para saber se o ganho de desempenho é real.

Se 1, 4 ou 5 falharem, a recomendação muda para a opção D (seção 7).

---

## 7. Ganhos, custos e riscos

### 7.1 Ganhos esperados

| Ganho | Tamanho | Base |
|---|---|---|
| Integração com o macOS (menus, colar, arrastar, Quick Look, barra de menus, Atalhos e App Intents, avisos, teclado) | **Grande** | Vários incidentes e aprendizados do Brain são manias do WebKit que somem com AppKit/SwiftUI |
| Navegador embutido como view normal | Grande | Acaba a janela por cima da tela, o `unstable` do Tauri e as pontes `objc2` |
| Manutenção: duas cadeias de build em vez de três; instalação sem Rust | Médio | Hoje: uv + Node + Rust + Xcode CLT |
| Desempenho da tela e dos terminais | **Médio, a confirmar** | A tela web é o processo mais pesado (seção 1.4), mas a amostra é uma só e pode ser animação |
| App pronto para o Mac com Apple Silicon e para recursos novos do macOS | Médio | O Swift é a linguagem de primeira classe da plataforma |

### 7.2 Custos e o que se perde

- **Revisão pelo Chrome deixa de existir** para as telas nativas. É a troca mais sensível para o Pedro e para os agentes.
- **Ritmo de entrega cai** durante a migração: 24 a 43 dias ativos sem funcionalidade nova visível nas telas em migração.
- **Agentes menos fluentes** em SwiftUI no macOS do que em React; mais voltas por tela.
- **Duas linguagens para sempre** se o núcleo ficar em Python (e é a recomendação).
- **Decisões de mão única:** a F1 (trocar a casca) é fácil de desfazer; a partir da F3 voltar ao React custa caro, porque o React deixa de receber funcionalidade. A F6 é a mais difícil de desfazer.

### 7.3 Riscos

| Risco | Probabilidade | Impacto | Como tratar |
|---|---|---|---|
| SwiftTerm não reproduzir fielmente as TUIs do Claude Code e do Codex | Média | Alto | Testado na F0; plano B libghostty-vt com desenho próprio; plano C terminal como ilha web (xterm.js num `WKWebView`) |
| Agentes rendendo pouco em SwiftUI | Média | Alto | F0 mede; telas pequenas primeiro; um guia de estilo SwiftUI da MÊTIS (tokens, componentes base) para os agentes copiarem |
| Compilação lenta no Mac Intel atrasar cada ciclo | Média | Médio | Código em módulos SwiftPM pequenos; medir na F0 |
| Conflito do projeto do Xcode no lote em paralelo | Alta se usar `.pbxproj` | Médio | Projeto descrito em texto (SwiftPM/XcodeGen) |
| Período misto longo (telas React e nativas juntas) | Média | Médio | Uma tela, um dono; F3 e F4 em levas curtas |
| Paridade: função esquecida na troca | Alta | Médio | Checklist por tela a partir da `INTERFACE.md` e da `PARIDADE-ORCA.md`; o Pedro aprova cada leva |
| macOS 26 ser o último no Intel | Certa | Baixo | O app funciona igual no próximo Mac; não usar recursos que exigem Apple Silicon |
| Bibliotecas jovens (Textual 0.x, SDK de MCP em Swift 0.x, Grape sem manutenção clara) | Média | Baixo | Ficam fora do caminho crítico; ilha web ou código próprio onde não houver biblioteca estável |

---

## 8. Recomendação

1. **Fazer a F0 (2 a 4 dias)** antes de decidir a migração. Ela custa pouco e responde as três perguntas que decidem tudo: o terminal fica fiel, os agentes rendem em SwiftUI e como o Pedro passa a revisar.
2. **Se a F0 passar, migrar o app por etapas (F1 a F4), mantendo o núcleo em Python.** A F1 já tira o Rust e o Tauri sem mexer em nenhuma tela; a F2 leva a tela mais usada.
3. **Não migrar o núcleo agora.** Reabrir a pergunta depois da F4, com a experiência do Swift no projeto e com um motivo concreto (não o de "uma linguagem só").
4. **Se a F0 falhar, não migrar** e atacar as dores pontuais no Tauri: medir o que gasta a CPU da tela (efeitos vivos, xterm), considerar o desenho do xterm por WebGL, e reduzir as manias do WebKit uma a uma.

### Perguntas para o Pedro (último item do checklist)

1. **Revisão:** aceita trocar a revisão pelo Chrome por foto da tela tirada pelo agente e pelo app de desenvolvimento aberto ao lado? Sem isso, a recomendação muda.
2. **Núcleo:** "100% Apple" é o objetivo mesmo com o núcleo em Python como motor sem tela, ou o núcleo em Swift é condição? (Muda o custo de 2–4 para 3,5–7 meses.)
3. **Ilhas web:** aceita que Monaco, editor de nota, Mermaid e a conversa (no começo) continuem como WebKit dentro da tela nativa?
4. **Ícones e cara:** manter Phosphor e o visual atual, ou aproveitar para SF Symbols e o visual do macOS 26?
5. **Quando:** fazer a F0 já, ou depois de alguma entrega em andamento?

---

## Premissas, pontos em aberto e próximo passo

**Premissas**
- O Mac de uso continua o i9 com macOS 26 durante a migração; o alvo mínimo do app é macOS 26.
- O núcleo, a API e os dados não mudam de forma nas fases 1 a 5.
- O ritmo de trabalho segue parecido com o de novembro e dezembro.
- As versões de bibliotecas citadas vieram de pesquisa em 09/12/2026 e algumas são de fontes de terceiros; confirmar na F0: SwiftTerm (1.15?), libghostty-vt 1.0, swift-sdk de MCP 0.12.x, Textual 0.x, Hummingbird 2.

**Em aberto**
- Se o `SpeechTranscriber` roda em português no Intel (só importa se o núcleo for para Swift).
- Se a CPU da tela web vem da tecnologia ou das animações (medir na F0).
- Se o OpenAPI que o FastAPI gera é bom o bastante para gerar o cliente Swift (swift-openapi-generator) ou se os tipos de `app/src/types.ts` são portados à mão.
- Formato do projeto: SwiftPM puro com script que monta o `.app`, ou XcodeGen.

**Próximo passo sugerido:** o Pedro responde as perguntas da seção 8 e, se for sim, vira tarefa dele a F0 (prova com o SwiftTerm, a casca com a tela React e uma tela nativa), com os critérios da seção 6.1 como critério de aceite.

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
