# MÊTIS: visualizador de artefatos (v1.15.0)

> Tarefa do kanban do Pedro (id 019fe171, coluna Auto): ver os artefatos do Claude dentro da MÊTIS, com a mesma aparência e o mesmo comportamento do visualizador do Claude Code. **Atualizado em:** 2026-12-08.

## 1. Referência: como o Claude Code mostra um artefato

Levantado pela documentação oficial (code.claude.com/docs/en/artifacts, desktop e errors; support.claude.com sobre publicar e compartilhar) e conferido no claude.ai de verdade, no Chrome com login e no WebKit da MÊTIS sem login, em 2026-12-08.

- **O visualizador é a página do artefato no claude.ai.** O Claude Code no terminal não tem painel próprio: ao publicar, imprime o link e abre o navegador nele. `Ctrl+]` reabre o último artefato e `/artifacts` lista os seus.
- **No Claude para Mac (o app de desktop),** o artefato abre num painel à direita da conversa: uma barra fina com ícone, título e ⋯ à esquerda; comentários com a seta, Compartilhar, ampliar e o botão que fecha o painel à direita; embaixo, só o conteúdo. Na conversa fica um cartão "Título · Artefato · Qualquer pessoa com o link". É esse o jeito que o Pedro pediu (prints de 2026-12-08).
- **Endereços:** `claude.ai/code/artifact/<id>` (Claude Code), `claude.ai/artifact/<id>` (o que o MCP de artefatos devolve) e, nos publicados antigos, `claude.ai/public/artifacts/<id>` e `claude.site/artifacts/<id>`.
- **Tela do claude.ai (com login):** um `header` com uma linha de 45 px: a casinha, o título, o ⋯ ("Opções do artefato, <título>"), o avatar ("Você"), **Comentar**, a seta ("Mais opções de comentário"), **Conversar com o Claude** e **Compartilhar** ("Compartilhar, compartilhado com qualquer pessoa que tenha o link": o rótulo diz com quem está). O `main` começa em `top: 45px` e o iframe do conteúdo fica nele. O artefato de design tem uma segunda linha no `header` (páginas, Traduzir, Reproduzir, Compartilhar) e o `main` começa em 82 px. O título da aba do navegador é o título do artefato, e ao abrir o claude.ai troca o `#` do endereço.
- **Os botões:** o ⋯ abre o menu do artefato (Compartilhar, Exportar, Abrir no app para desktop, Fixar, Mudar o nome, Duplicar, Atualizar, Detalhes, Apagar); **Comentar** liga o modo de comentar (vira "Concluir comentários", `aria-pressed`); a seta abre "Mostrar todos os comentários". Os menus são do Radix: abrem no `pointerdown`, então apertar pelo script pede a sequência inteira de eventos de ponteiro, não só `click()`.
- **Isolamento:** o conteúdo roda num `iframe` de uma origem própria por artefato, `<id>.frame.claudeusercontent.com`, com `sandbox="allow-scripts allow-same-origin allow-forms allow-pointer-lock allow-popups"`. Pela documentação, o CSP só deixa buscar dados da própria origem e do Google Fonts e carregar scripts de alguns CDNs.
- **Quando não abre:**
  - sem login, a página não redireciona: mostra "Faça login para ver esta página" e o botão **Entrar** no próprio endereço do artefato;
  - id que não existe: "Página não encontrada", com o título "Página não encontrada – Claude";
  - sem permissão: a documentação não mostra a tela exata.

## 2. Regras na MÊTIS

- **Origem:** o próprio claude.ai, pelo link. A MÊTIS não baixa nem guarda o conteúdo, então a tela, as versões, os comentários e o Compartilhar são os do Claude, sem cópia para envelhecer.
- **Como abre:** todo link de artefato que hoje abriria o navegador da MÊTIS abre o visualizador. Isso vale para o ⌘clique no terminal, inclusive no hiperlink OSC 8 que o Claude Code imprime, para o link na conversa, no kanban e no Estudo, para `metis web <link>` e para o ⌘K com o link colado. Com "links no navegador do Mac" nos Ajustes, ou com ⌘⇧clique, vai para o Mac, como os outros links.
  - `⌃]` reabre o último artefato, como no Claude Code.
  - O ⌘K lista os 8 últimos artefatos abertos, no grupo Artefatos, no lugar do `/artifacts`.
- **Onde fica:** num painel à direita do painel em foco, como no Claude para Mac, e o foco continua na conversa. Já à mostra, nada muda; com outro artefato num painel, o novo toma o lugar dele; com o painel em foco vazio, ou já de artefato, ocupa ele. É uma aba como as outras: arrasta, divide e fecha igual. O mesmo artefato aberto de novo não abre outra aba.
- **A barra:** uma só, fina, da MÊTIS.
  - Ícone, título e ⋯. O ⋯ aperta o ⋯ do claude.ai: o menu do artefato abre dentro da página, logo abaixo da barra.
  - O título abre o menu da MÊTIS: Recarregar (⌘R), Copiar o link, Abrir no navegador da MÊTIS, Abrir no navegador do Mac, Mostrar a barra do claude.ai, Ampliar e Fechar. O botão direito na barra abre o mesmo menu. Enquanto ele está aberto, a página sai da frente, porque a página nativa fica por cima de tudo da interface.
  - À direita, comentários (aceso com o modo de comentar ligado) e a seta, Compartilhar, ampliar ⤢ e fechar. Ampliar deixa o artefato sozinho na tela da worktree; de novo, volta à divisão de antes (ou, sem ela, põe a conversa mais nova à esquerda).
  - Sem o artefato aberto (carregando ou com problema), os botões do claude.ai ficam apagados e o ⋯ abre o menu da MÊTIS.
- **Só o artefato:** a barra do claude.ai fica invisível e o conteúdo sobe até a barra da MÊTIS. No artefato de design, só a primeira linha some; a das páginas e do Reproduzir é dele e fica.
- **Cartão na conversa:** o artefato que o agente publicou (resultado da ferramenta de publicar do servidor de artefatos) ou mandou como link aparece num cartão com o título e "Artefato · claude.ai", na primeira vez que aparece na conversa. Link em bloco de código não conta. Clicar abre o painel; ⇧clique, no Mac.
- **O que fica no navegador:** o agente que abre um link de artefato pelo `navegador_abrir` recebe uma aba do navegador, para poder ler e clicar. O botão de globo do visualizador também abre o artefato numa aba do navegador, com o modo de design.
- **Quando não abre:** a página fica escondida e a MÊTIS diz o que houve, com o que dá para fazer.

| Situação | Como a MÊTIS sabe | O que mostra |
|---|---|---|
| Sem internet | `navigator.onLine` | "Sem conexão"; abre sozinho quando a conexão volta |
| Sem login | endereço `/login`, Google ou Apple, ou o texto "Faça login…" / "Log in to…" | Entrar aqui (mostra a página do login), Trazer o login do Chrome (Ajustes → Navegador), Abrir no navegador do Mac |
| Não existe | página curta com "não encontrada" / "not found" | Tentar de novo, Abrir no Mac, Ver a página mesmo assim |
| Sem permissão | página curta com "sem permissão" / "don't have access" | as mesmas |
| Não respondeu em 25 s | ainda carregando no prazo | Tentar de novo; depois de 8 s, já oferece abrir no Mac |
| Veio em branco | carregou sem nada no prazo | Tentar de novo |

Na dúvida, a página aparece como está: a MÊTIS só esconde quando o claude.ai diz qual é o problema.

- **Fora do app (a tela da MÊTIS aberta no Chrome, em localhost):** não há página nativa, e o claude.ai só deixa a página do artefato e o iframe do conteúdo aparecerem dentro do próprio claude.ai (`frame-ancestors`, conferido em 2026-12-08). Então o painel mostra a barra, a explicação e **Abrir o artefato numa aba**, em vez de um quadro quebrado. O conteúdo dentro do painel só se vê no app.

## 3. Estrutura técnica

- **Página nativa isolada:** o mesmo WebKit filho do navegador (`browser.rs`), com rótulo `artifact-…` e outro script injetado (`artifact.js`). A página do artefato não ganha `window.__metis`: sem modo de design e sem as ações do agente. O `artifact.js` faz três coisas:
  - repassa atalhos (⌘K, ⌘R, ⌘1…⌘9, ⌃]);
  - esconde a barra do claude.ai: marca a linha do `header` que tem o ⋯ (ou o `header` inteiro, quando não há segunda linha), deixa ela invisível no topo e sobe o `main`. O estilo vai por `adoptedStyleSheets`, porque o CSP do claude.ai barra `<style>` injetado, e é refeito quando o claude.ai remonta a página. A barra continua no lugar, invisível, para os menus dele abrirem logo abaixo da barra da MÊTIS;
  - expõe `window.__metisArtifact`: `so(liga)`, `acionar("opcoes" | "compartilhar" | "comentar" | "comentarios")` (fecha outro menu aberto antes) e `estado()` (rótulo do Compartilhar e modo de comentar). A barra chama pelo `browser.eval` e relê o estado a cada 2,5 s.
  - O IPC do Tauri não vale para página de fora, e o token do núcleo nunca chega lá.
  - As `navegador_*` do agente só enxergam as abas do tipo navegador.
  - Dentro dela, o claude.ai ainda isola o artefato na origem `claudeusercontent.com`.
- **Login:** a página usa o cofre do perfil padrão do navegador da MÊTIS, então entrar no claude.ai por uma vale para a outra, e importar os cookies do Chrome também serve.
- **Laço da página nativa:** saiu do `BrowserView` para `components/useNativePage.ts`, usado pelos dois. Ganhou `cover`: com o problema já claro (ou sem conexão), a página some e a interface mostra a explicação no lugar dela; se nascer coberta, nasce com 1 ponto, para não piscar. Enquanto carrega ela fica à mostra, porque o WebKit escondido não monta o React do claude.ai (precedente do Brain, "Aba do navegador da MÊTIS em segundo plano não anima nem hidrata a página…").
- **Leitura da página:** `lib/artifacts.ts` tem o reconhecimento do link, o script de leitura (`PROBE`: endereço, título, começo do texto, quantos iframes de `claudeusercontent.com` e quantos elementos) e a classificação (`classifyArtifact`). O visualizador lê a cada 0,8 s até o artefato aparecer ou o problema ficar claro.
- **Recentes:** `localStorage` (`metis.artefatos.recentes`), até 20, com o título que a página dá.
- **Testes:**
  - `npm run test:artefatos` testa links, classificação (inclusive com o texto real do claude.ai sem login, aberto e com id inexistente), recentes, os links do cartão da conversa, o título da ferramenta de publicar e o resumo do compartilhamento;
  - `cargo test --lib browser::` testa o rótulo e o script sem `__metis`.

## 4. Falta conferir na janela

- Na janela, ao lado do Claude para Mac: o painel abrindo à direita da conversa pelo cartão e pelo ⌘clique, o ⋯, os comentários e o Compartilhar abrindo os do claude.ai logo abaixo da barra, ampliar e voltar, e fechar. No Chrome, o `artifact.js` foi conferido nos dois tipos de artefato (comum e de design): conteúdo de ponta a ponta, ⋯, Compartilhar fechando o ⋯ aberto, comentar ligando e desligando e o estado lido certo.
- O WebKit da MÊTIS aceitar os eventos de ponteiro sintéticos como o Chrome aceitou (o Radix abre no `pointerdown`).
- O login do claude.ai dentro do WebKit: o Google pode recusar o login em app embutido. Se recusar, o caminho é Trazer o login do Chrome.
- A abertura automática ao publicar não entrou: o Claude Code abre o navegador do Mac sozinho (dá para desligar com `CLAUDE_CODE_ARTIFACT_AUTO_OPEN=0`). Para abrir no visualizador, a MÊTIS precisaria ler o link na conversa do agente. Fica como próximo passo, se o Pedro quiser.
