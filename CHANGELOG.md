# Mudanças da MÊTIS

Cada versão, da mais nova para a mais velha. O detalhe de cada uma está no [`README.md`](README.md), o plano em [`docs/MAPA.md`](docs/MAPA.md) e o porquê das decisões no Brain, em `01-PROJETOS/Personal Harness/`. Versões no formato `MAIOR.MENOR.CORREÇÃO`, uma tag `v*` por versão.

## v2.4.0 · 2 novidades

Lançada pelo `metis lancar`, com os commits desde a v2.3.2.

- **Novidades:**
  - escolher a versão específica do modelo (Opus 5.5, Opus 5.6…) na conversa, no kanban, nos agentes e nas automações
  - contador do tempo de trabalho em cada conversa, no cabeçalho da conversa e do terminal

## v2.3.2 · página do navegador não aparece mais por cima do app nem sai cortada

Lançada pelo `metis lancar`, com os commits desde a v2.3.1.

- **Correções:** página do navegador não aparece mais por cima do app nem sai cortada.

## v2.3.1 · a sincronização lê uma visão do Notion e não esgota mais a cota do plano gratuito

Lançada pelo `metis lancar`, com os commits desde a v2.3.0.

- **Correções:** a sincronização lê uma visão do Notion e não esgota mais a cota do plano gratuito.

## v2.3.0 · o kanban e o Notion ficam na mesma etapa, nos dois sentidos

Lançada pelo `metis lancar`, com os commits desde a v2.2.0.

- **Novidades:** o kanban e o Notion ficam na mesma etapa, nos dois sentidos.

## v2.2.0 · o GPT faz e ajusta os dots dos agentes, em pelúcia

Lançada pelo `metis lancar`, com os commits desde a v2.1.0.

- **Novidades:** o GPT faz e ajusta os dots dos agentes, em pelúcia.
- **Correções:**
  - o Codex aposentar o modelo padrão não derruba mais as imagens
  - a conversa acompanha o fim e não sobe mais sozinha

## v2.1.0 · os agentes aparecem como dots, com a arte pintada a um clique em Ajustes

Lançada pelo `metis lancar`, com os commits desde a v2.0.1.

- **Novidades:** os agentes aparecem como dots, com a arte pintada a um clique em Ajustes.

## v2.0.1 · 2 correções

Lançada pelo `metis lancar`, com os commits desde a v2.0.0.

- **Correções:**
  - a barra recolhida cabe os três botões da janela e fica centralizada
  - a primeira abertura não sobe dois núcleos e o app liga mesmo aberto em segundo plano

## v2.0.0 · a MÊTIS é um app de Mac nativo, todo em Swift

A janela em Tauri e a tela em React saem; entra o app em Swift ([`mac/`](mac/README.md)), que vinha sendo feito ao lado desde a 1.20.0. O núcleo em Python, os dados, as contas, os terminais e os comandos `metis` são os mesmos. O caminho todo está em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md).

- **Todas as telas em Swift:** Início e Entrada, Terminais, Kanban, Projetos e roadmap, Agentes com o Templo e o estúdio, Estudo, Brain, Quadros, Automações, Artefatos, Conectores e Ajustes. A conversa, a barra de entrada, o git da worktree e os editores de código e de notas também são nativos.
- **Terminais** no SwiftTerm, desenhados pela placa de vídeo, com a divisão por worktree e a busca.
- **WebKit só no que já é web:** o navegador embutido, os artefatos e as prévias de HTML e de diagrama.
- **O que vem junto da versão anterior:** os logins do navegador embutido, a permissão de avisos do Mac, os temas e os atalhos. As escolhas feitas na "MÊTIS nativa" de teste entram na primeira abertura, e aquele app sai do Mac quando estiver fechado.
- **O que recomeça:** as abas, a divisão da tela e o lugar de cada agente no Templo que estavam na tela antiga.
- **Novo:** desfazer e refazer nos Quadros e nas Automações, inserir dados de outro passo por um botão, e o erro da automação resumido na causa.
- **Diferente:** o editor de notas do Brain mostra o Markdown colorido, com a marcação à vista.
- **Instalar** precisa só do `uv` e do Swift do Xcode; Node e Rust não são mais usados.
- **Voltar:** Ajustes → Sobre → Voltar para v1.21.3, que fica montada.

## v1.21.3 · o Claude parado numa pergunta ao abrir aparece como esperando você, e a mensagem da barra não o fecha

Lançada pelo `metis lancar`, com os commits desde a v1.21.2.

- **Correções:** o Claude parado numa pergunta ao abrir aparece como esperando você, e a mensagem da barra não o fecha.

## v1.21.2 · o modelo de significado do Brain é lido do disco e o núcleo cai de ~1 GB para ~100 MB

Lançada pelo `metis lancar`, com os commits desde a v1.21.1.

- **Correções:** o modelo de significado do Brain é lido do disco e o núcleo cai de ~1 GB para ~100 MB.

## v1.21.1 · pasta sem git abre como projeto na MÊTIS, com a pasta principal e sem worktrees

Lançada pelo `metis lancar`, com os commits desde a v1.21.0.

- **Correções:** pasta sem git abre como projeto na MÊTIS, com a pasta principal e sem worktrees.

## v1.21.0 · os terminais e o navegador embutido na MÊTIS nativa (F2)

A 1.21.0 junta as duas tarefas da etapa 5 da migração para Swift, feitas em paralelo no lote 947ff489, cada uma na sua worktree, num lançamento só. A MÊTIS atual segue igual, menos o véu de quando um terminal está aberto na nativa.

### Terminais na MÊTIS nativa (F2)

Tarefa do kanban (22e36179; F2 em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 6): a tela de Terminais chega ao app em Swift ([`mac/`](mac/README.md)), com o SwiftTerm ligado ao terminal de verdade do núcleo.

- **Tela de Terminais (⌘T):** os projetos como cartões de worktree (mudanças, commits à frente e atrás, as sessões dentro, filtro e os chips Esperando, Trabalhando e Mudanças), as abas e a divisão da tela, a mesma árvore da MÊTIS atual, guardada por worktree. ⌘D e ⌘⇧D dividem, ⌘⇧W tira o painel, ⌘⌥setas movem o foco, ⌘1 a ⌘9 vão para as abas.
- **Terminal flutuante** (⌃\`), **salto rápido** (⌘K para abas e ações, ⌘J para recentes, worktrees e telas), **busca** (⌘F), hibernação e **Retomar uma conversa** do Claude ou do Codex no disco, na pasta e na conta dela.
- **Terminal SwiftTerm** ligado ao PTY: o histórico volta ao abrir e ao religar, a ligação se refaz sozinha quando cai (com o núcleo reiniciando, o guardião segura os agentes), colar, links e arquivo arrastado, desenho por Metal.
- **Um terminal num app só:** com as duas MÊTIS abertas, cada terminal fica aberto num app por vez, porque os dois brigariam pelo tamanho do terminal. A MÊTIS atual mostra "Aberto na MÊTIS nativa" com **Trazer para cá**, e a nativa tem **Devolver à MÊTIS atual**. Uma queda curta da ligação (3 s, ou 20 s depois de reiniciar o núcleo) não passa o terminal para o outro app.
- **Tema do terminal no núcleo:** o tema do Ghostty escolhido numa MÊTIS vale para as duas (na nativa, Ajustes → Aparência → Terminal).
- **Falta**, na tarefa seguinte da F2: a barra de entrada, a barra de status e a conversa. E a conferência com o Claude Code e o Codex reais.
- **Testes:** `core/tests/test_f2_dono.py` e `mac/Tests/MetisNucleoTests/TerminaisTests.swift`.

### Navegador embutido na MÊTIS nativa (F2)

Tarefa do kanban (a32f0a40; F2 em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seções 2.1 e 6): o navegador embutido entra no app em Swift como um painel do layout, não mais uma janela por cima da tela.

- **Painel ao lado de qualquer tela (⌘⌥B)**, com divisória arrastável e as abas da worktree em que você está. Menus, seletores e diálogos da página abrem por cima dela.
- **O mesmo da MÊTIS atual:** abas, voltar e avançar, endereço com busca, aparelhos emulados, zoom da página (⌘⌥= ⌘⌥- ⌘⌥0), perfis com cofre próprio e importação do Chrome (Ajustes → Navegador), aba anônima, inspetor, downloads em `~/Downloads` sem sobrescrever e o **modo de design**, que manda o elemento escolhido para um agente da worktree. O script das páginas é o mesmo arquivo da MÊTIS atual.
- **Quem atende os agentes:** com as duas abertas, os comandos `navegador_*` e o `metis web` vão para a nativa só quando Ajustes → Navegador → Navegador dos agentes diz "nativa" e ela está aberta (`GET /navegador/dono`, ajuste `navegador_app`). Fechar a nativa devolve o navegador à atual sem mexer no ajuste. O padrão é a atual até a troca (F5).
- **Cofres por app:** os logins feitos na MÊTIS atual não passam para a nativa. Importe do Chrome ou entre de novo.
- **Testes:** `core/tests/test_f2_navegador_dono.py` e `mac/Tests/MetisNucleoTests/NavegadorTests.swift`.

### Na junção dos terminais com o navegador (integração do lote)

- **O painel do navegador acha a worktree na tela de Terminais:** a tela de Terminais recebe os pedidos de abrir um terminal ou um projeto, e o painel do navegador procurava a worktree só nesses pedidos. Com as duas, ele mostrava as abas de todas as worktrees. Agora vale a worktree da aba em foco ou, sem aba, a aberta na coluna, pela mesma regra dos comandos dos agentes.
- **Testes:** `mac/Tests/MetisNucleoTests/JuncaoLote947ff489Tests.swift`.

## v1.20.3 · as duas MÊTIS sobem o núcleo sozinhas, mesmo abertas de dentro de um terminal

Correções da F1 (tarefa 76269278), achadas na prova da v1.20.2, quando a MÊTIS ficou uma noite sem núcleo.

- **Aberta de dentro de um terminal da MÊTIS:** o `open` passa o ambiente, e o app herdava o núcleo daquela sessão (`HARNESS_CORE_URL` e `HARNESS_TOKEN`). Com ele, a MÊTIS atual e a nativa ficavam presas a um núcleo que já tinha saído, sem procurar nem subir outro (a nativa passou 15 horas assim), e a troca de perfil da MÊTIS atual ficava bloqueada. Agora o ambiente de um terminal da MÊTIS sai ao abrir, o núcleo do ambiente só vale se aceitar o token, e o núcleo que um app sobe não leva a sessão nem o token do MCP de outro terminal.
- **Abrir sem núcleo no ar:** a MÊTIS atual que abria e não achava o núcleo ficava fora do ar até ser aberta de novo. Agora ela se liga ao que estiver no ar, ou sobe um, e recarrega nele.
- **Diagnóstico:** `kill -USR1 <pid do núcleo>` escreve no `nucleo.log` onde cada thread está.

## v1.20.2 · a MÊTIS atual se religa sozinha quando a nativa troca o núcleo

Correções da F1 (tarefa 76269278), achadas na troca de perfil de verdade feita pela MÊTIS nativa.

- **A MÊTIS atual se religa sozinha:** quando a nativa reinicia o núcleo ou troca de perfil, a MÊTIS atual ficava em "token inválido" até ser fechada e aberta de novo. Agora, se a ligação cai e não volta em uns 5 s, ela procura o núcleo que está no ar e recarrega nele.
- **A nativa espera 30 s antes de subir um núcleo:** depois de uma queda, ela esperava só uns 2 s, e a troca de perfil feita pela MÊTIS atual podia ganhar um segundo núcleo no perfil novo. Agora espera como a MÊTIS atual.

## v1.20.1 · prova da troca da MÊTIS nativa junto com a atual

Versão de prova da F1 (tarefa 76269278), sem mudar o que a MÊTIS faz: a primeira troca feita pelo ajudante da v1.20.0, que conhece a MÊTIS nativa.

- **O que se confere:** com as duas abertas, o Atualizar agora troca o `MÊTIS.app` e a `MÊTIS nativa.app`, a nativa fecha sozinha no passo de abrir e volta já na v1.20.1, nas novidades, e os agentes seguem vivos no guardião dos terminais.

## v1.20.0 · a base da MÊTIS nativa em Swift, ligada ao núcleo (F1)

### A base do app novo (F1)

Tarefa do kanban (76269278; F1 em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seções 4.2, 6 e 10.5): o app novo em Swift e SwiftUI ([`mac/`](mac/README.md)) deixa de ser só a prova da F0 e vira a base onde cada tela nova pluga, aberto ao lado da MÊTIS atual e ligado ao mesmo núcleo.

- **Janela e menus nativos:** moldura escondida, barra lateral com as telas, a **Equipe** (com as sprites e quem pede você primeiro), os **Projetos** (com as cores da barra), o uso dos planos, o perfil e a versão; menus Ir (⌘1 a ⌘0), Núcleo (Reiniciar ⌥⌘R, Religar, Perfil, Trocar o tema) e Ajustes ⌘,. As telas que ainda não vieram dizem de que fase são e abrem a MÊTIS atual.
- **Ligação com o núcleo:** acha o núcleo do perfil ativo ou sobe um (com o PATH do shell de login, como a casca Tauri), **reinicia** no mesmo endereço e com o mesmo token (a MÊTIS atual se religa sozinha), **troca de perfil** (e volta ao de antes se o outro não subir) e se religa sozinha quando a ligação cai.
- **Tema no núcleo:** a escolha do tema virou o ajuste `tema` do núcleo; as duas MÊTIS mostram o mesmo e a troca numa aparece na outra.
- **Fontes da casa** (Geist, Geist Mono, Bricolage Grotesque) e os tokens do tema.
- **Troca de versão:** a tela de carregamento com os passos e as novidades e o **Atualizar agora** em Ajustes → Sobre. Quando a versão nova entra, o ajudante troca também a `MÊTIS nativa.app`, espera ela fechar e a abre de novo nas novidades; se a versão voltar, a nativa volta junto. A nativa se apresenta ao núcleo como um cliente à parte e não toma o lugar da janela da MÊTIS atual; a um núcleo de antes desta versão ela nem se apresenta.
- **Preparação em segundo plano:** com a MÊTIS nativa instalada, a preparação monta a dela junto com a versão, e a instalação a substitui; sem ela instalada, nada muda, e a falha dela não segura a versão.
- **Avisos do Mac e ⌥Espaço** já existem no app novo, desligados em Ajustes → Este app: até a troca eles continuam com a MÊTIS atual.

## v1.19.3 · prova da troca sozinha quando ninguém está trabalhando

Versão de prova da A4 (tarefa 1ca2397d), sem mudar o que a MÊTIS faz: ela entra pelo gatilho de ninguém trabalhando há 5 minutos com a janela aberta, e depois o Voltar para a v1.19.2 tem de ficar, sem a abertura aplicá-la de novo.

## v1.19.2 · o Voltar não é desfeito pela abertura da janela

Achado na prova da A4 no Mac (tarefa 1ca2397d): o Voltar de Ajustes → Sobre da v1.19.1 para a v1.19.0 trocou o app e o núcleo certo, mas a janela da v1.19.0 abriu, o gatilho da abertura viu a v1.19.1 pronta e mais nova e a aplicou de novo em 7 segundos.

- **A versão deixada fica de lado:** o Voltar grava a versão de que saiu (`~/.harness/aplicar-segura`) e os gatilhos sozinhos (abertura e ninguém trabalhando) a pulam. Ela entra pelo Atualizar agora, no sino e em Ajustes → Sobre, e uma versão mais nova que ela entra normalmente; a próxima troca para a frente solta a trava.
- **Vale daqui para a frente:** quem respeita a trava é o núcleo da versão para onde se volta, então ela vale ao voltar para a v1.19.2 ou mais nova.

## v1.19.1 · prova da troca sozinha no Mac

Versão de prova da A4 (tarefa 1ca2397d): a primeira que entra pelo ajudante da v1.19.0, sem fechar nem abrir a MÊTIS à mão. Não muda o que a MÊTIS faz.

- **O que se confere:** o Atualizar agora cobre a janela com os passos, a janela fecha e abre sozinha na versão nova, esta tela de novidades aparece e os agentes seguem vivos no guardião dos terminais. Depois, Voltar para v1.19.0 em Ajustes → Sobre troca na hora, sem build, e a v1.19.1 entra de novo sozinha quando ninguém estiver trabalhando por 5 minutos.

## v1.19.0 · a versão nova entra sozinha, com a tela das novidades e a volta automática

### Aplicar a versão nova sozinha (A4)

Tarefa do kanban (1ca2397d; A4 da trilha de atualização em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 10.3, itens 4, 5, 6 e 8): a versão pronta (montada e testada em segundo plano desde a v1.18.0) só entrava em uso pelo Atualizar de Ajustes → Sobre, num terminal, e depois era fechar e abrir a MÊTIS e reiniciar o núcleo, tudo à mão.

- **Quando entra:** pelo primeiro gatilho, só a versão **pronta** e só na MÊTIS instalada. **Ninguém trabalhando** há 5 minutos com a janela aberta: nenhuma sessão em "trabalhando", nenhum lote, tarefa da coluna Auto ou automação rodando, nenhuma preparação ou lançamento no meio, nada digitado nos terminais nem na janela (tecla ou clique) e nenhuma sessão que mudou de estado nesse tempo. **Ao abrir a MÊTIS** (não num recarregar). **Atualizar agora**, no aviso "vX pronta" do sino e em Ajustes → Sobre. Nenhum gatilho espera o build: a versão que ainda prepara entra no próximo.
- **Tempo sem atividade:** 5 minutos de partida, em Ajustes → Sobre → Entrar sozinha (5, 10, 15 ou 30 min, ou Só ao abrir; ajuste `atualizar_ocioso_min`).
- **Na abertura e no Atualizar agora**, um agente no meio do turno não segura, porque o guardião dos terminais o mantém vivo durante o reinício. Seguram o lote, a automação, a preparação e o lançamento (que morrem num reinício) e, sem o guardião, a sessão trabalhando. O Atualizar agora de Ajustes → Sobre diz o que segura e tem **Atualizar mesmo assim**.
- **A tela que cobre a janela** mostra o passo (trocando o app, reiniciando o núcleo, religando os terminais, abrindo a MÊTIS nova) e **"O que há de novo"**: as entradas do `CHANGELOG.md` depois da versão em uso até a nova, cada uma abrindo os detalhes. Na janela nova, ela fica com as novidades até o **Continuar** (ou Esc) e não volta depois de vista.
- **O ajudante** (`core/src/harness_core/aplicar.py`, `python -m harness_core.aplicar`, solto do núcleo e rodando o código da versão em uso): guarda o app em uso na cópia dela (`versoes/<anterior>/.pronta`, pronto e testado), troca o `MÊTIS.app` pelo app pronto da nova, pede ao núcleo em uso para guardar as sessões e desligar mantendo os terminais, sobe o núcleo da cópia nova com o mesmo ambiente e um token novo, espera ele responder, pede à janela para fechar (sem ⌘Q; ela fecha sozinha ao ler o passo) e abre o app novo, que se liga ao núcleo novo. No fim apaga as cópias velhas (ficam a nova, a anterior e qualquer uma com processo rodando). Passos em `~/.harness/aplicar.json`, registro em `~/.harness/aplicar/<versão>.log`.
- **Volta sozinha:** se o núcleo novo não responde em 60 s (ou a troca falha), o ajudante derruba o núcleo novo, põe o app anterior de volta, sobe o núcleo anterior e marca a versão nova como **com erro** (não entra de novo sozinha; Tentar de novo em Ajustes → Sobre). A janela, que ainda é a do app anterior, se religa ao núcleo e mostra o aviso; com ela fechada, o núcleo avisa pelo Mac ao subir. Troca que parou no meio (o Mac desligou) fecha como "parou" no núcleo seguinte.
- **Voltar de propósito:** Ajustes → Sobre → **Voltar para vY** faz a mesma troca para a anterior, sem build, porque o app dela ficou guardado. Cópia de antes da A4, sem o app guardado, volta pelo terminal com o `instalar.sh`, como antes.
- **Casca:** `app_identity` (pid e executável, para o ajudante esperar a janela certa), `update_progress` (lê o passo do arquivo, porque o núcleo sai do ar no meio), `app_quit` e `core_reconnect` (liga a janela ao núcleo que o ajudante subiu).
- **Rotas:** `GET /sistema/aplicar` (a última troca e o que segura agora), `POST /sistema/aplicar` (`abertura`, `agora`, `voltar`, com `forcar`), `POST /sistema/aplicar/visto`, `POST /sistema/janela`, `POST /sistema/atividade`, o evento `aplicar` e `anterior` e `ocioso_min` no `GET /sistema/versao`.
- **Correção da A3 que ficou de fora da v1.18.0:** o motivo do erro da preparação diz a causa (as primeiras linhas de erro depois do último passo), não o caminho do log do npm.
- **Testes:** `core/tests/test_a4_aplicar.py` (o ajudante de verdade contra núcleos de mentira: a versão que entra com o app trocado, o núcleo reiniciado e o app anterior guardado; a quebrada que volta sozinha e fica com erro; voltar de propósito; o ajudante solto que termina sozinho; os gatilhos e o que segura cada um) e `app/tests/aplicar.test.ts` (`npm run test:aplicar`: os passos, a tela e o Markdown das novidades).

## v1.18.0 · a versão nova preparada em segundo plano e o núcleo que reinicia sem derrubar os agentes

A 1.18.0 junta tarefas do kanban feitas em paralelo no lote 611bbfa2, cada uma na sua worktree, num lançamento só.

### Preparar a versão nova em segundo plano, com teste rápido (A3)

Tarefa do kanban (3d50fc95; A3 da trilha de atualização em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 10.3, item 3): o build da versão (uv sync, npm ci e 3 a 4 minutos de Rust no Mac Intel) acontecia na frente do Pedro, na hora de atualizar, mesmo quando a mudança era só no Python.

- **Quando:** a MÊTIS instalada procura tag nova no repositório principal ao subir o núcleo, logo depois de um lançamento (`metis lancar` ou o fim do lote) e a cada **2 horas** (antes, 6 h). A de desenvolvimento não prepara nada.
- **Montar:** o núcleo roda o `instalar.sh --preparar <tag>` da própria versão nova, com prioridade baixa (`nice` e `taskpolicy -b`). Ele monta a cópia em `~/.harness/versoes/<tag>` (uv sync, npm ci, build) e guarda o app em `<cópia>/.pronta/MÊTIS.app`, sem tocar no app instalado nem na versão em uso. Uma montagem por vez (trava `versoes/.montando`): a instalação à mão espera a de segundo plano, e a de segundo plano deixa para a próxima rodada se houver outra.
- **Teste rápido:** sobe o núcleo novo pelo `.venv` da cópia numa porta à parte, com `HOME`, pasta de dados, Brain, pastas de projeto e `.claude.json` temporários e `METIS_TESTE_RAPIDO=1` (sem agendador). Ele não enxerga as rotinas, automações e tarefas de verdade, então nada roda em dobro. Confere o `/health` (com a versão da tag) e o `/sessions` e derruba o núcleo de teste.
- **Estados:** `preparando`, `pronta` e `erro` ("com erro"), em `~/.harness/preparo.json`, com o registro em `~/.harness/preparo/<tag>.log`. Só a pronta é oferecida: o aviso "MÊTIS vX pronta" sai quando ela fica pronta. A com erro avisa no sino, mostra o motivo e o registro em Ajustes → Sobre, e só é tentada de novo pelo **Tentar de novo** ou pelo `metis preparar`.
- **Atualizar sem esperar build:** enquanto a aplicação sozinha (A4) não chega, o **Atualizar** de Ajustes → Sobre e o `metis atualizar` seguem como antes, mas pulam o `npm ci` e o build quando acham a versão preparada e testada no mesmo commit.
- **Comandos e rotas:** `metis preparar [versão] [--ver]`, `POST /sistema/preparar`, `POST /sistema/preparo/avisar`, `preparo` e `preparando` no `GET /sistema/versao` e o evento `preparo`.
- **Testes:** `core/tests/test_v1180_preparar.py` (o `instalar.sh --preparar` com ferramentas de mentira, a trava, o teste rápido com o núcleo de verdade isolado, núcleo quebrado de propósito, build com erro e a versão nova que vira pronta depois de um lançamento sem ninguém mexer).

### Guardião dos terminais (A5)

Tarefa do kanban (3ebdd2a8, alta; A5 da trilha de atualização em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 10.3, item 7): o núcleo era dono dos PTYs, então reiniciá-lo derrubava todos os agentes (o A2 os reabria com `--resume`, perdendo o turno do meio). Tinha de estar pronto antes da F2, quando os dois apps passam a usar os mesmos terminais.

- **Guardião dos terminais** (`core/src/harness_core/guardiao.py`): um processo pequeno, solto do núcleo, que só segura os terminais (abre, guarda o histórico de 2 MB com os modos, repassa entrada e saída, para, continua e encerra). O núcleo o sobe na primeira vez, com o mesmo Python, e fala com ele por `~/.harness/guardiao.sock` (0600, com a chave de `~/.harness/guardiao.chave`). Saída em `~/.harness/guardiao.log`.
- **Protocolo 1**, com versão: quadros com cabeçalho JSON e corpo cru, `ola` fixo para sempre, e daqui para a frente só cresce (a tabela está na docstring do `guardiao.py`).
- **No núcleo** (`guardiao_cliente.py`): o terminal no guardião (`PtyRemota`) tem a mesma interface do de antes e um espelho do histórico, então a janela, o `tail_lines` e a entrega leem daqui. O histórico, os modos e quem assiste passaram para `Historico`, em `pty_session.py`, comum aos dois.
- **Reiniciar com agentes trabalhando:** o núcleo se solta do guardião e o seguinte se religa aos terminais vivos, com o mesmo id, processo, título, estado, conversa e histórico (inclusive o que saiu com o núcleo fora do ar). A janela de hoje já religava sozinha: limpa a tela e recebe o histórico de novo. O `/desligar` que vem logo depois do `/sistema/reabrir/guardar` (o que a janela faz ao reiniciar) mantém os terminais; `/desligar?terminais=manter|fechar` diz explicitamente; desligar de vez (`metis desligar`, Ajustes, trocar de perfil) fecha os terminais e o guardião.
- **Mensagem da barra:** a espera continua no núcleo (CLI pronta, menu fechado). A que espera a vez fica guardada também no guardião, e o núcleo seguinte a entrega, depois de dar uns segundos para a janela religar e contar se há um menu na tela. Quando chega a vez, colagem, espera e Enter vão ao guardião de uma vez, então o Enter sai mesmo que o núcleo reinicie no meio.
- **Hooks e central de MCP dos agentes religados:** o relay lê o endereço e o token do núcleo de agora em `~/.harness/nucleo.env` e, com o núcleo reiniciando, tenta de novo por até 15 s (o `UserPromptSubmit` não espera). Os tokens da central de MCP das sessões religadas continuam valendo.
- **Coluna Auto:** a tarefa cujo terminal seguiu vivo volta a "rodando", e o fim do turno dela move o cartão para Em teste, como antes.
- **Troca do guardião:** a versão é a impressão do código dele. Um núcleo que acha um guardião de outra versão segue com ele enquanto houver terminal vivo e troca quando o último fecha; sem terminais, troca na hora; no próximo login sobe o da versão instalada.
- **Sem guardião** (`HARNESS_GUARDIAO=0`, ou ele não subiu), os terminais abrem no núcleo como antes, e o A2 segue de reserva. Estado em `GET /sistema/guardiao`.
- **Testes:** `core/tests/test_a5_guardiao.py` (reinício com agentes trabalhando e a tela religada, terminal que sai com o núcleo fora, histórico de 3 MB com os modos, mensagem que esperava o menu durante o reinício, Enter que sai com o núcleo parado no meio da entrega, colagem de 350 KB pelo guardião, troca do guardião com e sem terminais, reinício e desligar pelo app inteiro, relay achando o núcleo novo, tarefa da coluna Auto). `test_pty_session` e `test_v180_terminal` seguem como régua.

### Na junção da A3 com a A5 (integração do lote)

- **Teste rápido sem guardião largado:** o núcleo de teste da A3 sobe o guardião dos terminais da pasta temporária dele, numa sessão própria e feito para sobreviver ao núcleo. O `killpg` da A3 não chegava nele, e, para a A5, um SIGTERM é um reinício: cada teste rápido deixava um guardião rodando numa pasta já apagada. Agora o teste rápido desliga o núcleo de teste de vez (`/desligar?terminais=fechar`, que fecha o guardião junto), derruba o guardião que ainda sobrar daquela pasta e registra no log se o guardião do núcleo novo subiu.
- **A cópia do guardião não é apagada:** o `instalar.sh` só poupa a cópia de uma versão se o `pgrep` achar um processo dela. Com o Python do Homebrew, que se reexecuta, o guardião aparecia no `ps` como `…/Python.app/… -m harness_core.guardiao`, sem o caminho da cópia. A cópia de um guardião de versão anterior, ainda com terminais vivos, sairia na instalação seguinte, e ele não abriria mais terminal (o `ptyexec` roda do Python dessa cópia). O guardião passa a levar `--pasta <cópia>/core/src/harness_core` na linha de comando, e a mesma regra do instalador o enxerga.
- **Testes:** `core/tests/test_lote_611bbfa2_juncao.py`.

## v1.17.1 · a instalação não apaga mais a cópia do núcleo em uso

Achado ao instalar a v1.17.0: o `metis atualizar` apagou `~/.harness/versoes/v1.15.0`, que era de onde rodava o núcleo em uso. O núcleo seguiu de pé, com o código na memória, mas o comando `metis` dos terminais ficou apontando para uma pasta que não existia mais até o núcleo reiniciar.

- **Causa:** o `instalar.sh` guarda as duas versões mais novas e qualquer uma cujo núcleo ainda esteja rodando. Para saber se está rodando, usa o `pgrep -f`, e no Mac o `pgrep` deixa de fora os próprios ancestrais. O `metis atualizar` roda num terminal da MÊTIS, filho do núcleo em uso, então a trava nunca o via. O defeito existia desde a v0.9.4 e só apareceu quando havia três cópias com o núcleo na mais velha.
- **Correção:** `pgrep -a -f`, que inclui os ancestrais.
- **Teste:** `test_installer_keeps_the_copy_of_the_core_it_runs_under` em `core/tests/test_v1170_lancar.py` (o instalador roda como filho do "núcleo" de uma cópia velha: ela fica, e a cópia parada sai).

## v1.17.0 · lançar a versão nova sem passos à mão, as conversas de volta depois de reiniciar o núcleo e a prova da MÊTIS em Swift

A 1.17.0 junta tarefas do kanban feitas em paralelo no lote a0138050, cada uma na sua worktree, num lançamento só.

### Lançar a versão nova sem passos à mão (A1)

Tarefa do kanban (c43ec0ce, alta; A1 da trilha de atualização em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 10.3, itens 1 e 2): do lote terminado até a versão nova, tudo era à mão (subir o main, tag, push às vezes bloqueado), e a cópia instalada procurava a versão nova na pasta de onde o instalador rodou, o que quebrou quando uma worktree foi apagada.

- **`metis lancar`** (`core/src/harness_core/lancar.py`), à mão ou sozinho no fim do lote:
  1. acha o repositório principal (`git rev-parse --git-common-dir`), nunca a worktree de onde rodou;
  2. busca o main do GitHub: se ele andou e o daqui está atrás, o daqui anda por fast-forward; se divergiram, para e diz;
  3. propõe a versão pelo SemVer a partir dos commits desde a última tag no main: `feat:` sobe a menor; `fix:`, `perf:`, `refactor:` e `revert:` a correção; `!` depois do tipo ou `BREAKING CHANGE` a maior. Só `docs:`, `test:`, `chore:`, `style:`, `ci:` e `build:` não lançam nada ("nada a lançar"). Se uma tarefa já subiu a versão nos arquivos, vale a maior das duas;
  4. numa worktree temporária no topo do main (a pasta do main não muda no meio): escreve a versão nos 7 arquivos que a guardam (pyproject, uv.lock, package.json, package-lock.json, tauri.conf.json, Cargo.toml, Cargo.lock), a entrada do `CHANGELOG.md` a partir dos commits (só se a versão ainda não tiver uma; a escrita pela tarefa fica), **roda a suíte do núcleo** (main verde) e faz o commit `chore: vX.Y.Z, …`;
  5. leva o main ao commit da versão por fast-forward (na pasta dele, se aberta), cria a tag anotada e faz o push do main e da tag juntos (`--atomic`).
  - Erro antes da tag (main vermelho, divergência, pasta do main com mudança nos mesmos arquivos) deixa o main e as tags como estavam. Um lançamento por vez. Estado em `~/.harness/lancamento.json`, registro de cada um em `~/.harness/lancamento/<versão>.log`.
  - Opções: `--simular` (mostra a versão e a entrada do CHANGELOG, sem mexer em nada), `--versao vX.Y.Z`, `--sem-testes`, `--sem-push`/`--push`, `--publicar` (o push que ficou) e `--ver` (o último lançamento).
- **Push bloqueado:** se o push falha (sem rede, sem permissão, proteção do GitHub) ou fica para o Pedro, a versão fica **pronta**: tag e main no repositório (a MÊTIS instalada já a enxerga) e o sino mostra **Publicar vX** com um botão, que faz só o push. Rodado de dentro de um terminal de agente da MÊTIS, o `metis lancar` não faz o push sozinho: deixa o botão para o Pedro (`--push` força).
- **Fim do lote:** quando o lote leva o main **do repositório da MÊTIS** adiante (`metis lote concluir`), o núcleo lança sozinho, em segundo plano. O aviso do lote passa a dizer "A MÊTIS está lançando a versão nova"; os lotes de outros projetos seguem como antes. O fim do lançamento chega ao sino (publicada, Publicar vX ou o motivo da parada) e, com a janela fechada, vira aviso do Mac; ao abrir, a janela pega o "Publicar vX" que ainda espera.
- **Repositório fixo:** a versão nova é procurada só no repositório principal. O `instalar.sh` resolve o principal mesmo rodando de uma worktree, aponta a origem da cópia instalada para ele e grava o caminho em `~/.harness/repositorio`. Uma cópia antiga cuja origem é uma worktree apagada se acha de novo pelos projetos da MÊTIS (o repositório com o mesmo primeiro commit) e é consertada.
- **Rotas:** `GET /sistema/lancamento`, `POST /sistema/lancar`, `POST /sistema/lancamento/publicar` e `POST /sistema/lancamento/avisar` (o `metis lancar` de um terminal avisa a janela); evento `lancamento`.
- **A instalação e o `metis atualizar` de hoje** seguem iguais; só o repositório de onde vêm passou a ser sempre o principal.
- **Teste que dependia do terminal:** `test_harness_command_works_inside_app_terminals` falhava quando a suíte rodava de dentro de um terminal da MÊTIS (o `metis` de verdade vinha antes no PATH); agora tira do PATH os outros `metis`, e o lançamento roda os testes sem as variáveis da sessão.
- **Testes:** `core/tests/test_v1170_lancar.py` (lançar à mão, de uma worktree, main vermelho, push bloqueado e publicar, versão subida pela tarefa, só docs, GitHub à frente e divergente, um por vez, CLI num terminal de agente, rotas e sino, fim do lote, instalador numa worktree apagada e cópia antiga consertada) e `npm run test:lancamento`.

### As conversas dos agentes voltam depois de reiniciar o núcleo (A2)

Tarefa do kanban (90117716, alta, A2 da trilha de atualização em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 10.3, item 7): reiniciar o núcleo fechava todos os terminais e agentes, porque o núcleo é dono dos PTYs. Paliativo até o guardião dos terminais (A5).

- **Antes de reiniciar**, a janela pede ao núcleo para guardar o que está aberto (`POST /sistema/reabrir/guardar`): cada sessão viva com pasta, conta, agente, etiqueta, modelo, força, modo de permissão, tamanho do terminal e a conversa (o id da statusline do Claude, o rollout do Codex). Vai para `<HARNESS_HOME>/reabrir.json`.
- **Ao subir**, o núcleo novo lê esse arquivo (vale 10 minutos e uma vez só), apaga e reabre tudo antes de aceitar a primeira conexão:
  - Claude e Codex com `--resume` / `codex resume` da mesma conversa (o histórico volta na tela); sem conversa no disco, abrem do zero no mesmo lugar; o Codex reabre sem o aviso de atualização;
  - shells vazios na mesma pasta (agente de CLI "outra" roda a CLI de novo);
  - **com o mesmo id de sessão**, então cada uma volta à mesma aba (mesma ordem) e ao mesmo painel da divisão, que a janela guarda pelo id. Enquanto o núcleo velho fecha as sessões, a janela não tira os painéis da divisão.
- **Turno no meio:** se perde (o processo morreu com o núcleo). A conversa volta parada no que a CLI gravou e nada é reenviado sozinho, para não repetir metade de uma ação (um commit, uma mensagem). O Pedro recebe o aviso "Hermes perdeu o turno do meio" (ou "n agentes perderam…"), com clique na sessão. A sessão traz `reaberta`: `conversa`, `nova`, `shell` ou `interrompida`.
- **O que não volta** (pasta apagada, CLI fora do PATH) vira o aviso "n sessões não voltaram", com o motivo no `nucleo.log`; a conversa continua no Histórico. Conta que sumiu: volta na conta ativa. Sessão que já tinha saído não volta.
- **Núcleo de antes desta versão** (o caso de instalar esta versão e reiniciar o núcleo velho pela faixa): ele não sabe guardar, então a janela leva a lista dele (`GET /sessions`) ao núcleo novo (`POST /sistema/reabrir`), que acha a conversa pela statusline (Claude) ou pela pasta e hora (Codex).
- **Desligar não guarda:** Desligar a MÊTIS e `metis desligar` continuam fechando tudo de vez; na próxima abertura ela começa sem terminais. Trocar de perfil também.
- **Testes:** `core/tests/test_a2_reabrir.py` (3 conversas, uma no meio de um turno, e um shell entre dois núcleos; conversa sem histórico; pasta apagada; arquivo velho ou estragado; lista de núcleo velho). Prova real com o Claude e o Codex de verdade num núcleo à parte: o histórico voltou na tela reaberta.

### A prova da MÊTIS em Swift, com terminal e tela nativos (F0)

Tarefa do kanban (8c3daaa6, F0 do plano em [`docs/MIGRACAO-SWIFT.md`](docs/MIGRACAO-SWIFT.md), seção 6): a migração para Swift e SwiftUI só segue se uma prova curta passar. **A MÊTIS atual não muda:** a prova é outro app, ao lado, ligado ao mesmo núcleo.

- **`mac/`:** pacote SwiftPM puro (sem `.pbxproj`), montado por `mac/scripts/montar.sh` como "MÊTIS nativa" (`dev.pedroaquino.metis.nativo`), que não disputa nada com a `/Applications/MÊTIS.app`. Uma janela com os terminais do núcleo, um terminal **SwiftTerm 1.99.6** ligado ao WebSocket do PTY de cada sessão e a tela Ajustes → Recursos nativa com os tokens do tema. Testes do `MetisNucleo` por `swift test`.
- **Resultado** ([`docs/F0-PROVA-SWIFT.md`](docs/F0-PROVA-SWIFT.md)): os seis critérios da seção 6.1 passaram. Terminal fiel ao xterm.js com os mesmos bytes (Claude Code 71 de 71, Codex 284 de 299 por um só caractere), 8 MB de saída em 0,14 s contra 1,08 s, mudança numa tela em 2 a 3 s de build, tela de Recursos com 57 MB e cerca de 1% de CPU contra cerca de 485 MB e 8% no React. O Pedro aprovou revisar as telas nativas por foto do app e pelo app de desenvolvimento ao lado. **Recomendação: seguir para a F1.**
- **Ferramentas da prova** em `mac/prova/` (comparar o SwiftTerm com o xterm.js corte a corte, medir memória e CPU) e fotos em `docs/f0/`.

### Na junção da A1 com a A2 (integração do lote)

- **Reiniciar no meio de um lançamento:** o lançamento do fim do lote roda numa thread do núcleo (a suíte leva minutos) e a A2 fez do reinício do núcleo uma coisa de rotina. Reiniciar no meio matava o lançamento em silêncio: o estado ficava em "lancando" para sempre e a worktree temporária ficava largada. Agora o núcleo novo, na mesma subida em que reabre as conversas, fecha o que ficou preso (`lancar.recover`): antes da tag vira **erro** com o passo onde parou ("rode `metis lancar` de novo"); com a tag já criada vira **Publicar vX** no sino. Limpa a worktree temporária e avisa pelo Mac. Um `metis lancar` de verdade rodando num terminal de fora (com a trava) não é tocado.
- **Testes:** `core/tests/test_lote_a0138050_juncao.py`.

## v1.16.0 · avisos do Mac claros, com a sessão de origem

Tarefa do kanban (5d92f20c, urgente): os avisos da MÊTIS no Mac saíam sem o ícone dela, com mensagem pouco clara e sem dizer qual sessão avisou. Referência: os avisos do Orca (título com o agente e o que houve, a sessão de origem e a última fala no corpo).

- **O padrão** (`core/src/harness_core/avisos.py`), igual com a janela aberta e fechada:
  - **título:** quem e o que houve, curto para caber no banner: "Hermes terminou", "Hermes precisa de você", "Hermes pede aprovação", "Automação “x” falhou", "Lote de x espera você", "MÊTIS 1.17.0 disponível";
  - **subtítulo:** a sessão de origem, `projeto › worktree` (só o projeto no repositório principal, a pasta fora de um projeto; "Automações", "Kanban › coluna Auto", "Atualização da MÊTIS" nos que não são de sessão);
  - **corpo:** o que dá para saber sem abrir o app: a última fala do agente ao terminar (até 180 caracteres), o que ele pede em português ("Pede permissão para usar Bash. Responda no terminal da sessão." no lugar do "Claude needs your permission to use Bash"; ferramenta de MCP aparece como `tarefa_mover (metis)`), o que a aprovação quer fazer ("… Aprove ou recuse na MÊTIS."), o erro da automação.
- **Um texto só:** o núcleo monta o aviso e manda pronto no evento `session.hook` e no `approval` (chave `aviso`); a janela usa esse na Central de Notificações e o núcleo usa o mesmo com ela fechada. O sino da janela não mudou.
- **Clique:** leva à sessão que avisou (ou diz que ela já fechou), ao cartão da aprovação, a Automações, ao Kanban (lote da coluna Auto, que antes não levava a lugar nenhum) ou a Ajustes → Sobre (versão nova). Os avisos de cada sessão ficam empilhados juntos na Central.
- **Ícone:** o aviso sai pelo app (ícone da MÊTIS) e o Editor de Scripts fica só de reserva. Achado: no Mac do Pedro o `--aviso` do app instalado respondia "sem permissão" (saída 3), então os avisos com a janela fechada saíam pelo Editor de Scripts. Agora:
  - a janela confere a permissão com o macOS a cada aviso enquanto ela não está liberada: ligar a MÊTIS em Ajustes do Sistema → Notificações passa a valer sem reabrir o app;
  - Ajustes → Agentes e avisos ganhou **Abrir Notificações** (direto na MÊTIS, em Ajustes do Sistema) quando o aviso está pendente ou negado, e o estado se atualiza ao voltar para a janela;
  - o `--aviso` diferencia "ainda não liberado" (3) de "desligado" (5), e o núcleo anota no `nucleo.log` e em `GET /avisos/estado` por que o último aviso saiu sem o ícone (Ajustes mostra);
  - a reserva leva a mesma origem (subtítulo do osascript), e a reserva pedida pela janela (`POST /avisos/mac`) leva também o alvo e o grupo.
- **Lote da coluna Auto:** "Lote de x chegou ao main" com "n tarefa(s) integrada(s) no main, sem push. Confira e publique quando quiser.", e o de espera termina com "Clique para ver o lote no Kanban.".
- **Testes:** `core/tests/test_v1160_avisos.py`.

## v1.15.0 · visualizador de artefatos

Tarefa do kanban (019fe171, alta): ver os artefatos que o Claude cria dentro da própria MÊTIS, num visualizador de artefatos, sem o claude.ai, sem o navegador do Mac e sem o navegador embutido. Desenho e regras em [`docs/ARTEFATOS.md`](docs/ARTEFATOS.md).

- **Cópia local:** o núcleo lê as conversas do Claude Code (os transcripts de cada conta) e guarda uma cópia de cada artefato que um agente publica: o HTML do `publish_version`, os arquivos do `publish_files`, as trocas do `edit_version` e o documento do `read_artifact` lido inteiro. Só conta chamada que deu certo. A leitura é incremental, a cada 10 s, e fica em `<HARNESS_HOME>/artefatos/`.
- **Tela Artefatos** na barra lateral: a lista (título, projeto e quando foi publicado, com busca) e, ao lado, o artefato rodando dentro da MÊTIS, com recarregar, copiar o link, abrir ao lado da conversa, abrir no claude.ai e tirar a cópia.
- **Painel ao lado da conversa:** o link de artefato (⌘clique no terminal, cartão da conversa, kanban, Estudo, `metis web <link>`, ⌘K) abre numa aba à direita do painel em foco, com uma barra fina (título, recarregar, abrir no claude.ai, ampliar, fechar) e o artefato embaixo. ⌃] reabre o último.
- **Agente e artefato lado a lado:** o artefato que o agente de um terminal aberto publica abre sozinho na metade ao lado do terminal dele, na worktree dele, sem tirar o foco do terminal. O núcleo guarda de que conversa veio cada cópia.
- **Isolamento:** o artefato roda num iframe com `sandbox` sem `allow-same-origin`, e o núcleo serve os arquivos pela chave do artefato (sem o token) com `Content-Security-Policy: sandbox`. A página fica numa origem opaca: não lê a tela, os cookies nem o núcleo da MÊTIS. Funciona igual no app e na tela aberta no Chrome.
- **Quando não tem:** artefato feito fora disso (no claude.ai ou antes desta versão) mostra "A MÊTIS ainda não tem este artefato", com Abrir no claude.ai e Procurar de novo. Cópia que pode estar atrás do claude.ai (edição que não casou) ou com arquivo que sumiu do disco ganha aviso.
- **Limite:** artefato que usa os recursos do claude.ai (banco, conectores, perguntar ao Claude) abre, mas essas partes só funcionam no claude.ai.
- **Por dentro:** o laço que põe a página nativa sobre a interface saiu do `BrowserView` para `useNativePage`; duas aberturas da mesma aba ao mesmo tempo não dão mais erro (`browser.rs`). O menu de contexto ganhou `openMenuAt`. Trocar só o `#` do endereço não apaga o título da aba.
- **Testes:** `npm run test:artefatos` e `core/tests/test_v1150_artefatos.py`.

## v1.14.0 · o lote concluído sai da coluna Auto

Tarefa do kanban (7bc76047, urgente): o lote terminado continuava na coluna Auto, recolhido, parecendo um lote vazio, e a coluna acumulava lotes que não rodavam mais.

- **Por que ficava:** a coluna mostrava os lotes ativos e mais os dois últimos terminados, recolhidos; recolhido, o lote não mostra as tarefas e parece vazio.
- **O que conta como terminado:** `concluido` (o main andou por fast-forward, ou nenhuma tarefa trouxe mudança) e `encerrado` (pelo Pedro). Lote sem nenhuma tarefa também conta: o núcleo o encerra ao carregar o arquivo, sem mexer no main. Rodando, verificando antes do main e esperando você continuam na coluna, porque ainda falta algo (o orquestrador ou a sua decisão).
- **Na coluna:** só os lotes que ainda não terminaram. O núcleo diz em `ativo`, na vista dos lotes, e a coluna filtra por ele. O lote sai assim que o núcleo publica o fim (`kanban.lotes`), sem recarregar a janela; ao se ligar de novo ao núcleo, a janela busca a fila e os lotes outra vez, para o lote que terminou com ela desligada não ficar parado.
- **As tarefas:** não saem de onde estão (Em teste, Concluída ou Pendente, no lote encerrado antes de rodar) e o cartão continua com a linha do lote.
- **Histórico:** os 10 últimos lotes terminados continuam no `kanban-lotes.json`. `metis lote historico` os lista, do mais recente ao mais antigo, e `metis lote ver <id>` mostra um com as tarefas.
- **Os que já estavam parados:** saem sozinhos com a versão nova, sem passo à mão; o arquivo não muda (o lote sem tarefas vira `encerrado` no próximo salvamento).

## v1.13.0 · efeitos vivos em volta das sprites

Pedido do Pedro depois da 1.12.0: faltava movimento no parado, porque raio em volta do corpo e arma mágica pintados ficavam congelados na Casa.

- **Efeitos vivos:** a tela desenha em volta da sprite pintada quatro efeitos, que se combinam. Eles não gastam desenho do plano e não tremem, porque a sprite continua um quadro só.
  - **Raios:** estalam em arco junto ao corpo, saem do que a pintura tem de aceso (a arma, a magia) e de vez em quando estalam para fora; cada um muda de forma enquanto dura.
  - **Aura:** pulsa em volta do contorno, com fiapos subindo.
  - **Faíscas:** sobem da magia pintada (ou do corpo) e somem.
  - **Brilho:** o que a sprite tem de aceso pulsa e pisca. Sprite clara, com muito aceso, pulsa menos para não desbotar.
- **Como a tela sabe onde desenhar:** lê os pixels da sprite (e de cada pose) uma vez, numa grade de 256: o contorno do personagem, os pés e as partes acesas. Dois canvas, um atrás e um na frente da sprite, ficam dentro do mesmo invólucro que respira e pula, e os efeitos acompanham o corpo.
- **Cor:** automática, da magia pintada quando ela não é dos tons quentes de pele, ouro e bronze (as 9 sprites atuais davam todas 20° a 33° de matiz, isto é, metal, não magia), senão a cor do agente, acesa. Também dá para escolher uma das prontas (azul elétrico, ouro, violeta arcano, fogo, verde, rosa) ou qualquer outra. Força suave, normal ou forte.
- **Pelo estado:** trabalhando estala mais, comemorando solta mais faíscas, com erro e dormindo quase apaga.
- **Onde aparece:** nas sprites grandes (64 px ou mais): a Casa, o Início, o Estudo e o palco do estúdio. Nos ícones das listas, não. Um relógio só, a uns 30 quadros por segundo, anima todas e para a sprite que sai da tela. Com "reduzir movimento" do macOS, fica um quadro parado com a aura e o brilho.
- **No estúdio:** a seção **Efeitos vivos**, entre o palco e as poses, liga os efeitos, a cor e a força. O palco mostra na hora, na sprite atual, num rascunho ou numa pose, e salva sozinho. "Usar esta" num desenho pedido com raio, fogo, aura ou magia liga os efeitos que combinam (raio: Raios e Brilho; fogo: Faíscas e Brilho; aura: Aura e Brilho) e avisa. As sugestões do chat ganharam o tema Magia.
- **Pedido ao GPT:** quando o pedido tem magia, o GPT pinta como um brilho preso à arma ou ao corpo, sem raio, faísca ou fumaça soltos em volta. Esses ficariam parados, e o recorte joga fora o que não encosta na figura. Quem mexe em volta agora é a tela.
- **Núcleo:** `PUT /agents/{id}/effects` (`effects`, `color`, `strength`). O agente ganhou `effects`, `effect_color` e `effect_strength`, que ficam no arquivo como `efeitos`, `efeito_cor` e `efeito_forca`. Salvar o formulário mantém os efeitos.

## v1.12.0 · o estúdio da sprite e as poses dos estados

Dois pedidos do Pedro depois da 1.11.0: a criação da sprite era uma coluna minúscula no canto da tela de Agentes, com um vão em branco no meio, e os agentes precisavam de animação de verdade.

- **Estúdio da sprite:** em Novo agente e Editar, o formulário fica à esquerda com a largura de antes e todo o espaço que sobra vira o estúdio. Ele tem um palco grande com a galeria de rascunhos embaixo e o chat numa coluna em altura cheia ao lado. Com pouco espaço (abaixo de uns 700 px para o estúdio), o chat desce para baixo do palco.
- **Palco:** mostra a sprite atual ou o rascunho escolhido, compara os dois lado a lado e põe o fundo do Templo de Métis, de dia ou de noite (a escolha fica guardada). "Usar esta" e "Ajustar esta" ficam embaixo dele.
- **Galeria:** os rascunhos de cada agente ficam guardados no núcleo e voltam depois de reiniciar. Os de antes desta versão aparecem pelo nome. Clicar põe o rascunho no palco; dois cliques o usam.
- **Chat:**
  - o desenho parte da sprite atual do agente (antes sempre partia do zero, mesmo com sprite), de um rascunho ou do zero;
  - sai em 1, 2 ou 3 versões de uma vez;
  - aceita até 3 imagens de referência (botão, colar ou arrastar), das quais o GPT tira só o que o pedido diz;
  - tem sugestões por tema (cabelo, roupa, armadura, objeto, asas, cores, jeito) e uma caixa de várias linhas (Enter gera, Shift+Enter quebra a linha);
  - mostra quanto tempo o desenho está levando ou se está na fila, com Cancelar (o Codex sai junto);
  - cada resultado tem Usar esta, Ajustar esta e Outra versão.
- **Poses dos estados:** partindo da sprite atual, o GPT pinta numa imagem só uma folha 3 × 2 com o mesmo personagem parado, trabalhando, esperando você, dormindo, comemorando e com erro. Custa 1 desenho por agente.
  - A MÊTIS separa as casas, recorta cada pose e a põe na escala da sprite atual (a pose parada da folha só mede a escala), com o meio dos pés no mesmo lugar: trocar de pose não faz o personagem crescer nem escorregar.
  - No estúdio, você confere cada pose no palco (ou toca os estados em sequência) antes de usar.
  - A Casa, o Início e as listas trocam a pose conforme o estado, e o movimento suave de cada estado continua por cima.
  - Trocar a sprite tira as poses (elas eram da anterior). Reenviar a mesma imagem não tira.
  - `metis sprites poses [ids] [--pedido "..."]` pinta e aplica as poses de vários agentes de uma vez.
  - **Agentes atuais:** os 9 agentes já saíram com poses, pintadas pelo GPT com `metis sprites poses`. O Hermes foi primeiro, para conferir a folha, e depois os outros 8.
- **Núcleo:**
  - `GET /sprites/jobs?agent=` lista a galeria e `DELETE /sprites/jobs/{id}` cancela um desenho;
  - `POST /sprites/jobs` aceita `agent`, `from_agent` e `references`;
  - as poses usam `POST /agents/{id}/poses/jobs`, `GET /sprites/jobs/{id}/pose/{estado}`, `POST`/`DELETE /agents/{id}/poses` e `GET /agents/{id}/pose/{estado}`;
  - o agente ganhou o campo `poses`.
- **Pedido ao GPT:** a sprite agora sabe que vai morar no Templo de Métis (mármore, ouro e bronze), e não mais num escritório.

## v1.11.0 · sprites dos agentes em arte pintada no estilo de League of Legends e o Templo de Métis

A tarefa do kanban (id 92d52ce6) trocou o estilo das sprites dos agentes de pixel art para arte pintada no estilo de League of Legends, pela imagem de referência que o Pedro mandou, mantendo a composição: corpo inteiro, em pé, parado, greco-romano e com o objeto do papel.

- **Modelo novo:** `core/src/harness_core/assets/sprite-modelo.png` é a imagem do Pedro (1024 × 1024). O pedido ao GPT descreve o estilo pintado (pinceladas suaves, luz de recorte, sem grade de pixel nem contorno preto), um personagem só, e o fundo transparente (ou magenta liso, se o gerador não conseguir).
- **Sem pixelização:** a MÊTIS só recorta (`cutout`): usa a transparência do gerador ou tira o fundo liso com borda suave e sem halo, e põe o personagem num quadrado de 640 × 640, centrado e apoiado no chão. A folha 2 × 2 do movimento parado saiu (quadros pintados nunca saem iguais); a respiração agora é da tela, suave, a partir dos pés.
- **Telas:** a sprite pintada reduz suave em todo lugar (sala, Hoje, listas, conversas); o palco da criação e da edição a mostra no espaço todo, respirando; o avatar recortado aproxima mais para pegar cabeça e ombros. A pixel art antiga (até 160 px) e o busto padrão continuam com o pixel marcado.
- **Agentes atuais:** `metis sprites repintar [ids]` repinta cada agente com sprite no estilo novo a partir da sprite antiga (o mesmo personagem) e já aplica; a antiga vai para `~/.harness/agentes/sprites/pixel-art/`.
- **Animação no estilo novo:** os estados (trabalhando, concluiu, erro, dormindo) ganharam movimentos suaves próprios da arte pintada, a partir dos pés e proporcionais ao tamanho; os de antes andavam em degraus de um pixel e davam tranco na figura pintada. Cada agente respira no seu tempo (um atraso fixo tirado do id), para a sala não respirar em coro. Na sala, a sombra é uma mancha suave sob os pés e quem está sob o mouse ganha um brilho claro, no lugar do contorno de pixel.
- **O Templo de Métis** (pedido do Pedro, no lugar do escritório em pixel art): a Casa dos agentes é um cenário novo, pintado pelo GPT no mesmo estilo das sprites, de dia e de noite (`app/src/assets/templo-dia.jpg` e `templo-noite.jpg`, 1536 × 1024), com a estátua de Métis e a coruja no meio. Cada agente tem um posto do papel dele, com um círculo dourado no chão: o tesouro (Agamenon), o relógio de sol (Aurora), a prancheta do arquiteto (Dédalo), o quadro de tábuas (Gerente de Projetos), o posto do mensageiro (Hermes), o cofre (Imu), o oráculo (Paladino), a academia (Platão) e a vigia com o farol (Ronda); o arquivo fica livre para o próximo agente. Todos ficam de pé no posto (sem as pernas atrás da mesa), as chamas tremem e a água da estátua cintila por cima do desenho, e a dica da sala subiu para o céu do templo. Os lugares guardados do escritório não valem no templo (`metis.sala.lugares.templo`).
- **A janela aberta vê a repintura:** o `metis sprites repintar` reenvia cada sprite nova pela rota do núcleo no fim; sem isso, a janela aberta seguia pedindo a tira de quadros apagada e mostrava os agentes em branco (o ⌘R não recarrega a lista de agentes).
- **Erro do Codex legível:** quando o Codex não entrega a imagem, a mensagem mostra a linha `ERROR:` dele (ex.: o limite de uso da conta e a hora em que volta), e não a última linha da saída (que era ruído, como o tempo de um hook). Vale também para as imagens do Estudo.

## v1.10.0 · a aba Projetos, com roadmap e projeto novo, e a sprite inteira na criação de agentes

A 1.10.0 junta duas tarefas do kanban feitas em paralelo pelo lote 17f40f84, cada uma na sua worktree a partir da 1.9.0.

### A aba Projetos

A tarefa do kanban (id 806ad96e) pediu um lugar próprio para o roadmap de cada projeto, ligado ao kanban e ao projeto, de onde sempre parte a criação de um projeto novo e onde os agentes de apoio entram.

- **Aba Projetos** na barra lateral (e no ⌘K, com "Novo projeto"): os projetos do Brain por estágio, com filtro, e o projeto aberto com o objetivo, o estágio, as tarefas do kanban por coluna e os botões para o kanban do projeto (já filtrado nele), a nota no Brain e os terminais na pasta do código.
- **Roadmap** com quatro seções editáveis na própria aba: Anotações, Documentação, Próximos passos e Ideias, em Markdown com `[[links]]`. Mora numa nota própria na pasta do projeto, `01-PROJETOS/<Projeto>/Roadmap de <Projeto>.md` (`tipo: roadmap`), ligada à nota do projeto em Recursos. Gravar troca só a seção editada, então o que for escrito no Obsidian em outra seção (ou numa seção a mais) fica; um `##` dentro do texto vira `###` para não cortar a seção. Projeto que já existe não muda nada até a primeira seção ser escrita (ou o "criar agora").
- **Projeto novo** pela aba: nome, objetivo, estágio e o código (só no Brain, um repositório novo na pasta de projetos da MÊTIS ou uma pasta que já existe). Nasce a pasta no Brain com a nota pelo modelo do vault (`_templates/T-projeto.md`), o roadmap ligado e o kanban (a seção Próximas ações, vazia, sem o `- [ ]` em branco do modelo); com código, o repositório entra nos Projetos da barra e no `diretorio:` da nota. O "Criar um projeto novo" do Adicionar projeto leva para cá; a pasta só com git continua lá, como "Só uma pasta com git".
- **Agentes do projeto:** o gerente de projetos (propõe quais próximos passos e ideias viram tarefa e só lança as que você aprovar) e o arquiteto de sistemas (escreve a Documentação com o desenho do sistema e as decisões em aberto). Cada papel usa um agente da galeria, escolhido no cartão do papel (o padrão é o Gerente de Projetos e o Dédalo, guardado em `projetos_agentes` nos ajustes). O Acionar abre o agente na pasta do código (ou no Brain, sem pasta), com o pedido na barra de entrada para você revisar e mandar.
- **O kanban não mudou:** as tarefas continuam na seção Próximas ações da nota do projeto, e os projetos e kanbans de antes funcionam como antes.

### A sprite inteira na criação de agentes

A tarefa do kanban (id 6ab9abc5) pediu a sprite do agente mais visível na aba de criação de agentes. Ela aparecia a 120 px fixos num quadro de 180 px, com os pixels esticados numa escala quebrada (de 1,3× a 2,2×, um pixel mais largo que o vizinho), pequena demais para ver o personagem.

- **Palco da sprite** (`SpriteStage`, em `AgentSprite.tsx`): mede o espaço e usa a maior escala inteira de pixel que cabe, com a figura inteira, centrada e apoiada no chão. Refaz a conta ao redimensionar a janela ou passar para outra tela. Se a escala inteira deixar a sprite com menos de 75% do espaço (tela 1× ou espaço apertado), ela ocupa o espaço todo, com os pixels marcados a partir de 1,5× e suave abaixo disso.
- **O palco acompanha a janela:** de 200 a 320 px de altura, com o brilho da cor do agente e uma sombra no chão. O busto padrão, de quem ainda não tem sprite, ocupa 60% do palco.
- **A sprite escolhida no chat** para um agente novo já aparece no palco com o movimento parado (a escolha guarda o trabalho inteiro, com os quadros), e as prévias do chat da sprite seguem a mesma regra.

## v1.9.0 · a interface nova, a MÊTIS sem o Orca e o Maestri, e o lote na coluna Auto

A 1.9.0 junta três tarefas do kanban feitas em paralelo, cada uma na sua worktree a partir da 1.8.0, num lançamento só.

### A interface nova

A tarefa do kanban (id c884a2b1) pediu a interface inteira mais rápida e num padrão só, com uma biblioteca de componentes e sem perder nenhuma função. O Pedro aprovou o protótipo em 2026-12-03 e todas as telas foram refeitas nele. Levantamento, comparação, padrão e medição em [`docs/INTERFACE.md`](docs/INTERFACE.md).

- **Base e biblioteca:** continua Tauri + React; os componentes ganharam uma base própria sobre React Aria (só comportamento e acessibilidade, o visual é dos tokens do tema), ícones Phosphor e as fontes Geist, Geist Mono e Bricolage Grotesque, todas dentro do app.
- **Mais rápida para abrir:** as telas carregam sob demanda, com pré-carga depois da primeira. O JS do pacote inicial caiu de 2.115 KB para 1.062 KB e a abertura, de 281 ms para 236 ms na régua com a CPU 4× mais lenta.
- **Barra lateral nova** no lugar da barra de título e da faixa de ícones: as telas com nome, a Equipe com o busto de quem trabalha, os Projetos, o uso do plano, o sino, o Pomodoro, o tema e o perfil. Recolhe com um clique.
- **Início** (era Hoje): a ágora com os agentes em ação e o balão do que cada um faz, a Entrada com tudo o que pede você (aprovações, perguntas, entregas, erros, rotinas, precedentes) e o item aberto ao lado, onde dá para aprovar, ver o fim da conversa e responder. O que o Hoje mostrava continua no Panorama, embaixo.
- **Casa dos agentes** (era Sala): o escritório de ponta a ponta, a fila de todos, a placa com nome e estado, a câmera que aproxima em quem você clica, a ficha flutuante, a vista Lista e dia ou noite à mão. Novo agente e Editar com a sprite e o chat do GPT ao lado.
- **Kanban, cartão da tarefa e ⌘K**, **Brain e Quadros**, **Estudo**, **Automações**, **Conectores**, **Ajustes** e **Terminais** no mesmo padrão, cada um com o que mudou de lugar listado em [`docs/INTERFACE.md`](docs/INTERFACE.md#4-migração-o-que-cada-tela-virou).
- **Quem usava Inter e Fira Code no padrão** passa para Geist e Geist Mono uma vez; as duas antigas continuam em Ajustes → Aparência.

### A MÊTIS sem o Orca e o Maestri

A tarefa do kanban (id 19ce8b79) pediu a MÊTIS independente do Orca e do Maestri: worktrees, projetos e o resto funcionando com os dois fechados e sem citar nenhum deles.

- **Pastas próprias.** Os projetos novos (clonar e criar, no Adicionar projeto) nascem em `~/metis/projetos`, e as worktrees em `~/metis/worktrees/<repo>/<nome>`. Antes as worktrees iam para `~/orca/workspaces` e os projetos novos para onde a maioria já morava (`~/orca/projects`). `HARNESS_PROJECTS_DIR` e `HARNESS_WORKTREES_DIR` mudam o padrão; o Novo workspace mostra a pasta de verdade, em vez do caminho do Orca escrito no texto.
- **`metis projetos migrar`** traz o que ainda mora em `~/orca`: o repositório de cada projeto da MÊTIS vai para `~/metis/projetos/<pasta>` e cada worktree de `~/orca/workspaces` vai para `~/metis/worktrees` (a de dentro do repositório, como `.claude/worktrees`, vai junto com ele; a que mora em outro lugar fica). Depois de mover, o `git worktree repair` refaz os vínculos do git, e os caminhos guardados mudam junto: a lista de projetos, as tarefas da coluna Auto, o `diretorio:` das notas de projeto do Brain (o que liga a tarefa e o contexto do Brain à pasta), a pasta e o texto dos agentes, das automações e das rotinas, o histórico das conversas do Claude (a pasta dele tem o caminho no nome) e a origem das versões instaladas (o `metis atualizar` continua achando o repositório). A janela leva junto as notas de revisão, a divisão da tela de cada worktree, a pasta atual e as recentes, e o uso dos modelos conta para o projeto certo o que foi gravado com o caminho antigo.
- **Sem perda de dados.** Sem `--aplicar`, o comando só mostra o plano. Com ele, nada é apagado nem sobrescrito: destino que já existe deixa o projeto onde está, e se algo falha no meio de um projeto o que já tinha mudado dele volta. Ele não roda com a MÊTIS ligada (os terminais têm as pastas abertas) nem com outro programa usando uma das pastas (lista quem é). No fim, avisa os ambientes Python (`.venv`) que precisam de `uv sync --reinstall`, porque os scripts deles guardam o caminho antigo.
- **Worktree sem o Orca.** A MÊTIS cria, abre e apaga worktree só com o `git`, sem abrir o Orca nem depender dele. O aviso de "Orca fechado" vinha do `scripts/andar.sh` da Plataforma Seller Pro, que cria a worktree pelo `orca worktree create`; na MÊTIS, o caminho é o Novo workspace (ou `metis worktree nova`) com o script de setup do projeto (`scripts/andar.sh preparar`, que não usa o Orca).
- **Referências que saíram:** os textos com o Orca (o tema do terminal, o caminho no Novo workspace e na proposta de automação), o "Migrado do Maestri" no cartão do agente e os comentários de origem. **O que fica, de propósito, como isolamento:** as variáveis `ORCA_*` não passam para os terminais (os ganchos que o Orca deixou no `~/.claude/settings.json` saem na hora sem elas), as skills do Maestri ficam desligadas nas sessões da MÊTIS, o agente importado e não migrado continua fora e a pasta `.maestri` do Brain não entra no índice.
- **O migrar leva junto os lotes.** O lote da coluna Auto (abaixo) guarda no `kanban-lotes.json` o repositório, a worktree dele e a de cada tarefa; o `metis projetos migrar` troca esses caminhos também, para um lote que espera você não apontar para pastas que mudaram de lugar.

### Lote na coluna Auto, com um orquestrador que integra no main

- **Rodar em lote.** O botão de lote no cabeçalho da coluna Auto liga a escolha: cada cartão ganha uma caixa, e você marca de 2 a 8 tarefas abertas de um projeto só (as de outro projeto, as concluídas e as que já estão na fila ficam apagadas, com o motivo). "Rodar em lote…" abre a janela com as escolhidas, na ordem em que você marcou, e o jeito de rodar: a integração, quantas rodam ao mesmo tempo (1 a 4), o orquestrador (Claude Code, Codex ou um agente da MÊTIS) e o modelo dele, e o agente das tarefas, como no Rodar sozinha.
- **Cada tarefa na própria worktree, como hoje.** As do lote entram na fila do Auto marcadas com ele, sempre numa worktree, e rodam ao mesmo tempo até o número escolhido, fora do limite da fila comum (a tarefa única continua no "N por vez" de sempre). O pedido de cada uma diz que ela faz parte de um lote e que o trabalho precisa estar em commit no branch dela para entrar. O cartão anda como sempre: Em andamento ao começar, Em teste quando o agente termina.
- **Um orquestrador no main.** Junto com o lote, a MÊTIS cria a worktree do lote (branch `lote-<id>`, a partir do main da pasta do projeto) e abre nela um agente que acompanha as tarefas (`metis lote ver`). A MÊTIS escreve nele, uma por vez, qual tarefa integrar: o branch, a pasta, quantos commits ela trouxe e se ficou mudança sem commit.
- **Integração coordenada.** O orquestrador faz `git merge --no-ff` do branch da tarefa no branch do lote, resolve os conflitos de texto (versão e CHANGELOG com uma versão só, uma seção por tarefa), lê lado a lado as regras das tarefas do mesmo domínio (estado guardado com chave que a outra tarefa muda, como na 1.8.0), roda os testes e diz o resultado com `metis lote marcar`. A MÊTIS confere no git: só aceita "integrada" com o branch da tarefa dentro do branch do lote e a worktree do lote limpa, sem merge pela metade. Se ele terminar o turno sem dizer, a MÊTIS confere sozinha; se não estiver integrada, cobra uma vez e, na segunda, o lote espera você.
- **Estratégia:** à medida que cada uma termina (padrão: o conflito aparece cedo, na ordem em que terminam) ou só quando todas terminarem (na ordem da escolha).
- **O main só anda no fim, e nunca quebrado.** Com tudo resolvido, o orquestrador traz o main atual para o branch do lote, roda a suíte inteira e o build e chama `metis lote concluir`; a MÊTIS leva o main até o branch do lote por fast-forward. Ela recusa se o main andou desde o começo (o orquestrador traz e roda a suíte de novo) ou se a pasta do main tem mudança sem commit (ela não mexe no que é seu). Nunca há merge direto no main, nem push, nem PR.
- **Falha e conflito.** Tarefa que não abriu ou cujo terminal fechou antes de terminar fica fora ("falhou"); a que terminou sem mudar nada fica como "sem mudança" e não segura o lote. Conflito que o orquestrador não resolve com segurança (decisão de produto, as duas tarefas querem coisas opostas) ele desfaz com `git merge --abort` e marca com o porquê, e o lote segue com as outras. No fim, com alguma fora, o lote não leva nada ao main sozinho: para em "esperando você" e avisa no macOS. Você escolhe: **Retomar** (o conflito volta ao orquestrador, reaberto se tinha fechado), **Levar ao main sem as que ficaram fora** ou **Encerrar** (o main fica como estava; as worktrees e o branch do lote ficam).
- **O andamento à vista.** Na coluna Auto, um painel por lote: o estado (rodando, verificando antes do main, esperando você, no main, encerrado), a barra de progresso, o aviso, cada tarefa com o estado (na fila, rodando, pronta, integrando, integrada, com conflito, falhou, sem mudança) e a nota do orquestrador, e os atalhos para o terminal de cada tarefa e do orquestrador. O cartão da tarefa mostra "lote · integrada" (ou o estado dela).
- **Um lote por projeto de cada vez**, para dois orquestradores não levarem ao mesmo main. Se o núcleo reiniciar no meio, o lote fica em "esperando você" (o orquestrador e as tarefas que rodavam fecharam junto).
- **Comando `metis lote`:** `ver [id]`, `marcar <lote> <tarefa> integrada|conflito --nota "…"` e `concluir <lote>`, usados pelo orquestrador. O orquestrador não hiberna.
- **O que continua igual:** a tarefa única no Auto (arrastar para a coluna ou o ⚡), a criação de cada worktree, o limite "N por vez" da fila comum.
- **No Kanban novo:** o botão de lote fica no cabeçalho da coluna Auto, ao lado do "N por vez"; na escolha, a caixa de marcar aparece antes do ponto do projeto; e o estado da tarefa no lote ("lote · integrada", "com conflito"…) vai na linha de andamento do pé do cartão, que abre o terminal dela; a janela "Rodar em lote" é um diálogo da base nova, como a do "Rodar sozinha".

## v1.8.0 · terminal estável, menu de contexto e planos de estudo com o agente

A 1.8.0 junta quatro tarefas do kanban feitas em paralelo, cada uma na sua worktree, num lançamento só.

### O terminal estável, sem perder o texto enviado

A tarefa do kanban (id 6f1ba88d) pediu um terminal em que todo texto enviado chega inteiro. A reprodução, com o Claude 2.1.334 e o Codex 0.154 reais, mostrou que o xterm.js e o PTY não perdiam nada: 200 KB colados chegaram inteiros, mesmo com a CLI lendo devagar, e textos curtos, de 20 KB e de 100 KB, colados ou mandados com o agente respondendo, chegaram certos nas duas CLIs. O texto se perdia pelo **momento** e pelo **lugar** em que era escrito. Por isso o terminal continua o mesmo, e a entrega da mensagem passou para o núcleo, que vê o terminal.

- **A mensagem enviada com o agente ainda abrindo chega inteira.** Antes de a CLI ligar o modo cru, o macOS ecoava o texto na tela, cortava a linha em 1024 bytes (o resto sumia) e a CLI podia descartar tudo ao trocar de modo; um pouco depois, o Claude ainda não tinha ligado a colagem e a mensagem ficava parada na caixa, sem o Enter. Agora o núcleo espera a CLI estar em modo cru, com a colagem ligada e a tela de abertura parada, e só então cola e dá o Enter.
- **A mensagem não cai mais num menu do agente.** Mandada na hora, ela caía nas telas de abertura: o Enter escolhia a opção marcada ("No, exit" fechava o Claude; "Update now" rodava a atualização do Codex) e as letras viravam teclas do menu. Na revisão de hooks do Codex, o "t" de uma palavra confia em todos os hooks e o espaço liga e desliga cada um. Agora, com um menu na tela (confiar na pasta, atualizar, revisar hooks, permissão, pergunta), a mensagem fica na barra com "vai quando o menu fechar…" e sai sozinha quando ele fecha. Para escolher sem sair da barra, ↑↓ andam no menu e, depois delas, o ⏎ confirma a opção; o ⏎ sem ter mexido não escolhe nada (um ⏎ a mais não fecha o Claude no "No, exit"). A pergunta de confiança do Claude 2.1.334, que não tem número nas opções, passou a contar como menu. Fechado o menu, o núcleo ainda espera a tela do agente parar (o Codex liga os MCPs depois da revisão de hooks, e o Enter que chegava nesse meio sumia, deixando a mensagem parada na caixa). A opção de escrever a resposta de uma pergunta ("Type something") continua recebendo a mensagem.
- **Duas mensagens seguidas não se juntam.** O Enter saía 120 ms depois, num relógio da janela: duas mensagens rápidas (você e uma automação, ou dois Enter) podiam virar colagem, colagem, Enter, Enter. Agora o núcleo manda uma por vez, e o Enter de cada uma só sai depois de a colagem inteira ter chegado ao terminal (com uma pausa um pouco maior para colagem grande).
- **O terminal volta sozinho se a conexão cair.** Antes, se a ligação da janela com o terminal caísse, ele parava de mostrar e de receber até reabrir a janela, e o que você mandava nesse meio-tempo, ou com ela ainda abrindo, sumia sem aviso. Agora ela se refaz sozinha (a tela é redesenhada do histórico) e o que foi mandado espera e sai quando ela volta. Uma mensagem estranha (um emoji partido ao meio) também não derruba mais a conexão.
- **A colagem continua certa numa sessão longa.** O Codex liga a colagem uma vez, ao abrir, e o núcleo guarda só os últimos 2 MB da saída: depois disso, a janela que se ligava (ao reabrir a MÊTIS) não sabia mais que devia colar entre as marcas. Agora o núcleo acompanha os modos do terminal e os repõe na frente do histórico.
- **O pedido mandado ao agente que acabou de abrir** (o commit pelo painel de Mudanças, "Pedir ao agente") espera o terminal dele aparecer, em vez de sumir quando ele ainda não estava montado. O pedido do Concierge para o Hermes aberto vai pela mesma entrega (com as quebras de linha).
- **O que continua igual:** o terminal de agente só para ler com a barra como entrada, ⌥⏎ só cola, ↑↓ e Esc vão para o menu, o shell recebe na hora, as abas, as worktrees, a conversa, a hibernação e o terminal flutuante.

### Menu de contexto no clique com o botão direito

- **O botão direito abre o menu da MÊTIS**, no ponto do clique e no visual dos outros menus dela, com o atalho de cada opção à direita (os remapeados em Ajustes → Atalhos aparecem como estão). O menu do WebKit, que trazia o "Recarregar" e recarregava a janela inteira, não aparece mais; com ⌥ apertado ele volta (para o Inspecionar elemento).
- **Onde abre e o que mostra:**
  - **Campos de texto** (barra da conversa, buscas, formulários, editor de notas): Recortar, Copiar, Colar e Selecionar tudo. Recortar e Copiar ficam apagados sem seleção (e no campo de senha), Colar fica apagado no campo só de leitura.
  - **Texto selecionado** em qualquer outro lugar: Copiar.
  - **Terminal:** Copiar (a palavra sob o clique já vem selecionada, como no Terminal do Mac), Colar, Selecionar tudo, Buscar no terminal, Mostrar a conversa (agentes), Dividir à direita e para baixo, Tirar da divisão (ou Esconder, no flutuante) e Fechar. O cabeçalho do painel abre a parte de divisão e fechar.
  - **Conversa do Claude e do Codex:** Copiar, Copiar a mensagem (a sua ou a do agente), Selecionar tudo, Abrir o link (na MÊTIS ou no navegador do Mac), Copiar o link, Abrir o arquivo citado, Copiar o caminho, Buscar na conversa, Mostrar o terminal e a parte do painel.
  - **Abas:** Mostrar, Dividir (na aba do painel em foco) ou Abrir à direita e embaixo (nas outras, como arrastar a aba para a borda), Tirar da divisão e Fechar.
  - **Cartões do kanban:** Abrir o cartão, Executar agora, Rodar sozinha (Auto)…, Ver o terminal, Mover para as outras colunas, Abrir a nota do projeto e Excluir… (com a confirmação de sempre; apagado com a tarefa rodando).
  - **Barra lateral:** no terminal, Mostrar, Renomear…, Copiar a pasta e Fechar; na worktree, Abrir, Fixar no topo, Dar um apelido…, Copiar o caminho, Novo workspace e Apagar a worktree… (com a confirmação de sempre); no projeto, Abrir ou Recolher, Novo workspace, Scripts, Cor, Copiar o caminho e Tirar da lista.
- **Colar pelo menu é o mesmo que ⌘V:** o app manda ao WebKit o mesmo comando do menu Editar (`app_edit` no Tauri), então um print colado vira anexo, o terminal do agente manda o texto para a barra e o shell cola no modo de colagem do programa. Recortar e Copiar dos campos vão pelo mesmo caminho.
- **Fecha** no clique fora, no Esc, ao rolar fora dele, ao trocar de janela e depois de escolher; pelo teclado, ↑↓ andam pulando as apagadas, Início e Fim, ⏎ ou espaço escolhem, uma letra pula para a opção que começa com ela. Perto das bordas o menu vira para dentro e nunca fica cortado.
- **O menu não tira o foco** do campo onde se clicou: a seleção continua, e o campo que salva ao perder o foco (o apelido da worktree) não fecha antes de colar.
- **O clique direito não mexe mais no que já existia:** no terminal do agente e na conversa ele não joga mais o foco para a barra (só o clique comum faz isso), e o arrasto de abas e cartões continua só no botão esquerdo.
- **Fora do menu:** o editor de código (Monaco) continua com o menu dele, e o navegador embutido com o do site.

### Reiniciar um plano de estudos do zero

- **Reiniciar plano** na aba Planos do Estudo: cada cartão ganhou o **reiniciar**, ao lado do excluir, para estudar o plano de novo do zero sem excluir e criar outra vez. Vale para plano em andamento, parado, desativado ou que ainda não começou.
- **Pede confirmação** dizendo o que some e o que fica; Cancelar (ou Esc) não muda nada.
- **Some do plano:** o progresso de cada conceito (domínio, respostas registradas, confiança, calibração e revisões marcadas), as perguntas do agente nas notas dos conceitos, os minutos do Pomodoro contados no plano (o dia, a sequência e a nota do dia continuam com eles) e as conversas de estudo abertas do plano, que são encerradas.
- **Fica:** o nome, o tema, o objetivo, o foco e a entrega de cada semana, o estado, o foco e as notas dos conceitos, com o resumo e os relacionados (o título é o identificador no Brain: arquivar os conceitos faria cada um nascer duplicado quando você estudar de novo).
- **Nada é apagado:** antes de zerar, o que havia vai para a nota `historico/<Plano> reiniciado em AAAA-MM-DD.md` na pasta do plano (a tabela de cada conceito, as respostas, as perguntas, os minutos e o cronograma de antes), e a nota do plano inteira vai para `~/.harness/estudo/versoes/`. O aviso depois do reinício abre o histórico.
- **O cronograma recomeça nesta semana** (opção marcada na confirmação, quando o plano já passou da semana 1): as semanas andam semanas inteiras até a semana 1 ser a de hoje, com o mesmo foco, a mesma entrega e o mesmo dia da semana; só a célula das datas muda, e o início e o fim do plano andam junto. Desmarcada, as datas ficam.
- **O agente de estudo começa do início:** a nota do plano ganha `reiniciado:` e a linha no Log, e toda sessão nova do plano leva no papel de sistema que ele foi reiniciado e que o que o agente lembrar de antes não vale. O `estudo_plano` também avisa.
- **O cartão mostra o progresso:** quantos conceitos já foram estudados ("nenhum estudado" depois do reinício) e a marca "reiniciado" com o dia. Só a janela reinicia: um terminal (o `metis` ou um agente) recebe 403, como no excluir.

### O agente de estudo propõe o plano, e você revisa cada semana

- **Gerar com o Platão.** No cronograma de um plano, "Gerar com <agente>" (ou "Reorganizar", quando o cronograma já tem foco) pede ao agente de estudo conectado uma proposta de cronograma. Uma caixa deixa dizer o que ele deve levar em conta ("foco em entrevista", "testes antes da API"). Ele monta sozinho, sem abrir conversa, em meio minuto a alguns minutos, e a proposta aparece na tela: as etapas e o porquê da ordem, e uma linha por semana com foco e entrega. Dá para pedir também no formulário do Novo plano, logo depois de criar.
- **O plano nunca muda sem você.** A proposta fica guardada na MÊTIS até você revisar: cada semana vem ao lado do que o plano tem hoje nas mesmas datas, com caixa para marcar e com início, fim, foco e entrega editáveis. "Aplicar ao plano" grava só as marcadas, com as suas edições; as desmarcadas deixam o plano como está. As semanas do plano que a proposta não cobre ficam, a não ser que você marque para tirar. "Descartar proposta" apaga a proposta sem tocar no plano. Depois de aplicar, tudo continua editável como antes.
- **O que você escreveu à mão é preservado.** A MÊTIS sabe quais semanas vieram do agente e foram aplicadas sem mudança; as outras, com foco ou entrega escritos (inclusive as dos planos de antes), contam como suas. Ao reorganizar, o agente recebe essas semanas marcadas para preservar. Na revisão, a semana proposta que troca uma semana sua, ou uma que você mudou depois de a proposta chegar, vem desmarcada e com aviso, e o texto de hoje aparece ao lado. Nada seu some sem você marcar.
- **Nível atual e horas por semana.** O formulário do plano ganhou os dois campos, que vão para o frontmatter da nota (`nivel`, `horas_semana`) e para o agente. Os planos de antes, sem eles, abrem e funcionam igual.
- **A conversa de planejar termina na mesma revisão.** "Conversar com <agente>" continua abrindo a conversa para montar o plano junto, mas no fim o agente manda a proposta pela ferramenta nova `estudo_proposta` (no lugar da `estudo_cronograma`, que gravava direto), e ela aparece para revisar. O `estudo_plano` marca com ✍ as semanas escritas por você.
- **Cada aplicação fica registrada:** a nota de antes vai para `~/.harness/estudo/versoes/<plano>/`, e o 📝 Log do plano diz que o cronograma veio da proposta do agente, revisada por você, e quantas semanas você editou. Só a janela aplica (um terminal recebe 403). Criar, editar, desativar e excluir sem o agente funcionam como antes.
- **A proposta acompanha o reinício do plano.** Reiniciar com o cronograma recomeçando nesta semana anda junto as semanas que vieram do agente (continuam contando como dele, e as suas como suas) e a proposta que esperava a sua revisão, ou que o agente ainda estava montando, para as datas novas. Antes de juntar as duas tarefas, ela viria toda desmarcada como "mudou depois" e as semanas do agente passariam a contar como suas.

## v1.7.0 · a barra da conversa com modelo, força e a prévia dos anexos

- **Modelo e força na barra.** A barra do Claude e do Codex ganhou, no jeito do campo do Codex, dois botões na linha de baixo: o modelo (Padrão da CLI, Fable, Opus, Sonnet e Haiku no Claude; no Codex, os modelos que o próprio Codex lista para a sua conta) e a força do raciocínio (de Baixa a Máxima; no Codex, só as que o modelo escolhido aceita, Ultra inclusive). Os botões mostram o que vale agora: a escolha da conversa, ou o que a CLI informa (o Claude manda o modelo e a força na statusline), ou o padrão do config do Codex.
- **A troca vale só para a conversa e a partir da próxima resposta.** A MÊTIS reabre a mesma conversa, no mesmo painel e em poucos segundos, com as flags oficiais da CLI (`claude --resume <id> --model --effort`, `codex resume <id> -m -c model_reasoning_effort=`), que valem só para a sessão. Nada é gravado como padrão: o `/model` do Claude interativo grava o modelo nas settings dele (a barra antiga fazia isso sem avisar) e o do Codex é um menu. O rascunho e os anexos da barra vão junto para a conversa reaberta, e a escolha continua valendo se a conversa for reiniciada ou continuada. Com o agente trabalhando, esperando uma resposta sua ou ainda sem conversa, a troca espera ou reabre do zero, sem perder nada.
- **Cada anexo aparece como prévia, no lugar do caminho.** Imagem em miniatura; vídeo com um quadro dele e o ▶; PDF e documentos com a primeira página; o resto com o ícone do tipo, o nome e o tamanho. O × tira o anexo antes de enviar, e o clique abre a prévia grande: a imagem inteira, o player do vídeo e do áudio, ou a miniatura com o Mostrar no Finder. Vale para o botão +, o print colado com ⌘V e o arquivo arrastado do Finder (que vai pelo caminho original).
- **Sem prévia possível:** formato que o QuickLook do Mac não desenha (ou que demora mais de 8 s) fica com ícone, nome e tamanho, e vai do mesmo jeito. Acima de 50 MB pelo + ou pelo ⌘V, o anexo fica com aviso e não sobe; arrastado do Finder, vai pelo caminho, sem limite.
- **Na conversa, a sua mensagem mostra os anexos** (a imagem em miniatura, como antes; vídeo, PDF e arquivos em cartão) e o caminho deles sai do balão. A mensagem longa colada pela barra, que o Claude 2.1 grava embrulhada, voltou a aparecer na conversa (sumia).
- **O agente recebe como antes:** o texto e os caminhos numa colagem só, com o Enter. A mensagem enviada enquanto o anexo sobe ou o agente reabre vai sozinha quando dá, mas não vai para um menu do agente (o Enter escolheria a opção marcada): o aviso de atualização e a revisão de hooks do Codex passam a contar como menu, e ↑↓ e Esc vão para o menu mesmo com texto na barra.
- **Atalhos da barra** no botão ?, e o modo de aprovação continua onde estava (⇧⇥ na barra vazia troca o do Claude; os padrões ficam em Ajustes). O modo pedido na abertura (o "auto" da coluna Auto) agora acompanha a sessão quando ela reinicia ou reabre, e a força escolhida no Rodar sozinha do kanban passa a valer também para o Claude.

## v1.6.0 · só os agentes da MÊTIS, sem os do Maestri

- **A MÊTIS trabalha só com os agentes dela:** os criados nela e os que vieram do Maestri e foram migrados de propósito. A Sala dos agentes, a coluna Auto e o Rodar sozinha do kanban, o Estudo, o Novo workspace, o ⌘K, os Quadros, o catálogo das automações e o `metis agente` mostram e abrem só esses.
- **O agente importado do Maestri e não migrado fica de fora.** Ele não aparece em nenhuma lista e nada o abre: nem terminal, nem rotina, nem automação, nem a coluna Auto, nem o Estudo, nem pelo id. Quem ainda apontar para ele recebe "agente não encontrado (veio do Maestri e não foi migrado para a MÊTIS)". O arquivo dele não é apagado nem mexido.
- **Saiu o "Importar do Maestri"** da Sala dos agentes (e a rota do núcleo). A MÊTIS não lê mais os papéis nem os terminais do Maestri. Os arquivos do Maestri continuam onde estão.
- **A Aurora foi migrada** e funciona como antes, com a rotina do check-in. O papel dela não manda mais rodar `maestri list` nem encaminhar ao "Tutor" do Maestri: pedido técnico vai para o agente de estudo conectado na aba Estudo. No editor, o agente migrado mostra "Migrado do Maestri".
- **As skills do Maestri ficam desligadas nas sessões da MÊTIS.** `maestri`, `maestri-chat`, `maestri-manager` e as outras falam com os agentes do canvas do Maestri, que não existem aqui. No Claude elas não rodam (a sessão recusa), no Codex elas nem aparecem, e a barra do "/" não as sugere mais. As skills continuam instaladas para quem usar o Maestri fora da MÊTIS.

## v1.5.0 · agente de estudo ou de trabalho, e o de estudo abre no Estudo

- **Cada agente é de estudo ou de trabalho.** Na aba Agentes, o cartão do agente (à direita da sala) ganhou a propriedade **tipo**, com Trabalho e Estudo, e o formulário de editar ganhou o campo Tipo ao lado da CLI. A escolha fica no arquivo do agente (`tipo:` em `~/.harness/agentes/<agente>.md`) e continua depois de fechar e abrir a MÊTIS. Na lista de arquivos da sala, o agente de estudo leva a marca "estudo"; no cenário, ele continua na mesa dele com os demais.
- **O agente de estudo abre no Estudo.** Pela tela de Agentes (Abrir no Estudo no cartão, dois cliques no cenário ou Abrir no Estudo no editor), o agente de estudo abre uma conversa de estudo com ele, a mesma do "Conversar com" do Estudo (modo visual, o caderno do NotebookLM e o plano em foco), e a MÊTIS vai para a aba Estudo com essa conversa no painel da direita. O agente de trabalho continua abrindo em Terminais.
- **Os agentes de antes são de trabalho**, e o agente novo também nasce de trabalho: nada muda até você marcar algum como de estudo. Estudo vale para o Claude e o Codex; a Outra CLI fica de trabalho.
- **Trocar o tipo não move o terminal aberto.** A conversa que já está aberta fica onde nasceu até você fechar (a de estudo no Estudo, a outra em Terminais), e o botão do cartão diz para onde vai ("Ir para o Estudo" ou "Ir para o terminal"). O próximo terminal já abre pelo tipo novo.
- **No Estudo, o agente aparece com nome e sprite.** O topo do painel mostra a sprite e o nome do agente da conversa em vista, e, com mais de uma conversa aberta, cada aba leva a sprite e o nome do agente dela. O + abre outra conversa com o agente de estudo em vista. Se nenhum agente estiver conectado ao Estudo, uma barra em cima da conversa deixa conectar um. O agente conectado continua sendo escolha sua no Estudo: ser de estudo não conecta o agente sozinho.
- **O terminal de um agente de estudo ganha as ferramentas de estudo** (NotebookLM e imagens), de onde quer que tenha sido aberto. O ⌘K e o lançador da tela Terminais continuam abrindo em Terminais.

## v1.4.0 · planos de estudo: criar, editar, desativar e excluir, com mais de um ativo

- **A aba Plano virou Planos.** Cada plano aparece num cartão com o nome, o tema, o período, a semana de hoje, os conceitos, o que vence para revisar e os minutos da semana. Dali dá para **pôr em foco**, **editar** (tema, período e objetivo), **desativar** ou **ativar** e **excluir**. Clicar no cartão mostra o cronograma do plano embaixo.
- **Novo plano.** Você dá o nome, o tema, o início, o fim e o objetivo, e a MÊTIS cria a nota do plano no Brain, em `01-PROJETOS/<plano>/<plano>.md` (um projeto como os outros, com `plano_estudo: ativo`, o objetivo no topo e o cronograma já com as semanas do período, sem foco). Os conceitos do plano ficam na pasta dele, como já era.
- **O agente de estudo monta o cronograma com você.** "Montar com <agente>" (ou "Ajustar", quando o cronograma já tem foco) abre uma conversa no painel do agente: ele lê o plano, faz até quatro perguntas (o que você já sabe, horas por semana, a entrega final e o que não pode faltar), propõe a tabela semana a semana e só grava na nota quando você aprovar, pela ferramenta nova `estudo_cronograma`. Dá para marcar no formulário do novo plano para essa conversa abrir logo depois de criar.
- **Editar o cronograma à mão.** "Editar cronograma" vira a tabela num formulário: datas, foco e entrega de cada semana, tirar e acrescentar semanas. Ao salvar, as semanas ficam em ordem de data e a tabela da nota é trocada no lugar: as colunas que a MÊTIS não conhece (a "Origem" do AI Engineer 2027), o negrito e os [[links]] das células que não mudaram continuam como estavam.
- **Mais de um plano ativo, com um em foco.** O seletor "plano" na barra do Estudo escolhe o plano em foco: o Pomodoro registra nele (a linha do dia no Brain ganha o `[[plano]]`), O que eu sei mostra os conceitos dele e as sessões com o agente valem para ele. O agente sabe de qual plano é a sessão e quais são os outros ativos, e as ferramentas `estudo_*` aceitam `plano`.
- **Desativar só pausa:** o plano sai do foco e das sessões, a nota fica onde está e volta com Ativar. **Excluir arquiva:** a pasta inteira do plano (nota e conceitos) vai para `04-ARQUIVO/` com um aviso no topo da nota, porque o vault não apaga nota; o plano sai do Estudo e do kanban de projetos. Excluir é só pela janela, com confirmação. Se o plano em foco sai, o foco passa para outro ativo.
- **Cada mudança fica na nota do plano:** o frontmatter, a tabela e uma linha no 📝 Log do dia. Antes de trocar um cronograma, a nota de antes fica guardada em `~/.harness/estudo/versoes/<plano>/` (as 20 últimas), para desfazer se precisar.
- **O plano de antes continua igual.** O AI Engineer 2027 é adotado como plano ativo e em foco (ganha `plano_estudo: ativo`) e passa a ter as mesmas opções dos novos.

## v1.3.3 · a MÊTIS não fecha mais sozinha e os projetos não somem

- **Os projetos, a conversa e o resto da janela não somem mais depois de umas horas.** A cada 3 minutos a MÊTIS pergunta ao Codex quanto da cota já foi usado, e cada pergunta deixava um `codex app-server` esquecido, preso ao núcleo. Em umas 5 horas o núcleo chegava ao limite de 256 arquivos abertos que o macOS dá a um app aberto pelo Finder, e daí em diante não conseguia ler mais nada: a lista de projetos aparecia vazia ("Adicione um repositório git"), a conversa dizia que o transcript não existia mais e o resto da tela falhava junto. Agora cada pergunta fecha o Codex inteiro, e o núcleo começa com folga de 8192 arquivos. Os dados nunca se perderam: o `projects.json` continuou no disco.
- **Adicionar ou remover projeto com o núcleo nesse estado não apaga mais a lista.** Antes, a lista que falhou na leitura contava como vazia, e o projeto novo era gravado por cima dos outros. Agora a MÊTIS avisa que não conseguiu ler e não grava nada.
- **A janela não fecha mais sozinha.** Quando a tela recarregava no meio da carga de um arquivo dela, o WebKit cancelava essa carga, e a MÊTIS, compilada para abortar em vez de tratar o erro, fechava na hora. Agora o erro é tratado e a janela segue aberta.

## v1.3.2 · o site do NotebookLM aparece na aba do Estudo

- **A aba NotebookLM mostra o site.** Desde a 1.3.0 a página ficava em branco e a janela avisava "aba de navegador inválida": a aba do Estudo tinha um nome que o navegador embutido da MÊTIS recusava. Agora o NotebookLM abre ali, no caderno escolhido, como em qualquer aba do navegador.

## v1.3.1 · o login do NotebookLM fica aberto até você entrar

- **Entrar e ligar ao chat voltou a funcionar.** A janela do Chrome abria, piscava e fechava sozinha, e a aba continuava dizendo que o login tinha vencido. O perfil próprio do `notebooklm-py` guardava o cookie de uma sessão do Google que já tinha caído; o CLI tomava esse cookie por login feito, salvava uma sessão que não vale e fechava a janela antes de você conseguir entrar. Agora o Entrar sempre começa num perfil limpo (`--fresh`): a janela abre na tela de login do Google e espera até você terminar, inclusive a verificação em duas etapas (até 14 minutos, eram 5).
- **Quando o login não vale, a aba diz por quê.** Se a janela fechar e o Google não tiver dado uma sessão válida, a aba avisa e pede para entrar de novo, em vez de voltar calada para "o login venceu". Tempo esgotado e janela fechada no meio também aparecem em português.

## v1.3.0 · o NotebookLM dentro do Estudo e o chat explicando com diagramas e imagens

- **NotebookLM na aba de Estudo.** Uma aba nova, NotebookLM, ao lado de Foco, O que eu sei e Plano, abre o site de verdade (notebook.google.com) no navegador da MÊTIS: cadernos, fontes, chat, resumos em áudio e vídeo, tudo sem sair da MÊTIS. O login do Google dessa página fica no perfil do navegador escolhido (dá para importar os cookies do Chrome, como em qualquer aba).
- **O caderno do estudo.** A barra da aba lista os seus cadernos (pelo `notebooklm-py`, o mesmo CLI da skill do NotebookLM) e escolhe um: o site vai para ele e o agente de estudo passa a explicar com base nas fontes dele, citando de onde veio cada ponto. Ao lado, o resumo que o NotebookLM faz do caderno, as perguntas que ele sugere (um clique manda para o chat) e as fontes. **Entrar e ligar ao chat** abre o login do Google do `notebooklm-py` (no Chrome do Mac, num perfil próprio) e a MÊTIS confere sozinha quando termina.
- **O agente de estudo é seu e se conecta.** A aba de Estudo começa sem agente (nada de Sócrates fixo nem do check-in da Aurora, que vinham da época do Maestri). Crie o seu agente de estudos na aba Agentes e conecte no painel da direita do Estudo; o × do cabeçalho desconecta (as conversas abertas continuam em Terminais). Entram na lista os agentes do Claude ou do Codex criados na MÊTIS; os herdados do Maestri ficam de fora.
- **O chat do Estudo é a conversa rica.** O painel do agente trocou a espiada em texto puro pela conversa da 1.2.0: fluxogramas, mapas mentais e outros diagramas Mermaid desenhados, tabelas, imagens e código com cor, com "Ampliar". O botão de alargar divide a tela com o centro, para diagrama e imagem ficarem grandes; o + abre outra conversa.
- **Modo de estudo.** Toda sessão do agente de estudo explica em passos curtos, com exemplo concreto em cada passo, fecha com uma pergunta de fixação (e a sua confiança de 1 a 5, registrada no mapa) e usa recurso visual sempre que a explicação pede: Mermaid para fluxo, sequência, mapa mental, linha do tempo e estrutura; tabela para comparar; imagem quando a forma importa. Essas regras vão junto com o papel do agente que você conectar.
- **Imagens desenhadas pelo GPT.** A ferramenta `estudo_imagem` da central pede a ilustração ao gerador de imagens do GPT pelo Codex (o mesmo caminho das sprites, pelo seu plano), com rótulos em português; a imagem fica em `~/.harness/estudo/imagens` e aparece na conversa. Leva cerca de 1 minuto: o agente escreve a explicação enquanto isso e mostra a imagem quando fica pronta.
- **Conversar com o agente** abre uma conversa de estudo livre (com o panorama do caderno e três perguntas, se houver um escolhido).
- **Central:** `cadernos`, `caderno_fontes`, `caderno_perguntar` (a resposta do NotebookLM com as citações) e `caderno_fonte` (o texto da fonte, em pedaços) e `estudo_imagem`, só nas sessões de estudo, sem pedir aprovação.
- **Precisa do `notebooklm-py` 0.8 ou mais novo:** o NotebookLM mudou para notebook.google.com e as versões anteriores davam o login como vencido. A aba avisa com o comando para atualizar.

## v1.2.0 · o Claude e o Codex abrem numa conversa com imagens, fluxogramas e código desenhados

- **O painel do agente agora é uma conversa,** no jeito do app do Codex: o que você mandou em balões à direita, a resposta do agente em texto corrido, e as ferramentas (comandos, leituras, edições, buscas, MCP, subagentes) em linhas compactas que abrem com o resultado. Três ou mais ferramentas seguidas viram um resumo ("7 ações · 2 comandos · 2 edições…") que abre num clique; com o agente trabalhando, as últimas ficam à mostra.
- **Imagens na conversa.** O print que você cola ou anexa aparece no seu balão. A imagem que uma ferramenta devolve (o print do navegador, uma imagem lida) aparece na linha dela, mesmo com o grupo fechado. A imagem que o agente gera em arquivo aparece assim que fica pronta: o `.png` ou `.svg` que ele escreveu e o caminho de imagem que ele cita na resposta. No Codex, a imagem vista (`view_image`) e a gerada também. Clicar amplia dentro do painel, com "Abrir numa aba" e "Mostrar no Finder". Se o macOS entregar o anexo em JPEG XL (`.jxl`) ou AVIF disfarçado de `.png`, a MÊTIS o transforma em PNG antes de passá-lo ao agente.
- **Fluxogramas e diagramas desenhados.** Bloco ` ```mermaid ` (fluxograma, sequência, estados, Gantt, mapa mental…) vira o desenho, nas cores do tema, com "Ampliar" e "Código". Diagrama com erro de sintaxe mostra o código e o motivo.
- **O resto do conteúdo rico:** tabelas com cabeçalho e rolagem de lado, código com a cor do editor (o mesmo Monaco) e botão de copiar, diff da edição em verde e vermelho com a contagem +N −N, links que abrem no navegador da MÊTIS (com ⇧, no do Mac), caminhos de arquivo que abrem numa aba, o plano do agente como checklist, o pensamento recolhido e marcos do turno ("Trabalhou por 2m 11s", conversa compactada, `/model sonnet`, interrompido).
- **Ao vivo:** a conversa é conferida a cada 0,9 s com o agente trabalhando (2,5 s parado) e só o que mudou vem do núcleo. Embaixo, "Trabalhando" com o tempo; quando o agente espera uma resposta sua, um aviso com "Ver o terminal". A tela fica no fim enquanto você está no fim; rolando para cima, ela para e aparece o botão de descer. Conversa longa carrega as mensagens antigas ao chegar no topo.
- **O terminal continua lá, no mesmo painel.** O Claude e o Codex seguem rodando interativos no terminal, pelo plano, como sempre: a conversa é desenhada a partir do registro que a própria CLI grava. A alternância no cabeçalho (ou ⌘⇧T) mostra o terminal, e ele aparece sozinho quando o agente abre um menu (permissão, pergunta, plano, `/model`): ↑↓ e ⏎ na barra vazia escolhem, e ao sair do menu a conversa volta. "Voltar à conversa" dispensa o menu da vez.
- **Tudo o que o terminal fazia continua:** a barra de baixo (escrever, ditar, anexar, colar print, `@nota`, `/comando`, modelo), ⌘F (agora busca na conversa, ou no terminal quando ele está na frente), reiniciar e continuar, passar para o outro agente, o ⋯ com o ID e o transcript, o mini-mapa do Brain, a hibernação e o terminal flutuante. O terminal comum (shell) não muda.
- **Sessões já abertas** ganham a conversa ao atualizar: ela é lida do registro, com o histórico inteiro, sem reiniciar o agente.
- **Ajustes → Agentes → "O Claude e o Codex abrem em":** Conversa (padrão) ou Terminal. A troca feita no cabeçalho vale para aquele painel.
- **Conversas do Codex 0.154 voltam a ser achadas.** Nessa versão a primeira mensagem vem depois de uns 90 KB de instruções (lista de skills, AGENTS.md), e o núcleo só olhava os primeiros 64 KB: a conversa ficava vazia com o Codex trabalhando, e a conversa também sumia do histórico, do "continuar" e do "passar para o Claude". Agora o começo é lido linha a linha até a primeira mensagem.
- **O comando do Codex aparece rodando desde o começo.** O Codex só grava o comando no registro quando ele termina, e um teste de 4 minutos deixava a conversa parada em "Trabalhando". Agora a linha do comando entra assim que o Codex o chama, girando, e fecha com o resultado no fim, inclusive quando ele roda vários comandos de uma vez.
- **Codex retomado pelo histórico** já abre com a conversa antiga, sem esperar o primeiro turno novo.

## v1.1.4 · dá para excluir tarefa do kanban

- **Excluir uma tarefa.** Antes, uma tarefa só saía do kanban apagando a linha à mão na nota do Brain. Agora há a lixeira no rodapé de cada cartão e no alto do cartão aberto, e ⌫ (ou Delete) com o cartão em foco faz o mesmo. Antes de excluir, uma confirmação mostra a tarefa e diz o que vai junto; Enter confirma, Esc desiste (com o cartão aberto, o Esc fecha só a confirmação).
- **O que sai junto:** a linha some das Próximas ações da nota do projeto, com a descrição e o checklist, sem deixar linha vazia sobrando. A atividade, os comentários e os anexos da tarefa saem do núcleo, e o arquivo do anexo também, quando foi a MÊTIS que guardou (o que está em `~/.harness/anexos`). Não dá para desfazer.
- **Fila do Auto:** a tarefa que estava na fila sai dela. A que está rodando não pode ser excluída: feche o terminal dela antes (a lixeira fica apagada, com o aviso).
- **Só você exclui.** As tarefas são suas (decisão de 2026-11-10): não há ferramenta de excluir para os agentes, e o núcleo recusa o pedido que vem de um terminal.
- **Tarefas repetidas:** com duas tarefas de mesmo título, excluir a de cima passa o id dela para a de baixo, e a atividade e a fila do Auto da de baixo vão junto.

## v1.1.3 · o calendário das datas fecha ao clicar fora, a prioridade troca e o agente cria a tarefa inteira

- **O calendário do cartão não fechava quando você clicava fora,** nem depois de escolher a data. Era o calendário nativo do WebKit, aberto por um campo escondido que nunca recebia o foco; tudo indica que esse calendário só fecha quando o campo perde o foco, e sem foco não havia o que perder. Agora o calendário é do próprio cartão: fecha ao escolher o dia, ao clicar fora ou no Esc (o Esc fecha só o calendário, o cartão fica aberto), e abrir o do Início fecha o da Entrega.
- **De quebra, sai em português e nas cores do tema** ("novembro de 2026", D S T Q Q S S), com hoje destacado, a data escolhida marcada, setas para trocar o mês e o botão Hoje.
- **A prioridade não trocava, e ficava em Normal.** Na pílula "⚑ Normal ↓", só a palavra era o seletor; a bandeira, a seta e a borda eram a moldura dele, e no WebKit da janela clicar na moldura não abre o menu. Agora a pílula inteira abre o menu. A pílula do Status tinha o mesmo defeito e saiu junto.
- **O agente cria a tarefa já inteira no kanban.** A ferramenta `tarefa_nova` da central (e o `metis tarefa nova`) só levava título, rótulos e subtarefas; a descrição, a prioridade e o prazo ficavam de fora. Agora ela aceita também `descricao` (Markdown, o corpo do cartão), `prioridade` (urgente, alta, media, normal, baixa ou minima), `inicio` e `entrega` (AAAA-MM-DD), e a tarefa nasce como o cartão aberto a deixaria. Campo errado é recusado antes de gravar, sem deixar meia tarefa na nota. No `metis tarefa nova`: `--descricao`, `--prioridade`, `--inicio`, `--entrega`, `--rotulo` e `--subtarefa`.

## v1.1.2 · o editor de código abre com tema personalizado

- **O editor de código ficava em "carregando o editor…" e nunca abria** quando o tema da MÊTIS era um tema criado por prompt ou importado (como o Noite em Atenas). O Monaco só aceita letras, números e hífen no nome do tema, e o nome levava o `tema:` do id. Agora o nome vai limpo e o editor abre na hora, com as cores do tema.
- **Trocar para um tema personalizado com um arquivo aberto** não derruba mais a tela (dava o mesmo erro).
- **Se o editor não abrir por outro motivo, o motivo aparece no lugar do "carregando",** e o próximo arquivo tenta carregar o editor de novo (antes, uma falha ficava guardada até reabrir a MÊTIS).

## v1.1.1 · a janela não trava mais com um agente encerrado em foco

- **A janela abria vazia e parada** (sem projetos, sem terminais, sem uso, só "núcleo conectado") quando a aba em foco era um agente que já tinha terminado. O terminal de agente manda o foco para a barra de baixo, e o agente encerrado não tem barra: a barra devolvia o foco ao terminal, que mandava de volta, sem fim. No WebKit da janela isso não estourava a pilha, girava para sempre e a tela congelava antes de mostrar os dados. Agora, sem barra, o foco vai direto ao terminal. O defeito vinha da 0.9.9 e só aparecia nesse caso.

## v1.1.0 · o cartão do kanban abre inteiro, no jeito do ClickUp

- **Clicar num cartão de tarefa abre o cartão inteiro,** no desenho do ClickUp: título, status (com o botão de passar para a próxima coluna e o de concluir), prioridade, datas de início e de entrega, projeto, etiquetas, descrição, checklist e anexos à esquerda; a atividade e os comentários à direita. O duplo clique que abria as subtarefas no próprio cartão saiu.
- **O agente e o modelo ficam no cartão,** com o mesmo painel do raio: Claude Code, Codex ou um agente seu, modelo, raciocínio, permissão e worktree ou pasta do projeto. Dali dá para **Executar agora** (que agora respeita o agente e o modelo escolhidos) ou **Rodar sozinha** (a coluna Auto). O pedido leva a descrição, o checklist, as datas e os caminhos dos anexos, então o agente vê o print que você anexou.
- **Tudo o que é da tarefa continua na nota do Brain.** Prioridade e datas são os campos do plugin Tasks no fim da linha (🔺 ⏫ 🔼 🔽, 🛫 início, 📅 entrega), a descrição são as linhas recuadas logo abaixo, antes das subtarefas. O Obsidian mostra igual, e os agentes leem tudo pela nota e pela ferramenta `tarefas`.
- **Atividade, comentários e anexos** ficam no núcleo (`~/.harness/tarefas.db`, que entra no backup; os arquivos em `~/.harness/anexos`). A atividade diz quem mexeu: você, o Auto ou o agente do terminal que rodou `metis tarefa` ou a central de MCP. Trocar o título pelo app leva o histórico e a fila do Auto junto para o id novo.
- **Anexar:** botão Anexar arquivo, arrastar do Finder para o cartão ou colar um print com ⌘V. Imagem aparece em miniatura; clicar abre no app padrão do Mac.
- **Checklist editável:** clicar no texto de um item edita, o × tira o item.
- **O cartão no quadro** mostra a prioridade, a data de entrega (em vermelho quando passou), e se tem descrição, anexos e comentários.

## v1.0.2 · print colado com ⌘V vira anexo

- **Colar um print na barra de mensagem agora funciona.** Antes, ⌘V com uma imagem na área de transferência não fazia nada: a barra só aceitava texto, e o jeito era o botão de anexar ou arrastar o arquivo. Agora o print copiado (⌘⌃⇧4) ou uma imagem copiada do navegador vira anexo na hora, como no botão de anexar: o arquivo vai para `~/.harness/anexos`, com nome `print-<data>-<hora>.png`, e o caminho entra na mensagem para o agente abrir.
- **Vale também com o foco no terminal.** No terminal de um agente, o print vai para a barra do próprio painel. No terminal comum, o caminho é colado direto, como no arrastar.
- Quando a colagem traz texto, o texto continua valendo. Um trecho copiado de planilha ou do Word leva junto uma imagem dele, e não vira anexo.

## v1.0.1 · o aviso de núcleo antigo some ao reiniciar

- **O aviso "o núcleo em execução é a v0.9.9" não sumia na 1.0.0,** nem depois de reiniciar o núcleo. O núcleo já era o da 1.0.0, mas continuava dizendo que era o 0.9.9, porque o número dele estava escrito num segundo lugar que ficou para trás no lançamento. Agora o núcleo lê a própria versão do mesmo lugar que o lançamento atualiza, e um teste falha se o núcleo e o app ficarem com números diferentes.

## v1.0.0 · a MÊTIS no lugar do Orca e do Maestri

A primeira versão estável. Antes dela, tudo o que entrou da v0.9.6 à v0.9.8 (git e GitHub, editores, agentes e terminal, navegador, conectores e kanban, automações, perfis, backup, Skills e estudo) passou por uma revisão de código, PR por PR, e o que ela achou foi corrigido. Ficaram 72 testes novos, 463 no total.

- **Janela com os botões do macOS:** vermelho, amarelo e verde de verdade, com tela cheia pelo botão verde, por ⌃⌘F e pelo menu Visualizar. Em tela cheia a barra começa na borda.
- **Escritório final da Sala dos agentes**, de dia e de noite, com a pixel art nítida.
- **Rotinas voltaram a ser só abrir o agente:** a rotina abre o terminal com o pedido e já conta como rodou. Antes ela esperava o agente "devolver a saída" por 2 horas e virava erro (foi o que aconteceu com o check-in da Aurora), além de segurar a vaga das automações. O pedido vai exatamente como foi escrito, e uma automação comum com "Rotina" no nome não vai mais parar na tela Rotinas.
- **Seus dados mais protegidos:**
  - Importar um backup não apaga mais as contas dos conectores nem as variáveis de ambiente e os segredos que já estão no Mac.
  - O backup não troca mais por `<SEGREDO REMOVIDO>` palavras como "task-…" ou "risk-…".
  - Uma Skill com nome `..` não consegue mais mandar o `~/.claude` para a Lixeira.
- **Git sem perder trabalho:**
  - No conflito do Sincronizar, "nosso" volta a ser a mudança deste branch (estava invertido durante o rebase).
  - Resolver bloco a bloco não reescreve mais o arquivo inteiro, nem o fim das linhas nem os acentos.
  - O push forçado não apaga mais o commit de um colega que chegou só pela busca automática do painel.
- **Editores sem perder texto:**
  - O que você digitou é gravado ao sair da nota.
  - Uma gravação que falha não fica tentando sem parar.
  - A sua gravação não passa por cima do que o agente acabou de salvar.
  - Arquivos fora do UTF-8 abrem só para leitura, em vez de serem corrompidos.
  - ⌘⇧K volta a apagar a linha dentro do editor.
- **Aprovação mais segura:**
  - Ferramenta de MCP externo sem a marca de "só leitura" volta a pedir aprovação (antes passava pelo nome, como `query`).
  - No navegador, rodar JavaScript na página ou digitar e enviar um formulário pede aprovação.
  - No teste de uma automação, um passo Código marcado como "escreve" não roda de verdade.
- **Terminal:**
  - Um texto no terminal não consegue mais ler a sua área de transferência.
  - Acordar um agente hibernado não faz ele dormir de novo 30 s depois, e agente com servidor de dev aberto não hiberna.
  - "Copiar o ID da conversa" funciona, e com dois Codex na mesma pasta cada um acha a sua conversa.
  - O `/` da barra prefere o comando que você digitou inteiro.
- **Navegador:** `navegador_js` funciona em sites que bloqueavam o código, como o GitHub e o Google, e uma aba aberta logo ao iniciar usa o perfil certo.
- **Conectores e kanban:**
  - Conectar o GitHub pelo login do `gh` volta a funcionar.
  - Mudar os rótulos de uma tarefa não muda mais o número dela nem marca como feita uma tarefa cancelada.
  - A agenda de um dia mostra os eventos daquele dia.
  - O MCP que demora a iniciar não fica preso pela metade.
- **Mais leve:** o fim de turno dos agentes não trava mais o núcleo enquanto lê a conversa, o painel de agentes só relê o que mudou, e o painel de git roda metade dos processos.

## v0.9.9 · as telas dos mockups e o kanban do jeito certo

- **Agentes:** abre na **Sala dos agentes**, agora a casa de trabalho dos agentes: o escritório animado (de dia das 6h às 18h, de noite no resto) cobrindo a sala inteira, com cada agente de corpo inteiro na sua mesa (as 9 mesas, a mesa redonda e o mosaico); cada agente fica na sua mesa, com as pernas atrás do móvel, e com o movimento parado da própria sprite (respira e pisca), o nome embaixo, o balão quando trabalha ou espera você e a sprite no estado (trabalhando, esperando você, dormindo, concluiu, erro). Agente novo aparece na primeira mesa livre; arrastar leva o agente para qualquer lugar da sala, e soltar perto de uma mesa faz ele sentar nela (com a mesa ocupada, os dois trocam); dois cliques abrem o terminal. As sprites ficaram bem maiores e as mesinhas saíram. Lembra o último agente aberto (não volta mais sempre para o primeiro). À direita, as propriedades, a missão, a última mensagem, Abrir terminal e Editar. Apagar um agente direto da sala: a lixeira ao passar o mouse na lista ou o botão ao lado de Editar, com confirmação; o arquivo e a sprite vão para a lixeira dos agentes.
- **Conectores:** cartões das contas e abas Conectados, Catálogo, Permissões por agente e Atividade. No painel do conector, cada ferramenta com o seu modo: **livre, pede aprovação ou desligada** (a desligada some dos agentes). A tabela de permissões libera ou tira uma conta de um agente com um clique.
- **Kanban novo**, no jeito do CodeAgentSwarm: Pendente, **Auto**, Em andamento, Em teste e Concluído (recolhido), com as tarefas de todos os projetos, busca e filtro de projeto. Arraste uma tarefa para **Auto** (ou use o ⚡): escolha Claude, Codex ou um agente, o modelo, o raciocínio, a permissão e se roda numa worktree nova ou na pasta do projeto. Ela começa sozinha (até 1 a 4 por vez), vai para Em andamento e, quando o agente termina, para Em teste, esperando a sua revisão.
- **Arrastar cartão** reescrito para a janela do app (WebKit), no kanban e no Hoje.
- **Hoje:** resumo do dia, caixa do Hermes, mini-kanban dos projetos (arraste para mudar o estágio), grafo por projeto, precedente sugerido e os cartões Agentes, Rotinas, Uso dos planos e Conectores.
- **Brain:** árvore do vault e busca à esquerda, abas com o grafo de sempre (zoom, arrasto, filtros, áreas e forças; a busca acende as notas achadas) e as notas, a nota à direita com propriedades, backlinks e onde mais ela serve, e a gaveta de conversas com os agentes embaixo, que fica do tamanho da caixa de pergunta quando não há conversa aberta.
- **Estudo:** a nota da aula no centro e o Sócrates ao lado. As perguntas que o Sócrates escreve na nota viram formulário (alternativas, confiança e o seu raciocínio); responder manda para ele e marca a alternativa na nota. Foco (Pomodoro), O que eu sei e Plano viraram abas; o placar fica à esquerda.
- **Terminais:** cada terminal de agente tem a própria barra de entrada (anexar, trocar o modelo, ditar, enviar); a barra lateral ganhou Tarefas e Rotinas no topo e sessões numa linha só; o painel da direita tem abas de ícone e a aba do Brain com precedentes, aprovação e grafo local.
- **Editor de código** abre na hora: o Monaco carrega em segundo plano depois que a MÊTIS abre.
- **Avisos do macOS com o ícone da MÊTIS**, como os do Orca: saem pela Central de Notificações em nome do app (não mais pelo Editor de Scripts), e clicar no aviso abre a sessão, a aprovação ou a automação. Com a janela fechada, o núcleo avisa pelo próprio app. Na primeira vez, o macOS pergunta se a MÊTIS pode mandar avisos; Ajustes → Agentes e avisos mostra o estado e tem "Testar aviso". O app passa a sair assinado (assinatura local, sem conta da Apple), porque o macOS não deixa app sem assinatura mandar aviso.
- **Uso dos modelos** (Ajustes → Contas e uso, ou clicando no uso na barra de baixo): quanto cada modelo gastou hoje, em 7 ou em 30 dias, em tokens (entrada, saída, cache gravado e lido) e em custo equivalente em API, com o gráfico por dia, a tabela por modelo e o gasto por projeto. Conta também as sessões abertas fora da MÊTIS: lê os registros que o Claude Code e o Codex gravam no Mac, sem rede e sem credencial. A barra de baixo mostra o gasto de hoje, e clicar nela abre uma janela suspensa com as barras de uso do plano de cada conta (5 horas e semana, quanto falta para zerar), o gasto de hoje por modelo e o atalho para o painel completo; o limite do Claude (5h e 7d) agora sobrevive a reiniciar o núcleo e mostra quando foi visto.
- **Sprites no modelo da MÊTIS, com movimento parado:** o GPT desenha uma folha com 4 quadros do mesmo personagem (normal, respirando, normal, piscando) e a MÊTIS reduz os quatro com a mesma grade, as mesmas cores e o mesmo chão, e anima em loop na sala, no painel e no chat da sprite. O pedido já diz que o personagem fica na mesa do escritório (luz, ângulo, pés no chão). Toda sprite nova sai no mesmo modelo, a referência que você escolheu (corpo inteiro, chibi greco-romano, pixel art com contorno preto e fundo transparente), com as características que você pedir (cabelo, roupa, cores, o que segura). Quem desenha é sempre o GPT, pela ferramenta de imagem do Codex com o seu plano; imagem feita de outro jeito é recusada. A MÊTIS acha a grade de pixels do desenho e deixa em pixel art de verdade nela (uns 40 × 80 pixels), em vez de espremer em 48 × 48. O modelo aparece no chat da sprite.
- **Projetos e workspaces no jeito do Orca:** o cabeçalho de Projetos tem filtro, Adicionar projeto e Novo workspace juntos à direita, com ícones maiores (e a fileira "novo em" sem as caixinhas). **Adicionar projeto** abre um diálogo com "Abrir pasta" (o seletor de pasta do macOS), os repositórios que já estão no seu Mac com um clique (os mais mexidos primeiro), clonar de uma URL, criar um projeto novo (pasta com git, README e o primeiro commit) e digitar o caminho. **Novo workspace** (⌘N, ou o + de cada projeto) abre um diálogo com o projeto, de onde sai (branch novo, branch existente ou commit), o nome, o que abre nele (Claude Code, Codex, um agente seu, um terminal ou nada), o pedido inicial para o agente, o avançado (copiar o .env) e "Criar mais". Saíram a caixinha de caminho e o formulário apertado dentro da árvore.
- **Ícones oficiais do Claude e do Codex** no lugar de ✻ e ◇: na barra de baixo, na janela do uso, no painel de uso, nas contas, na barra lateral (criar terminal e sessões), nas abas, no histórico, no kanban, nos quadros, nas automações e nos diálogos. O terminal comum segue como `>_`.
- **Logos nos Conectores:** cada ferramenta aparece com o logo dela (Slack, ClickUp, Notion, GitHub, Google, n8n e dezenas de outras, reconhecidas pelo nome ou pelo endereço do MCP), nos cartões, no catálogo, no painel, nas permissões, na atividade, nos MCPs do Claude e do Codex e no cartão do Hoje.

## v0.9.8 · o que o MAPA prometeu (em cinco partes)

### Parte 5 · código e estudo

- **Checks falhos ao agente:** no cartão do PR, o botão leva ao agente da worktree os checks que falharam (do PR, ou do último commit sem PR) com o fim do log de cada um, para consertar.
- **Revisão de PR por IA, só leitura:** "Revisar com IA" abre um Claude (em modo plano) ou um Codex (sandbox só leitura) que lê o diff e o repositório e lista os problemas por gravidade, com arquivo e linha. Não edita, não faz commit e não comenta no GitHub: a revisão fica no terminal.
- **Grafo do código pelo MCP:** numa worktree com o grafo do graphify, os agentes ganham na central as ferramentas de consultar o grafo (buscar, caminho entre dois pontos, explicar um nó). Na aba Arquivos, o tamanho e a idade do grafo, "atualizar" (reextrai o código mudado, sem IA) e "gerar com o agente" (o `/graphify` pelo seu plano).
- **Estudo completo,** em três abas. **Foco:** a semana do cronograma, com revisar os conceitos vencidos, medir o que você sabe e praticar, cada um abrindo uma sessão com o Sócrates. **O que eu sei:** cada conceito é uma nota em `01-PROJETOS/<projeto>/conceitos`, com domínio (de "não vi" a "consigo ensinar"), acertos e erros, próxima revisão (revisão espaçada) e se a sua confiança bate com o acerto; abrir a nota, aprender um conceito ou criar outro. **Plano:** a tabela do cronograma da nota do projeto, com a semana de agora em destaque. O Sócrates registra cada resposta pela central; nota permanente continua só com a sua destilação.
- **Perfis** (Ajustes → Perfis e backup): cada perfil é uma MÊTIS separada (ex.: Pessoal e Seller Pro), com pasta, núcleo, senhas no Keychain e, se quiser, Brain próprios. Trocar fecha os terminais do perfil atual e reabre a MÊTIS no outro; o perfil em uso aparece na barra de título.
- **Backup:** exportar a configuração (ajustes, atalhos, comandos, projetos, agentes com as sprites, automações, rotinas, temas e o registro do estudo) num .zip em Downloads, sem senha nem token; conferir o que um backup traz antes de importar, e importar guardando antes um backup automático de agora.
- **Skills:** instalar de um repositório git, de uma pasta ou de um .zip no Claude, no Codex ou no projeto; atualizar pela origem, exportar em .zip para compartilhar, copiar para a outra CLI, mostrar no Finder e mandar para a Lixeira.

### Parte 4 · automações

- **Passo Código:** Python ou JavaScript rodando no Mac, sem gastar cota; o Claude escreve a partir da descrição.
- **Gatilhos novos:** evento da MÊTIS (nota nova no Brain, tarefa mudou de coluna, agente terminou ou errou, worktree criada, captura rápida) e novidade num conector (sondagem de uma ferramenta de tempos em tempos).
- **Troca por cota:** o passo de agente roda no outro provedor quando a janela de 5 h passa de 80%, e a troca aparece na execução. Nos terminais, a mesma conta acima de 80% sugere passar o trabalho para a outra CLI.
- **Criar e ajustar por frase:** o Claude monta (ou muda) a automação; a proposta aparece tracejada no canvas e só vai para o rascunho quando você aplica.
- **Importar do n8n:** um workflow colado (ou lido de um n8n ligado em Conectores) vira automação, com o que não tem igual marcado para revisar.
- **Estratégias de agentes:** explorar e construir, planejar e executar, melhor de N e portão de revisão, prontas para preencher.
- **Rotinas viraram automações** de um gatilho e um agente, com a recuperação e o aviso no Slack de antes; a tela Hoje continua igual.

### Parte 3 · conectores e kanban

- **Conectores novos:** Notion (MCP oficial, login no navegador), GitHub (MCP oficial, com o login do `gh` ou um token), Google (Gmail, Agenda e Drive pelas APIs do Google, com o cliente OAuth do Pedro) e **MCP próprio**: qualquer servidor por endereço (com login, token ou nada) ou por comando, ou um achado no **catálogo oficial de MCP**. Os logins se renovam sozinhos.
- **Testar conexão** de cada conta: responde ou não, quantas ferramentas e em quanto tempo.
- **MCPs do Claude e do Codex** lado a lado, com **copiar de um para o outro** pela própria CLI.
- **Kanban:** **rótulos** (`#etiqueta`) com filtro, **subtarefas** marcadas e criadas no cartão, a **lista do ClickUp** do projeto numa coluna (mudar o status muda no ClickUp, trazer para as Próximas ações, executar com agente) e o **painel de agentes** (precisa de você, trabalhando, feito, parado).
- **Atividade dos agentes:** quem está aberto, há quanto tempo e quanto custou, e a linha do tempo do que cada um fez (terminou, perguntou, saiu), com a prévia.
- **Cota dos planos no Hoje**, por conta do Claude e do Codex.

### Parte 2 · navegador e tela

- **O agente usa o navegador da MÊTIS** pela central de MCP: abrir, ler a página (com refs para clicar), clicar, digitar, teclas, listas, rolar, esperar, foto da tela, console, rede e JavaScript. Cada ação mostra o cursor "agente" andando até o alvo, e a aba ganha o chip "agente". A aba que o agente abre entra na lista sem tirar você do que está vendo.
- **Perfis do navegador** (Ajustes → Navegador): cada um com os próprios cookies e logins; o perfil das abas novas e o de cada aba (na barra de endereço). **Importar cookies do Chrome** (e do Brave, Edge e Arc) para um perfil, com o macOS pedindo licença para ler a chave.
- **Emulação de aparelho** na barra da aba: iPhone, Android, iPad ou notebook, com o tamanho da tela e o user agent; encolhe com zoom quando não cabe no painel.
- **⌘K com endereços e histórico:** digitar um endereço oferece abrir; as páginas visitadas aparecem ao digitar. Os links do terminal (⌘ + clique) abrem na MÊTIS ou no navegador do Mac, como preferir.
- **Barra lateral:** filtro por nome e por estado (esperando você, trabalhando, com mudanças), worktrees fixadas no topo, apelido para a worktree e nome novo para o terminal (duplo clique), cor por projeto.
- **Worktree a partir de um branch que já existe** (local ou do remoto) **ou de um commit**, no formulário e no `metis worktree nova --branch/--commit`.
- **Temas por prompt e importados do VS Code e do Obsidian** (Ajustes → Aparência), com o contraste conferido e corrigido. **Fontes** da interface e do terminal, **tamanho da letra** do terminal, **densidade** e **zoom da janela** (⌘+, ⌘-, ⌘0).

### Parte 1 · agentes e terminal

- **Agente com argumentos e variáveis próprios** (tela de Agentes): argumentos extras no fim da linha de comando e variáveis de ambiente só daquele agente, no Claude e no Codex.
- **Outra CLI:** um agente pode ser qualquer programa de terminal (opencode, aider, um script), com o comando, os argumentos e as variáveis dele. Roda num terminal comum, sem a central de MCP.
- **Hibernar agente parado** (Ajustes → Agentes e avisos: nunca, 15, 30 ou 60 min): o Claude ou o Codex que espera você há esse tempo fica pausado e para de gastar memória e CPU; acorda quando você foca o terminal ou escreve para ele. Automações e rotinas não hibernam.
- **Menu ⋯ do terminal:** copiar o ID da conversa, o caminho do transcript, as últimas mensagens ou a pasta.
- **Programas no terminal copiam para o Mac** (OSC 52: o `y` do vim e do tmux por SSH vão para a área de transferência).
- **Temas do terminal do Kitty e do Warp**, além dos do Ghostty; "Colar um tema" descobre o formato sozinho.
- **Barra de baixo:** `@` sugere notas do Brain e insere o título e o caminho; `/` num Claude ou num Codex lista os comandos do projeto, os seus, as skills e os da CLI, com a descrição.
- **`metis worktree nova <projeto> <nome>`** e **`metis agente <claude|codex|agente> [pedido]`**: um agente abre outra worktree ou outro agente pelo terminal.
- **Skill da MÊTIS** (Ajustes → Skills): ensina o Claude e o Codex a usar o comando `metis` e a central de MCP; "Instalar no Claude e no Codex" grava nas pastas de cada conta.

## v0.9.7 · editores dentro da MÊTIS (paridade com o Orca, bloco D)

- **Editor de código (Monaco, o do VS Code)** nos arquivos da worktree: abrir um arquivo (⌘P, Arquivos, "Abrir arquivo") já é editar. ⌘S salva, ou "Salvar sozinho". Só grava se o arquivo não mudou no disco desde que abriu: sem edição pendente, a aba recarrega sozinha quando o agente mexe no arquivo; com edição pendente, aparece o aviso com as duas versões lado a lado (ficar com a do disco ou gravar a sua por cima). Markdown, CSV e HTML mantêm a prévia em "Visualizar".
- **Editor de notas do Brain (CodeMirror, o motor do Obsidian)**: "Editar" no leitor de notas, ou "Abrir ao lado" numa aba junto dos terminais. Visualização ao vivo (a marcação some fora da linha do cursor), `[[links]]` clicáveis (os de nota que não existe ficam tracejados), callouts coloridos, frontmatter como caixa de propriedades, tarefas com caixinha clicável, `[[` sugere títulos do vault e `/` insere blocos. Salva sozinho e nunca grava por cima do que o Obsidian salvou depois.
- Com o foco num editor, ⌘D, ⌘F, ⌘L e ⌘⌥ e as setas são do editor. Fechar uma aba com mudança não salva avisa antes.

## v0.9.6 · Git e GitHub (paridade com o Orca, bloco C)

- **Marcar por trecho e por linha.** No diff, em "Não marcado": marcar ou descartar um trecho, ou escolher linhas (clique no número; ⇧ + clique escolhe um intervalo). Em "Marcado": desmarcar trecho ou linhas. Descartar pede confirmação.
- **Comparar com qualquer ref:** no diff (modo Comparar) e no painel ("Comparar com outro branch"), o que mudou desde que o branch saiu de um branch, tag ou commit, contando o que não foi commitado. Imagem mostra antes e agora lado a lado.
- **Botão de subir que muda com o estado:** publicar branch, subir, puxar ou sincronizar (pull com rebase e push); buscar o remoto; forçar com `--force-with-lease` quando a subida é recusada.
- **Commit:** corrigir o último commit (amend, com aviso se já subiu); a saída do pre-commit fica à vista, com "Consertar com o agente".
- **Merge, rebase, cherry-pick e revert em andamento:** faixa com continuar, abortar e "Resolver com o agente"; conflito bloco a bloco (o nosso, o deles, os dois ou a base), ou o arquivo inteiro de um lado.
- **GitHub pelo `gh`:** cartão do PR do branch (checks, revisão, conflito), abrir PR por formulário ou pelo agente, sair do rascunho e juntar (rebase, squash ou merge); issues e PRs abertos na coluna GitHub das tarefas do kanban, com "Executar com agente" numa worktree nova.
- **Ajustes → Git:** receitas do commit e do PR, qual agente abre, assinar os commits e o editor externo ("Abrir no editor" no painel).
- Descartar arquivo não rastreado manda para a Lixeira.

## v0.9.5 · correção

- **A MÊTIS instalada abre pelo Finder, pelo Launchpad e pelo Dock.** Aberto fora de um terminal, o app recebia só o PATH mínimo do macOS (`/usr/bin:/bin:/usr/sbin:/sbin`) e não achava o `uv` para subir o núcleo, nem o núcleo achava o `claude` e o `codex`. Agora o app pergunta o PATH ao shell de login ao abrir sem terminal (até 5 s; se não responder, segue com o que veio).

## v0.9.4 · uso diário

- **MÊTIS de uso instalada.** `scripts/instalar.sh [versão]` monta uma cópia da versão marcada em `~/.harness/versoes/<versão>`, com o núcleo dela, e põe o `MÊTIS.app` em `/Applications`. Os dados seguem em `~/.harness`.
- **Atualizar.** A MÊTIS instalada procura versão nova no repositório a cada 6 horas e avisa no sino. Ajustes → Sobre mostra a versão e atualiza num terminal à vista; `metis versao` e `metis atualizar` fazem o mesmo pelo terminal. O núcleo em uso só passa para a versão nova quando é reiniciado.
- **MÊTIS de desenvolvimento separada.** `scripts/dev.sh` usa `~/.harness-dev` e a porta 47840, com outro identificador: não divide o núcleo, os terminais nem as rotinas com a de uso, e deixa o ⌥Espaço para ela.
- **Kanban:** arrastar cartão funciona na janela do app (arrasto com o ponteiro).
- **Codex avisa** quando termina o turno, pelo `notify` dele, sem desligar o `notify` que já estava no `config.toml`. Enter num Codex parado marca "trabalhando". O passo de agente das Automações no Codex também é cobrado quando termina sem devolver a saída.
- **Agente que saiu** mostra o código de saída na faixa de reiniciar.
- Este `CHANGELOG.md`.

## v0.9.3 · terminal e navegação (paridade com o Orca, bloco B)

- Divisão da tela em árvore, salva por worktree: dividir à direita (⌘D) e para baixo (⌘⇧D), arrastar a aba para a borda de um painel, divisórias arrastáveis, ⌘⇧W tira o painel, ⌘⌥ e as setas andam entre painéis.
- Busca no terminal (⌘F), com maiúsculas, regex e contagem.
- Comandos salvos (⌘⇧K), globais ou de um projeto.
- ⌘J: abas pelas mais recentes, worktrees e telas.
- Atalhos remapeáveis (Ajustes → Atalhos e `~/.harness/atalhos.json`).
- Busca nos Ajustes, também em inglês e espanhol.
- Tema do terminal importado do Ghostty, com o Ghostty Default Style Dark embutido.

## v0.9.2 · sessões, agentes e avisos (paridade com o Orca, blocos A e E)

- O núcleo roda por conta própria: fechar, recarregar ou recompilar a janela não fecha os terminais.
- Histórico das conversas do Claude e do Codex com retomar; reiniciar e continuar o agente que saiu; passar o trabalho entre Claude e Codex.
- Modo de permissão por CLI, pastas dos projetos como confiáveis, Mac acordado.
- Avisos do macOS e sino com não lidos; Recursos; Skills; scripts de setup e arquivamento por projeto; `metis sessoes`, `metis sessao` e `--json`.
- Correção: Reiniciar o núcleo não deixa mais a MÊTIS sem núcleo (porta em TIME_WAIT).

## v0.9.1 · Quadros

- Quadro livre por projeto, um `.canvas` do Obsidian na pasta do projeto no Brain, com notas, sessões vivas, tarefas, links, notas suas, grupos e ligações. Nota solta numa sessão vira contexto.

## v0.9.0 · Automações

- O "n8n da MÊTIS": canvas de passos (Ferramenta, Agente, Condição, Aprovação, Brain, Esperar), YAML com rascunho e publicada num git local, testar em ensaio, execuções, Pedir conserto e Reexecutar daqui; gatilhos manual, `metis rodar` e agendado.

## v0.8.0 · Brain vivo

- Busca por significado local (potion-multilingual-128M), `brain_conflitos` antes de decidir, sugestões de precedente entre projetos julgadas pelo Haiku, MCP `metis-brain` e hook de início de sessão também fora da MÊTIS, mini-mapa e janela de contexto.

## v0.7.2

- A barra de baixo é a única entrada dos terminais do Claude e do Codex; o terminal fica só para ler.

## v0.7.1 · OS pessoal

- Captura rápida no ⌥Espaço, Hermes (concierge), agente por descrição, sprites animadas por estado, Estudo com Pomodoro na nota do dia.

## v0.7.0 · rotinas e Hoje

- Rotinas que abrem um agente na hora marcada, com janela de recuperação para o Mac dormindo; tela Hoje.

## v0.6.0 · conectores e avisos

- Central de MCP em todo Claude e Codex, Slack (bot por workspace) e ClickUp (OAuth), `metis lembrete`, aprovação de escrita num cartão, Atividade.

## v0.5.1

- Grafo do Brain com uma nuvem por área, forças vivas e nomes no hover.

## v0.5.0 · Brain e kanban

- Busca no Brain, leitor de notas, kanban de projetos (estágio na nota) e de tarefas (Próximas ações), Executar com agente, precedentes v1, `metis brain` e `metis tarefa`.

## v0.4.2

- Correção: a página do navegador embutido não fica mais presa fora do lugar.

## v0.4.1

- Botão do navegador na barra lateral e `metis web`.

## v0.4.0 · navegador embutido

- Navegador por worktree (WebKit do macOS) com modo de design; sprites dos agentes por prompt ao Codex.

## v0.3.0 · código

- Projetos e worktrees, painel da worktree (mudanças, arquivos, portas), revisão do diff com notas, commit pelo agente, visualizadores, agentes em arquivo. O app passa a se chamar MÊTIS.

## v0.2.0 · núcleo do dia a dia

- Codex, várias contas por pasta, abas, tela dividida, terminal flutuante, ⌘K, barra de entrada com ditado (Whisper local) e anexos, Ajustes.

## v0.1.0 · fatia vertical

- Moldura do app (Tauri + React + núcleo Python), o Claude Code real num terminal, contexto e cota na barra de status.
