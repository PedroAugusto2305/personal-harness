# Análise do código para terminar a MÊTIS nativa

> **Feito na v2.0.0 (2026-12-29):** todas as etapas até a troca. A MÊTIS é o app em Swift; o texto abaixo é a análise e o plano de 2026-12-23.

2026-12-23. Pedido do Pedro: terminar a MÊTIS nativa, **melhor que o Orca e 100% em Swift**, analisando o que existe, extraindo o que presta para o app de Mac e trabalhando em branches para não danificar a `main`. Este documento é a análise e o mapa; o plano de fases continua em [`MIGRACAO-SWIFT.md`](MIGRACAO-SWIFT.md) e a lista de etapas em [`ETAPAS-MIGRACAO-SWIFT.md`](ETAPAS-MIGRACAO-SWIFT.md).

## 1. O que existe (medido na `v1.21.1`)

| Parte | Tamanho | Destino |
|---|---|---|
| Tela React (`app/src`) | 50.179 linhas de TS/TSX (contando testes) e 30.595 de CSS | **Substituída.** Serve de especificação, não de código |
| Casca Tauri (`app/src-tauri`) | 1.534 linhas de Rust | **Substituída** (janela, navegador e avisos já têm versão Swift) |
| Núcleo Python (`core/`) | 38.090 linhas em 74 módulos, mais 19.284 de testes | **Fica** até a troca do app; ver seção 5 |
| App nativo (`mac/`) | 8.845 linhas de Swift antes desta etapa | **É para onde tudo vai** |

O diagnóstico, sem exagero para nenhum lado:

- **Não é código morto.** Resolvendo os imports dos 124 arquivos da tela, nenhum está órfão, e só 5 exports não têm uso (`PixelAvatar`, `customThemes`, `TYPE_LABEL`, `TYPE_ICON`, `obsidianUrl`). Uma faxina não resolveria nada.
- **O problema é onde a regra mora.** `App.tsx` tem 3.232 linhas e guarda estado de quase tudo; doze componentes passam de 900 linhas e misturam regra, pedido ao núcleo e desenho. Só o `AutomationsView` tem 58 usos de estado e efeito.
- **O problema é o peso.** Na F0, a mesma tela de Recursos gastou cerca de 57 MB e 1% de CPU em Swift, contra 485 MB e 8% no React.
- **O núcleo é a parte boa.** Tem teste, API estável e já atende os dois apps ao mesmo tempo. É por isso que a tela pode ser trocada sem tocar nos dados.

## 2. O que extrair, e como

**Extrair a regra, não o código.** Cada regra que hoje só existe na tela vira função pura em `MetisNucleo`, com teste; a tela SwiftUI fica fina. Onde o núcleo já decide, o Swift só pergunta.

| Regra que hoje mora na tela | Onde está | Vai para |
|---|---|---|
| Divisão da tela em árvore | `lib/layout.ts` | pronta (F2) |
| Conversa em blocos, diff, anexos, modelo e força | `lib/chat.ts`, `lib/composer.ts` | **pronta nesta etapa** (`Conversa`, `Markdown`, `Barra`) |
| Menu do agente que segura a mensagem | `findMenu` em `TerminalView.tsx` | **pronta nesta etapa** (`TelaDoAgente`), com um defeito corrigido (seção 4) |
| Link de artefato na conversa | `lib/artifacts.ts` | **pronta nesta etapa** (`Artefatos`) |
| Atalhos remapeáveis | `lib/keymap.ts` | **pronta** (`Atalhos`) |
| Leitura e montagem de patch parcial | `lib/diff.ts`, `lib/patch.ts` | etapa 7, Git |
| Filtros, ordem e colunas do Kanban | `KanbanView.tsx`, `KanbanParts.tsx` | etapa 7, Kanban |
| Avisos e sino | `lib/inbox.ts` | **pronta** (`AvisosDoSino`) |
| Pomodoro | `lib/pomodoro.ts` | etapa 9, Estudo |
| JSON Canvas | `lib/canvas.ts` | etapa 9, Quadros |
| Markdown do Obsidian (links, callouts) | `lib/obsidian.ts` | etapa 9, Brain |

**Não trazer:** o CSS (as cores já estão em `Tema`), o `contextMenu.ts` (o macOS tem menu de contexto), o `audio.ts` (AVFoundation), a ponte do navegador, o `terminals.ts`, a régua `perf.ts` (Instruments) e as manias do WebKit que ocuparam boa parte dos consertos.

**Atenção na troca (F5):** a tela atual guarda preferências no `localStorage` (abas, divisões, período, atalhos, aparência). O que o Pedro sentiria falta precisa passar para o núcleo ou ser importado uma vez.

## 3. "100% Swift", como foi entendido

- **O app inteiro é nativo, sem pedaço da tela React dentro.** Isso muda o plano antigo, que aceitava ilhas web para a conversa, o Monaco e o editor de nota. A conversa já nasceu nativa; o editor de código e o de nota serão `NSTextView`.
- **WebKit só onde o conteúdo é web:** navegador embutido, NotebookLM e artefatos.
- **Uma exceção pequena:** o Mermaid. Não existe desenhista de Mermaid em Swift que cubra os diagramas usados. Um `WKWebView` escondido desenha, devolve PDF vetorial e desliga depois de 60 segundos sem uso; o que aparece na tela é imagem nativa.
- **O núcleo Python vem depois da troca do app** (seção 5).

## 4. Achados que valem para a MÊTIS atual

- **Menu do agente no alto de uma tela vazia passa despercebido.** O `findMenu` olha as últimas linhas da *tela*; num painel alto, com sessão nova, elas estão em branco, e a mensagem da barra não é segurada. A nativa conta a partir da última linha escrita. **A correção na `main` não foi feita:** depende do Pedro pedir.

## 5. Melhor que o Orca: a régua

Só conta o que dá para medir ou apontar na tela:

| O quê | Orca | MÊTIS nativa | Situação |
|---|---|---|---|
| Memória | 1.122 MB em 8 processos (1.4.321, `ps`, 2026-12-28, com duas conversas abertas e em uso; em 23/12 foram cerca de 1,7 GB) | 334 MB: 238 do app e 96 do núcleo, em release, com 8 terminais à vista (4 conversas e 4 shells com 6.000 linhas cada) | medido; os Claudes da bancada são de mentira e o navegador estava fechado |
| CPU parada | não medida | 0,45% do app e 0,7% do núcleo, na mesma cena | medido |
| Motor | Electron | AppKit, SwiftUI e Metal | feito |
| Terminal, divisão, worktrees, navegador para o agente | tem | tem | feito |
| Conversa desenhada, com diff, plano e diagrama | tem | tem | feito nesta etapa |
| Kanban com coluna Auto e lote | não tem | tem | feito (7b) |
| Segundo cérebro, Estudo, agentes com papel, Quadros, Automações | não tem | tem | feito (9a a 9e) |
| Um ⌘K para tudo | abas, arquivos, endereços, agentes e histórico | o mesmo, mais tarefas, notas do Brain, ajustes, contas, temas e todas as ações com atalho | feito (paridade) |
| Funções do Orca marcadas para a 1.0 | ver [`PARIDADE-ORCA.md`](PARIDADE-ORCA.md) | conferidas uma a uma, abaixo | feito |

### Conferência com a lista 1.0 do Orca (2026-12-28)

Feita de dois jeitos: comparando as rotas do núcleo que cada app usa, e procurando na nativa cada linha da lista marcada "1.0". Quatro coisas tinham ficado para trás e entraram em `nativa/paridade`:

| Faltava | Onde está agora |
|---|---|
| **Passar o trabalho** Claude ↔ Codex | Botão no alto do painel do agente e no menu da sessão, com recado opcional. Acima de 80% da janela de 5 horas, com a outra CLI folgada, ele diz "Claude a 86%" |
| **Copiar da conversa** (id, transcript, últimas mensagens) | Menu da sessão |
| **Menu do botão direito no terminal** | Copiar, colar, selecionar tudo, o link sob o mouse, buscar, mostrar a conversa, dividir e fechar |
| **Token pessoal do ClickUp** | A coluna do ClickUp pede quando ele recusa o login (vai para o Keychain) |

O ⌘K ganhou os arquivos da worktree, as notas do Brain, as conversas anteriores, o endereço digitado, as páginas visitadas, as portas abertas, a troca de conta e as ações com atalho.

A medição com 8 painéis achou o que as fotos de uma tela só não mostravam: um painel menor que o conteúdo era desenhado por cima do vizinho, e o layout se refazia sem parar (8% de CPU parado). Agora cada painel se contém, o cabeçalho e a barra se recolhem conforme a largura, dividir respeita um mínimo de 230 x 200 pontos, e o terminal novo nasce com as colunas do painel.

O teclado kitty, que na MÊTIS atual espera o xterm 6.1, já vem no SwiftTerm (lido no código dele, ainda sem prova com um programa que o use).

Fica de fora, como na MÊTIS atual: o Jupyter com kernel, os PRs empilhados e tudo o que a lista marca "Depois" ou "Fora".

**Sobre o núcleo em Swift.** São 38 mil linhas com boa cobertura de teste, e ele não desenha nada: a troca não deixa a tela mais rápida. A ordem recomendada serve para os dois casos: primeiro o app, depois (F7) o núcleo, módulo a módulo, com os testes atuais como contrato. Falta o Pedro dizer se o núcleo em Swift é condição para considerar terminado.

## 6. Branches e worktrees

```
main                    intocada; é a MÊTIS que o Pedro usa
└── nativa/integracao   junta tudo e só volta para a main quando ele pedir
    ├── nativa/conversa etapa 6, integrada
    └── nativa/<tema>   uma por tela, nasce da integração e volta para ela
```

- As worktrees ficam em `~/metis/worktrees/personal-harness/nativa-*`.
- Uma branch por vez entra na integração, e **compila e testa depois de cada merge**: tarefas Swift paralelas já colidiram por nome de tipo no mesmo módulo.
- A API do núcleo só cresce, porque a MÊTIS atual usa a mesma.
- Conferência na bancada isolada (`mac/scripts/isolado.sh`), que sobe um núcleo próprio, com dados de mentira e um Claude falso. Nunca com o núcleo de uso.

## 7. Ordem de execução

| Etapa | O que entra | Situação |
|---|---|---|
| 6 | Conversa, barra de entrada, barra de status | **pronta** em `nativa/conversa` |
| 7a | Início e Entrada | **pronta** em `nativa/inicio` |
| 7b | Kanban, cartão aberto, coluna Auto, lote e ⌘K | **pronta** em `nativa/kanban` |
| 7c | Projetos, Artefatos e o painel da worktree (git, arquivos, editor, portas, Brain, contexto) | **pronta** em `nativa/projetos` |
| 7d | Conectores, Ajustes, sino e atalhos remapeáveis | **pronta** em `nativa/conectores` |
| 7e | Criar, apagar, renomear e fixar worktree, e a cor e o apelido do projeto, na coluna dos Terminais (falta achada na 7d) | **pronta** em `nativa/worktrees` |
| 8 | Corte: a MÊTIS atual passa a receber só correção | decisão do Pedro |
| 9a | Agentes (Templo, sprites, estúdio) | **pronta** em `nativa/agentes` |
| 9b | Estudo | **pronta** em `nativa/estudo` |
| 9c | Brain (nota, grafo, editor) | **pronta** em `nativa/brain` |
| 9d | Quadros | **pronta** em `nativa/quadros` |
| 9e | Automações | **pronta** em `nativa/automacoes` |
| 9f | Paridade: o que a conferência com a lista do Orca achou (seção 5) | **pronta** em `nativa/paridade` |
| 10 | Troca do app, `v2.0.0` | falta |
| F7 | Núcleo em Swift | aberta |
