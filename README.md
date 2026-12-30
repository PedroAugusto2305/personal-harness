# MÊTIS

**Inteligência em ação.** O ambiente pessoal onde agentes, projetos e memória trabalham juntos. Antes se chamava Personal Harness; a marca (símbolo, logotipo, cor e voz) está em [`docs/marca/`](docs/marca/) e na seção Marca de [`docs/DESIGN.md`](docs/DESIGN.md).

OS pessoal e ADE no Mac: os agentes (Claude Code, Codex) rodam em terminais de verdade, com o Brain como memória. O plano completo está em [`docs/MAPA.md`](docs/MAPA.md), o visual em [`docs/DESIGN.md`](docs/DESIGN.md) e a régua do Orca em [`docs/PARIDADE-ORCA.md`](docs/PARIDADE-ORCA.md).

## O que já faz

**Na 2.3.1:** a sincronização com o Notion **não esgota mais a cota do plano gratuito**: em vez de consultar o banco, lê uma visão salva, sem filtro, que você indica em `--visao`. Os projetos já ligados precisam ser ligados de novo com ela. Se alguém puser um filtro nessa visão, a MÊTIS avisa e não cancela nada. E texto com `<nome>` na descrição chega inteiro ao Notion.

**Na 2.3.0:** o **kanban e o Notion ficam na mesma etapa**, nos dois sentidos. Cada projeto pode ser ligado a uma página do banco de projetos do Notion: a tarefa criada de um lado (por você ou pelo Gerente de Projetos) aparece no outro, e título, etapa, prioridade e datas se acompanham em cerca de um minuto. Se os dois lados mudaram, vale a mudança mais recente. Tarefa que some de um lado vira Cancelada no outro; nada é apagado. Usa a conta do Notion ligada em Conectores, com chamadas fixas, sem modelo. Só entra o projeto que você ligar com `metis notion ligar`.

**Na 2.2.0:** o **GPT faz e ajusta os dots dos agentes**, em pelúcia 3D. A aba Dot do editor é o estúdio que já servia à arte pintada: você conversa, anexa referências, compara rascunhos e pede as poses dos estados. O dot nasce da forma e da cor do desenhado e fica guardado à parte da arte pintada; quem ainda não tem pelúcia continua com o desenhado. Cada desenho sai pelo Codex, com o seu plano.

Também na 2.2.0: a **conversa acompanha o fim de verdade**. Mensagem que chega com a rolagem no embalo não solta mais a tela, a conversa longa não é relida do zero a cada resposta, e carregar as mensagens antigas não tira do lugar o que você está lendo. E o Codex aposentar o modelo padrão do seu `config.toml` não derruba mais as imagens.

**Na 2.1.0:** os agentes viram **dots**: cada um é uma forma de cor chapada com dois olhos, desenhada pelo app, e os olhos dizem se ele trabalha, espera você, terminou, deu erro ou dorme. A Casa dos agentes ganhou **o chão** (separados pelo que pedem de você) e **o monte** (empilhados, dá para pegar e arrastar). A arte pintada e o Templo continuam guardados e voltam em Ajustes → Aparência → Visual dos agentes.

**Na 2.0.0:** a MÊTIS passa a ser um **app de Mac nativo, todo em Swift** ([`mac/`](mac/README.md)): SwiftUI e AppKit nas telas, SwiftTerm nos terminais e um editor de código próprio. A janela em Tauri e a tela em React saíram do repositório. O núcleo em Python continua o mesmo, com os mesmos dados, terminais, contas e comandos `metis`. Os logins do navegador embutido, a permissão de avisos do Mac e as escolhas feitas na MÊTIS nativa de teste vêm junto. O que é página da web segue no WebKit do macOS: o navegador, os artefatos e as prévias de HTML e de diagrama. Voltar para a 1.21.3 é um botão em Ajustes → Sobre.

**Na 1.18.0:** a **versão nova fica pronta antes de você precisar dela**. Quando aparece uma tag nova (logo depois de lançar, ao abrir e a cada 2 horas), a MÊTIS instalada monta a cópia e o app em segundo plano, com prioridade baixa, e sobe o núcleo novo num teste rápido, isolado dos seus dados, para ver se ele responde. Só a versão **pronta** é oferecida, e atualizar não espera mais o build. A que fica **com erro** não é oferecida: Ajustes → Sobre mostra o motivo, o registro e **Tentar de novo** (`metis preparar`). A versão em uso não muda durante a preparação.

Também na 1.18.0: **reiniciar o núcleo não derruba mais os agentes**. Os terminais moram no **guardião dos terminais**, um processo à parte que segura os PTYs: o núcleo reinicia, se religa aos terminais vivos com o histórico, e os agentes seguem trabalhando no meio do turno. A mensagem da barra que esperava a vez sai depois do reinício, e desligar a MÊTIS de vez continua fechando tudo.

**Na 1.17.0:** **lançar uma versão nova é um comando só**, que o fim do lote chama sozinho no repositório da MÊTIS: `metis lancar` confere o main (verde, e por fast-forward com o do GitHub), propõe a versão pelos commits (`feat:` sobe a menor, `fix:` a correção), escreve a entrada do `CHANGELOG.md`, cria a tag e faz o push. Se o push for bloqueado, a versão fica pronta e o sino mostra **Publicar vX** com um botão. E a MÊTIS instalada procura a versão nova só no repositório principal, mesmo quando a worktree de onde o instalador rodou foi apagada.

Também na 1.17.0: **reiniciar o núcleo não perde mais os agentes**. As conversas do Claude e do Codex voltam com o histórico (`--resume`), cada uma na mesma aba e no mesmo painel, e os shells voltam vazios na mesma pasta; quem estava no meio de uma resposta perde esse turno e a MÊTIS avisa. Um lançamento interrompido pelo reinício é fechado e avisado, sem ficar preso. E a **prova da MÊTIS em Swift** (F0) mora em [`mac/`](mac/README.md): um app à parte, ligado ao mesmo núcleo, com terminal SwiftTerm e uma tela nativa. Ele passou nos seis critérios do plano ([`docs/F0-PROVA-SWIFT.md`](docs/F0-PROVA-SWIFT.md)), e a MÊTIS de uso não muda.

**Na 1.16.0:** os **avisos do Mac** ficaram claros: o título diz quem e o que houve ("Hermes terminou", "Hermes precisa de você"), o subtítulo diz a sessão de origem (`projeto › worktree`) e o corpo traz a última fala do agente ou o que ele pede, em português. O clique leva à sessão, à aprovação, às Automações, ao Kanban ou à atualização. Ajustes → Agentes e avisos abre as Notificações do macOS quando os avisos da MÊTIS ainda não estão liberados (sem a permissão, eles saem pelo Editor de Scripts, sem o ícone).

**Na 1.15.0:** um **visualizador de artefatos** dentro da MÊTIS. O núcleo guarda uma cópia de cada artefato que um agente publica, e a tela Artefatos mostra a lista e o artefato rodando isolado, sem claude.ai nem navegador; o link de artefato na conversa ou no terminal abre num painel ao lado. Ver [`docs/ARTEFATOS.md`](docs/ARTEFATOS.md).

**Na 1.14.0:** o lote sai da coluna Auto assim que termina, concluído (o main andou ou nada mudou) ou encerrado, e um lote sem tarefas também não fica parado lá. Na coluna ficam só os lotes que ainda rodam, verificam ou esperam você. As tarefas seguem nas colunas onde estão, com a linha do lote no cartão, e os lotes terminados (os 10 últimos) ficam no histórico do núcleo, em `metis lote historico` e `metis lote ver <id>`. A janela que volta a se ligar ao núcleo busca a fila e os lotes de novo.

**Na 1.13.0:** os agentes ganharam **efeitos vivos** no parado. A tela desenha raios que estalam em volta do corpo e saem da arma, aura que pulsa, faíscas que sobem e brilho que faz piscar o que a pintura tem de aceso, seguindo o contorno da sprite e o estado do agente, sem gastar desenho do plano. No estúdio, a seção Efeitos vivos escolhe os efeitos, a cor e a força, e "Usar esta" num pedido com raio, fogo, aura ou magia já liga os que combinam.

**Na 1.12.0:** a criação da sprite ganhou a tela inteira ao lado do formulário. Ela tem um palco grande, que compara com a sprite atual e mostra o Templo de dia ou de noite, a galeria dos rascunhos guardados e o chat em altura cheia. O chat parte da sprite atual, de um rascunho ou do zero, sai em 1 a 3 versões, aceita imagens de referência e sugestões por tema, e cancela no meio. Os agentes ganharam **poses por estado** (trabalhando, esperando você, dormindo, comemorando e com erro), pintadas pelo GPT numa folha só a partir da sprite atual; a Casa troca a pose conforme o estado. `metis sprites poses` pinta as de vários agentes de uma vez.

**Na 1.11.0:** os agentes em arte pintada no estilo de League of Legends, no lugar da pixel art: o GPT pinta pelo Codex a partir do modelo do Pedro, a MÊTIS só recorta (sem pixelizar), cada agente respira no seu tempo e os estados se mexem suave. A Casa dos agentes virou o **Templo de Métis**, pintado no mesmo estilo de dia e de noite, com cada agente de pé no posto do papel dele. `metis sprites repintar` levou os agentes de antes ao estilo novo.

**Na 1.10.0:** a aba **Projetos**, a porta de entrada dos projetos. Cada projeto tem o seu roadmap (anotações, documentação, próximos passos e ideias, editáveis ali mesmo e guardados numa nota `Roadmap de <Projeto>` na pasta do projeto no Brain), o caminho para o kanban, a nota e os terminais dele, e os agentes de apoio: o gerente de projetos (transforma próximos passos em tarefas, só com o seu OK) e o arquiteto de sistemas (escreve a documentação do sistema). Um projeto novo nasce por ali, já com nota, roadmap e kanban, e com o repositório se você quiser.

**Na 1.10.0:** a sprite aparece inteira e nítida em Novo agente e Editar, no maior tamanho em que cada pixel vira um número inteiro de pixels da tela, num palco que acompanha a altura da janela. A sprite escolhida no chat já aparece com o movimento parado.

**Na 1.9.0:** a interface nova, do protótipo aprovado pelo Pedro, em todas as telas e sem tirar função. Barra lateral com as telas, a Equipe e os Projetos no lugar da barra de título e da faixa de ícones; o Início com os agentes em cena e a Entrada com tudo o que pede você; a Casa dos agentes com a câmera e a ficha; Kanban, Brain, Quadros, Estudo, Automações, Conectores, Ajustes e Terminais no mesmo padrão (Geist, ícones Phosphor, componentes sobre React Aria). Abre mais rápido: metade do JS no pacote inicial. Detalhe em [`docs/INTERFACE.md`](docs/INTERFACE.md).

**Na 1.9.0:** dá para rodar várias tarefas do kanban em lote. O botão de lote na coluna Auto deixa marcar de 2 a 8 cartões de um projeto; cada tarefa roda na própria worktree, ao mesmo tempo, e um agente orquestrador, numa worktree do lote a partir do main, integra o trabalho delas conforme terminam (merge, conflitos, a leitura das regras lado a lado e os testes). O main só anda no fim, por fast-forward, depois da suíte verde; o conflito que o orquestrador não resolve fica marcado para você decidir, sem tocar no main. O andamento do lote e o estado de cada tarefa ficam num painel na coluna Auto.

**Na 1.9.0:** a MÊTIS não depende mais do Orca nem do Maestri. Os projetos novos nascem em `~/metis/projetos` e as worktrees em `~/metis/worktrees`, e `metis projetos migrar` traz o que ainda mora em `~/orca` (primeiro mostra o plano; com `--aplicar`, e a MÊTIS desligada, move, conserta o git e troca os caminhos na lista de projetos, na coluna Auto, no `diretorio:` do Brain, nos agentes, nas automações e no histórico do Claude). Criar e abrir worktree é só pelo `git`, sem abrir o Orca.

**Na 1.8.0:** o terminal não perde mais o texto enviado. A mensagem da barra é entregue pelo núcleo: espera o Claude ou o Codex terminar de abrir (antes, o texto mandado cedo era cortado ou ficava parado na caixa), espera o menu do agente fechar (antes, o Enter escolhia a opção marcada, como "No, exit" ou "Update now", e as letras viravam teclas do menu), vai uma por vez e só dá o Enter depois de a colagem inteira chegar. A ligação da janela com o terminal se refaz sozinha se cair, sem perder o que foi mandado, e a colagem continua certa em sessão longa.

**Também na 1.8.0:** o clique com o botão direito abre o menu da MÊTIS, com as opções do que foi clicado e o atalho de cada uma: Recortar, Copiar, Colar e Selecionar tudo nos campos de texto; Copiar no texto selecionado; e menus próprios no terminal, na conversa, nas abas, nos cartões do kanban e na barra lateral (terminais, worktrees e projetos). Colar pelo menu é o mesmo que ⌘V (um print vira anexo). O menu do WebKit, com o "Recarregar" que recarregava a janela, só aparece com ⌥.

**Também na 1.8.0:** dá para reiniciar um plano de estudos do zero, pelo **reiniciar** do cartão na aba Planos do Estudo, com confirmação. O progresso de cada conceito (domínio, respostas, revisões), as perguntas do agente, os minutos do Pomodoro do plano e as conversas abertas dele saem; o nome, o tema, o objetivo, o foco e a entrega das semanas e as notas dos conceitos ficam. O que havia vai para uma nota de histórico na pasta do plano, o cronograma pode recomeçar na semana de hoje e o agente de estudo começa do início.

**Também na 1.8.0:** o agente de estudo (o Platão) gera ou reorganiza o cronograma de um plano como proposta, a partir do tema, do período, do objetivo, do nível atual e das horas por semana, e você revisa semana a semana na aba Planos: marca, desmarca, edita, aplica ou descarta. Nada entra no plano sem você aplicar, e as semanas que você escreveu à mão vêm desmarcadas e com aviso quando a proposta as troca.

**Na 1.7.0:** a barra da conversa do Claude e do Codex escolhe o modelo e a força do raciocínio, só para aquela conversa e a partir da próxima resposta (a MÊTIS reabre a mesma conversa com as flags da CLI, sem gravar nada como padrão), e mostra cada anexo como prévia no lugar do caminho: a miniatura da imagem, um quadro do vídeo, a primeira página do PDF, ou o ícone com nome e tamanho, com o × para tirar antes de enviar. A sua mensagem na conversa mostra os mesmos anexos.

**Na 1.6.0:** a MÊTIS trabalha só com os agentes dela: os criados nela e os migrados do Maestri de propósito (a Aurora). O importado do Maestri que não foi migrado não aparece nem abre por nenhum caminho; o "Importar do Maestri" saiu; e as skills do Maestri ficam desligadas nas sessões do Claude e do Codex abertas pela MÊTIS. Os arquivos do Maestri continuam onde estão.

**Na 1.5.0:** cada agente é de estudo ou de trabalho, escolhido na aba Agentes (no cartão do agente ou no formulário) e guardado no arquivo dele. O de estudo, aberto pela tela de Agentes, abre uma conversa de estudo com ele no painel do Estudo, com o nome e a sprite dele; o de trabalho continua abrindo em Terminais. Os agentes de antes são de trabalho, e trocar o tipo não move o terminal que já está aberto.

**Na 1.4.0:** planos de estudo na aba Planos do Estudo: criar (a nota do plano nasce no Brain com as semanas do período), montar ou ajustar o cronograma com o agente de estudo, editar à mão, desativar, ativar e excluir (a pasta vai para `04-ARQUIVO`, nada é apagado). Vários planos ativos ao mesmo tempo, com um em foco para o Pomodoro, o mapa e as sessões.

**Na 1.3.3:** a MÊTIS não fecha mais sozinha, e depois de horas aberta a lista de projetos e a conversa não somem mais (o núcleo esgotava os arquivos abertos com um Codex esquecido a cada consulta da cota).

**Na 1.3.2:** a aba NotebookLM do Estudo mostra o site de verdade (antes ficava em branco com o aviso "aba de navegador inválida").

**Na 1.3.1:** o Entrar da aba NotebookLM abre o login do Google num perfil limpo e a janela fica aberta até você terminar (antes ela piscava e fechava sozinha, presa a uma sessão do Google que já tinha caído); se o login não valer, a aba diz por quê.

**Na 1.3.0:** o NotebookLM dentro do Estudo, numa aba com o site de verdade no navegador da MÊTIS, e o caderno escolhido vira a base das respostas do agente de estudo (pelo `notebooklm-py`, com as citações das fontes). A aba de Estudo começa sem agente: você cria o seu agente de estudos na aba Agentes e conecta (ou desconecta) no Estudo. O chat do Estudo virou a conversa rica: o agente explica em passos, com fluxogramas e mapas mentais desenhados, tabelas e imagens desenhadas pelo GPT (pelo Codex), e fecha com uma pergunta de fixação.

**Na 1.2.0:** o painel do Claude e do Codex abre numa conversa no jeito do app do Codex: seus balões, a resposta em Markdown, as ferramentas em linhas que abrem com o resultado, e as imagens (coladas, devolvidas por ferramenta e geradas em arquivo), os fluxogramas Mermaid, as tabelas e o código com cor desenhados na própria conversa. O terminal de verdade continua no mesmo painel, roda o agente pelo plano como sempre e aparece sozinho quando o agente abre um menu; ⌘⇧T alterna. Ajustes → Agentes escolhe se o agente abre na conversa ou no terminal.

**Na 1.1.4:** dá para excluir tarefa do kanban, pela lixeira do cartão, pela do cartão aberto ou com ⌫ no cartão em foco, sempre com confirmação. A tarefa sai da nota com a descrição e o checklist, e a atividade, os comentários e os anexos saem do núcleo. A que está rodando no Auto não pode ser excluída, e um agente não exclui.

**Na 1.1.3:** o calendário das datas do cartão fecha ao clicar fora, ao escolher o dia e no Esc, em português e nas cores do tema; a prioridade e o status trocam clicando em qualquer ponto da pílula (antes, só na palavra); e um agente cria a tarefa já inteira pelo `tarefa_nova`, com descrição, prioridade, início e entrega, além de rótulos e subtarefas.

**Na 1.1.2:** o editor de código abre com tema personalizado (criado por prompt ou importado); antes ficava em "carregando o editor…".

**Na 1.1.1:** a janela não trava mais (vazia, só com "núcleo conectado") quando a aba em foco é um agente que já terminou.

**Na 1.1.0:** clicar num cartão do kanban abre o cartão inteiro, no jeito do ClickUp: status, prioridade, datas, etiquetas, descrição, checklist, anexos, o agente e o modelo que rodam a tarefa (o mesmo painel do raio, com Executar agora e Rodar sozinha) e, ao lado, a atividade e os comentários. O que é da tarefa continua na nota do Brain.

**Na 1.0.2:** um print colado com ⌘V na barra de mensagem (ou no terminal) vira anexo, como no botão de anexar.

**Na 1.0.1:** o aviso de que o núcleo é de outra versão some depois de reiniciar (na 1.0.0 o núcleo continuava se dizendo 0.9.9).

**Na 1.0, a versão estável:** a revisão de código de tudo o que entrou da v0.9.6 à v0.9.8, com o que ela achou corrigido (dados, git, editores, aprovações e terminal; a lista está no [`CHANGELOG.md`](CHANGELOG.md)), a janela com os botões vermelho, amarelo e verde do macOS e tela cheia, o escritório final da Sala dos agentes e as rotinas voltando a só abrir o agente com o pedido.

**Na 0.9.9, as telas dos mockups e o apanhado do Pedro:**

- **Sala dos agentes** (ícone de pessoas): a casa de trabalho dos agentes, o Templo de Métis pintado de dia e de noite (desde a v1.11.0), com cada agente de pé no posto do papel dele, respirando no seu tempo, e o balão quando ele trabalha ou espera você. Arraste para qualquer lugar; solto perto de um posto, ele encaixa. Apagar um agente pela lista ou pelo painel.
- **Sprites no modelo da MÊTIS:** quem desenha é sempre o GPT (a ferramenta de imagem do Codex, pelo seu plano), no modelo de referência e com as características que você pedir, em 4 quadros de movimento parado.
- **Kanban com a coluna Auto:** Pendente, Auto, Em andamento, Em teste e Concluído, com as tarefas de todos os projetos. Solte uma tarefa em Auto e ela roda sozinha num agente (numa worktree nova ou na pasta do projeto) e para em Em teste para você revisar.
- **Telas no desenho dos mockups:** Hoje, Brain (árvore do vault, abas e o grafo de sempre), Estudo (as perguntas do Sócrates como formulário), Terminais (barra de entrada em cada agente) e Conectores (cada ferramenta livre, pedindo aprovação ou desligada).
- **Avisos do macOS com o ícone da MÊTIS**, pela Central de Notificações, com o que houve, a sessão de origem (`projeto › worktree`) e a última fala do agente; clicar no aviso abre a sessão, a aprovação, a automação, o Kanban ou a atualização.
- **Uso dos modelos:** tokens e custo equivalente em API por modelo, por dia e por projeto (Ajustes → Contas e uso). Clicar no uso da barra de baixo abre as barras do plano de cada conta.
- **Projetos e workspaces no jeito do Orca:** Adicionar projeto (abrir pasta, os repositórios do Mac, clonar ou criar) e Novo workspace (⌘N).
- **Ícones oficiais:** Claude e Codex com o ícone deles em todo lugar, e cada conector com o logo da ferramenta.

**Na 0.9.8, tudo o que o MAPA prometeu, em cinco partes. Parte 5 (código e estudo):**

- **Checks falhos ao agente** e **revisão de PR por IA** (Claude em modo plano ou Codex só leitura, sem editar nem comentar no GitHub), no cartão do PR do painel de Git.
- **Grafo do código pela central de MCP:** numa worktree com o grafo do graphify, os agentes consultam o grafo; na aba Arquivos, atualizar sem IA ou gerar com o agente.
- **Estudo completo:** Foco (revisar os vencidos, medir, praticar), O que eu sei (um conceito por nota em `01-PROJETOS/<projeto>/conceitos`, com domínio, revisão espaçada e calibração da confiança) e Planos (desde a 1.4.0, vários planos de estudo, cada um com o cronograma na nota dele no Brain; desde a 1.8.0, o agente de estudo propõe o cronograma e você revisa cada semana antes de aplicar).
- **Perfis** (Ajustes → Perfis e backup): cada perfil é uma MÊTIS separada, com pasta, núcleo, senhas e Brain próprios; **backup** da configuração num .zip sem segredos, com conferir antes de importar.
- **Skills:** instalar de git, pasta ou .zip no Claude, no Codex ou no projeto; atualizar, exportar, copiar para a outra CLI e mandar para a Lixeira.

**Parte 4 de 5 (automações):**

- **Passo Código** (Python ou JavaScript, escrito pelo Claude), **gatilhos por evento** da MÊTIS e **por novidade** num conector.
- **Criar e ajustar por frase**, **importar do n8n** e **estratégias de agentes** (melhor de N, portão de revisão…).
- **Troca por cota:** o agente roda no outro provedor acima de 80% da janela de 5 h; os terminais sugerem a troca.
- **Rotinas viraram automações** (a tela Hoje continua igual).

**Parte 3 de 5 (conectores e kanban):**

- **Conectores:** Notion, GitHub (com o login do `gh`), Google (Gmail, Agenda e Drive) e **MCP próprio** (por endereço, por comando ou do catálogo oficial de MCP); testar conexão; copiar um MCP entre o Claude e o Codex.
- **Kanban:** rótulos com filtro, subtarefas no cartão, a lista do ClickUp do projeto e o **painel de agentes** (⌘K → Painel de agentes).
- **Atividade** com o que cada agente fez, tempo e custo; **cota dos planos** no Hoje.

**Parte 2 de 5 (navegador e tela):**

- **O agente usa o navegador da MÊTIS** pelas ferramentas `navegador_*` da central de MCP: lê a página, clica, digita, tira foto e vê o console e a rede, com o cursor "agente" à vista.
- **Perfis do navegador** com cookies separados, **cookies importados do Chrome**, **emulação de iPhone, Android e iPad**, e o ⌘K com endereços e histórico.
- **Barra lateral** com filtro, fixados, apelidos, terminais renomeados e cor por projeto; **worktree a partir de um branch ou commit**.
- **Temas por prompt ou importados do VS Code e do Obsidian**, fontes, densidade e zoom (⌘+ ⌘-).

**Parte 1 de 5 (agentes e terminal):**

- **Agentes com argumentos e variáveis de ambiente próprios**, e agentes de **outra CLI** (opencode, aider, um script): na tela de Agentes, escolha "Outra CLI" e escreva o comando.
- **Hibernar agente parado** (Ajustes → Agentes e avisos): o agente que espera você há 15, 30 ou 60 min fica pausado e acorda quando você volta a ele.
- **Menu ⋯ do terminal:** copiar o ID da conversa, o caminho do transcript, as últimas mensagens ou a pasta. Programas no terminal (vim, tmux) copiam para o Mac.
- **Barra de baixo:** `@` sugere notas do Brain; `/` lista os comandos e as skills do Claude ou do Codex daquele terminal.
- **Skill da MÊTIS** (Ajustes → Skills): ensina os agentes a usar o `metis` e a central de MCP.

**Na 0.9.7, editores dentro da MÊTIS:**

- **Arquivos da worktree abrem num editor de código** (nativo desde a 2.0.0; antes, o Monaco), numa aba ao lado dos terminais. ⌘S salva, ou ligue "Salvar sozinho". Se o agente mexer no arquivo, a aba recarrega; se você tinha uma edição pendente, aparece o aviso com as duas versões lado a lado, para escolher. Markdown, CSV e HTML continuam com a prévia em "Visualizar".
- **Notas do Brain editáveis**, com cara de Obsidian: "Editar" no leitor, ou "Abrir ao lado" para editar numa aba junto dos terminais. A marcação some fora da linha do cursor; `[[` sugere títulos do vault, `/` insere título, tarefa, callout, tabela ou código; o frontmatter vira uma caixa de propriedades; tarefas têm caixinha. Salva sozinho, e nunca grava por cima do que o Obsidian salvou depois.
- Com o foco num editor, ⌘D, ⌘F e ⌘L são do editor (como no VS Code). Fechar uma aba com mudança não salva avisa antes.

**Na 0.9.6, Git e GitHub (paridade com o Orca):**

- **Marcar por trecho e por linha** no diff: em "Não marcado", cada trecho tem marcar e descartar; clique no número da linha para escolher linhas soltas (⇧ + clique pega um intervalo). Em "Marcado", desmarcar do mesmo jeito.
- **Comparar com outro branch, tag ou commit:** no painel de mudanças ("Comparar com outro branch") ou no modo Comparar do diff. Imagens aparecem antes e agora, lado a lado.
- **O botão do branch muda com o estado:** Publicar branch, Subir ↑, Puxar ↓ ou Sincronizar; o ícone ao lado busca o remoto. Subida recusada oferece forçar com `--force-with-lease`.
- **Commit:** "Corrigir o último commit" (amend); se o pre-commit recusar, a saída aparece e "Consertar com o agente" manda para ele.
- **Merge e rebase:** a faixa da operação em andamento tem Continuar, Abortar e Resolver com o agente; cada conflito abre bloco a bloco (o nosso, o deles, os dois) ou vai inteiro para um lado.
- **GitHub** (pelo `gh` já logado): o PR do branch com checks e revisão, Criar PR (formulário ou agente), Pronto para revisão e Juntar. No kanban, as tarefas de um projeto ganham a coluna GitHub com as issues e os PRs abertos; "Executar com agente" numa issue cria a worktree `issue-<n>-…` e deixa o pedido na barra.
- **Ajustes → Git:** as receitas que o agente da worktree recebe no commit e no PR, qual agente abre, assinar os commits e o editor externo.

**Na 0.9.5:** a MÊTIS instalada abre pelo Finder, pelo Launchpad e pelo Dock com o PATH do seu shell (antes, aberta assim, não achava o `uv`, o `claude` nem o `codex`).

**Na 0.9.4, uso diário:**

- **A MÊTIS de uso fica instalada** em `/Applications/MÊTIS.app`, montada de uma versão marcada (`scripts/instalar.sh`, ver [Instalar e atualizar](#instalar-e-atualizar)). Ela não recompila quando o código muda, então dá para usá-la o dia todo enquanto a MÊTIS é desenvolvida.
- **Atualizar:** a instalada procura versão nova a cada 6 horas e avisa no sino; Ajustes → Sobre atualiza num terminal à vista (ou `metis atualizar`). Os terminais abertos continuam; o núcleo passa para a versão nova quando você o reinicia.
- **A de desenvolvimento** (`scripts/dev.sh`) usa outros dados (`~/.harness-dev`) e outra porta, então as duas abrem juntas sem dividir terminais nem rodar as rotinas duas vezes.
- **Kanban:** arrastar cartão funciona na janela do app.
- **Codex avisa** quando termina (pelo `notify` dele, sem desligar o que você já tinha no `config.toml`), e o estado dele passa a "trabalhando" quando você manda uma mensagem.
- **Agente que saiu** mostra o código de saída.
- A lista de mudanças de cada versão está no [`CHANGELOG.md`](CHANGELOG.md).

**Na 0.9.3, terminal e navegação (paridade com o Orca):**

- **Divisão da tela por worktree.** Cada worktree guarda a própria divisão (e "fora dos projetos" também), e ela volta como estava ao reabrir a MÊTIS. Escolher uma worktree na barra lateral, ou uma aba dela, mostra a divisão de lá; as abas das outras worktrees ficam em cinza na barra de abas.
  - ⌘D divide à direita e ⌘⇧D para baixo, quantas vezes quiser; o painel novo ganha a aba mais nova da worktree que não está à vista, ou fica vazio com os botões de abrir.
  - Arraste uma aba para a borda de um painel para dividir ali, ou para o meio para trocar. Arraste a divisória para mudar o tamanho (dois cliques voltam ao meio).
  - ⌘⇧W tira o painel da divisão (a aba continua aberta); ⌘⌥ e as setas andam entre os painéis. Fechar uma aba tira o painel dela e o vizinho cresce.
- **Busca no terminal** (⌘F ou a lupa no cabeçalho): acende todos os achados, também no histórico de rolagem, com contagem, maiúsculas e regex. Enter vai para o próximo, ⇧Enter para o anterior, Esc fecha.
- **Comandos salvos** (⌘⇧K, ou pelo ⌘K; Ajustes → Comandos salvos): comandos do shell e prompts, para todos os projetos ou só um. O comando roda no shell em foco (ou no mais recente da worktree, ou abre um); o prompt vai para a barra de entrada, para revisar. Ficam em `~/.harness/comandos.json`.
- **Pular para** (⌘J): as abas pelas mais recentes (Enter volta para a anterior), as worktrees e as telas.
- **Atalhos remapeáveis** (Ajustes → Atalhos): Mudar grava a próxima tecla; um atalho de outra ação passa para esta e a outra fica sem (com aviso); os do macOS são recusados. O que você muda fica em `~/.harness/atalhos.json`, que também dá para editar à mão.
- **Busca nos Ajustes:** ⌘, já abre com o foco na busca, que entende português, inglês e espanhol ("shortcuts", "tema", "awake"…), abre a seção e acende a linha.
- **Tema do terminal** (Ajustes → Aparência): os temas do Ghostty (do Ghostty.app, da sua pasta de temas e do seu config), do Kitty (`~/.config/kitty`) e do Warp (`~/.warp/themes`), ou um tema colado em qualquer um dos três formatos. Os temas da interface também podem ser feitos por prompt ou importados do VS Code e do Obsidian. O **Ghostty Default Style Dark**, o tema do seu Orca, vem junto.

**Na 0.9.2, sessões, agentes e avisos (paridade com o Orca):**

- **Agentes sobrevivem a fechar o app.** O núcleo roda por conta própria: fechar, recarregar ou atualizar a janela não fecha os terminais, e as rotinas e automações seguem com a janela fechada (Mac acordado). Desligar de vez: Ajustes → Desligar a MÊTIS, ou `metis desligar`. Se o núcleo em execução for de outra versão, a tela oferece reiniciá-lo, e **os agentes seguem trabalhando** (desde a 1.18.0): os terminais moram no **guardião dos terminais**, um processo à parte que o núcleo reinicia sem derrubar, e a tela se religa a eles com o histórico; a mensagem da barra que esperava a vez sai depois do reinício. Se o guardião não estiver de pé, vale o de antes: os terminais fecham e voltam no mesmo lugar, as conversas do Claude e do Codex com o histórico (`--resume`) e os shells vazios; um agente no meio de uma resposta perde esse turno e a MÊTIS avisa.
- **Retomar uma conversa** (⌘K): o histórico do Claude e do Codex de todas as contas, com busca; retomar abre `claude --resume` ou `codex resume` na pasta certa.
- **Agente que saiu:** Reiniciar, ou Continuar a conversa. **Passar o trabalho** do Claude para o Codex (e o contrário), com o registro da conversa e as últimas mensagens.
- **Ajustes → Agentes e avisos:** modo de permissão das sessões novas por CLI (padrão, manual, auto, yolo), pastas dos projetos e worktrees como confiáveis, Mac acordado (nunca, com agente trabalhando, sempre), avisos do macOS e som quando o agente termina ou espera você, aprovações e erros. Os avisos do agente seguem os hooks do Claude Code: o `Stop` é "terminou" e o `Notification` (pedido de licença ou pergunta) é "espera você". O Codex não tem esses hooks e por enquanto não avisa.
- **Sino** na barra de título com os avisos não lidos (e no ícone do Dock); **Recursos** (memória e CPU por sessão); **Skills** (do usuário e do projeto); **scripts da worktree** por projeto (ao criar e antes de apagar).

**Na 0.9.1, os Quadros** (ícone de quadro na faixa): um quadro livre por projeto, como o Canvas do Obsidian, e é de fato um `.canvas` do Obsidian em `01-PROJETOS/<Projeto>/quadros/` no Brain, que abre lá também.

- Cartões: notas do Brain (título, tipo, status e resumo), sessões vivas do Claude, do Codex ou do shell (estado, últimas mensagens, campo para mandar mensagem e abrir o terminal), tarefas do kanban, links (abrem no navegador da MÊTIS, com modo de design para localhost), notas suas e grupos, ligados por setas com rótulo.
- Arraste uma nota do Brain para cima de uma sessão (ou ligue as duas): a sessão recebe o pedido de ler a nota e ela entra no mini-mapa daquela sessão.
- Editou no Obsidian? A MÊTIS percebe e recarrega; ela nunca grava por cima do que o Obsidian salvou depois.

**Na 0.9.0, as Automações (o "n8n da MÊTIS"):**

- **Canvas de passos** (ícone de fluxo na faixa): gatilho, Ferramenta, Agente, Condição, Aprovação, Brain e Esperar, ligados por setas, com notas no canvas. Cada automação é um YAML legível em `~/.harness/automacoes/`, com histórico num git local.
- **Rascunho e publicada sempre explícitos:** editar (pela tela, à mão ou por um agente) só mexe no rascunho; o motor só roda a publicada; voltar é publicar uma versão antiga. Detalhes mostra a diferença.
- **Ferramenta** chama a central de MCP direto, sem agente e sem gastar cota (Brain, kanban, lembrete, Slack, ClickUp…). Quem fala com outras pessoas pede a sua aprovação antes.
- **Agente** abre um terminal de verdade do Claude ou do Codex, pelo plano, só com as ferramentas liberadas no passo; o resultado volta pela ferramenta `saida` e é conferido contra o formato combinado (até 2 pedidos de correção).
- **Testar** roda o rascunho em **ensaio**: o que falaria com outras pessoas vai para a sua DM; dados fixados substituem a chamada; esperar vira 3 segundos.
- **Execuções** com entrada, saída, itens e tempo de cada passo; erro nunca calado (vermelho na tela e DM no Slack em produção), **Pedir conserto** (um Claude corrige o rascunho) e **Reexecutar daqui**.
- **Gatilhos:** manual, `metis rodar <automação>` e agendado (com a recuperação das rotinas para o Mac dormindo).
- Ficou para a 0.9.x: passo de Código, criar por frase, gatilhos por evento e por sondagem, troca de provedor por cota e as rotinas virando automações.

**Na 0.8.0, o Brain vivo:**

- **Busca por significado, local.** O modelo [potion-multilingual-128M](https://huggingface.co/minishlab/potion-multilingual-128M) (model2vec, ~260 MB em disco, roda só com numpy no Mac Intel e entende português) dá um vetor a cada registro do Brain. Precedentes passam a ser achados por significado e por palavra, juntos. O modelo só carrega no núcleo, quando precisa, e sai depois de 20 minutos parado; ele é lido direto do disco e soma poucos MB ao núcleo.
- **Antes de decidir:** `brain_conflitos` (MCP) e `metis brain conflitos "<decisão>"` mostram decisões parecidas do mesmo projeto (repetição ou contradição) e registros parecidos dos outros (precedente).
- **Sugestões entre projetos:** cada registro novo procura outros projetos com registros bem parecidos. Se houver, o Claude (Haiku, pelo plano, no máximo 25 por dia) julga se vale lá e já escreve a decisão. A sugestão aparece no painel Brain do projeto, em Hoje e no leitor de notas; **Aceitar** vira decisão aceita no projeto alvo pelo `brain.py registrar`, ligada à nota de origem (dá para editar título e resumo antes).
- **Fora da MÊTIS também:** `metis brain mcp` é um servidor MCP do Brain para o Claude Code e o Codex abertos em qualquer terminal (instalado como `metis-brain`), e `metis brain contexto` é o hook de início de sessão do `~/.claude/settings.json` com os precedentes e as sugestões do projeto da pasta. Nenhum dos dois carrega o modelo: usam os vetores já guardados e pedem ao núcleo o vetor de um texto livre quando a MÊTIS está aberta.
- **Mini-mapa** no canto de cada terminal de agente: o projeto em âmbar e as notas do Brain que a sessão viu (precedentes do início, leituras, buscas, conflitos) ou registrou. Clique abre a nota.
- **Janela de contexto** (aba Contexto do painel, ou clique em "contexto" na barra de status): o que ocupa o contexto do Claude em foco, por categoria (fixo da sessão, comandos, arquivos lidos, MCP, hooks…) e os itens que mais pesam, lidos do transcript.

**Na 0.7.2:** a barra de baixo (Ditar, Anexar) é a única entrada dos terminais do Claude e do Codex. O terminal fica só para ler: o que você digita ou cola nele vai para a barra, e a caixa de entrada vazia do Claude some atrás de um véu (a linha de modo, como "auto mode on", vai para o cabeçalho do terminal). Com a barra vazia, ↑↓, Enter, Esc, ⇧Tab e ⌃C vão para o agente, para escolher opções de menus e perguntas, confirmar e interromper. O shell segue um terminal normal.

**Na 0.7.1, o resto do OS pessoal:**

- **Captura rápida** (⌥Espaço de qualquer app, ou ⌘K → "Captura rápida"): uma caixinha por cima de tudo. "me lembra de pagar o boleto sexta 9h" vira lembrete no Slack; "tarefa revisar o PR no Personal Harness" vira linha nas Próximas ações do projeto; "tarefa…" ou "anota…" sem projeto vai para as Capturas do dia no Brain; o resto vai para o **Hermes**, o concierge, num terminal da MÊTIS, que age pela central de MCP.
- **Hermes**: agente novo, concierge da captura rápida.
- **Agente por descrição**: em "Novo agente", descreva numa frase e o Claude rascunha nome, papel, dor, cor e pasta; "Testar sem salvar" abre um terminal com o rascunho. Todo agente ganhou o campo "Qual dor resolve?".
- **Sprites animadas** por estado na barra lateral e nas abas: respira parado, balança trabalhando, "!" esperando você, pulinho ao concluir, treme no erro.
- **Estudo** (ícone de livro): Pomodoro (25/5, 50/10 ou 15/3) que continua ao trocar de tela, com o relógio na barra de título; cada foco vira uma linha em "📚 Estudo" na nota do dia do Brain. Placar com o piso de 20 minutos, a semana, a sequência e o aviso de dois dias seguidos sem estudar; botões para a Aurora e o Sócrates.

**Na 0.7.0, rotinas e Hoje:**

- **Rotinas**: um agente que abre sozinho num terminal na hora marcada, com um pedido como primeira mensagem (`claude "<pedido>"`, interativo e pelo plano). Dias da semana, hora, aviso no Slack (toca no iPhone) e janela de recuperação: se o Mac dormia na hora e acordou dentro dela, roda; depois, pula e fica registrado. Cada rotina é um `.md` em `~/.harness/rotinas/`.
- **Hoje** (ícone de casa): as rotinas do dia com o que rodou, pulou ou espera, o que está em andamento nos projetos do Brain, o que aguarda a sua aprovação e um lembrete rápido. À direita, todas as rotinas com a próxima execução e o editor (nome, agente, dias, hora, recuperação, pedido, aviso).
- Já vêm duas: **Check-in de estudo** com a Aurora (seg a sáb, 20h50, aviso no Slack, recupera até 21h50) e **Consolidação semanal do Brain** com a Alexandria (sexta, 22h10, recupera até o dia seguinte).

**Desde a 0.6:**

**Novo na 0.6, conectores e avisos:**

- **Central de MCP**: todo Claude e todo Codex aberto na MÊTIS já vem com o MCP "metis" (por `--mcp-config` no Claude e `mcp_servers` no Codex, com um token por terminal). Ele traz as ferramentas do Brain e do kanban (`brain_buscar`, `brain_ler`, `brain_precedentes`, `tarefas`, `tarefa_mover`, `tarefa_nova`, que desde a 1.1.3 cria a tarefa com descrição, prioridade e datas), o `lembrete` e as ferramentas de cada conta conectada, com o id da conta na frente.
- **Conectores** (ícone de tomada): **Slack** por um bot da MÊTIS em cada workspace (o passo a passo e o manifesto estão na tela; você cola o token do bot) e **ClickUp** pelo MCP oficial, com login no navegador. Várias contas por ferramenta; tokens no Keychain do Mac.
- **Lembretes**: `metis lembrete "pagar o boleto" sexta 9h` (ou "amanhã 14:30", "em 20 min", "13/11 9h") agenda a mensagem do bot na sua DM do Slack; o iPhone toca na hora, mesmo com o Mac dormindo. Os agentes fazem o mesmo pela ferramenta `lembrete`.
- **Aprovação**: mensagem para outras pessoas e escrita no ClickUp esperam o seu "Aprovar" num cartão que aparece em qualquer tela (dá para desligar por conta). Em 10 minutos sem resposta, a ação não acontece.
- **Atividade**: tudo o que os agentes fizeram pela central, com quem, o quê e o resultado.
- **Conectores por agente**: no editor de agentes, escolha quais contas cada um pode usar (todas, nenhuma ou algumas).

**Desde a 0.5:**

**Novo na 0.5, Brain e kanban:**

- **Grafo do Brain** (v0.5.1): sem nota aberta, o Brain mostra o grafo das notas, com uma nuvem por área do projeto (vinda do `area:` da nota) e as ligações entre projetos na cor de acento. Os nomes ficam escondidos e aparecem passando o mouse; o botão "Nomes" mostra os dos projetos. As forças ficam vivas, como no Obsidian: o grafo se acomoda animando, arrastar um nó puxa os vizinhos, e o painel "Forças" tem força de centro, repulsão, força e distância das ligações (guardados entre aberturas). Pinça aproxima, dois dedos andam, passar o mouse acende as ligações, clicar abre a nota; a busca acende as notas achadas. Filtros por tipo, "Precedentes entre projetos", "Notas sem ligação" e a legenda liga e desliga cada área.
- **Brain** (ícone de grafo na faixa, ou ⌘K → "Buscar no Brain"): busca por palavra em todo o vault, sem acento e por começo de palavra, com filtro por tipo (decisões, incidentes, aprendizados, entregas, projetos, conhecimento) e por projeto. A nota abre ao lado, com `[[links]]` clicáveis (link para nota que não existe fica tracejado), callouts, "Citada por" e "Abrir no Obsidian".
- **Kanban** (ícone de colunas, ou ⌘K → "Kanban de projetos"): os projetos de `01-PROJETOS` como cartões nas colunas Ideia, Planejando, Construindo, Em produção e Pausado. Arrastar grava `estagio:` na nota. O cartão abre as tarefas, que são as "Próximas ações" da nota, em Pendente, Em andamento, Em teste e Concluído. Arrastar troca a etiqueta na linha (`#em-andamento`, `#em-teste`) ou marca `[x]` com a data; "+ Adicionar" escreve uma linha nova.
- **Executar com agente**: numa tarefa, cria uma worktree com o nome dela, abre o Claude, põe a tarefa em "Em andamento" e deixa o pedido na barra de entrada para você revisar.
- **Precedentes v1**: toda sessão do Claude aberta na pasta de um projeto do Brain começa com decisões, incidentes, aprendizados e entregas de **outros** projetos que batem com as tarefas abertas. No painel da worktree, a aba **Brain** mostra o projeto, as tarefas abertas e os mesmos precedentes.
- **Para os agentes**: `metis brain buscar|ler|precedentes`, `metis tarefas` e `metis tarefa nova|mover`, em qualquer terminal da MÊTIS.

**Desde a 0.4:**

- **Navegador embutido**: abas de navegador ao lado dos terminais (botão de globo na barra lateral, ⌘K → "Abrir navegador", "Abrir" no painel Portas, `metis web <endereço>` em qualquer terminal, ou ⌘ + clique num link do terminal; com ⇧, abre no navegador do Mac). É o WebKit do macOS, com barra de endereço, voltar e avançar, recarregar, inspetor (devtools), aba anônima, downloads em `~/Downloads` e links `target=_blank` virando aba nova.
- **Modo de design**: botão Design na barra da aba (ou ⌘K → "Modo de design", que abre uma aba já no modo se nenhuma estiver em foco), realça o elemento sob o mouse; o clique manda para a barra de entrada do agente da worktree o seletor, o texto, o HTML, o estilo e, quando a página é React, Svelte ou Vue em desenvolvimento, o componente e o arquivo de origem. Esc sai.
- **Sprites por prompt**: na tela de Agentes, o estúdio da sprite ao lado do formulário: palco, galeria de rascunhos e chat. Você descreve (com imagens de referência, se quiser), o GPT pinta pelo Codex no estilo de League of Legends (arte pintada, a partir do modelo do Pedro) e a MÊTIS tira o fundo e enquadra em 640 × 640. As **poses dos estados** saem da sprite atual, num desenho só, e a Casa troca a pose conforme o estado. Os **efeitos vivos** (raios, aura, faíscas e brilho, na cor e na força escolhidas) são desenhados pela tela em volta da sprite e se mexem no parado, sem gastar desenho. `metis sprites repintar` passa as sprites antigas em pixel art para o estilo novo, e `metis sprites poses` pinta as poses de vários agentes de uma vez. Todo agente é **greco-romano** por padrão; sem sprite escolhida, ganha um busto greco-romano gerado do nome.
- O app escolhe uma porta livre para o núcleo e o núcleo se encerra se o app morrer, então recompilar ou travar não deixa a MÊTIS "sem núcleo".

**Desde a 0.3, para programar:**

- **Projetos e worktrees**: a barra lateral é organizada por projeto (repositório git), depois as worktrees, depois os terminais de cada uma. Cria worktree com branch novo (em `~/orca/workspaces/<repo>/<nome>`, a mesma pasta do Orca, copiando o `.env`) e já abre o Claude nela. Apagar avisa se há terminal aberto ou mudança sem commit, e nunca apaga um branch com commits que não foram juntados.
- **Painel da worktree** (⌘⇧B): **Mudanças** (marcar, desmarcar, commit, pull e push), **Arquivos** (árvore com as cores do git) e **Portas** (os servidores que os terminais subiram, com um clique para abrir).
- **Revisão com notas**: o diff de cada arquivo abre numa aba; uma nota por linha, e "Mandar ao agente" junta todas na barra de entrada do agente da worktree.
- **Commit pelo agente**: "Pedir ao agente" manda o agente da worktree escrever a mensagem e commitar, no terminal dele (se não houver agente aberto, abre um Claude).
- **Visualizadores**: Markdown, imagem, PDF, CSV, áudio, vídeo, HTML (sem scripts) e código. ⌘P abre qualquer arquivo da worktree.
- **Agentes em arquivo**: cada agente é um `.md` em `~/.harness/agentes/` (nome, descrição, CLI, modelo, conta, pasta, cor, argumentos extras, variáveis de ambiente e o papel; na outra CLI, o comando). A tela de Agentes edita tudo, inclusive a sprite (PNG pintado, com fundo transparente). Desde a v1.6.0 a MÊTIS não importa mais do Maestri: o importado antes (`origem: maestri:<id>`) só conta se foi migrado, isto é, se a `origem` ficou vazia e o arquivo guarda `migrado: maestri:<id>`; sem isso ele não aparece nem abre. Para trazer um da lixeira (`~/.harness/agentes/.lixeira/`), mova o `.md` de volta e faça essa troca. O papel vai como `--append-system-prompt` no Claude e `developer_instructions` no Codex.

**Desde a 0.2:**

- **Claude Code e Codex de verdade em terminais**, com a sua conta, do mesmo jeito que no seu terminal. Também abre shell comum. A MÊTIS não lê nem guarda login.
- **Abas, tela dividida (em árvore, por worktree, desde a 0.9.3) e terminal flutuante** (⌃\`). Os terminais ficam vivos ao trocar de aba, dividir ou abrir os Ajustes.
- **Salto rápido** (⌘K): pula para um terminal, abre um novo, divide a tela, troca de conta ou de tema.
- **Barra de entrada** embaixo dos terminais: escreva com calma, revise e mande para o terminal em foco (⏎ envia, ⌥⏎ só cola).
- **Ditado com o microfone**: o botão Ditar vira uma onda sonora ao vivo enquanto grava; ao parar, o Whisper transcreve no próprio Mac (sem internet, sem custo) e o texto cai na barra para revisar.
- **Anexos**: o botão Anexar ou arrastar arquivos do Finder. Solto num terminal, o caminho vai direto para ele; solto na barra, vira anexo com prévia (v1.7.0: miniatura, quadro do vídeo, primeira página do PDF ou ícone com nome e tamanho, e o × para tirar) e o caminho vai junto com o texto no envio. A prévia sai do núcleo (`/anexos/miniatura`: Pillow para imagem, QuickLook do Mac para o resto, guardada em `~/.harness/cache/miniaturas`).
- **Modelo e força da conversa** (v1.7.0): os botões da barra trocam o modelo e a força do Claude e do Codex só para aquela conversa. O núcleo reabre a mesma conversa com `--resume <id> --model --effort` (Claude) ou `resume <id> -m -c model_reasoning_effort=` (Codex); a lista do Codex vem do `models_cache.json` da conta.
- **Versão específica do modelo**: o seletor lista cada versão que a CLI oferece para a sua conta (Opus 5.6, Opus 5.5…), agrupada por família, e o nome geral (“Opus, sempre a mais nova”) continua valendo. A lista do Claude vem da própria CLI (pedido `initialize`, cerca de 1 s, sem gastar resposta), fica em `~/.harness/cache/modelos-claude.json` e se renova quando o Claude Code se atualiza, a cada 6 horas ou por **Atualizar a lista**; a do Codex é o `models_cache.json` dele. A força mostra só o que a versão aceita. O botão mostra a versão em uso, a que a CLI informa. Uma versão indisponível não entra (a conversa fica como está, com o motivo), a tarefa da coluna Auto não começa com ela, e a barra avisa se quem responde não é a versão escolhida: a CLI troca uma aposentada pela mais nova sem dizer nada. Vale também no Rodar sozinha, no lote, no editor de agentes e nas automações. Rotas `GET /sessions/{id}/modelos` e `GET /modelos/{cli}`.
- **Contas e uso**: várias contas do Claude Code e do Codex, cada uma na própria pasta (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`). Troca pelos Ajustes, pelo ⌘K ou com `metis switch`. A barra de status mostra as janelas de 5 horas e 7 dias da conta em uso de cada plano, em destaque a partir de 80%.
- **Status do agente** (trabalhando, esperando você) vindo dos hooks do Claude Code, e o contexto da sessão em foco.
- **Ajustes**: contas e uso, aparência (Drácula azul, Grafite, Claro), voz e atalhos.

As outras telas do protótipo aparecem na faixa de ícones e mostram em que versão chegam.

O projeto do Brain de uma pasta vem do `diretorio:` no frontmatter da nota do projeto (o mesmo vínculo do `brain.py`); uma worktree conta como o repositório principal dela.

## Comando `metis`

Dentro dos terminais do app (e em `core/` com `uv run metis`):

```sh
metis contas                       # contas de cada CLI e qual está em uso
metis switch codex pessoal         # as próximas sessões do Codex usam a conta "pessoal"
metis login claude trabalho        # cria a conta e abre o login oficial do Claude Code nela
metis web 5173                     # abre uma aba do navegador da MÊTIS
metis brain buscar webhook guru    # busca no Brain (--tipo decisao, --projeto "Nome")
metis brain ler "Título da nota"   # mostra a nota e quem cita ela
metis brain precedentes            # registros de outros projetos parecidos com o desta pasta
metis brain conflitos "Webhook passa por fila"  # antes de decidir: repetição, contradição, precedente
metis brain sugestoes              # sugestões de precedente esperando você neste projeto
metis brain mcp                    # servidor MCP do Brain por stdio (sessões fora da MÊTIS)
metis brain contexto               # hook SessionStart fora da MÊTIS (lê o JSON do Claude no stdin)
metis sessoes                      # terminais abertos, com o id (--json para agentes)
metis sessao ler 6d57ea05          # o fim do terminal ou as últimas mensagens do agente
metis sessao escrever 6d57ea05 "oi" # manda para o terminal, como a barra de baixo
metis desligar                     # desliga a MÊTIS de vez (fechar a janela não desliga)
metis automacoes                   # as automações, com estado e a última execução
metis rodar "Briefing da manhã"    # roda a versão publicada agora
metis tarefas                      # Próximas ações do projeto desta pasta, com o id
metis tarefa mover 4ea9e8ea em-teste
metis worktree nova personal-harness corrige-login  # worktree nova (--base, --sem-env)
metis worktree nova personal-harness --branch origin/ajuste  # a partir de um branch que já existe (ou --commit <sha>)
metis agente codex "rode os testes" # abre outro agente num terminal (claude, codex ou um agente salvo)
metis notion ver                   # os projetos ligados ao Notion, com a última volta e o erro, se houver
metis notion ligar "Projeto" --conta notion-pessoal --pagina <id> --banco <id> --visao <id> --contexto "Seller Pro"
metis notion desligar "Projeto"    # para de sincronizar; as tarefas ficam dos dois lados
metis versao                       # a versão em uso e se há uma nova
metis atualizar                    # instala a versão nova neste terminal (ou: metis atualizar v0.9.4)
metis lancar                       # lança a versão nova: main verde, versão, CHANGELOG, tag e push (--simular só mostra)
```

O nome antigo, `harness`, continua funcionando como apelido. Os dados seguem em `~/.harness`.

## Instalar e atualizar

Precisa do macOS 26, do `uv` e do Swift 6.2 ou mais novo (o Xcode, ou o Xcode Command Line Tools).

```sh
./scripts/instalar.sh           # a versão marcada mais nova (a maior tag v*)
./scripts/instalar.sh v0.9.4    # uma versão específica (também serve para voltar)
```

- Cada versão vira uma cópia em `~/.harness/versoes/<versão>`, com o núcleo dela; o app vai para `/Applications/MÊTIS.app`. Ficam as duas cópias mais novas (e qualquer uma cujo núcleo ainda esteja rodando).
- A primeira instalação compila o app inteiro e demora alguns minutos num Mac Intel; as seguintes reaproveitam o cache em `~/.harness/build/swift`.
- **Voltar para uma versão de antes da 2.0.0** (`instalar.sh v1.21.3`): se a cópia dela já está montada, é só a troca. Senão, o instalador daquela versão compila o app antigo, e aí ele precisa de Node 22+ e Rust.
- Os dados (agentes, rotinas, automações, contas, conectores) seguem em `~/.harness`, de qualquer versão.
- A versão nova vem sempre do repositório principal (gravado em `~/.harness/repositorio`), mesmo que o script rode de uma worktree.
- **Lançar** (criar a versão que a instalada vai oferecer): `metis lancar`, ou sozinho no fim de um lote da coluna Auto no repositório da MÊTIS. Confere o main, propõe a versão pelos commits desde a última tag, escreve a versão nos arquivos e a entrada do `CHANGELOG.md` (a que a tarefa já escreveu fica), roda a suíte do núcleo, cria a tag e faz o push. Com o push bloqueado, o sino mostra **Publicar vX**. `metis lancar --simular` mostra o que faria.
- **Entrar sozinha (A4):** a versão nova, depois de preparada e testada em segundo plano, entra sozinha quando ninguém trabalha há 5 minutos (nenhum agente trabalhando, nenhum lote, tarefa da coluna Auto ou automação rodando e nada digitado; o tempo muda em Ajustes → Sobre), ao abrir a MÊTIS ou pelo **Atualizar agora** do sino e de Ajustes → Sobre. Uma tela cobre a janela com o passo e "O que há de novo" (do `CHANGELOG.md`); um ajudante troca o app, reinicia o núcleo com os terminais vivos e abre a janela nova, sem ⌘Q. Se o núcleo novo não responder em 60 s, a MÊTIS volta sozinha para a anterior e avisa. **Voltar para vY** em Ajustes → Sobre faz a mesma troca para a anterior, cujo app fica guardado.
- Depois de instalar à mão ou pelo terminal (`metis atualizar`): feche a MÊTIS (⌘Q) e abra de novo. Os terminais continuam; quando quiser, a janela oferece reiniciar o núcleo para a versão nova, e os agentes seguem trabalhando no guardião dos terminais. O guardião só troca de versão quando não há terminal aberto, ou no próximo login.

## Desenvolver

```sh
./scripts/dev.sh        # compila e abre a "MÊTIS Dev" deste repositório
```

A MÊTIS Dev tem outro nome e outro identificador, então abre ao lado da de uso. Ela usa `~/.harness-dev` (os modelos são os da de uso, por link, e os agentes vêm copiados na primeira vez; as rotinas não) e a porta 47840, e deixa o ⌥Espaço para a de uso. Para abrir os dados de uso de propósito: `HARNESS_HOME=~/.harness ./scripts/dev.sh`.

Testes do núcleo e do app:

```sh
cd core && uv run pytest
cd mac && swift test
```

As fotos do app num núcleo isolado e as provas do terminal estão em [`mac/README.md`](mac/README.md).

## Como funciona

```
mac/ (Swift: SwiftUI + SwiftTerm)  ──HTTP/WebSocket em 127.0.0.1──►  core/ (Python, FastAPI)
                                                                     │  PTY por sessão
                                                                     ▼
                                                       claude --settings {statusLine + hooks}
                                                                     │  relay.sh (curl + token)
                                                                     └──► núcleo: contexto, cota, status
                                                       codex app-server ──► cota do Codex (a cada 3 min)
                                                       Whisper local    ──► ditado (WAV 16 kHz)
```

- O núcleo roda por conta própria (desde a 0.9.2): a janela se liga a ele pelo `~/.harness/runtime.json` e não o derruba ao fechar. A saída dele fica em `~/.harness/nucleo.log`.
- Os terminais moram no **guardião dos terminais** (desde a 1.18.0, `core/src/harness_core/guardiao.py`): um processo pequeno, solto do núcleo, que só segura os PTYs e fala com o núcleo por `~/.harness/guardiao.sock` (protocolo com versão, chave em `~/.harness/guardiao.chave`, saída em `~/.harness/guardiao.log`). O núcleo reinicia e se religa aos terminais vivos; desligar a MÊTIS de vez fecha os terminais e o guardião. `HARNESS_GUARDIAO=0` faz o núcleo abrir os terminais dentro dele, como antes. Estado em `GET /sistema/guardiao`.
- Cada sessão do Claude recebe um `--settings` com a statusline e os hooks apontando para o núcleo. Esse `--settings` tem precedência sobre `~/.claude/settings.json`, então o Orca e o seu Claude Code de sempre não são afetados.
- O núcleo só escuta em `127.0.0.1` e exige um token novo a cada execução.
- Variáveis do Orca, marcadores da sessão que abriu o núcleo e o Python do próprio núcleo não passam para os agentes.
- Cada conta é uma pasta de configuração. A conta "padrão" usa o `~/.claude` e o `~/.codex` de sempre.
- O modelo de voz (Whisper "small", cerca de 460 MB) e o de significado (potion-multilingual-128M em float16, cerca de 260 MB) ficam em `~/.harness/modelos`; os anexos, em `~/.harness/anexos`.
- As sugestões de precedente ficam em `~/.harness/sugestoes.db`; os vetores, no `brain.db` (cache, refeito do vault). Na primeira vez, o núcleo marca todos os registros que já existem como vistos: só os novos são julgados.

## Estrutura

```
core/    núcleo em Python (uv): sessões, PTY, relay, API
mac/     o app de Mac em Swift (SwiftPM), os testes e as provas dele
docs/    mapa, design e paridade com o Orca
scripts/ instalar.sh (MÊTIS de uso) e dev.sh (desenvolvimento)
```
