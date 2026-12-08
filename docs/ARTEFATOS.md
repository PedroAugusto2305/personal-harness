# MÊTIS: visualizador de artefatos (v1.15.0)

> Tarefa do kanban do Pedro (id 019fe171, coluna Auto): ver os artefatos do Claude dentro da MÊTIS, com a mesma aparência e o mesmo comportamento do visualizador do Claude Code. **Atualizado em:** 2026-12-08.

## 1. Referência: como o Claude Code mostra um artefato

Levantado pela documentação oficial (code.claude.com/docs/en/artifacts, desktop e errors; support.claude.com sobre publicar e compartilhar) e conferido no claude.ai de verdade, no Chrome com login e no WebKit da MÊTIS sem login, em 2026-12-08.

- **O visualizador é a página do artefato no claude.ai.** O Claude Code não tem painel próprio: ao publicar, imprime o link e abre o navegador nele. `Ctrl+]` reabre o último artefato e `/artifacts` lista os seus.
- **Endereços:** `claude.ai/code/artifact/<id>` (Claude Code), `claude.ai/artifact/<id>` (o que o MCP de artefatos devolve) e, nos publicados antigos, `claude.ai/public/artifacts/<id>` e `claude.site/artifacts/<id>`.
- **Tela (com login):** uma faixa de cima com a casinha, o ícone e o título do artefato, o menu ⋯ e **Conversar**; embaixo, à direita, o avatar de quem publicou, os comentários e **Compartilhar** (link, versões, quem vê). O título da aba do navegador é o título do artefato.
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
- **Onde fica:** numa aba ao lado dos terminais da worktree em foco, como o navegador e os arquivos. Ela entra na divisão da tela, arrasta e fecha como as outras. O mesmo artefato aberto de novo ganha o foco em vez de abrir outra aba.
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

## 3. Estrutura técnica

- **Página nativa isolada:** o mesmo WebKit filho do navegador (`browser.rs`), com rótulo `artifact-…` e outro script injetado (`artifact.js`). Ele só repassa atalhos (⌘K, ⌘R, ⌘1…⌘9, ⌃]). A página do artefato não ganha `window.__metis`: sem modo de design e sem as ações do agente.
  - O IPC do Tauri não vale para página de fora, e o token do núcleo nunca chega lá.
  - As `navegador_*` do agente só enxergam as abas do tipo navegador.
  - Dentro dela, o claude.ai ainda isola o artefato na origem `claudeusercontent.com`.
- **Login:** a página usa o cofre do perfil padrão do navegador da MÊTIS, então entrar no claude.ai por uma vale para a outra, e importar os cookies do Chrome também serve.
- **Laço da página nativa:** saiu do `BrowserView` para `components/useNativePage.ts`, usado pelos dois. Ganhou `cover`: com o problema já claro (ou sem conexão), a página some e a interface mostra a explicação no lugar dela; se nascer coberta, nasce com 1 ponto, para não piscar. Enquanto carrega ela fica à mostra, porque o WebKit escondido não monta o React do claude.ai (precedente do Brain, "Aba do navegador da MÊTIS em segundo plano não anima nem hidrata a página…").
- **Leitura da página:** `lib/artifacts.ts` tem o reconhecimento do link, o script de leitura (`PROBE`: endereço, título, começo do texto, quantos iframes de `claudeusercontent.com` e quantos elementos) e a classificação (`classifyArtifact`). O visualizador lê a cada 0,8 s até o artefato aparecer ou o problema ficar claro.
- **Recentes:** `localStorage` (`metis.artefatos.recentes`), até 20, com o título que a página dá.
- **Testes:**
  - `npm run test:artefatos` testa links, classificação (inclusive com o texto real do claude.ai sem login, aberto e com id inexistente) e recentes;
  - `cargo test --lib browser::` testa o rótulo e o script sem `__metis`.

## 4. Falta conferir na janela

- Lado a lado com o Chrome: abrir, recarregar, Compartilhar e Conversar dentro do visualizador, e fechar.
- O login do claude.ai dentro do WebKit: o Google pode recusar o login em app embutido. Se recusar, o caminho é Trazer o login do Chrome.
- A abertura automática ao publicar não entrou: o Claude Code abre o navegador do Mac sozinho (dá para desligar com `CLAUDE_CODE_ARTIFACT_AUTO_OPEN=0`). Para abrir no visualizador, a MÊTIS precisaria ler o link na conversa do agente. Fica como próximo passo, se o Pedro quiser.
