# O app da MÊTIS (Swift e SwiftUI)

O app de Mac da MÊTIS, todo em Swift, que fala com o núcleo Python ([`core/`](../core)) por HTTP e WebSocket. Nasceu ao lado da MÊTIS em Tauri e React e tomou o lugar dela na 2.0.0. Plano da migração em [`docs/MIGRACAO-SWIFT.md`](../docs/MIGRACAO-SWIFT.md); resultado da prova F0 em [`docs/F0-PROVA-SWIFT.md`](../docs/F0-PROVA-SWIFT.md).

WebKit só onde o conteúdo já é web: o navegador embutido, os artefatos e as prévias de HTML e de Mermaid. O resto é SwiftUI e AppKit.

## Terminais (F2)

- **Tela** (`TerminaisTela.swift`, estado em `TerminaisEstado.swift`): à esquerda os projetos como cartões de worktree (mudanças ●, commits para subir ↑ e para puxar ↓, as sessões dentro, Claude, Codex e Terminal na worktree escolhida, filtro por texto e os chips Esperando, Trabalhando e Mudanças, "Fora dos projetos"); à direita a barra de abas (as da worktree primeiro, as outras apagadas depois) e os painéis da divisão. Arrastar uma aba para um painel a põe nele ou divide para o lado em que caiu.
- **Divisão** (`MetisNucleo/Divisao.swift`): uma árvore por worktree, em JSON (`{root, focus}`), guardada em `UserDefaults` (`terminais.divisoes`). ⌘D e ⌘⇧D dividem, ⌘⇧W tira o painel, ⌘⌥setas movem o foco, dois cliques na divisória voltam ao meio.
- **Atalhos** (menu Terminais): ⌘K salto rápido (abas e ações), ⌘J pular para (recentes, worktrees e telas), ⌃\` terminal flutuante, ⌘F busca no terminal, ⌘+ e ⌘- letra. Na tela de Terminais, ⌘1 a ⌘9 vão para as abas; fora dela, para as telas.
- **Retomar uma conversa** (o relógio da coluna, ou ⌘K): as conversas do Claude e do Codex no disco (`GET /historico`), com "só aqui"; abre com `--resume` na pasta e na conta delas.
- **Terminal** (`TerminalPTY.swift`): um `HospedeDoTerminal` por sessão aberta guarda a view do SwiftTerm e o WebSocket, então trocar de aba ou de divisão não refaz a ligação. Segura o backlog até a view ter tamanho (lição da F0), limpa a tela e recebe o histórico de novo ao religar (com espera crescente até 5 s), cola por `paste`, abre links http(s), aceita arquivo arrastado (vira o caminho citado). **Metal ligado por padrão** (`METIS_METAL=0` desliga). Hibernado acorda ao focar. Até 12 terminais fora da tela ficam ligados; acima disso, os menos usados soltam a ligação.
- **Passar o trabalho** (`Terminais/PassarOTrabalho.swift`, regra em `MetisNucleo/Passagem.swift`): a seta com o ícone da outra CLI, no alto do painel, abre o Codex (ou o Claude) na mesma pasta com a conversa desta e um recado opcional (`POST /sessions/{id}/passar`). A de origem continua aberta; com a tela dividida, a nova vai para o painel vizinho. Acima de 80% da janela de 5 horas da conta, com a outra folgada, o botão avisa.
- **Botão direito no terminal:** copiar, colar, selecionar tudo, o link escrito sob o mouse, buscar, mostrar a conversa, dividir e fechar. Se o programa no terminal pediu o mouse, o clique é dele. O menu da sessão também copia o id da conversa, o transcript e as últimas mensagens.
- **Tema do terminal:** Ajustes → Aparência → Terminal escolhe um tema do Ghostty (os da MÊTIS, o do seu config e os instalados) ou as cores do tema da MÊTIS; mora no núcleo (`tema_terminal`). Fonte Geist Mono.

## Conversa, barra de entrada e barra de status (etapa 6)

A regra mora em `MetisNucleo` (`Conversa`, `Markdown`, `RealceDeCodigo`, `TelaDoAgente`, `Barra`, `Artefatos`), com teste; a tela, em `Conversa/`, `Barra/` e `BarraDeStatus.swift`.

- **Conversa** (`Conversa/`): lê `GET /sessions/{id}/conversa` a cada 0,9 s com o agente trabalhando e 2,5 s parado. Markdown por `AttributedString`, texto selecionável em `NSTextView`, código pintado, tabelas, ferramentas agrupadas, diff, plano, imagens e anexos com zoom e Quick Look, cartão do artefato publicado, busca (⌘F). ⌘⇧T alterna conversa e terminal, por sessão.
- **Tempo de trabalho** (`ContadorDaConversa`): no cabeçalho da conversa, com ela ou com o terminal à vista. Quem conta é o núcleo (`tempo_conversa.py`, `GET /sessions/{id}/conversa/tempo`), pelas horas do transcript: o agente trabalhando (até 30 min sem linha nova) e as suas pausas de até 5 min. Nada é gravado à parte, então fechar, reiniciar e retomar não mudam a conta; `/clear` começa outra. Fica fora da `ConversaView` para não redesenhar as mensagens.
- **Mermaid:** um `WKWebView` escondido desenha e devolve PDF vetorial; o que aparece é imagem nativa. Desliga depois de 60 s sem uso (`Recursos/mermaid.min.js`).
- **Barra** (`Barra/`): rascunho por sessão, `/` comandos, `@` notas do Brain, anexos por botão, colagem ou arrastar, ditado (⌘⇧M), modelo (cada versão, de `GET /sessions/{id}/modelos`) e força. Quem entrega a mensagem é o núcleo. Fora de uma conversa, a lista vem de `estado.lerModelos(cli, conta:)` e o campo é o `CampoDeModelo`.
- **Menu do agente:** com um menu aberto no terminal, a mensagem espera e o terminal aparece na frente da conversa, com **Voltar à conversa**. A leitura (`TelaDoAgente`) conta da última linha escrita, e não do pé da tela.
- **Barra de status:** janelas de 5 horas e 7 dias, contexto, custo da sessão e o núcleo.

### Início e Entrada (etapa 7a)

`Inicio/`, com a regra em `MetisNucleo/Inicio.swift` e o mapa dos projetos em `GrafoDeProjetos.swift` (a física do d3-force, sem dependência). As telas relêem por assunto: o evento do núcleo sobe `EstadoApp.mudancas[.brain]` (ou `.rotinas`, `.precedentes`) e quem mostra usa `.task(id: Chave(estado, .brain))`.

### Kanban e ⌘K (etapa 7b)

`Kanban/`, com a regra em `MetisNucleo/Kanban.swift` (recorte, colunas, lote, frases da atividade, setas) e o estado em `KanbanEstado`, que fica no app: a fila do Auto e os lotes chegam por evento com a tela fechada. Mover é otimista: o cartão muda na hora e volta se o núcleo recusar. Mudar o título muda o id da tarefa, e o cartão aberto segue o id novo.

A paleta (`Paleta.swift`) é uma só para o app: o ⌘K vazio mostra as abas, o que dá para abrir e as telas; tarefas, worktrees, ajustes, temas, contas, portas abertas e as outras ações com atalho só aparecem com texto. Conforme se digita (`PaletaAchados.swift`), entram no fim da lista os arquivos da worktree, as notas do Brain, as conversas anteriores e o navegador (o endereço, as páginas visitadas ou a busca na web). As ações de divisão só existem com os Terminais à vista.

### Conectores (etapa 7d)

`Conectores/`, com os tipos, as rotas e a regra das permissões em `MetisNucleo/Conectores.swift`. As marcas vêm de `Recursos/marcas.json`, gerado do simple-icons por `node scripts/marcas.mjs <pasta com node_modules/simple-icons>`; marca que não está lá vira a inicial do nome. Segredo digitado vai na chamada e some do campo: o núcleo grava no Keychain e nunca devolve.

### Ajustes, sino e atalhos (etapa 7d)

`Ajustes/`, uma seção por arquivo (Núcleo, Este app e Sobre dividem o `SistemaAjustes.swift`), sobre as peças de `PecasDosAjustes.swift`. A busca (`BuscaNosAjustes`) leva à seção e acende a linha pelo título: **linha nova precisa do mesmo texto no `.acende("…")` (ou no `Linha(titulo:)`) e na lista `fixos`**. Grava sempre só o que mudou (`estado.gravarAjustes`), porque o núcleo e os agentes também gravam.

- **Atalhos** (`MetisNucleo/Atalhos.swift`, `Acoes.swift`): cada ação tem um id e roda por `EstadoApp.fazer(id)`, venha da tecla, do menu ou da paleta. A tecla é a física, no formato do `keymap.ts`, guardada em `~/.harness/atalhos.json`. Dica com atalho usa `teclas("id")`, nunca a tecla escrita à mão.
- **Sino** (`Sino.swift`, `MetisNucleo/AvisosDoSino.swift`): guarda os 50 últimos avisos. O toque, a notificação e o número no Dock só saem com Ajustes → Este app → Avisos do Mac.
- **Letras e densidade** (`Fontes.swift`): ficam em cada Mac. Mudar sobe `Tema.variante`, e as telas se redesenham com a letra nova; altura de linha de lista usa `Aparencia.altura(_:)`.

### Worktrees e projetos (etapa 7e)

A coluna dos Terminais (`Terminais/ColunaDeWorktrees.swift`) cria, apaga, renomeia e fixa worktree, e guarda a cor e o apelido. A regra e as rotas moram em `MetisNucleo/Worktrees.swift`. **Novo workspace** (⌘N) parte de um branch novo, de um que já existe ou de um commit, mostra onde a pasta vai nascer e abre o agente com o pedido inicial. **Adicionar projeto** abre uma pasta, clona, cria do zero ou escolhe um repositório achado no Mac. **Apagar** conta antes os terminais abertos e as mudanças sem commit, e só passa por cima do que está escrito na folha: se o núcleo recusar por outro motivo, pede outro clique.

Uma worktree fixada aparece duas vezes na coluna (no alto e no projeto). As duas linhas precisam de `id` diferente (`fixada:<caminho>`), senão a `LazyVStack` reaproveita a linha errada.

### Os dots (2.1.0)

O padrão desde a 2.1.0. `MetisNucleo/Dot.swift` tem a geometria (forma, rosto, olhos por estado, casca da física) e quem é quem; agente novo tira a forma do id e usa a cor dele. `Dots/` desenha: `DotParado` nos ícones, `DotVivo` no palco e o monte, onde o SpriteKit só faz a conta da física e dorme quando ninguém mexe. Quem escolhe entre dots e arte pintada é `VisualDosAgentes` (preferência `agentes.visual`; `METIS_DOTS=0|1` vale só para aquela abertura). As telas não sabem qual dos dois está ligado: pedem um `Busto` ou uma `SpriteDoAgente`.

### O dot de pelúcia (estúdio dos dots)

Com os dots ligados, a aba **Dot** do editor é o mesmo estúdio da arte pintada (`EstudioView`), com `EstudioEstado(.dots)`: palco, rascunhos, conversa com o GPT e poses dos estados. Cada agente tem um `EstudioEstado` por visual (`EditorEstado.estudios`), e o núcleo guarda os dois lados separados (`look=dots`, em `agentes/dots/`): fazer ou tirar um dot não mexe na arte pintada. O pedido leva a forma (`Dot.Forma.pedido`) e a cor do dot desenhado.

Quem tem pelúcia aparece com ela em todo lugar; quem não tem continua desenhado. `MoldeDaPelucia` tira do contorno da imagem **parada** o tamanho (a mesma área visual dos desenhados), os pés e a casca da física, e todas as poses usam esse molde: trocar de estado não muda o tamanho. `DesenhoDoDot` põe a imagem no lugar do corpo e dos olhos e mantém o movimento (respira, pula, balança), menos piscar e seguir o mouse. No monte, a de pelúcia se endireita sozinha, porque o rosto dela não gira à parte do corpo. `METIS_BANCADA_DOTS=<pasta>` põe pelúcias na bancada.

### A Casa dos agentes e o estúdio da sprite (etapa 9a)

`Agentes/` tem o Templo de Métis (dia e noite, câmera, arrastar de posto), a lista, a ficha e o editor, com uma aba para o papel e outra para a sprite. A regra mora em `MetisNucleo/Agentes.swift` (postos, câmera, rascunho, rotas) e `LeituraDaSprite.swift` (contorno e partes acesas da pintura, raios, busto greco-romano).

**Quem anima é o Core Animation** (`SpriteViva.swift`): a respiração, a aura e o brilho são animações de camada, e o app acorda duas vezes por segundo só para sortear os próximos raios e faíscas das sprites à vista. Com nove agentes no Templo, o app fica em 1 a 2% de um núcleo. Animação do SwiftUI que não acaba (`phaseAnimator`, `repeatForever`) refaz o layout da janela a cada quadro: um pontinho pulsando custava 16%. Use `PontoVivo`, que já é de camada.

`EstanteDeSprites` baixa cada imagem uma vez, no tamanho em que aparece (128, 320 ou 640 px), e guarda até 48 MB.

### Estudo (etapa 9b)

`Estudo/` tem o Hoje (cronograma, aula e o que você sabe), o mapa, os planos com a revisão da proposta, as notas com perguntas e o NotebookLM. A regra mora em `MetisNucleo/Estudo.swift` (inclusive o Pomodoro, que segue correndo em qualquer tela e aguenta o Mac dormir) e `Notas.swift`. `Brain/NotaView.swift` e `ArvoreDoVault` são da tela do Brain também.

`ConversaComBarra` põe uma conversa fora dos Terminais sem tomar o terminal de quem o tem aberto: lê o transcript e escreve pelo núcleo.

**A conversa é montada de verdade, sem `LazyVStack`** (`CorteDaConversa`): ela abre com os últimos 24 blocos e completa para cima em pedaços, só com a rolagem parada. A lista preguiçosa estimava as alturas e, quando errava, jogava a tela para outro lugar; montar 140 blocos custa o mesmo por atualização que montar 20. Quando entram mensagens por cima, `RolagemDoMac` anda a diferença exata na `NSScrollView`, na mesma passada.

**Quem solta a conversa do fim é só a sua mão** (`FimDaConversa`). Mensagem que chega com o trackpad ainda no embalo afasta o fim sem você ter subido: não conta, e ao parar a tela vai ao fim. Não use `scrollPosition` aqui: ele guarda uma posição e volta a ela quando a lista muda.

### Brain (etapa 9c)

`Brain/` tem o grafo do vault, a busca, a árvore, a nota para ler e editar, o que há em volta dela e a conversa com o Hermes. A simulação de forças é nossa (`MetisNucleo/Forcas.swift`, a conta do d3 com Barnes-Hut) e roda fora da fila principal; parada, não gasta nada. `SensorDeTela` e `Camera` (dois dedos andam, a pinça aproxima no cursor) servem a qualquer tela com zoom.

A nota se edita com o mesmo `EditorDeArquivo` dos arquivos (`Documento(.nota)`), gravando pela rota do vault: confere o hash, salva sozinha, avisa se o Obsidian gravou por cima e guarda uma cópia do que não foi. `[[` completa com os títulos.

### Quadros (etapa 9d)

`Quadros/` abre os `.canvas` do Obsidian que moram na pasta de cada projeto. A regra (cartões, ligações, curvas, lugar livre, o que vira contexto) mora em `MetisNucleo/Quadros.swift`; um campo que a MÊTIS não conhece volta para o arquivo como estava. Os cartões são telas de verdade ampliadas pela `Camera` e as ligações são um `Canvas` por baixo. Grava 0,8 s depois da última mudança; se o Obsidian gravou antes, o quadro é relido em vez de passar por cima. Desfazer e refazer (⌘Z, ⇧⌘Z) valem para o quadro aberto.

### Automações (etapa 9e)

`Automacoes/` é o canvas das automações: a lista, o desenho, o passo aberto à direita (ou com a entrada e a saída lado a lado), as execuções, os detalhes com as versões e a diferença, e os quatro jeitos de criar (do zero, por uma frase, do n8n, de uma estratégia pronta). A regra mora em `MetisNucleo/Automacoes.swift` (o desenho) e `ExecucoesDaAutomacao.swift` (execuções, catálogo e rotas).

O arquivo de cada automação é um YAML que o Pedro também edita à mão, e o núcleo grava as chaves **na ordem em que chegam**. Por isso nada aqui passa por dicionário do Swift nem por `JSONValor`: `JSONEmOrdem` guarda a ordem e os campos que a tela não conhece. O rascunho grava 600 ms depois da última mudança; o que muda por fora (Pedir conserto, edição no arquivo) é relido a cada 5 s. Desfazer e refazer valem para qualquer mudança do desenho.

Para conferir: `METIS_BANCADA_AUTOMACOES=1 mac/scripts/isolado.sh --tela automacoes --doc bom-dia-do-kanban`, com `--modo execucoes|detalhes|gaveta|gatilho`, `--cartao "<passo>"` (e `--painel entrada|saida|largo`), `--mandar testar` e `--dialogo nome|frase|n8n|estrategia`.

### Bancada isolada

`mac/scripts/isolado.sh` sobe um núcleo próprio numa pasta temporária, com projetos de mentira e um `claude` falso (`scripts/isolado/claude`) que grava transcript de verdade, e abre o app nele. **É o jeito de conferir tela sem tocar no núcleo de uso.** Rode no máximo duas por vez.

```sh
mac/scripts/montar.sh debug
mac/scripts/isolado.sh --foto /tmp/conversa.png --espera 7 --mandar "menu"
```

`METIS_BANCADA_NOTAS=1500` enche o vault para medir o grafo. `METIS_BANCADA_QUADROS=1` semeia um quadro com um cartão de cada tipo (`Checkout`) e um vazio. `METIS_BANCADA_AUTOMACOES=1` semeia cinco automações: publicada e ativa, com aprovação, com erro, sem passos e uma que não abre. `METIS_BANCADA_ESTUDO=1` semeia dois planos de estudo, conceitos com respostas, uma pergunta e uma proposta (os testes `Estudo` ao vivo pedem). `METIS_BANCADA_LONGA=14` repete a conversa de exemplo 14 vezes. `METIS_BANCADA_AGENTES=1` enche a Casa com nove agentes, poses e efeitos (com `METIS_BANCADA_SPRITES`); quem desenha no estúdio é o `codex` de mentira (`scripts/isolado/codex`), que não gasta o plano. `METIS_BANCADA_WORKTREES=1` põe três worktrees no projeto `loja` (uma com mudança e terminais, uma fixada com apelido). `@S1`, `@S2` e `@S3` nos argumentos viram as sessões semeadas (`--sessao @S3` é a conversa vazia). `METIS_BANCADA_AGENTE=aurora` abre a primeira conversa com esse agente, e `METIS_BANCADA_SPRITES=~/.harness/agentes/sprites` usa as suas sprites no lugar da modelo. As mensagens `menu`, `demora` e `sai` fazem o Claude falso abrir um menu, trabalhar por uns segundos ou encerrar. `METIS_BANCADA_GUARDAR=1` guarda a pasta e os logs. `METIS_BANCADA_AJUSTES=1` põe duas contas, 30 dias de uso, comandos, atalhos, um tema e skills. `METIS_BANCADA_LIMITE=86` faz o Claude falso informar 86% da janela de 5 horas (o padrão é 37). `METIS_BANCADA_KANBAN=1` enche a coluna Auto (fila, lote e aviso de mentira). `METIS_BANCADA_GIT=mudancas` deixa no repositório um arquivo marcado, um mudado e um novo; `=conflito`, um merge parado. `METIS_BANCADA_CONECTORES=1` liga quatro contas de mentira, com os segredos num arquivo da pasta temporária (`scripts/isolado/cofre_de_arquivo.py`) e nunca no Keychain do Mac.

A bancada roda uma cópia do app com outro identificador (`build/bancada/`) e guarda as preferências na própria pasta (`METIS_PREFERENCIAS`): nada dela chega às preferências da MÊTIS instalada. Com a tela do Mac bloqueada, a foto é recusada.

Na foto, a janela fica atrás das outras (o Stage Manager não a encolhe e ela não atrapalha quem está usando o Mac), e o diálogo aberto sai junto.

`mac/scripts/ao-vivo.sh [Kanban|Projetos|Git|Conectores|Ajustes]` roda no mesmo núcleo isolado as suítes `…AoVivoTests`, que chamam as rotas de verdade; no `swift test` comum elas ficam de fora.

## Como o app fala com o núcleo

- **Achar e subir:** lê o perfil ativo (`~/.harness/perfis.json`, ou `HARNESS_HOME`, que trava o perfil), procura o núcleo no ar (`runtime.json`, pid vivo, `GET /sessions` 200) e, sem ele, sobe `uv run --project <core> harness-core` com porta, token e perfil, em grupo de processos próprio e com o registro em `<pasta>/nucleo.log`. O núcleo vem, nessa ordem, de `HARNESS_CORE_DIR`, da cópia instalada (`~/.harness/versoes/<versao-instalada>/core`), da pasta gravada no `Info.plist` ao montar (`MetisNucleoPasta`) ou do repositório (rodando pelo `swift run`). Aberto pelo Finder, adota o PATH do shell de login antes.
- **Reiniciar** (Ajustes → Núcleo, ou ⌥⌘R): guarda as sessões, desliga com os terminais mantidos no guardião e sobe no **mesmo endereço e com o mesmo token**, então os terminais e os agentes se religam sozinhos.
- **Trocar de perfil:** `POST /perfis/<id>/ativar`, desliga o núcleo deste perfil fechando os terminais e abre o do outro; se ele não subir, volta ao de antes.
- **Religar:** quando a ligação de eventos cai, tenta o mesmo endereço uma vez e depois procura de novo pelo `runtime.json`; só sobe um núcleo depois de 30 s sem achar nenhum e nunca durante uma troca de versão ou de perfil, nem enquanto o do `runtime.json` estiver vivo.
- **Cliente da API** (`MetisNucleo/API.swift`): tipos **escritos à mão**, só o que cada tela usa, com os campos novos opcionais e o resto ignorado. O OpenAPI do FastAPI não serve para gerar o cliente: das 335 rotas, nenhuma declara o tipo da resposta.
- **Tema:** a escolha mora no núcleo (ajuste `tema`: `dracula`, `grafite`, `claro` ou `tema:<id>`).
- **Fontes:** Geist, Geist Mono e Bricolage Grotesque, em `Recursos/Fontes` (WOFF2, que o CoreText registra direto) e copiadas para o pacote pelo `montar.sh`.
- **Troca de versão (A4):** a janela se apresenta ao núcleo (`POST /sistema/janela`), manda tecla e clique como atividade e dispara o gatilho da abertura uma vez, só rodando de um `.app`. Durante a troca lê o passo de `aplicar.json`, fecha sozinha quando o ajudante espera por ela, e a cópia nova abre nas novidades. Se a troca falhar com a janela aberta, ela se religa ao núcleo que ficou.
- **Avisos do Mac e ⌥Espaço** (Ajustes → Este app) vêm ligados na MÊTIS instalada e desligados nas outras cópias (`swift run`, MÊTIS Dev, bancada). Os avisos saem pela Central de Notificações em nome da MÊTIS, só com a janela sem foco, respeitando os ajustes de avisos do núcleo; o clique abre a sessão, também com a MÊTIS fechada. Com a janela fechada quem avisa é o núcleo, que chama o executável com `--aviso '<json>'`: mostra o aviso e sai, sem janela (0 mostrou, 2 fora de um `.app`, 3 sem permissão, 4 recusado, 5 desligado nos Ajustes).
- **Preparação em segundo plano (A3):** o `instalar.sh --preparar` monta `<cópia>/.pronta/MÊTIS.app` (release, compilação guardada em `~/.harness/build/swift`) e testa o núcleo dela; a instalação só troca o app.
- **O que veio da MÊTIS nativa de teste** (até a 1.21, `dev.pedroaquino.metis.nativo`): na primeira abertura o app copia as escolhas dela (divisões, tela, recentes), menos avisos e ⌥Espaço, que passam a valer pelo padrão (`MetisNucleo/Heranca.swift`). A `MÊTIS nativa.app` antiga sai do Mac quando estiver fechada (`aplicar.retire_native`).

## Navegador embutido (F2)

- **Onde fica:** um painel à direita de qualquer tela (⌘⌥B, ou o menu Navegador), com divisória arrastável. Mostra as abas da worktree da tela em que você está (na tela de Terminais, a da aba em foco ou, sem aba, a worktree aberta na coluna); fora dela, todas. É uma view normal do layout (`WKWebView` do AppKit), então menus, seletores e folhas abrem por cima da página.
- **O que faz**: abas, voltar e avançar, endereço com busca, aparelhos emulados (tamanho e user agent, encolhidos com o zoom da página quando não cabem), zoom da página (⌘⌥= ⌘⌥- ⌘⌥0), perfis com cofre próprio (`WKWebsiteDataStore(forIdentifier:)`, o mesmo identificador de 32 hex do núcleo), aba anônima, inspetor, `target=_blank` em aba nova, diálogos da página como folha, downloads em `~/Downloads` sem sobrescrever (o WebKit grava numa pasta temporária e o arquivo passa para Downloads fora da thread principal: o pedido de licença da pasta, na primeira vez, não congela a janela), histórico no núcleo e o **modo de design**, que abre uma caixa com o elemento (HTML, estilo, seletor, arquivo) para mandar a um agente da worktree.
- **O script das páginas** é o `Recursos/navegador.js`: o `montar.sh` copia para `Contents/Resources/navegador.js`, e o `swift run` lê do repositório. A página fala com o app por `metis://pick|key|design-off`, que a aba cancela e lê; os atalhos apertados dentro da página voltam para o menu do app.
- **Comandos dos agentes** (`navegador_*` e `metis web`): o núcleo manda o pedido pelos eventos (`browser_bridge.py`) e o app responde (`Navegador/ComandosDoAgente.swift`).
- **Cofres por app:** o WebKit guarda cookies pelo identificador do pacote. O da MÊTIS é o mesmo desde o app em Tauri, então os logins continuam; a MÊTIS Dev e a bancada têm os delas, vazios.
- **Prova sem o Pedro:** `--web <endereço>` abre o painel com uma aba nesse endereço; `--design` liga o modo de design nela; `METIS_DOWNLOADS=<pasta>` troca a pasta dos downloads; `METIS_DEPURAR=1` registra o elemento escolhido.

## Formato

- **Pacote SwiftPM puro, sem projeto do Xcode.** Tudo é texto (`Package.swift` e as pastas `Sources/`), então o lote da coluna Auto integra por merge sem o conflito clássico do `.pbxproj`.
- O `.app` é montado por [`scripts/montar.sh`](scripts/montar.sh): compila, monta `build/MÊTIS.app` com `Info.plist` próprio e assina ad-hoc. Quem instala é o [`scripts/instalar.sh`](../scripts/instalar.sh) da raiz.
- **Três identificadores:** `dev.pedroaquino.metis` (a MÊTIS), `dev.pedroaquino.metis.dev` (a MÊTIS Dev, `METIS_VARIANTE=dev`) e `dev.pedroaquino.metis.bancada` (a bancada): nenhuma cópia de teste mexe nas preferências e nos logins da instalada.
- Alvo mínimo: macOS 26. Linguagem: Swift 6 (o app em modo estrito de concorrência; as ferramentas de prova em modo Swift 5).

| Alvo | O que é |
|---|---|
| `MetisNucleo` | Fala com o núcleo, sem interface: `runtime.json`, HTTP com token, WebSocket do PTY, tokens do tema, formatadores. Testado por `swift test` |
| `MetisNativo` | O app (SwiftUI + SwiftTerm) |
| `metis-terminal-prova` | Prova de fidelidade do terminal sem janela: grava uma sessão real e passa os bytes pelo emulador do SwiftTerm |

## Comandos

```sh
cd mac
swift build                       # debug (do zero ~60 s no i9; mudança numa tela 2 a 3 s)
swift test                        # testes do MetisNucleo
scripts/montar.sh                 # monta build/MÊTIS.app (debug)
scripts/montar.sh release         # release (do zero ~135 s)
METIS_VARIANTE=dev scripts/montar.sh   # monta "build/MÊTIS Dev.app" (o scripts/dev.sh da raiz faz isso e abre)
scripts/isolado.sh                # abre o app montado num núcleo isolado, para mexer sem risco
```

`HARNESS_HOME=<pasta>` liga o app a outro núcleo (o de desenvolvimento, por exemplo), como no Python. `HARNESS_MAIN_HOME` e `HARNESS_PROFILES` trocam a pasta principal e o registro dos perfis, também como no núcleo; o `~` dos caminhos segue o `HOME`.

Para testar a troca de perfil e o Reiniciar sem tocar no núcleo de uso, rode o app com um núcleo isolado: `HOME`, `HARNESS_MAIN_HOME`, `HARNESS_PROFILES_DIR`, `HARNESS_WORKTREES_DIR`, `HARNESS_PROJECTS_DIR`, `HARNESS_CLAUDE_JSON` e `BRAIN_VAULT` numa pasta temporária, `METIS_TESTE_RAPIDO=1` e `HARNESS_CORE_DIR` apontando o `core/` (as mesmas variáveis do teste rápido da preparação), com um `perfis.json` de dois perfis em portas livres. **Confira o `runtime.json` da pasta isolada antes de usar `--acao`.**

### Opções do app (para o agente conferir a tela sem o Pedro)

| Opção | Efeito |
|---|---|
| `--tela <tela>` | Abre direto nela: `inicio`, `projetos`, `kanban`, `agentes` (e as outras da barra), `ajustes` ou `ajustes:<seção>` (`ajustes:contas`, `ajustes:agentes`…; ver `SecaoAjustes`), `terminais` (na última worktree), `terminal` (com `--sessao`) e `projeto` (com `--projeto`) |
| `--doc <nota.md>`, `--modo editar\|conversa\|nomes`, `--buscar <texto>` | Com `--tela brain`: a nota aberta, o editor (com `--escrever`), a conversa ou a busca |
| `--modo mapa\|planos\|cadernos\|arquivos`, `--doc <nota.md>`, `--mandar conversa\|foco` | Com `--tela estudo`: a aba, uma nota do vault aberta, uma conversa de estudo ou o Pomodoro correndo |
| `--doc <nome>`, `--cartao <trecho>`, `--modo adicionar` | Com `--tela quadros`: o quadro aberto, o cartão escolhido no meio e o menu de adicionar |
| `--agente <id>`, `--modo chao\|casa\|lista\|papel\|sprite\|novo` | Com `--tela agentes`: quem está escolhido e a vista (`casa` é o monte nos dots e o Templo na arte pintada). No estúdio, `--mandar <pedido>` desenha e `--mandar poses` pinta as poses |
| `--dialogo workspace[:branch\|:commit]\|projeto\|scripts\|apagar\|cores\|passar` | Com `--tela terminais`: a folha (ou o balão das cores) aberta, sobre a worktree da tela |
| `--acao workspace:<nome>` / `--acao apagar-worktree` | Cria uma worktree com o Claude e um pedido, ou apaga a da tela. **Só na bancada isolada** (exige `METIS_PREFERENCIAS`) |
| `--sessao <id>` / `--projeto <id>` | Com `--tela terminal` ou `--tela projeto`, qual sessão ou projeto mostrar nos Terminais. Para conferir tela, use um núcleo isolado |
| `--capa <arquivo.json>` | Mostra a tela da troca de versão com esse estado (o JSON do `aplicar.json`) |
| `--acao reiniciar` / `--acao perfil:<id>` / `--acao desligar` | Depois de ligar, reinicia o núcleo, troca de perfil ou desliga tudo, sem confirmar. **Age no núcleo em que ligou** |
| `--fazer <id>` | Roda uma ação como se fosse a tecla dela, 1,5 s depois de ligar (os ids são os de Ajustes → Atalhos: `avisos` abre o sino, `paleta`, `barra`…). Pode repetir |
| `--linha <título>` | Com `--tela ajustes:<seção>`, rola até a linha e a acende, como a busca dos Ajustes |
| `--sem-abertura` | Não dispara o gatilho da abertura (com `--foto`, também não) |
| `--aviso '<json>'` | Mostra um aviso do Mac (`titulo`, `texto`, `subtitulo`, `som`, `alvo`, `grupo`) e sai |
| `--modo projetos\|agentes`, `--cartao <trecho>`, `--dialogo rodar\|lote\|escolher\|nova` | No Kanban: o modo, a tarefa aberta e o diálogo. `--projeto` e `--buscar` recortam o quadro |
| `--modo contas\|catalogo\|permissoes\|atividade`, `--dialogo slack\|github\|google\|clickup\|notion\|mcp\|brain` | Em Conectores: a aba e o painel da direita |
| `--painel mudancas\|arquivos\|portas\|brain\|contexto` | Nos Terminais, abre o painel da worktree nessa aba |
| `--doc <tipo>:<caminho>[:<modo>]` | Abre um documento ao lado: `diff:src/a.ts:worktree` (`head`, `staged`, `worktree` ou uma ref), `arquivo:README.md` (`:ver` abre a prévia), `conflito:a.txt`, `artefato:https://…` |
| `--paleta tudo\|pular` | Abre o ⌘K ou o ⌘J, com o texto de `--buscar` |
| `--web <endereço>` / `--design` | Abre o painel do navegador com uma aba nesse endereço; `--design` liga o modo de design nela |
| `--vista conversa` / `--vista terminal` | O que o painel do agente mostra |
| `--buscar <texto>` | Abre a busca (⌘F) com o texto |
| `--mandar <texto>` | Escreve na barra e envia; pode repetir, uma a cada 2 s. **Fala com o agente da sessão:** só na bancada |
| `--escrever <texto>` / `--anexar <arquivo>` | Põe na barra sem enviar (abre as sugestões do `/` e do `@`) |
| `--rolar fim` | Abre a tela rolada até embaixo |
| `--eventos <arquivo>` | Entrega ao app eventos do núcleo em JSON, um por linha (para ver o que a bancada não provoca, como uma aprovação) |
| `--tema <id>` | `dracula`, `grafite`, `claro` ou o id de um tema de `~/.harness/temas` |
| `--foto <arquivo.png> [--espera 4]` | Tira a foto da própria janela depois de N segundos e fecha. **Não precisa da permissão de Gravação de Tela** (o app captura as próprias janelas) |
| `--tamanho 1280x820` | Tamanho da janela |
| `--reproduzir <arquivo.bin>` | Passa um fluxo gravado pelo terminal com janela e mede tempo, engasgo e CPU (critério 2) |
| `METIS_METAL=0` | Desenho do terminal sem Metal (o padrão, desde a F2, é com Metal) |
| `METIS_DEPURAR=1` | Registra os bytes que chegam do PTY e as janelas na hora da foto |

Exemplo: `build/MÊTIS.app/Contents/MacOS/Metis --tela sistema --foto /tmp/recursos.png`

A foto só sai com a tela do Mac acesa e destravada: com ela apagada ou travada, o app não ganha janela e diz "sem janela para fotografar".

## Provas do terminal (`prova/`)

```sh
# 1. Grava uma sessão real no núcleo em uso (cria, grava, fecha). As etapas esperam o texto
#    aparecer na tela antes de mandar a tecla; tecla mandada às cegas por tempo cai no
#    diálogo errado (o de atualização ou o de hooks do Codex).
.build/debug/metis-terminal-prova gravar --tipo codex --cwd /tmp/pasta --segundos 100 --saida /tmp/codex \
  --etapa 'Update available!::\e[B' --etapa '› 2. Skip::\r' --etapa 'Hooks need review::3' \
  --etapa '/model to change::submit:responda com uma tabela' --passo '90:/'

# 2. Compara SwiftTerm × xterm.js 6.0.0 (a referência) depois de cada pedaço recebido.
#    Precisa do @xterm/headless@6.0.0 instalado numa pasta qualquer (npm i @xterm/headless@6.0.0).
NODE_PATH=<pasta>/node_modules prova/comparar-cortes.sh /tmp/codex 120 32 1

# 3. Vazão: gera 8 MB de saída colorida e passa pelos dois sem janela.
python3 prova/gerar-saida-longa.py /tmp/longa.bin 8
.build/release/metis-terminal-prova reproduzir /tmp/longa.bin --vezes 2
NODE_PATH=<pasta>/node_modules node prova/xterm-headless.mjs /tmp/longa.bin --vezes 2

# 4. Memória e CPU do processo do app numa tela (os do WebKit, quando há página aberta, ficam de fora).
python3 prova/medir.py --nome swift -- build/MÊTIS.app/Contents/MacOS/Metis --tela sistema
```
