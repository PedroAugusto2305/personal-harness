# F0: prova da MÊTIS em Swift (resultado)

Tarefa 8c3daaa6, 2026-12-09 e 2026-12-10. Plano em [`MIGRACAO-SWIFT.md`](MIGRACAO-SWIFT.md) (seção 6, F0, e critérios em 6.1). O código da prova está em [`mac/`](../mac/README.md).

## Veredito

**Recomendação: seguir para a F1**, com uma condição: o Pedro precisa aprovar o novo jeito de revisar (critério 5). Esse é o único critério eliminatório que ainda está aberto, e só ele pode decidir isso. Se ele recusar, a recomendação muda para a opção D.

| # | Critério (6.1) | Resultado | Situação |
|---|---|---|---|
| 1 | Terminal fiel | Mesmos bytes, mesma tela: shell 29 de 29 momentos iguais, Claude Code 71 de 71, Codex 284 de 299 (as 15 diferenças vêm de um único caractere invisível). Redimensionar, backlog de 1,9 MB e busca funcionam. Mouse não foi exercitado | ✅ passa, com ressalvas |
| 2 | Velocidade do terminal | Saída de 8 MB: 0,14 s com Metal (0,46 a 0,75 s no desenho comum) contra 1,08 s do xterm.js. CPU de 0,27 a 0,58 s contra cerca de 2,4 s | ✅ passa com folga |
| 3 | Build | Incremental de uma tela em 2,4 a 3,2 s (meta: até ~30 s). Do zero: 62 s em debug e cerca de 135 s em release. Não precisa de Rust | ✅ passa com folga |
| 4 | Agente produtivo em SwiftUI | A tela de Recursos ficou pronta em poucas voltas, conferida por foto e com dados reais. Foram 3 erros de compilação no total. Ninguém abriu o Xcode | ✅ passa |
| 5 | Revisão do Pedro | Proposta montada e funcionando: foto tirada pelo próprio app, sem pedir permissão ao Mac, mais o app de desenvolvimento instalado ao lado | ⏳ **falta o OK do Pedro** |
| 6 | Memória e CPU da tela de teste | Recursos: Swift com 57 a 58 MB e 0,9 a 2% de CPU parado; React no WebKit com cerca de 485 MB e 8% | ✅ ganho real, de cerca de 8x |

## Como foi medido

- **Mac:** i9-9980HK (Intel), macOS 26.7.1, Xcode 26.5, Swift 6.3.2. **SwiftTerm 1.99.6** (a versão mais nova, de 08/12), fixada com `exact:` no `Package.swift`.
- **Núcleo:** um núcleo de desenvolvimento separado (`HARNESS_HOME` numa pasta temporária, porta 47850) com o código desta worktree. A MÊTIS instalada e o núcleo de uso não foram tocados.
- **Tela React:** o build do `app/` desta worktree (o mesmo da v1.16.0) aberto num `WKWebView`, que é o motor que o Tauri usa no Mac. Rodou numa janela própria (`metis-medida-web`), ligada ao mesmo núcleo de teste. A memória conta os processos do WebKit (conteúdo, GPU e rede) pelo `footprint`.
- **Terminal:** cada sessão real foi gravada byte a byte pelo WebSocket do PTY (`metis-terminal-prova gravar`). Depois os mesmos bytes passaram pelo SwiftTerm e pelo **xterm.js 6.0.0** (a mesma versão da tela React). Os dois rodaram sem janela, e a tela inteira foi comparada (texto, cores, estilos, cursor e modos) **depois de cada pedaço recebido**, não só no fim (`prova/comparar-cortes.sh`).
- As medidas de velocidade foram feitas em **release**. Em debug o SwiftTerm faz 1,7 MB/s, então medir em debug engana.

## 1. Terminal fiel

### Comparação byte a byte com o xterm.js

| Sessão | O que passou na tela | Momentos iguais |
|---|---|---|
| Shell | Cores de 16, 256 e 24 bits, negrito, itálico, sublinhado, acentos, 日本語, `less` (tela alternativa) | **29 de 29** |
| Claude Code 2.1.341 real | Diálogo de confiança na pasta, resposta com tabela e bloco de código com cor, menu do `/`, colagem entre marcas ligada, 19 perguntas do programa ao terminal respondidas pelo emulador | **71 de 71** |
| Codex 0.154.0 real | Aviso de atualização, diálogo de hooks, resposta com tabela e código, menu do `/` | **284 de 299** (texto igual em todos) |

- **As 15 diferenças do Codex vêm todas de um único caractere**: o U+200A (espaço fino) depois do ✨ no aviso de atualização. O xterm.js conta 0 coluna para ele e o SwiftTerm conta 1, então o estilo daquela linha anda uma coluna. O texto é o mesmo e, a olho, não se vê. Fica anotado para a F2.
- No começo, o Claude também diferia no **sublinhado dos links OSC 8**: o SwiftTerm só sublinha link com ⌘ apertado. Com `linkHighlightMode = .always` (o comportamento do xterm.js), os dois batem. A opção já fica ligada no app.

### No app, com janela

| Item | Resultado | Foto |
|---|---|---|
| Sessão viva do núcleo (shell) | Cores, itálico, sublinhado, fundo de 256 cores, acentos, 日本語 e `ls --color` desenhados certo | [terminal-ligado-ao-nucleo.png](f0/terminal-ligado-ao-nucleo.png) |
| Claude Code (reprodução da gravação real) | Mascote, caixa da mensagem, tabela, código colorido, menu do `/` | [terminal-claude-code.png](f0/terminal-claude-code.png) |
| Codex com Metal (reprodução) | Tabela, código colorido, caixa de entrada, menu do `/` | [terminal-codex-metal.png](f0/terminal-codex-metal.png) |
| **Backlog de sessão longa** | Ao abrir uma sessão com 1,9 MB de saída, o backlog chegou inteiro (1.909.381 bytes) e a tela abriu no fim certo, com o prompt | |
| **Redimensionar** | Com a janela aberta, mudar de 1280x820 para 900x560 fez o shell passar de 125x46 para 77x33 (`tput cols/lines`) | |
| **Busca** | `searchMatchSummary` e `findPrevious` do SwiftTerm acharam um texto 3 mil linhas acima em 146 ms. Na foto, a rolagem até o resultado não apareceu; isso fica para a F2, quando a busca ganha tela | |
| **Links** | Os links http(s) e OSC 8 ficam sublinhados e passam pelo `requestOpenLink`, que abre no Mac. O clique não foi testado com dado | |
| **Mouse** | Não foi exercitado: nem o Claude Code nem o Codex ligaram o modo de mouse em nenhuma gravação (`mouse: none`). O SwiftTerm suporta o modo, e o teste fica para a F2 com `vim` ou `htop` | |

### Bugs achados e corrigidos na prova

- **O terminal abria vazio, só com o cursor.** O backlog chega logo que o WebSocket abre, muitas vezes antes de o SwiftUI pôr a view na janela, e o que chegava nessa hora se perdia. Agora o coordenador segura os bytes até a view ter janela e tamanho.
- **A busca não achava nada antes de 500 linhas.** O padrão do SwiftTerm é 500 linhas de histórico, e a tela React guarda 5.000. Agora a view nasce com `TerminalOptions(scrollback: 5000)`.

### Achados para a F2 (não bloqueiam)

- **A detecção de menu precisa vir junto.** Numa gravação, uma mensagem mandada pela barra (`submit`) caiu dentro de um diálogo do Codex. O núcleo segura a mensagem quando a tela avisa que há menu aberto (`{"type":"menu"}`), mas o app Swift ainda não manda esse aviso. A lógica do `TerminalView.tsx` (`noteHold` e `findInputBox`) tem de ser portada junto com a barra de entrada.
- **O U+200A** conta colunas diferentes nos dois emuladores (veja acima).
- **Fontes:** a prova usou SF Mono 13. Geist Mono e Fira Code entram na F1/F2.

## 2. Velocidade do terminal

Uma saída de 8 MB com 94.549 linhas coloridas, com acentos e 日本語 (`prova/gerar-saida-longa.py`).

| Medida | SwiftTerm | xterm.js 6.0.0 |
|---|---|---|
| Sem janela, só o emulador (release) | 49 a 72 MB/s | 24 a 31 MB/s |
| Com janela, desenho comum | 0,46 a 0,75 s; maior engasgo 36 a 245 ms; CPU 0,49 a 0,58 s; 59 a 83 MB | — |
| Com janela, **Metal** | **0,14 s; maior engasgo 11 a 14 ms; CPU 0,27 s; cerca de 30 MB** | — |
| Com janela no WKWebView, desenho DOM (o da MÊTIS hoje) | — | 1,08 s (7,4 MB/s); maior engasgo 35 a 39 ms; CPU cerca de 2,4 s (conteúdo 1,85 + GPU 0,55); conteúdo 308 MB + GPU 200 MB |

O "maior engasgo" é o maior intervalo em que a thread principal ficou sem responder, medido por um relógio de 10 ms. **Recomendação para a F2: desenho por Metal.** Ele foi o mais rápido e o mais liso; com ele, a janela não chega a travar.

## 3. Build

| Medida | Tempo |
|---|---|
| `swift package resolve` (baixa o SwiftTerm) | 30 s, uma vez só |
| Do zero, debug | **62 s** (60,2 s pelo SwiftPM) |
| Mudança numa tela, debug | **2,4 a 3,2 s** |
| Mudança no `MetisNucleo`, debug | 1,4 a 1,5 s |
| Do zero, release | 130 a 137 s |
| Mudança, release | cerca de 8,8 s |

O `.app` é montado pelo `mac/scripts/montar.sh` (SwiftPM, `Info.plist` próprio e assinatura ad-hoc), que só precisa do Swift: **sem Rust e sem Node**. Para comparar: o build da tela React no Vite leva 3,5 s, mas o app Tauri ainda depende do Rust e do `cargo` para montar a casca. Numa mudança de tela, os dois ficam na mesma ordem de segundos.

## 4. Agente produtivo em SwiftUI

- A tela Ajustes → Recursos foi portada do `SettingsSystem.tsx` (três ladrilhos, cartão com "Modelo de significado" e "Mac acordado", lista de sessões por memória com "Fechar mesmo") e conferida por foto com dados reais ([recursos-swiftui.png](f0/recursos-swiftui.png)).
- Os números saem iguais aos da tela React: os formatadores (`1,8 GB`, `22%`) foram portados e têm teste.
- Houve **3 erros de compilação** no caminho: a API do SwiftTerm 1.99, que mudou (sem `getTerminal`); a concorrência estrita do Swift 6; e a captura de uma variável num `main.swift`. Cada um levou uma volta.
- Ninguém abriu o Xcode. A janela foi conferida por foto tirada pelo próprio app.

## 5. Revisão do Pedro (proposta, falta o OK)

Hoje o Pedro revisa pela tela em 127.0.0.1 no Chrome, o que não serve para uma tela nativa. A proposta:

1. **O agente confere sozinho, por foto.** O app aceita `--tela`, `--sessao`, `--tema`, `--tamanho` e `--foto arquivo.png`: abre na tela pedida, tira a foto da própria janela e fecha. A foto **não precisa da permissão de Gravação de Tela**, porque o app captura as próprias janelas. O agente olha a foto antes de entregar, como fiz nesta prova.
2. **O Pedro revisa no app de verdade.** `mac/scripts/montar.sh release --instalar` põe a "MÊTIS nativa" em `~/Applications`, ao lado da MÊTIS atual e com outro identificador. Ela se liga ao mesmo núcleo, então o Pedro abre e usa com os dados reais dele.
3. **Na tarefa, a entrega traz as fotos** das telas mexidas, para revisar antes de abrir o app.

Se aprovar, este é o jeito padrão a partir da F1. Sem esse OK, a recomendação muda para a opção D.

## 6. Memória e CPU da tela de teste

A tela Ajustes → Recursos, aberta e parada, com os dois apps ligados ao mesmo núcleo de teste e janelas do mesmo tamanho:

| | Memória | CPU parada (média) |
|---|---|---|
| **Swift (release)** | **57 a 58 MB** | **0,85 a 2,0%** |
| React no WKWebView | cerca de **485 MB** (conteúdo 329, GPU 89, rede 30, janela 35) | **8,15%** |

Numa segunda leitura sem os processos de GPU e de rede do WebKit, o React deu 265 MB e 5,2%. Mesmo nessa conta, o Swift gasta 4 a 5 vezes menos memória e de 3 a 8 vezes menos CPU. Parte da CPU do React vem do relógio de 3 s que redesenha a lista; o Swift faz o mesmo pedido a cada 3 s e quase não aparece.

## Decisões tomadas na prova

- **Onde mora:** na pasta `mac/` deste repositório. Assim o núcleo e o app andam no mesmo commit e a coluna Auto continua funcionando com uma worktree por tarefa.
- **Formato:** SwiftPM puro, montado por script, **sem `.xcodeproj` e sem XcodeGen**. Tudo é texto e o merge é limpo. O XcodeGen pode entrar se um dia faltar algo que só o Xcode faz (extensões, por exemplo), mas não faltou nada até aqui.
- **Identificador e nome:** `dev.pedroaquino.metis.nativo`, com o nome "MÊTIS nativa", versão `0.0.1-f0`, alvo mínimo macOS 26.
- **Separação:** o alvo `MetisNucleo` (cliente do núcleo, sem tela) fica separado do `MetisNativo` (telas). Ele é testável com `swift test` (8 testes) e serve depois a outras ferramentas.
- **Terminal:** SwiftTerm 1.99.6, com Metal recomendado, 5.000 linhas de histórico e links sempre sublinhados.

## Incidente durante a prova (para o Pedro saber)

Na segunda gravação do Codex, o Enter que a prova mandou caiu no diálogo "Confiar nesta pasta?", e o Codex acrescentou ao `~/.codex/config.toml` uma entrada para a pasta temporária da prova:

```toml
[projects."/private/tmp/claude-501/s/756173956607/scratchpad/cwd-codex"]
trust_level = "trusted"
```

Nada mais mudou: os estados dos hooks que estão no arquivo são anteriores, e as gravações seguintes não escreveram nele. A entrada aponta para uma pasta temporária e é inofensiva; **pode ser apagada à mão**. Na primeira gravação, um Enter mandado por tempo escolheu "Update now" no aviso de atualização do Codex. O `npm install -g` falhou por permissão e nada foi instalado. Daí o aprendizado: a prova passou a mandar cada tecla só depois de ver o texto esperado na tela (`--etapa 'TEXTO::TECLA'`).

## Premissas, pontos em aberto e próximo passo

**Premissas**
- A medida da tela React no `WKWebView` avulso representa a MÊTIS no Tauri: é o mesmo motor, e a casca do Tauri soma pouco.
- A comparação sem janela representa o que se vê: o desenho com janela foi conferido por foto nos três casos.

**Em aberto**
- O OK do Pedro para o jeito de revisar (critério 5).
- Testar com dado, na F2: mouse (`vim`, `htop`), clique em link, rolagem até o resultado da busca, o U+200A, e a detecção de menu portada.
- O tema escolhido na tela React fica no `localStorage` do WebKit, que o Swift não lê. Para os dois apps mostrarem o mesmo tema, a escolha precisa ir para o núcleo (F1).

**Próximo passo:** com o OK do critério 5, lançar o lote 2 da seção 11 do plano (F1 em diante).
