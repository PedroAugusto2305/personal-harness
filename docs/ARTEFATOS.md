# MÊTIS: visualizador de artefatos (v1.15.0)

> Tarefa do kanban do Pedro (id 019fe171, coluna Auto): ver os artefatos que o Claude cria dentro da própria MÊTIS. **Atualizado em:** 2026-12-09.

## 1. O que o Pedro pediu (e o que foi descartado)

- **Pedido, nas palavras dele (2026-12-09):** "uma funcionalidade de visualizar artefatos que o Claude cria dentro do Metis mesmo. Não no navegador. E nem no navegador interno do Metis. Mas sim um visualizador de Artefatos." E revisar pela tela da MÊTIS aberta no Chrome, em localhost, como nos outros projetos.
- **Descartado (2026-12-08):** mostrar a página do artefato no claude.ai num WebKit nativo, com uma barra da MÊTIS que apertava os botões do claude.ai escondido. Era uma janela à parte, frágil (dependia da tela do claude.ai), não aparecia na tela aberta no Chrome e precisava do login do claude.ai. O claude.ai também não deixa o artefato aparecer embutido em outro site: a página e o iframe de `claudeusercontent.com` mandam `frame-ancestors` só para o claude.ai.

## 2. Como funciona

- **Origem: uma cópia local.** O núcleo lê as conversas do Claude Code (`<conta>/projects/**/*.jsonl` de cada conta do Claude) e guarda uma cópia de cada artefato que um agente publica pelo servidor de artefatos (`mcp__claude-artifacts__…`). Só conta chamada com resultado sem erro:

| Chamada | O que vira cópia |
|---|---|
| `publish_version` | o HTML inteiro, que vem no próprio pedido (`content`) |
| `publish_files` | os arquivos lidos do disco (`path` → `as`); o que já sumiu fica em `faltando` |
| `edit_version` | as trocas sobre a cópia; se uma não casa, a cópia fica `desatualizada` |
| `read_artifact` sem `offset`/`limit` | o documento devolvido (o bloco `untrusted-document-…`) |

  O resultado diz o `slug`, o link (`url`), a versão e a data. O artefato é guardado pelo id do link (`claude.ai/artifact/<id>`) e achado também pelo slug.
- **Leitura incremental:** a cada 10 s, numa thread; guarda até onde leu cada transcript e os pedidos que ainda esperam o resultado. A primeira passada atravessa todos os transcripts.
- **Onde fica:** `<HARNESS_HOME>/artefatos/indice.json` e uma pasta por artefato.
- **Tela Artefatos** (barra lateral, depois de Quadros): a lista, com título, projeto e quando foi publicado, e a busca. Ao lado, o artefato escolhido rodando dentro da MÊTIS, com recarregar, copiar o link, abrir ao lado da conversa, abrir no claude.ai e tirar a cópia. O artefato no claude.ai continua lá.
- **Painel ao lado da conversa:** todo link de artefato que abriria o navegador abre uma aba de artefato à direita do painel em foco, e o foco fica na conversa. Vale para o ⌘clique no terminal (inclusive o hiperlink OSC 8), o cartão da conversa, o kanban, o Estudo, `metis web <link>` e o ⌘K com o link colado. ⌃] reabre o último, e o ⌘K lista os 8 últimos. A barra tem título (menu com recarregar, abrir no claude.ai, copiar o link, ampliar e fechar), recarregar (⌘R), Abrir no claude.ai, ampliar e fechar.
- **Agente e artefato lado a lado:** quando o agente de um terminal aberto publica um artefato (ou uma versão nova), ele abre sozinho na metade ao lado do terminal desse agente, na worktree dele, e o foco continua no terminal. O núcleo guarda em cada cópia o transcript da conversa que publicou por último (o de um subagente conta como o da sessão principal), e a tela casa com o transcript da statusline de cada terminal. Se a tela da worktree já tem um painel de artefato, o novo entra nele. Fora dessa worktree ou noutra tela, nada muda de lugar e um aviso diz que ele está ao lado do terminal. Artefatos que já existiam quando a tela abriu não abrem sozinhos.
- **Cartão na conversa:** o artefato que o agente publicou ou mandou como link aparece num cartão. Clicar abre o painel; ⇧clique abre no Mac.

## 3. Isolamento

- O artefato roda num `iframe` com `sandbox="allow-scripts allow-forms allow-popups allow-modals allow-downloads"`, sem `allow-same-origin`.
- O núcleo serve os arquivos em `GET /artefatos/ver/<chave>/<caminho>`. A chave é aleatória por artefato e a rota não pede o token, porque a página do artefato nunca pode receber o token do núcleo. A resposta vem com `Content-Security-Policy: sandbox …` (sem `allow-same-origin`), `Cache-Control: no-store` e `Referrer-Policy: no-referrer`.
- Com isso a página fica numa origem opaca: não lê a tela, os cookies, o `localStorage` nem o núcleo da MÊTIS, mesmo servida pelo núcleo. Na tela aberta no Chrome, `iframe.contentWindow.document` dá `SecurityError` (conferido em 2026-12-09).
- Só sai arquivo de dentro da pasta do artefato: caminho com `..` ou chave errada dá 404.

## 4. Quando não abre

| Situação | O que mostra |
|---|---|
| Sem cópia (feito no claude.ai ou antes desta versão) | "A MÊTIS ainda não tem este artefato", com Abrir no claude.ai e Procurar de novo |
| Uma edição do agente não casou com a cópia | aviso de que a cópia pode estar atrás do claude.ai |
| Arquivo publicado do disco que já tinha sumido | aviso com os arquivos que faltaram; sem a página de entrada, "a página não chegou à MÊTIS" |
| Artefato que usa recursos do claude.ai (banco, conectores, perguntar ao Claude) | abre; essas partes só funcionam no claude.ai, e o próprio artefato costuma avisar |

O artefato de design (feito a partir de um tipo, `create_from_type`) é desenhado pelo runtime do claude.ai: a cópia guarda os arquivos, mas a página não abre aqui.

## 5. Estrutura técnica

- **Núcleo:** `core/src/harness_core/artefatos.py` (`ArtifactStore`). Em `app.py`, as rotas `GET /artefatos` (com `?atualizar=true` lê na hora), `DELETE /artefatos/{id}` e `GET /artefatos/ver/{chave}/{caminho}`, e o laço `artifact_watch`.
- **Tela:**
  - `components/ArtifactsView.tsx`: a tela Artefatos (view `artifacts`);
  - `components/ArtifactView.tsx`: a aba do painel, com `ArtifactFrame` (o iframe), `ArtifactNotes` (os avisos) e `ArtifactMissing`;
  - `lib/useArtifacts.ts`: a lista do núcleo, compartilhada, relida a cada 5 s;
  - `lib/artifacts.ts`: o link, os recentes, o cartão da conversa e a cópia (`findStored`, `storedTitle`, `storedWhen`).
- **Testes:** `npm run test:artefatos` e `core/tests/test_v1150_artefatos.py`.

## 6. Falta conferir na janela

- (Até a 1.21, no app em Tauri: o iframe vindo de `http://127.0.0.1:<porta>` com o CSP da janela. Desde a 2.0.0 a página abre num `WKWebView` sem dados guardados e presa à própria pasta.)
- Um agente de verdade publicando um artefato novo: ele aparece na tela Artefatos e ao lado do terminal dele em até uns 15 s (10 s da leitura do núcleo e 5 s da tela). Conferido no Chrome em 2026-12-09 com uma conversa simulada no núcleo de teste.
