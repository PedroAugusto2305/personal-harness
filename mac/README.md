# MÊTIS nativa (Swift e SwiftUI)

O app novo da MÊTIS, que nasce ao lado da MÊTIS atual (Tauri + React) e fala com o **mesmo núcleo Python** pela mesma API HTTP/WebSocket. Plano em [`docs/MIGRACAO-SWIFT.md`](../docs/MIGRACAO-SWIFT.md); resultado da prova F0 em [`docs/F0-PROVA-SWIFT.md`](../docs/F0-PROVA-SWIFT.md).

Hoje (F0) é só a prova: uma janela com a lista de terminais do núcleo, um terminal **SwiftTerm** ligado ao WebSocket do PTY de cada sessão e uma tela nativa (Ajustes → Recursos) com os tokens do tema.

## Formato

- **Pacote SwiftPM puro, sem projeto do Xcode.** Tudo é texto (`Package.swift` e as pastas `Sources/`), então o lote da coluna Auto integra por merge sem o conflito clássico do `.pbxproj`.
- O `.app` é montado por [`scripts/montar.sh`](scripts/montar.sh): compila, monta `build/MÊTIS nativa.app` com `Info.plist` próprio e assina ad-hoc.
- **Outro identificador** (`dev.pedroaquino.metis.nativo`) e **outro nome** ("MÊTIS nativa"): não disputa nada com a `/Applications/MÊTIS.app`.
- Alvo mínimo: macOS 26. Linguagem: Swift 6 (o app em modo estrito de concorrência; as ferramentas de prova em modo Swift 5).

| Alvo | O que é |
|---|---|
| `MetisNucleo` | Fala com o núcleo, sem interface: `runtime.json`, HTTP com token, WebSocket do PTY, tokens do tema, formatadores. Testado por `swift test` |
| `MetisNativo` | O app (SwiftUI + SwiftTerm) |
| `metis-terminal-prova` | Prova de fidelidade do terminal sem janela: grava uma sessão real e passa os bytes pelo emulador do SwiftTerm |
| `metis-medida-web` | Abre uma página num `WKWebView` (o motor da MÊTIS atual) numa janela só dela, para medir a tela React |

## Comandos

```sh
cd mac
swift build                       # debug (do zero ~60 s no i9; mudança numa tela 2 a 3 s)
swift test                        # testes do MetisNucleo
scripts/montar.sh                 # monta build/MÊTIS nativa.app (debug)
scripts/montar.sh release         # release (do zero ~135 s)
scripts/montar.sh release --instalar   # e copia para ~/Applications
open "build/MÊTIS nativa.app"     # liga no núcleo que estiver no ar (~/.harness/runtime.json)
```

`HARNESS_HOME=<pasta>` liga o app a outro núcleo (o de desenvolvimento, por exemplo), como no Python.

### Opções do app (para o agente conferir a tela sem o Pedro)

| Opção | Efeito |
|---|---|
| `--tela sistema` / `--tela terminal` | Abre direto nessa tela |
| `--sessao <id>` | Com `--tela terminal`, qual sessão abrir |
| `--tema <id>` | `dracula`, `grafite`, `claro` ou o id de um tema de `~/.harness/temas` |
| `--foto <arquivo.png> [--espera 4]` | Tira a foto da própria janela depois de N segundos e fecha. **Não precisa da permissão de Gravação de Tela** (o app captura as próprias janelas) |
| `--tamanho 1280x820` | Tamanho da janela |
| `--reproduzir <arquivo.bin>` | Passa um fluxo gravado pelo terminal com janela e mede tempo, engasgo e CPU (critério 2) |
| `METIS_METAL=1` | Desenho do terminal por Metal (mais rápido; recomendado para a F2) |
| `METIS_DEPURAR=1` | Registra os bytes que chegam do PTY e as janelas na hora da foto |

Exemplo: `"build/MÊTIS nativa.app/Contents/MacOS/MetisNativo" --tela sistema --foto /tmp/recursos.png`

## Provas do terminal (`prova/`)

```sh
# 1. Grava uma sessão real no núcleo em uso (cria, grava, fecha). As etapas esperam o texto
#    aparecer na tela antes de mandar a tecla; tecla mandada às cegas por tempo cai no
#    diálogo errado (o de atualização ou o de hooks do Codex).
.build/debug/metis-terminal-prova gravar --tipo codex --cwd /tmp/pasta --segundos 100 --saida /tmp/codex \
  --etapa 'Update available!::\e[B' --etapa '› 2. Skip::\r' --etapa 'Hooks need review::3' \
  --etapa '/model to change::submit:responda com uma tabela' --passo '90:/'

# 2. Compara SwiftTerm × xterm.js 6.0.0 (o mesmo da tela React) depois de cada pedaço recebido.
#    Precisa do @xterm/headless@6.0.0 instalado numa pasta qualquer (npm i @xterm/headless@6.0.0).
NODE_PATH=<pasta>/node_modules prova/comparar-cortes.sh /tmp/codex 120 32 1

# 3. Vazão: gera 8 MB de saída colorida e passa pelos dois sem janela.
python3 prova/gerar-saida-longa.py /tmp/longa.bin 8
.build/release/metis-terminal-prova reproduzir /tmp/longa.bin --vezes 2
NODE_PATH=<pasta>/node_modules node prova/xterm-headless.mjs /tmp/longa.bin --vezes 2

# 4. Memória e CPU de uma tela (conta o processo do WebKit quando é a tela React).
python3 prova/medir.py --nome swift -- "build/MÊTIS nativa.app/Contents/MacOS/MetisNativo" --tela sistema
```

`prova/xterm-janela.html` é a mesma medida de vazão com o xterm.js desenhando de verdade, servida junto com `xterm.js`, `xterm.css` e `saida.bin` e aberta pelo `metis-medida-web`.

## O que ainda não existe (fica para a F1 e a F2)

Fontes da casa (Geist, Geist Mono), barra de entrada, véu da caixa do Claude, detecção de menu (que segura a mensagem da barra), abas e divisão, avisos, ⌥Espaço, perfis, subir o núcleo quando ele não está no ar. Lista completa nas fases do plano.
