# MÊTIS: direção visual

> O app se chamava Personal Harness até 2026-11-07. Folha de marca completa: https://claude.ai/artifact/5DNZE4R1Fo8TXs3UT5HxU5

## Marca

- **Nome:** MÊTIS, em caixa alta e com acento; `metis` no terminal e no código. Assinatura: **Inteligência em ação.** Descrição curta: **O ambiente pessoal onde agentes, projetos e memória trabalham juntos.**
- **Símbolo (variante C, Partes):** um M em meandro numa grade de 7 × 7 em que o traço e o vão têm a mesma largura (1 unidade). Dois arcos na cor do texto e o vale do meio suspenso em `acento`, separados por um corte de 0,35 unidade. Cantos retos, sem curva, diagonal ou gradiente. Arquivos: `docs/marca/metis-simbolo.svg` e `docs/marca/metis-icone.svg` (fonte dos ícones de `app/src-tauri/icons`, gerados com `npx tauri icon`). No app: `MetisMark` em `app/src/icons.tsx`.
- **Ícone do app:** escuro (`#1e1f29`) nos três temas, símbolo a 58% do quadrado. Na barra de menu, uma cor só.
- **Logotipo:** as letras desenhadas na mesma grade do símbolo; o acento do Ê é um pedaço de meandro em `acento`. Na interface, o nome vai em texto (Geist 600, espaço de 0,06 em entre as letras).
- **Fica de fora:** colunas, templos, bustos, elmos, louros, corujas, cérebro com circuitos, robô, infinito, estrela de quatro pontas, órbitas e gradiente neon.

> **Estado:** proposta, a validar com o Pedro. **Atualizado em:** 2026-11-07.
> Construída a partir das referências em [`../refs.md`](../refs.md) e do visual que o Pedro já usa no Orca.
> **Mockups:** cinco direções (A Cabine, B Foco, C Hoje, D Quadro livre, E Sala dos agentes) em https://claude.ai/artifact/LAFQ8F9HdM9XGpMpfA5KaG. O acento de cada uma muda no painel Tweaks (âmbar, índigo, verde).

## Direção atual (2026-12-03, v1.9.0): o protótipo aprovado

Esta seção vale por cima das de baixo. O Pedro aprovou em 2026-12-03 as 22 pranchas do protótipo (https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP), e a v1.9.0 aplicou todas no app sem tirar função. O detalhe (levantamento, base, biblioteca, migração e medição) está em [`INTERFACE.md`](INTERFACE.md).

- **Estrutura:** barra lateral larga com rótulos (Início, Kanban, Quadros, Brain, Agentes, Estudo, Automações, Conectores), Equipe com as sprites e Projetos; sem barra de título nem faixa de ícones. O Início é a caixa de entrada: a ágora com os agentes de pé no chão de meandro, a Entrada e o item aberto ao lado. A Casa dos agentes é o Templo de Métis de ponta a ponta (desde a v1.11.0, pintado no estilo das sprites, cada agente no posto do papel dele), com a câmera e a ficha.
- **Cores:** os tokens do tema Drácula azul continuam (tabela abaixo); o palco das telas é o `painel`, cartões e campos o `fundo`, e o verde (`--ok`) é só ponto e texto de concluído.
- **Tipografia:** Geist na interface, Geist Mono em terminal, caminhos, números e rótulos em caixa alta, Bricolage Grotesque nos títulos de tela, Pixelify Sans só nos balões das sprites. Inter e Fira Code continuam escolhíveis.
- **Ícones:** Phosphor, regular e cheio na tela aberta.
- **Componentes:** os do SwiftUI e do AppKit, com os tokens de `mac/Sources/MetisNucleo/Tema.swift` (até a 1.21 era uma base sobre React Aria).
- **Agentes:** sprite real ou busto em todo lugar onde um agente aparece.

## 0. Direção atual (2026-11-07, segunda rodada)

O Pedro pediu uma mistura de **Alethe + Orca + Obsidian**, em **tons de cinza e azul, quase um Drácula**, sem botões verdes ou amarelos, e com **troca de tema nos ajustes, inclusive criando tema por prompt**. Esta seção substitui os tokens, a tipografia com serifa e o acento âmbar das seções 2 e 3.

| Vem de | O que entra |
|---|---|
| Orca | Cinza neutro, árvore de projetos com worktrees e agentes em linhas (modelo e tempo em mono), caixa de mensagem arredondada com "Acesso total", modelo e microfone, barra de status com o uso de cada plano |
| Obsidian | Faixa de ícones à esquerda, explorador de arquivos, abas, propriedades, callouts, `[[links]]` e tags em pílula, painel de backlinks, grafo, Canvas com cartões de borda colorida |
| Alethe | Densidade de IDE, contorno no painel ativo, chips na barra de título (tema, memória) |

**Tema padrão "Drácula azul":**

| Token | Valor | Uso |
|---|---|---|
| `barra` | `#191a21` | Barra de título, faixa de ícones, barra de status |
| `painel` | `#21222c` | Barras laterais, caixa de mensagem |
| `fundo` | `#282a36` | Conteúdo |
| `superfície` | `#343746` | Cartões, chips |
| `borda` / `borda-forte` | `#3b3e4f` / `#44475a` | Linhas e contornos |
| `terminal` | `#1e1f29` | Fundo dos terminais |
| `texto` / `texto fraco` / `rótulo` | `#f8f8f2` / `#a9aec9` / `#8f95b2` | Texto |
| `acento` / `acento-texto` | `#82a0ff` / `#a9bcff` | Botão principal, seleção, links, painel ativo |
| `trabalhando` | `#8be9fd` | Status de agente rodando |
| `esperando você` | `#bd93f9` | Status que pede atenção |
| `alerta` / `erro` | `#ff79c6` / `#ff5555` | Cota alta, falha, gravando |

- **Tipografia:** Inter na interface, Fira Code nos terminais, caminhos, modelos e números. Sem serifa. (Na v1.9.0, Geist, Geist Mono e Bricolage Grotesque nos títulos: veja a direção de 2026-12-03 acima.)
- **Sprites:** camisas e acessórios na paleta Drácula (roxo, ciano, rosa, azul).
- **Temas prontos:** Drácula azul (padrão), Grafite (neutro, como o Orca) e Claro.

**Tema por prompt.** Em Ajustes → Aparência:
1. Você descreve o tema em texto.
2. Um agente (Claude ou Codex) devolve os tokens no formato acima, em `themes/<nome>.json`, e opcionalmente o tema do terminal.
3. O Harness confere o contraste: 4,5:1 para texto e 3:1 para borda e ícone. Se algum token falhar, ele devolve ao agente para ajustar antes de mostrar.
4. Você vê a prévia, aplica, ajusta com outro prompt ou salva.

Também dá para importar temas do Obsidian, do VS Code e do Ghostty. Como toda a interface usa tokens, trocar o tema troca o app inteiro. Nos mockups, o painel Tweaks troca entre os três temas prontos, e a prancha de Ajustes é clicável.

## 1. O que as referências têm em comum

| Referência | O que levar |
|---|---|
| **LearnHarness: sessão de aula** | Fundo quase preto e neutro; **título em serifa** grande; texto de leitura em sans; **rótulos e metadados em monoespaçada, caixa alta pequena**; lista de sessões com linha de status em mono ("esperando você · agora"); bloco "agentes em segundo plano" com tempo e custo; barra inferior com contexto e custo (`83.7k / 1M · $0.17`), gravação com onda sonora e botão vermelho "Parar", modelo e esforço em pílulas; mini-mapa do plano no canto com o nó atual em âmbar |
| **LearnHarness: grafo de conhecimento** | Grafo como **céu estrelado**: pontos pequenos, linhas finas, **nuvens de cor suave por assunto**, rótulos em mono tingidos; barra flutuante de pílulas (buscar, cadeias, importar, ajustes); campo grande arredondado embaixo com "Ditar", modelo e esforço |
| **Alethe: janela no macOS** | Densidade de IDE nos terminais; barra lateral com projetos em árvore, bolinha de cor por grupo e contadores; cabeçalho do painel com ícone do agente, **caminho em chip mono** e bolinha de status; **contorno de destaque no painel ativo**; perfil e memória usada na barra de título; interface em português |
| **Alethe: canvas de orquestração** | Cartões de etapa com `modelo · esforço` em mono; losangos de decisão; seta verde para "sim" e tracejada para "não"; **alternativa fantasma** ("se Claude baixo → Codex"); painel de detalhes à direita com seções em caixa alta; chips de cota por provedor (38%, 26%) |
| **CodeAgentSwarm** | Kanban ao lado dos terminais, com os agentes movendo os próprios cartões |
| **Seu Orca hoje** | Tema escuro, **Fira Code**, barra lateral `#18181b`, divisórias `#3f3f46` (paleta zinco), painel inativo a 90% de opacidade, transição de 140 ms |

**Síntese:** escuro e calmo; a cor só aparece onde significa alguma coisa; três vozes de tipografia (serifa para conteúdo, sans para leitura, mono para máquina); denso onde se trabalha (terminais, código) e respirado onde se lê (Brain, Hoje, Estudo).

## 2. Tokens

### Cores (tema escuro primeiro; o claro vem depois, com os mesmos nomes)

| Token | Valor | Uso |
|---|---|---|
| `fundo` | `#0f0f10` | Fundo do app |
| `painel` | `#141416` | Barra lateral, painéis |
| `superficie` | `#18181b` | Cartões, campos (o zinco do seu Orca) |
| `borda` | `#27272a` | Bordas finas |
| `borda-forte` | `#3f3f46` | Divisórias e hover (a divisória do seu Orca) |
| `texto` | `#e4e4e7` | Texto principal |
| `texto-fraco` | `#a1a1aa` | Texto secundário |
| `texto-mudo` | `#8e8e98` | Metadados, rótulos. O `#71717a` do zinco não passa 4,5:1 em letra pequena sobre o fundo |
| `acento` | `#f2c94c` | Foco, seleção, nó atual, ligação entre projetos no grafo |
| `sucesso` | `#4ade80` | Check passou, "sim" no fluxo |
| `atencao` | `#fb923c` | Cota acima de 80%, aprovação pendente |
| `erro` | `#f87171` | Falha, gravando |
| `info` | `#60a5fa` | Links, dicas |
| `claude` | `#d97757` | Só no ícone e na bolinha do agente Claude |
| `codex` | `#e4e4e7` | Só no ícone do Codex |

**Nuvens do grafo por área** (dessaturadas, com brilho suave): Carreira e estudo em oliva, trabalho em azul-petróleo, clientes em roxo, pessoal em rosa e Brain e sistema em verde. As ligações **entre** projetos (os precedentes) aparecem em `acento`: é a inteligência entre projetos ficando visível.

### Tipografia

| Voz | Fonte proposta | Onde |
|---|---|---|
| Máquina | **Fira Code** (você já usa) | Terminais, rótulos em caixa alta (11 px, espaçamento 0,08 em), caminhos, números, status |
| Leitura | **Inter** | Texto de interface e de notas |
| Conteúdo | **Source Serif 4** | Títulos de nota, de projeto, do painel Hoje, do Estudo |

### Forma e movimento

- Raio: 12 px em cartões e painéis, pílula (999 px) em botões e chips.
- Borda de 1 px e quase nenhuma sombra. Foco: borda `acento` mais um brilho leve, como o painel ativo do Alethe.
- Painel inativo a 90% de opacidade. Transições de 140 ms, como no seu Orca.

## 3. Padrões de tela

1. **Barra lateral.** Seções em mono caixa alta (PROJETOS, AGENTES, BRAIN). Projetos em árvore com a bolinha da área. Sessões com linha de status em mono. Rodapé "agentes em segundo plano" com tempo e custo, e a conta ativa.
2. **Painel de terminal.** Cabeçalho com ícone do agente, nome do papel, caminho em chip mono, bolinha de status (rodando, esperando você, parado) e ações (abrir no editor, expandir). Contorno `acento` no painel ativo.
3. **Barra de entrada.** Campo grande arredondado com enviar à direita. Embaixo, pílulas: 🎙️ Ditar (vira onda sonora e "Parar" em vermelho enquanto grava), 📎 anexo, modelo, esforço e `@nota`.
4. **Barra de status.** Contexto e custo da sessão (`83,7k / 1M · US$ 0,17`), chips de cota de 5 h e 7 dias por provedor (ficam laranja acima de 80%) e memória usada pelo app (importa no seu Mac Intel).
5. **Grafo do Brain.** Céu estrelado com nuvens por área, rótulo do projeto em mono e ligações entre projetos em âmbar. Barra flutuante: buscar notas, caminhos, filtros (decisão, incidente, aprendizado), ajustes.
6. **Mini-mapa.** No canto do terminal, o pedaço do grafo ligado à sessão: os precedentes em uso, com o projeto atual em âmbar.
7. **Canvas de fluxo.** Para rotinas e orquestração: cartões de etapa com `modelo · esforço`, losangos de decisão, alternativa fantasma por cota e painel de detalhes à direita.
8. **Kanban.** Colunas de estágio para projetos; Pendente, Em andamento, Em teste e Concluído para tarefas. Cartões com rótulos, contadores e a bolinha do agente que está trabalhando neles.
9. **Cartão interativo.** Pergunta com opções e barra de confiança (do LearnHarness), usado no Estudo e nas aprovações de conector.

## 4. Sprites dos agentes (arte pintada)

Cada agente tem um personagem em arte pintada no estilo de League of Legends (desde a próxima versão depois da v1.10.0, pedido do Pedro em 2026-12-03; até a v1.10.0 era pixel art). É o único lugar do app onde a cor e a brincadeira entram de propósito, e isso contrasta bem com a interface sóbria.

| Regra | Valor |
|---|---|
| Estilo | **Greco-romano, sempre** (pedido do Pedro, 2026-11-07): quíton, peplo ou toga, clâmide com fíbula, sandálias; louros, elmo coríntio ou ático, diadema, lança, escudo, pergaminho ou lira; detalhes de mármore, bronze e ouro |
| Traço | Pintura 2D de jogo, como as artes de campeão do League of Legends: pinceladas suaves, sombra mesclada, cores saturadas, luz de recorte quente, brilho no ouro e no metal, sem contorno preto e sem grade de pixel. Proporções estilizadas (cabeça grande, umas 3 cabeças de altura), corpo inteiro, em pé e parado, de três-quartos, luz vindo da frente-esquerda, segurando o objeto do papel |
| Modelo | `core/src/harness_core/assets/sprite-modelo.png` (1024 × 1024, a imagem que o Pedro mandou), anexada a todo pedido; vale o estilo, não o personagem (nem o fundo escuro dela) |
| Tamanho | Quadrado de 640 × 640, o personagem inteiro centrado e apoiado no chão, com 3% de folga no alto para a respiração (a sprite padrão continua um busto 16 × 16 em pixel art) |
| Fundo | Transparente. O GPT costuma entregar com transparência; se não der, pede-se um fundo magenta liso (`#FF00FF`) que a MÊTIS tira com borda suave |
| Exibição | Reduzida suave (`image-rendering: auto`), em qualquer tamanho; o palco da criação ocupa o espaço todo. Pixel marcado só para a pixel art antiga (até 160 px) e o busto |
| Onde aparece | Barra lateral, cabeçalho do terminal (com um selinho pequeno da CLI: Claude ou Codex), cartões do kanban (quem está trabalhando), Hoje |

**Como nasce** (feito na `v0.4.0`):
1. Na tela de Agentes, inclusive em "Novo agente", há um **chat da sprite**. Você descreve o personagem e a MÊTIS pede ao Codex (`codex exec` com a ferramenta de imagem) um desenho, sempre com o modelo anexado e a regra de estilo acima no pedido, um personagem só.
2. A MÊTIS pega a imagem original em alta (em `$CODEX_HOME/generated_images`, se o Codex tiver reduzido a cópia) e **recorta** (`cutout`, em `sprites.py`): usa a transparência do gerador ou tira o fundo liso (a cor da borda do personagem vem do miolo vizinho, o alfa sai de quanto o pixel anda do fundo até ela, e a cor do fundo sai do contorno), corta no personagem e o põe no quadrado de 640 px. Não há mais pixelização.
3. Para os agentes que já tinham sprite em pixel art, `metis sprites repintar [ids]` pede ao GPT o mesmo personagem no estilo novo (a sprite antiga vai aumentada como referência) e já aplica; a antiga fica em `~/.harness/agentes/sprites/pixel-art/`.
4. A sprite aparece no chat com "Usar esta". Desde a v1.12.0 o chat mora no **estúdio da sprite**, que ocupa a tela ao lado do formulário: o palco (compara com a atual e mostra o Templo de dia ou de noite), a galeria de rascunhos do agente e o chat. O desenho parte da sprite atual do agente, de um rascunho ou do zero, sai em 1 a 3 versões e leva até 3 imagens de referência. Os rascunhos ficam em `~/.harness/agentes/sprites/rascunhos/`, com o pedido, e voltam à galeria depois de reiniciar.
5. **Poses dos estados** (v1.12.0): a partir da sprite atual, o GPT pinta numa imagem só uma folha 3 × 2 com o mesmo personagem parado, trabalhando, esperando você, dormindo, comemorando e com erro (`build_pose_prompt`). A MÊTIS separa as casas pelo vão entre as poses, recorta cada uma e a põe na escala da sprite atual, com o meio dos pés no mesmo lugar (`pose_cells`). As poses ficam em `~/.harness/agentes/sprites/<id>-pose-<estado>.png` e saem quando a sprite muda.
6. **Efeitos vivos** (v1.13.0): em volta da arte pintada, a tela desenha raios, aura, faíscas e brilho (`SpriteFx.tsx`), a partir do contorno e das partes acesas da sprite, lidos dos pixels. A sprite segue um quadro só; quem se mexe são dois canvas, um atrás (aura) e um na frente (brilho, raios, faíscas), dentro do invólucro que respira. Cor automática: a da magia pintada, se não for dos tons quentes de pele, ouro e bronze; senão a do agente. Eles ficam no arquivo do agente (`efeitos`, `efeito_cor`, `efeito_forca`) e se escolhem no estúdio.
7. Sem sprite escolhida, o agente ganha um **busto greco-romano padrão**, desenhado a partir do nome: elmo coríntio com crista, coroa de louros, diadema, véu ou só o cabelo, com pele, cabelo e barba variando e a clâmide na cor do agente. Também dá para enviar um PNG pronto.
8. **Dot de pelúcia** (o outro visual, `look="dots"`): o mesmo caminho, com o pedido e o modelo de `dots.py`. É um boneco 3D de pelo curto, de uma cor só, com dois olhos pretos lustrosos e no máximo dois acessórios, sem boca nem mãos: a forma e a cor dizem quem é, os olhos e a postura dizem como ele está. A forma e a cor do dot desenhado vão no pedido. As imagens ficam em `~/.harness/agentes/dots/`, à parte da arte pintada, e o modelo troca em `agentes/dots/modelo.png`. Quando o gerador não entrega a transparência, o fundo é magenta ou, nos dots vermelhos, rosa e roxos, verde.
9. **Modelo do Codex**: se o padrão do `config.toml` saiu da lista da conta (a OpenAI aposenta modelos), o Codex recusa o pedido inteiro; o estúdio usa então o mais novo da mesma família (`modelos.codex_exec_model`), sem mexer no arquivo da pessoa.

**Estados animados** (feitos por código em cima da sprite, então o personagem nunca muda de cara; desde a v1.12.0, quem tem poses troca a pose pelo estado e o movimento abaixo continua por cima; desde a v1.13.0, os efeitos vivos acendem mais trabalhando e comemorando e quase apagam dormindo e com erro):

| Estado do agente | Animação |
|---|---|
| Parado | Respira: cresce 1,6% na altura a partir dos pés, em 3,6 s (a pixel art antiga e o busto sobem e descem 1 pixel). A folha de quadros desenhados (2 × 2, até a v1.10.0) saiu: quatro quadros pintados pelo GPT nunca saem iguais e a figura tremeria |
| Trabalhando | Balança mais rápido, com faíscas de digitação |
| Esperando você | Balão com "!" piscando em `atencao` |
| Dormindo (hibernado) | "zzz" subindo |
| Concluiu | Pulinho e confete de 3 cores |
| Erro | Treme, com fumacinha |

Fica para depois da 1.0: uma folha de sprites com quadros desenhados de verdade, mais difícil de manter coerente entre quadros, e uma "sala dos agentes", com cada personagem na sua mesa mostrando o que está fazendo.

## 5. O que evitar

- Gradientes coloridos, vidro fosco exagerado e muitas cores de marca.
- Ícones grandes e decorativos.
- Tela vazia sem orientação: todo estado vazio diz o que fazer (a tela do Alethe mostra um painel inteiro vazio).

## 6. Perguntas para o Pedro

1. Serifa nos títulos de conteúdo (como no LearnHarness), ou só mono e sans?
2. Acento âmbar, ou o índigo do Alethe?
3. Fira Code também nos rótulos da interface, ou outra mono (JetBrains Mono, como no LearnHarness)?
4. Quer um mockup da tela principal aplicando isto antes de qualquer código?
