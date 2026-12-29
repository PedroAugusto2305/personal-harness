# MÊTIS: a interface (v1.9.0)

> Tarefa do kanban do Pedro (id c884a2b1, coluna Auto): otimizar a interface completa da MÊTIS com React e uma biblioteca de componentes, sem perder função. **Atualizado em:** 2026-12-03.
> **Desde a v2.0.0** a tela é em Swift ([`mac/`](../mac/README.md)), com o mesmo desenho aprovado aqui; os arquivos do React citados abaixo saíram do repositório.
> Protótipo aprovado pelo Pedro em 2026-12-03 (22 pranchas): https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP

## 1. Levantamento (como estava na 1.8.0)

- **Base:** Tauri 2 (WebKit do macOS) + React 19 + Vite + TypeScript. Nenhuma biblioteca de componentes: cada tela tinha os próprios botões, selects nativos, diálogos e menus, e o estilo morava num `styles.css` de 8 mil linhas.
- **Pacote:** todas as telas no pacote inicial (2.115 KB de JS), inclusive o editor de código, o grafo e o canvas dos Quadros.
- **Visual:** faixa de ícones à esquerda (Obsidian), barra de título própria, Inter e Fira Code, ícones desenhados à mão em traço, cada tela com cabeçalho e densidade diferentes. As sprites dos agentes só apareciam na Sala e em poucos lugares.

## 2. Base e biblioteca: o que foi comparado e o que ficou

| Opção | A favor | Contra | Ficou? |
|---|---|---|---|
| Continuar em Tauri + React | Já roda o terminal (xterm.js), o navegador nativo, o núcleo e as atualizações; nada a reescrever | — | **Sim** |
| Trocar para Electron | Chromium igual em todo lugar | Pacote e memória bem maiores; reescrever a ponte nativa e o navegador embutido | Não |
| shadcn/ui + Radix + Tailwind | Muitos componentes prontos | Cara de "app de IA" que o Pedro recusou; Tailwind espalha o visual pelo JSX e brigaria com os temas por token e por prompt | Não |
| MUI / Mantine / Chakra | Completos | Visual próprio forte, pacote grande, temas por objeto JS e não por variável CSS | Não |
| **React Aria Components** | Só comportamento e acessibilidade (teclado, foco, leitor de tela, posição dos menus), nenhum visual; o estilo é CSS puro com os tokens do tema | Escrever o visual de cada peça | **Sim** |

A mesma escolha já tinha sido feita no Universo das Divas (decisão no Brain "Interface do Universo das Divas usa React Aria sem visual próprio para fugir da cara de IA"). A base própria mora em `app/src/ui/` (Select, Modal, Switch, Tooltip, menus) com `ui/tokens.css` (escalas de texto, raio, espaço, sombra, camada e movimento).

**Ícones:** Phosphor (regular e cheio na tela aberta), servidos como caminho SVG em `app/src/icons.tsx` (`ICON`, `ICON_FILL` e `ph()` para os de uma tela só), sem pacote de ícones no JS.
**Fontes:** Geist na interface, Geist Mono em terminal, caminhos, números e rótulos, Bricolage Grotesque nos títulos de tela e números grandes, Pixelify Sans só nos balões das sprites. Todas pelo `@fontsource`, dentro do app (nada de rede). Inter e Fira Code continuam escolhíveis em Ajustes → Aparência; quem estava no padrão antigo passa para Geist uma vez (`FONTS_VERSION` em `lib/appearance.ts`).

## 3. Padrão visual

- **Casca:** barra lateral global (`AppSidebar.tsx`, `shell.css`) com as telas (Início, Projetos, Kanban, Quadros, Brain, Agentes, Estudo, Automações, Conectores), a Equipe com o busto de quem trabalha, os Projetos (abrem os Terminais naquele projeto), o uso do plano, o perfil, o tema, o sino e o Pomodoro. Recolhe para 68 px. A barra de título e a faixa de ícones saíram; o espaço dos botões do macOS fica no topo da barra.
- **Cores:** os tokens dos temas (`styles.css`, topo). Palco das telas em `--side`, cartões e campos em `--bg`, elevado em `--elev`, barra em `--bar`, fio fino em `--hair`. Botão principal no acento (`--acc` com texto `--onacc`). Verde (`--ok`) só em ponto e texto de concluído; nenhum botão verde ou amarelo.
- **Texto:** título de tela em `.screen-title` (display, 30 px); rótulo de seção em mono, caixa alta, 11 px, `--fnt`.
- **Agentes:** a sprite real (`AgentSprite`, animada por estado) ou o busto recortado (`AgentAvatar`) em todo lugar onde um agente aparece: Início, Casa, Equipe, Kanban, cartão da tarefa, Conectores, aprovação, conversa e terminais.
- **Movimento:** hover de 90 a 140 ms, sem animação que atrapalhe ler; `prefers-reduced-motion` desliga câmera, balões e brilhos.

## 4. Migração (o que cada tela virou)

Regra do Pedro: "desde que não percamos nenhuma funcionalidade existente". Função que o protótipo não mostra ficou num lugar coerente (menu ⋯, cabeçalho, rodapé); dado que o protótipo mostra e o app não tem ficou de fora, sem inventar.

| Tela | O que mudou | O que mudou de lugar |
|---|---|---|
| **Início** (era Hoje) | Ágora com saudação, resumo e os agentes em ação de pé com balão; Entrada com aprovações, perguntas, entregas, erros, rotinas e precedentes, filtros, J/K e o item aberto ao lado (aprovar, ver o fim da conversa e responder, aceitar precedente, rodar rotina) | Projetos por estágio, grafo, rotinas, uso e conectores no Panorama, embaixo; a nota HOME num botão da ágora |
| **Casa dos agentes** (era Sala) | O escritório de ponta a ponta com fundo desfocado, fila de todos à esquerda, placa com nome e estado, câmera que aproxima no escolhido, ficha flutuante (Esc fecha), vista Lista, dia e noite à mão | A lista de arquivos virou a fila e a Lista; a legenda de estados virou os contadores do cabeçalho |
| **Novo agente / Editar** | Formulário à esquerda, sprite com o chat do GPT à direita | — |
| **Kanban, tarefa, ⌘K** | Cabeçalho com pílulas de projeto e o resumo do Auto; cartões com busto, subtarefas em segmentos e Revisar; cartão aberto com a faixa do agente e Atividade/Comentários; paleta com grupos e rodapé | Rótulos, subtarefas, nota e excluir no menu ⋯ do cartão; Atualizar, Terminais, nota e repositório no ⋯ do cabeçalho; busca atrás da lupa |
| **Brain e Quadros** | Coluna com contadores por tipo e árvore; nota com etiquetas, título em display, vizinhança, "Pode servir em" e quem leu; grafo em tela cheia com legenda; Quadros com "Neste quadro" e o canvas recortado | Abas viraram "notas abertas"; filtros do grafo na legenda; forças e opções no painel Ajustes do grafo |
| **Estudo** | Cronograma à esquerda com a proposta do agente, aula no meio com a sprite do professor, "O que você sabe" à direita | Aba Foco virou Hoje; o Pomodoro foi para a pílula do cabeçalho; confiança em cinco botões |
| **Automações e Conectores** | Lista, canvas e painel do passo; conectores em cartões, permissões por agente com os bustos, painel da conta | Painel do passo com "Expandir"; lembrete do Slack atrás de um botão |
| **Ajustes** | Coluna de seções com ícones, temas em miniatura, linhas rótulo/controle, Contas e uso com números, gráfico, cartões e tabela | Tamanho do terminal e zoom em controle deslizante |
| **Terminais** | Projetos como cartões de worktree com as sessões dentro, abas sublinhadas, painéis em cartão, conversa com balões e ferramentas agrupadas, barra de entrada com Ditar, Anexar, Nota, modelo e força | Criar terminal no pé do cartão da worktree; marcar arquivo na frente da linha em Mudanças |

As telas foram feitas em paralelo, cada uma na sua worktree, e integradas uma por uma no branch da tarefa, com o tipo checado, o build e a tela conferida no navegador contra um núcleo de teste isolado (pasta própria, token próprio, projetos e notas de exemplo).

## 5. Medição

Régua do próprio app (`lib/perf.ts`, `window.metisPerf()`) e dois scripts: `npm run medir` (tamanho do pacote) e `npm run medir:telas` (abre o build num Chrome sem janela, com a CPU 4× mais lenta, passa por todas as telas da barra lateral e dá a mediana de 9 rodadas). Antes e depois medidos na mesma máquina e na mesma hora, sem o núcleo (mede o custo da interface).

| Medida | 1.8.0 (antes) | 1.9.0 (depois) | Diferença |
|---|---|---|---|
| JS no pacote inicial | 2.115 KB | 1.062 KB (317 KB gzip) | −50% |
| JS inicial avaliado | 184 ms | 138 ms | −25% |
| Abertura (até a primeira tela pintada) | 281 ms | 236 ms | −16% |
| Abertura fria (sem cache) | 1.211 ms | 984 ms | −19% |

Troca de tela até pintar (CPU 4× mais lenta; dividir por 4 dá a ordem de grandeza no Mac):

| Tela | 1.8.0 | 1.9.0 |
|---|---|---|
| Início | 16,6 ms | 13,0 ms |
| Agentes | 18,6 ms | 15,8 ms |
| Quadros | 15,3 ms | 10,3 ms |
| Brain | 21,4 ms | 18,1 ms |
| Kanban | 28,9 ms | 27,3 ms |
| Automações | 8,8 ms | 14,1 ms |
| Conectores | 10,7 ms | 17,7 ms |
| Estudo | 19,5 ms | 25,0 ms |
| Ajustes | 23,3 ms | 28,6 ms |
| Terminais | 21,0 ms | 38,4 ms |

**Leitura:** o app abre mais rápido e carrega metade do JS, porque as telas passaram a carregar sob demanda (com pré-carga logo depois da primeira). A troca de tela continua abaixo de um quadro no Mac em todas, mas as telas mais ricas do visual novo (Terminais com os cartões de worktree e os bustos, Estudo, Ajustes, Conectores) ficaram alguns milissegundos mais lentas que a versão simples. Entre rodadas, a mesma tela varia uns 5 a 10 ms nessa régua.

## 6. Próximos passos

- Terminais: a troca para a tela é a mais lenta (38 ms na régua). Vale medir com o Perfil do Safari se o peso está na barra de projetos (bustos e cartões) e memorizar as linhas de sessão.
- Os nomes no grafo do Brain seguem desligados por padrão (o protótipo mostra os dos projetos); ligar em Ajustes do grafo → Nomes, ou mudar o padrão se o Pedro preferir.
- O protótipo mostra dados que o núcleo ainda não guarda (prazo do pedido de aprovação, quando cada agente leu uma nota, commits por worktree, checagens no painel de Mudanças, minutos por semana do cronograma). Ficaram de fora; cada um seria uma função nova.
