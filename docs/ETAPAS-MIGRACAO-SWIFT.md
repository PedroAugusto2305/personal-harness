# Etapas de execução da migração para Swift

> **Encerrado na v2.0.0 (2026-12-29):** a etapa 10 (a troca) foi feita. O texto abaixo é o plano como foi seguido.

> Guia para montar os lotes da coluna Auto na ordem certa. O plano completo é o [`MIGRACAO-SWIFT.md`](MIGRACAO-SWIFT.md).
> **Atualizado em:** 2026-12-09. As 20 tarefas já estão no kanban do Personal Harness, na coluna Pendente, nesta ordem.
> **Situação (2026-12-10):** a etapa 1 foi integrada no lote a0138050 (v1.17.0). A F0 passou nos seis critérios da seção 6.1 ([`F0-PROVA-SWIFT.md`](F0-PROVA-SWIFT.md)), com o critério 5 (revisão) aprovado pelo Pedro; a etapa 4 ainda espera a aprovação dele da F0 inteira.

## Como montar cada etapa

1. Filtre o kanban pelo rótulo da etapa (`etapa-01`, `etapa-02`, …) e escolha todos os cartões dela.
2. **Etapa com duas tarefas ou mais:** mande as tarefas juntas como um lote da coluna Auto.
3. **Etapa de uma tarefa só:** mande a tarefa sozinha para a coluna Auto, porque o lote pede pelo menos duas.
4. **Só comece uma etapa quando a anterior estiver no main** e a condição da coluna "Começa quando" estiver cumprida.

**Por que não dá para juntar etapas:** no lote, todas as tarefas saem do mesmo ponto do main, e o main só anda quando o lote termina. Uma tarefa não enxerga o código de outra do mesmo lote, então tarefas que dependem uma da outra ficam em etapas diferentes.

Cada cartão também traz, no topo da descrição, a linha **Ordem** com a etapa, com quem roda junto e quando começa.

## Etapas

| Etapa | Rótulo | Tarefas (id) | Como rodar | Começa quando |
|---|---|---|---|---|
| 1 | `etapa-01` | A1 Lançar versão nova sem passos manuais (`c43ec0ce`) · A2 Reabrir as conversas depois de reiniciar o núcleo (`90117716`) · F0 Provar a MÊTIS em Swift (`8c3daaa6`) | lote de 3 | agora |
| 2 | `etapa-02` | A3 Preparar a versão nova em segundo plano (`3d50fc95`) · A5 Separar o guardião dos terminais (`3ebdd2a8`) | lote de 2 | a etapa 1 estiver no main |
| 3 | `etapa-03` | A4 Aplicar a versão nova sozinha com tela de novidades (`1ca2397d`) | sozinha | a etapa 2 estiver no main |
| 4 | `etapa-04` | F1 Montar a base da MÊTIS nova em Swift (`76269278`) | sozinha | o Pedro aprovar a F0 nos critérios da seção 6.1 do plano e a etapa 3 estiver no main |
| 5 | `etapa-05` | F2 Terminais com SwiftTerm (`22e36179`) · F2 Navegador embutido (`a32f0a40`) | lote de 2 | a etapa 4 estiver no main |
| 6 | `etapa-06` | F2 Barra de entrada, barra de status e conversa (`53fbf996`) | sozinha | a etapa 5 estiver no main |
| 7 | `etapa-07` | F3 Início e Entrada (`39e9759f`) · F3 Kanban e ⌘K (`0d19014a`) · F3 Projetos, Git e Artefatos (`13eab347`) · F3 Conectores e Ajustes (`1ae077a8`) | lote de 4 | a etapa 6 estiver no main e os terminais do app novo estiverem no uso diário há uma semana |
| 8 | `etapa-08` | Corte: a MÊTIS atual passa a receber só correções (`ee13c23f`) | sozinha | a etapa 7 estiver no main |
| 9 | `etapa-09` | F4 Agentes, Templo e efeitos vivos (`32e3ffbd`) · F4 Estudo (`da41c0d6`) · F4 Brain (`22adff5d`) · F4 Quadros e Automações (`3005aa79`) | lote de 4 | o corte (etapa 8) estiver aplicado |
| 10 | `etapa-10` | F5 Trocar a MÊTIS atual pelo app em Swift (`77b24a9d`) | sozinha | a etapa 9 estiver no main e toda linha das tabelas 9.1 e 9.2 do plano estiver pronta ou descartada |

## Pontos de decisão do Pedro

- **Depois da etapa 1:** aprovar ou não a F0. Se ela não passar nos critérios da seção 6.1, a recomendação muda para não migrar (opção D do plano). As etapas 1 a 3 valem mesmo assim, porque melhoram a MÊTIS atual, e as tarefas da etapa 4 em diante deixam de fazer sentido (só o Pedro exclui tarefa, pela janela).
- **Antes da etapa 7:** confirmar uma semana com os terminais do app novo no uso diário.
- **Na etapa 8:** confirmar o conjunto de telas do corte (pergunta 2 da seção 8 do plano).
- **Antes da etapa 10:** conferir que toda linha das tabelas 9.1 e 9.2 está pronta ou descartada.

## Alternativa: antecipar o corte

Pela dependência, o corte só precisa de Terminais, Navegador, Início e Kanban prontos. Se o Pedro quiser parar antes de fazer tela nova em dobro, a ordem pode ficar assim:

| Etapa | Tarefas | Como rodar |
|---|---|---|
| 7 | Início e Entrada · Kanban e ⌘K | lote de 2 |
| 8 | Corte | sozinha |
| 9 | Projetos, Git e Artefatos · Conectores e Ajustes · Agentes · Estudo · Brain · Quadros e Automações | lote de 6 |
| 10 | Troca (F5) | sozinha |

Nesse caso, troque os rótulos `etapa-07`, `etapa-08` e `etapa-09` dos cartões e a linha **Ordem** das descrições.
