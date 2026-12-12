// Formatos que o núcleo (core/src/harness_core) devolve e publica.

export type Provider = "claude" | "codex";
export type SessionKind = Provider | "shell";
export type SessionStatus = "starting" | "running" | "working" | "waiting" | "exited";

export interface RateWindow {
  used_pct: number;
  resets_at: number | null;
}

export type RateLimits = Partial<Record<"five_hour" | "seven_day", RateWindow>>;

export interface Statusline {
  model: string | null;
  cwd: string | null;
  context: { used_pct: number | null; size: number | null; used_tokens: number | null };
  cost_usd: number | null;
  rate_limits: RateLimits;
  transcript?: string | null;
  /** Id da conversa no Claude (para continuar depois de sair). */
  session_id?: string | null;
  /** v1.7.0: id do modelo (claude-opus-5-5) e a força atual, quando o modelo tem força. */
  model_id?: string | null;
  effort?: string | null;
}

export interface Session {
  /** v0.9.8: processo pausado (SIGSTOP) por estar parado há muito tempo; acorda ao focar ou escrever. */
  hibernando?: boolean;
  /** v0.9.8: "pergunta" (Notification) ou "terminou" (Stop) e desde quando. */
  atencao?: "pergunta" | "terminou" | null;
  status_desde?: number;
  id: string;
  kind: SessionKind;
  title: string;
  cwd: string;
  created_at: number;
  account: string | null;
  tag: string | null;
  agent: string | null;
  ports: number[];
  status: SessionStatus;
  statusline: Statusline | null;
  exit_code: number | null;
  pid: number | null;
  /** v1.7.0: modelo e força escolhidos para esta conversa (null é o padrão da CLI). */
  modelo?: string | null;
  esforco?: string | null;
  /** A2: voltou depois de o núcleo reiniciar ("conversa", "nova", "shell") ou voltou sem o turno
   *  que estava no meio ("interrompida"); null quando nasceu neste núcleo. */
  reaberta?: "conversa" | "nova" | "shell" | "interrompida" | null;
  /** F2: o app em que o terminal está aberto agora ("janela" é este; "nativa" é a MÊTIS nativa). */
  dono?: "janela" | "nativa" | null;
}

/** v1.7.0: o tipo de um anexo, pela extensão (o núcleo e a barra usam os mesmos nomes). */
export type AttachmentKind = "imagem" | "video" | "audio" | "pdf" | "planilha" | "apresentacao" | "documento" | "compactado" | "codigo" | "arquivo";

/** v1.7.0: um anexo da barra ou da mensagem enviada: o caminho que o agente recebe e o que se mostra. */
export interface AttachmentInfo {
  caminho: string;
  nome: string;
  tamanho: number | null;
  tipo: AttachmentKind;
}

/** v1.7.0: um modelo que a barra oferece, com as forças que ele aceita. */
export interface ModelOption {
  id: string;
  nome: string;
  esforcos: string[];
  esforco_padrao: string | null;
}

/** v1.7.0: modelos e forças da conversa, o padrão da CLI (ou do agente) e o escolhido. */
export interface SessionModels {
  cli: "claude" | "codex";
  modelos: ModelOption[];
  esforcos: string[];
  padrao: { modelo: string | null; esforco: string | null; do_agente?: boolean };
  atual: { modelo: string | null; esforco: string | null };
}

export interface Account {
  id: string;
  name: string;
  dir: string | null;
  active: boolean;
}

export type Accounts = Record<Provider, { active: string; accounts: Account[] }>;

/** Limites do plano de uma conta. O Codex informa também o plano. */
export type AccountLimits = RateLimits & { plan?: string; updated_at?: number };

/** Uso por provedor e por conta (id da conta → limites). */
export type Usage = Record<Provider, Record<string, AccountLimits>>;

export interface VoiceStatus {
  model: string;
  state: "idle" | "loading" | "ready" | "error";
  error: string | null;
}

export interface Project {
  id: string;
  name: string;
  path: string;
}

export interface Worktree {
  path: string;
  head: string | null;
  branch: string | null;
  detached: boolean;
  locked: boolean;
  prunable: boolean;
  main: boolean;
  changes: number;
  ahead: number;
  behind: number;
  missing: boolean;
}

export interface GitFile {
  path: string;
  orig: string | null;
  x: string;
  y: string;
  staged: boolean;
  unstaged: boolean;
  untracked: boolean;
  conflict: boolean;
}

export interface GitStatus {
  branch: string | null;
  head: string | null;
  upstream: string | null;
  ahead: number;
  behind: number;
  files: GitFile[];
  /** v0.9.6: operação em andamento (merge, rebase…) e o último commit (subiu = já está no upstream). */
  operacao?: "merge" | "rebase" | "cherry-pick" | "revert" | null;
  ultimo_commit?: { sha: string; assunto: string; subiu: boolean } | null;
}

export interface Agent {
  id: string;
  name: string;
  description: string;
  /** "outra" (v0.9.8): qualquer CLI de agente (opencode, aider…), pelo `command`. */
  cli: Provider | "outra";
  /** v0.9.8: argumentos extras (sintaxe de shell), variáveis (CHAVE=valor por linha) e o comando da outra CLI. */
  args?: string;
  env?: string;
  command?: string;
  model: string;
  account: string;
  folder: string;
  color: string;
  /** "maestri:<id>" só nos importados e não migrados, que o núcleo não manda mais (v1.6.0). */
  origin: string;
  /** v1.6.0: de onde veio o agente migrado do Maestri ("maestri:<id>"); vazio nos criados na MÊTIS. */
  migrated?: string;
  prompt: string;
  sprite: boolean;
  /** v0.9.9: quadros do movimento parado (0 = só a sprite parada). */
  sprite_frames?: number;
  /** v1.12.0: os estados com pose pintada própria (working, waiting, sleeping, done, error). */
  poses?: string[];
  /** v1.13.0: os efeitos vivos que a tela desenha em volta da sprite, a cor deles ("" = automática) e a força. */
  effects?: string[];
  effect_color?: string;
  effect_strength?: "suave" | "normal" | "forte";
  updated_at: number;
  /** Contas de conector liberadas pela central: "" = todas; "nenhum" = nenhuma; senão ids separados por vírgula. */
  connectors: string;
  pain: string;
  /** v1.5.0: o de estudo, aberto pela tela de Agentes, abre a conversa no Estudo; sem o campo (núcleo antigo), trabalho. */
  tipo?: AgentType;
}

export type AgentType = "trabalho" | "estudo";

export interface SpriteJob {
  id: string;
  prompt: string;
  base: string | null;
  /** v0.9.9: quadros do movimento parado gerados (0 = só a sprite parada). */
  frames?: number;
  status: "running" | "done" | "error";
  error: string | null;
  note: string;
  created_at: number;
  finished_at: number | null;
  /** v1.12.0: o agente do rascunho, o ajuste da sprite atual dele, as referências anexadas e
   * quando o GPT começou (null = na fila, esperando a vez). */
  agent?: string | null;
  name?: string;
  from_agent?: boolean;
  refs?: number;
  started_at?: number | null;
  /** "sprite" (rascunho de sprite) ou "poses" (a folha das poses dos estados de um agente). */
  kind?: "sprite" | "poses";
}

export type AgentDraft = Pick<Agent, "name" | "description" | "pain" | "cli" | "model" | "account" | "folder" | "color" | "connectors" | "prompt" | "args" | "env" | "command" | "tipo">;

export interface TextFile {
  path: string;
  size: number;
  binary: boolean;
  truncated: boolean;
  text: string;
  mime: string;
  /** v0.9.7: sha256 do arquivo inteiro (o editor só grava se ninguém mudou desde que abriu). */
  hash?: string;
  mtime?: number;
  /** v1.0.0: false quando o arquivo não está em UTF-8 (o editor abre só para leitura). */
  utf8?: boolean;
}

/** Nota numa linha do diff, que vai em lote para o agente. */
export interface ReviewNote {
  id: string;
  file: string;
  line: number;
  side: "old" | "new";
  code: string;
  text: string;
}

/** v1.16.0: o aviso do Mac no padrão de `avisos.py` do núcleo. */
export interface MacNoticeText {
  titulo: string;
  subtitulo: string;
  texto: string;
}

/** v1.17.0: o último lançamento da MÊTIS (`metis lancar` ou o fim de um lote; `lancar.py` no núcleo). */
export interface Lancamento {
  /** lancando, publicar (pronta, falta o push), publicada, erro ou nada (nenhum commit pede versão). */
  estado?: "lancando" | "publicar" | "publicada" | "erro" | "nada";
  versao?: string;
  anterior?: string;
  titulo?: string;
  passo?: string;
  origem?: "mao" | "lote";
  erro?: string;
  push_erro?: string;
  log?: string;
  /** Só no `GET /sistema/lancamento`: há um lançamento rodando agora. */
  rodando?: boolean;
}

/** v1.18.0 (A3): a preparação da versão nova em segundo plano (montar a cópia e testar o núcleo). */
export interface Preparo {
  versao?: string;
  /** preparando, pronta (montada e testada: atualizar não espera build) ou erro (não é oferecida). */
  estado?: "preparando" | "pronta" | "erro";
  passo?: string;
  erro?: string;
  log?: string;
  inicio?: number;
  fim?: number;
}

/** A4: uma entrada do CHANGELOG.md entre a versão em uso e a nova ("O que há de novo"). */
export interface Novidade {
  versao: string;
  titulo: string;
  /** O texto da entrada em Markdown, como está no CHANGELOG.md. */
  texto: string;
}

/** A4: a troca de versão que o ajudante faz (`<dados>/aplicar.json`, `GET /sistema/aplicar`). */
export interface Aplicar {
  /** aplicando (o ajudante trabalhando), aplicada, voltou (o núcleo novo não subiu) ou parou (no meio). */
  estado?: "aplicando" | "aplicada" | "voltou" | "parou";
  /** preparando, trocando, reiniciando, religando, abrindo (a janela fecha sozinha), voltando, pronta. */
  passo?: string;
  gatilho?: "ocioso" | "abertura" | "agora" | "voltar";
  de?: string;
  para?: string;
  /** Voltando de propósito para uma versão mais velha (sem novidades). */
  voltar?: boolean;
  erro?: string;
  visto?: boolean;
  novidades?: Novidade[];
  inicio?: number;
  fim?: number;
  log?: string;
  /** O pid da janela que o ajudante espera fechar (0: nenhuma). */
  janela?: number;
  /** Só no GET: um ajudante está trabalhando agora. */
  rodando?: boolean;
  /** Só no GET: os minutos sem atividade que contam (0: só ao abrir ou no Atualizar agora). */
  ocioso_min?: number;
  /** Só no GET: o que segura a aplicação sozinha agora. */
  segura?: string[];
}

/** A4: a resposta do `POST /sistema/aplicar`. */
export interface AplicarResposta {
  aplicando: boolean;
  versao?: string | null;
  /** O que segurou (vazio quando começou). */
  motivos: string[];
  aplicar?: Aplicar;
}

export type CoreEvent =
  | { type: "aplicar"; aplicar: Aplicar }
  | { type: "hello"; version?: string; sessions: Session[]; usage: Usage; accounts: Accounts; projects: Project[]; agents: Agent[] }
  | { type: "prefs"; prefs: Prefs }
  | { type: "comandos" }
  | { type: "session.hibernate"; id: string; hibernando: boolean }
  | { type: "session.dono"; id: string; dono: "janela" | "nativa" | null }
  | { type: "atualizacao"; nova: string; versao: string }
  | { type: "preparo"; preparo: Preparo }
  | { type: "lancamento"; lancamento: Lancamento }
  | { type: "atalhos" }
  | { type: "awake"; ativo: boolean }
  | { type: "session.created"; session: Session }
  | { type: "session.closed"; id: string }
  | { type: "session.status"; id: string; status: SessionStatus; exit_code?: number | null; atencao?: "pergunta" | "terminou" | null; status_desde?: number }
  | { type: "session.statusline"; id: string; statusline: Statusline }
  /** v1.16.0: `aviso` é o aviso do Mac pronto no núcleo (título, subtítulo com a sessão de origem, corpo). */
  | { type: "session.hook"; id: string; name: string; message?: string | null; aviso?: MacNoticeText }
  | { type: "usage"; usage: Usage }
  | { type: "accounts"; accounts: Accounts }
  | { type: "projects"; projects: Project[] }
  | { type: "worktrees"; project: string }
  | { type: "agents"; agents: Agent[] }
  | { type: "ports"; ports: Record<string, number[]> }
  | { type: "open-web"; url: string; cwd: string | null }
  | ({ type: "browser.command" } & BrowserCommand)
  | { type: "navegador.perfis" }
  | { type: "barra"; barra: SidebarState }
  | { type: "session.renamed"; id: string; title: string }
  | { type: "temas-app" }
  | { type: "activity.event"; item: AgentEvent }
  | ({ type: "kanban.auto" } & AutoQueueView)
  | ({ type: "kanban.lotes" } & LotesView)
  | { type: "estudo.mudou" }
  | { type: "notebooklm"; status: Omit<NotebookStatus, "caderno"> }
  | { type: "notebooklm.caderno"; caderno: StudyNotebookChoice }
  | { type: "estudo.agente"; agente: string }
  | { type: "codigo.grafo"; root: string; status: string; detalhe?: string }
  | { type: "brain.changed"; project: string }
  | { type: "kanban.tarefa"; project: string; task: string }
  | { type: "connectors"; accounts: ConnectorAccount[] }
  | { type: "approval"; approval: Approval; aviso?: MacNoticeText }
  | { type: "approval.done"; id: string }
  | { type: "activity"; item: ActivityItem }
  | { type: "connector.error"; account: string; error: string }
  | { type: "routines"; routines: Routine[] }
  | { type: "routine.run"; routine: Routine; run: RoutineRun; session?: string }
  | { type: "study"; summary: StudySummary }
  | { type: "suggestions"; created?: number[]; decided?: number }
  | { type: "brain.session"; session: string }
  | { type: "brain.error"; error: string }
  | { type: "automation.run"; run: number; automation: string; status: AutoRunStatus; mode: AutoMode; error?: string }
  | { type: "automation.step"; run: number; automation?: string | null; step: string; status?: AutoStepStatus; itens?: number; erro?: string; nota?: string; sessao?: string }
  | { type: "automation.published"; automation: string; versao: number }
  | { type: "automation.error"; automation: string; error: string };

export type Connection = "connecting" | "online" | "offline";

/** Os três da MÊTIS ou um tema do núcleo (v0.9.8): "tema:<id>". */
export type ThemeName = "dracula" | "grafite" | "claro" | `tema:${string}`;

export type View = "term" | "agents" | "settings" | "brain" | "kanban" | "connectors" | "today" | "study" | "automations" | "boards" | "projects" | "artifacts";

// --- Rotinas e Hoje (v0.7) ---------------------------------------------------------------

export interface Routine {
  id: string;
  name: string;
  agent: string;
  cli: "claude" | "codex";
  folder: string;
  /** 0 = segunda … 6 = domingo */
  days: number[];
  time: string;
  /** minutos depois da hora em que ainda roda se o Mac estava dormindo */
  catchup: number;
  notify: boolean;
  active: boolean;
  prompt: string;
  created: number;
  updated_at: number;
  next?: string | null;
}

export type RoutineDraft = Pick<Routine, "name" | "agent" | "cli" | "folder" | "days" | "time" | "catchup" | "notify" | "active" | "prompt">;

export interface RoutineRun {
  id: number;
  routine: string;
  slot: number;
  ts: number;
  status: string;
  session: string;
  detail: string;
}

export interface StudySummary {
  today: number;
  floor: number;
  week: { day: string; minutes: number }[];
  week_total: number;
  streak: number;
  rest_day: boolean;
  risk: boolean;
  recent: { id: number; started: number; ended: number; minutes: number; subject: string; day: string }[];
  /** v0.9.8: conceitos para revisar hoje e a semana do cronograma. */
  vencidos?: number;
  semana_atual?: { numero: number; foco: string } | null;
  /** v1.3.0: o agente conectado à aba de Estudo ("" = nenhum). */
  agente?: string;
  /** v1.4.0: o plano em foco ("" = nenhum ativo) e os planos ativos com a semana de cada um. */
  foco?: string;
  planos?: { nome: string; semana_atual: StudyPlanWeekNow | null }[];
  /** v1.4.0: minutos da semana em cada plano. */
  por_plano?: Record<string, number>;
}

/** v1.4.0: a semana de hoje de um plano. */
export interface StudyPlanWeekNow {
  numero: number;
  inicio: string;
  fim: string;
  foco: string;
  entrega: string;
}

export interface StudyWeek {
  numero: number;
  inicio: string;
  fim: string;
  foco: string;
  entrega: string;
  atual: boolean;
}

/** v1.4.0: um plano de estudos (um projeto do Brain com plano_estudo: ativo ou inativo). */
export interface StudyPlanInfo {
  nome: string;
  caminho: string;
  estado: "ativo" | "inativo";
  em_foco: boolean;
  tema: string;
  inicio: string;
  fim: string;
  atualizado: string;
  semanas: number;
  semanas_com_foco: number;
  semana_atual: StudyPlanWeekNow | null;
  objetivo?: string;
  conceitos?: number;
  vencidos?: number;
  minutos_semana?: number;
  /** v1.8.0: os conceitos com algum progresso (resposta registrada ou domínio marcado). */
  estudados?: number;
  /** v1.8.0: o dia do último reinício (vazio = nunca reiniciado). */
  reiniciado?: string;
  /** v1.8.0: as conversas de estudo abertas deste plano (o reinício encerra). */
  conversas?: number;
  /** v1.8.0: o que o Pedro já sabe do tema e as horas por semana (vazio nos planos de antes). */
  nivel?: string;
  horas_semana?: string;
  /** v1.8.0: só na lista: a proposta do agente de estudo ("" = nenhuma). */
  proposta?: "" | "gerando" | "pronta";
  /** Só no GET de um plano. */
  cronograma?: StudyWeek[];
}

/** v1.8.0: o que o reinício de um plano fez. */
export interface StudyPlanResetResult {
  nome: string;
  historico: string;
  historico_titulo: string;
  conceitos: number;
  estudados: number;
  respostas: number;
  perguntas: number;
  datas: { de: [string, string]; para: [string, string] } | null;
  minutos: number;
  conversas_encerradas: number;
  plano: StudyPlanInfo;
}

export interface StudyPlanDraft {
  nome: string;
  tema: string;
  inicio: string;
  fim: string;
  objetivo: string;
  nivel: string;
  horas_semana: string;
}

/** v1.8.0: uma semana do cronograma, como a tela e o núcleo trocam. */
export interface StudyWeekDraft {
  inicio: string;
  fim: string;
  foco: string;
  entrega: string;
}

/** v1.8.0: uma semana da proposta do agente, ao lado do que o plano tem hoje nas mesmas datas. */
export interface StudyProposalRow extends StudyWeekDraft {
  /** As semanas do plano de hoje que cruzam as datas desta. */
  atual: StudyWeekDraft[];
  /** A proposta não muda nada nesta semana. */
  igual: boolean;
  /** Troca uma semana que o Pedro escreveu à mão. */
  do_pedro: boolean;
  /** O plano mudou nessas datas depois de a proposta ser feita. */
  mudou_depois: boolean;
  /** Se vem marcada na revisão (troca semana do Pedro ou mudada depois: desmarcada). */
  marcada: boolean;
}

export interface StudyProposalReview {
  plano: string;
  autor: string;
  criada: number;
  pedido: string;
  resumo: string;
  semanas: StudyProposalRow[];
  /** Semanas do plano que a proposta não cobre: ficam, a não ser que o Pedro tire. */
  sobram: (StudyWeekDraft & { do_pedro: boolean })[];
}

export interface StudyProposalStatus {
  estado: "nenhuma" | "gerando" | "erro" | "pronta";
  desde: number;
  erro: string;
  proposta: StudyProposalReview | null;
}

export interface StudyConcept {
  titulo: string;
  caminho: string;
  dominio: number;
  confianca_media: number | null;
  calibracao: number | null;
  proxima_revisao: string | null;
  vencido: boolean;
  acertos: number;
  erros: number;
  semana: string | number | null;
  relacionados: string[];
}

export interface StudyMap {
  projeto: string;
  conceitos: StudyConcept[];
  resumo: { total: number; por_dominio: Record<string, number>; vencidos: number; calibracao_media: number | null };
}

export interface StudyPlan {
  projeto: string;
  semanas: StudyWeek[];
  hoje: string;
  semana_atual: number | null;
}

export type StudySessionKind = "medir" | "aprender" | "praticar" | "revisar" | "conversa" | "planejar";

/** v1.3.0: o caderno do NotebookLM que o Sócrates usa como base (id vazio = nenhum). */
export interface StudyNotebookChoice {
  id: string;
  titulo: string;
  url: string;
}

/** v1.3.0: o NotebookLM pelo CLI do notebooklm-py. */
export interface NotebookStatus {
  instalado: boolean;
  versao: string | null;
  versao_ok: boolean;
  logado: boolean;
  erro: string | null;
  host: string;
  entrando: { rodando: boolean; inicio?: number; fim?: number; ok?: boolean | null; erro?: string | null; navegador?: string };
  caderno: StudyNotebookChoice;
}

export interface Notebook {
  id: string;
  titulo: string;
  papel: string | null;
  criado: string | null;
  visto: string | null;
  url: string;
}

export interface NotebookSource {
  id: string;
  titulo: string;
  tipo: string | null;
  url: string | null;
  status: string | null;
}

export interface NotebookDetail {
  id: string;
  url: string;
  fontes: NotebookSource[];
  resumo: string;
  topicos: string[];
}

export interface MetisProfile {
  id: string;
  nome: string;
  pasta: string;
  porta: number;
  vault: string | null;
  criado?: string;
}

export interface ProfilesState {
  ativo: string;
  atual: string;
  perfis: MetisProfile[];
  travado: boolean;
}

export interface BackupCheck {
  versao: string;
  data: string;
  perfil: string;
  novos: string[];
  substituidos: string[];
  /** Ficam como estão: o do zip apagaria um segredo daqui (o env de um agente, um token). */
  mantidos: string[];
  contas_para_reconectar: string[];
}

export interface AgentDraftSuggestion {
  name: string;
  description: string;
  pain: string;
  cli: "claude" | "codex";
  color: string;
  folder: string;
  prompt: string;
  sprite: string;
}

export interface TodayData {
  now: string;
  weekday: string;
  slots: { routine: Routine; slot: string; run: RoutineRun | null }[];
  manual: RoutineRun[];
  doing: (KanbanTask & { project: string })[];
  approvals: Approval[];
  study: StudySummary;
}

// --- Conectores, aprovação e Atividade (v0.6) ------------------------------------------------

export interface ConnectorAccount {
  id: string;
  kind: "slack" | "clickup" | "notion" | "github" | "google" | "mcp";
  service: string;
  name: string;
  created: number;
  meta: Record<string, string | number>;
  approve_writes: boolean;
  reminders: boolean;
  /** v0.9.9: modo escolhido por ferramenta. */
  tool_modes?: Record<string, ToolMode>;
}

export type ToolMode = "livre" | "aprovacao" | "desligada";

export interface ConnectorTool {
  nome: string;
  descricao: string;
  escrita: boolean;
  modo: ToolMode;
  /** O modo foi escolhido na tela (senão é o padrão da conta). */
  escolhido: boolean;
}

export interface ConnectorCatalog {
  [kind: string]: { name: string; auth: "token" | "oauth"; description: string; url?: string };
}

export interface Approval {
  id: string;
  session: string;
  who: string;
  tool: string;
  account: string;
  summary: string;
  args: Record<string, unknown>;
  created: number;
}

export interface ActivityItem {
  id: number;
  ts: number;
  session: string;
  who: string;
  tool: string;
  account: string;
  args: Record<string, unknown> | string;
  status: string;
  detail: string;
  ms: number;
}

// --- Brain e kanban (v0.5) ---------------------------------------------------------

export type NoteType = "decisao" | "incidente" | "aprendizado" | "entrega" | "projeto" | string;

export interface BrainHit {
  path: string;
  title: string;
  tipo: NoteType;
  projeto: string;
  status: string;
  data: string;
  resumo: string;
  /** Trecho com \x02 … \x03 em volta das palavras achadas. */
  snippet?: string;
  terms?: string[];
  /** Como o precedente foi achado (v0.8): "significado", "palavra" ou os dois. */
  via?: string[];
  /** Quanto se destaca da média, em desvios-padrão (busca por significado). */
  z?: number;
}

export interface BrainNote extends BrainHit {
  meta: Record<string, string>;
  body: string;
  backlinks: BrainHit[];
}

export type Stage = "" | "ideia" | "planejando" | "construindo" | "em-producao" | "pausado";
export type TaskState = "pendente" | "em-andamento" | "em-teste" | "concluida";

export interface BoardProject {
  name: string;
  path: string;
  stage: Stage;
  status: string;
  area: string;
  deadline: string;
  started: string;
  updated: string;
  directory: string;
  tasks: Record<TaskState, number>;
  next: string[];
  records: { decisoes: number; incidentes: number; entregas: number; aprendizados: number };
  proposals: number;
}

/** v1.10.0: um projeto na aba Projetos: o do kanban, com o objetivo e o estado do roadmap. */
export interface ProjetoItem extends BoardProject {
  objetivo: string;
  roadmap: { existe: boolean; preenchidas: number };
}

export type RoadmapKey = "anotacoes" | "documentacao" | "proximos" | "ideias";

export interface Roadmap {
  projeto: string;
  titulo: string;
  /** Caminho no vault (relativo). */
  caminho: string;
  existe: boolean;
  atualizado: string;
  secoes: { chave: RoadmapKey; titulo: string; dica: string; texto: string }[];
  /** A nota do projeto, relativa ao vault. */
  nota: string;
}

export type ProjetoPapel = "gerente" | "arquiteto";

export interface ProjetoAgente {
  papel: ProjetoPapel;
  nome: string;
  faz: string;
  /** Id do agente da galeria que faz o papel ("" = nenhum). */
  agente: string;
}

export interface NovoProjeto {
  nome: string;
  objetivo?: string;
  estagio?: Stage;
  /** nenhum: só no Brain; criar: repositório novo na pasta de projetos; pasta: uma pasta que já existe. */
  codigo?: "nenhum" | "criar" | "pasta";
  pasta?: string;
}

export interface ProjetoCriado {
  projeto: string;
  nota: string;
  roadmap: string;
  diretorio: string;
  repositorio: Project | null;
}

export interface KanbanTask {
  id: string;
  text: string;
  state: TaskState;
  line: number;
  subtasks_done: number;
  subtasks_total: number;
  cancelled: boolean;
  done_on: string;
  /** v0.9.8: rótulos (#etiquetas), o texto sem eles e as subtarefas. */
  rotulos?: string[];
  texto?: string;
  subtarefas?: Subtask[];
  /** v1.1: campos do plugin Tasks na linha (AAAA-MM-DD) e a descrição (linhas recuadas). */
  prioridade?: TaskPriority;
  inicio?: string;
  entrega?: string;
  criada?: string;
  descricao?: string;
}

/** v1.1: "" é a Normal (sem emoji na linha). */
export type TaskPriority = "" | "urgente" | "alta" | "media" | "baixa" | "minima";

export interface TaskPatch {
  titulo?: string;
  descricao?: string;
  prioridade?: TaskPriority;
  inicio?: string;
  entrega?: string;
}

export interface TaskEvent {
  id: number;
  ts: number;
  projeto: string;
  tarefa: string;
  quem: string;
  tipo: "criou" | "moveu" | "rotulos" | "subtarefa" | "titulo" | "descricao" | "prioridade" | "data" | "comentario" | "anexo" | "auto";
  texto: string;
  dados: Record<string, unknown>;
}

export interface TaskAttachment {
  id: string;
  ts: number;
  projeto: string;
  tarefa: string;
  quem: string;
  nome: string;
  caminho: string;
  tamanho: number;
}

/** v0.9.9: pasta ou nota do vault, para a árvore do Brain e do Estudo. */
export interface VaultNode {
  nome: string;
  caminho: string;
  tipo: "pasta" | "nota";
  filhos?: VaultNode[];
}

/** v0.9.9: tarefa de qualquer projeto, com o projeto e o número dela na nota. */
export type BoardTask = KanbanTask & { projeto: string; n: number; comentarios?: number; anexos?: number };

export interface AutoItem {
  id: string;
  projeto: string;
  tarefa: string;
  texto: string;
  criado: number;
  cli: "claude" | "codex";
  agente: string;
  modelo: string;
  esforco: "" | "low" | "medium" | "high" | "xhigh";
  permissao: "padrao" | "manual" | "auto" | "yolo";
  onde: "worktree" | "pasta";
  status: "fila" | "rodando" | "feito" | "erro" | "cancelado";
  sessao: string;
  pasta: string;
  erro: string;
  inicio: number;
  fim: number;
  /** v1.9.0: o lote da tarefa (vazio: tarefa única). */
  lote?: string;
  paralelo?: number;
}

/** v1.9.0: estado da tarefa dentro do lote. */
export type LoteTarefaEstado = "na-fila" | "rodando" | "pronta" | "integrando" | "integrada" | "conflito" | "falhou" | "sem-mudanca" | "cancelada";

export interface LoteTarefa {
  tarefa: string;
  texto: string;
  item: string;
  estado: LoteTarefaEstado;
  branch: string;
  pasta: string;
  sessao: string;
  nota: string;
  terminou: number;
  integrada: number;
}

export interface Lote {
  id: string;
  projeto: string;
  criado: number;
  estrategia: "ao-terminar" | "no-fim";
  paralelo: number;
  status: "rodando" | "verificando" | "esperando" | "concluido" | "encerrado";
  base: string;
  base_oid: string;
  repo: string;
  branch: string;
  pasta: string;
  sessao: string;
  atual: string;
  aviso: string;
  fim: number;
  tarefas: LoteTarefa[];
  contagem: Partial<Record<LoteTarefaEstado, number>>;
  /** v1.14.0: ainda na coluna Auto (rodando, verificando ou esperando, com tarefas). */
  ativo?: boolean;
}

export interface LotesView {
  lotes: Lote[];
}

/** O que a tela manda para começar um lote. */
export interface LoteNovo {
  projeto: string;
  tarefas: string[];
  estrategia: Lote["estrategia"];
  paralelo: number;
  cli: AutoItem["cli"];
  agente: string;
  modelo: string;
  esforco: AutoItem["esforco"];
  permissao: AutoItem["permissao"];
  orquestrador: { cli: AutoItem["cli"]; agente: string; modelo: string; esforco: AutoItem["esforco"] };
}

export interface AutoQueueView {
  limite: number;
  rodando: number;
  na_fila: number;
  itens: AutoItem[];
}

export type AutoSettings = Pick<AutoItem, "cli" | "agente" | "modelo" | "esforco" | "permissao" | "onde">;

export interface Subtask {
  indice: number;
  texto: string;
  feita: boolean;
}

export interface GraphNodeData {
  path: string;
  title: string;
  tipo: NoteType;
  projeto: string;
  status: string;
  data: string;
  /** Nuvem da área do projeto: carreira, trabalho, clientes, pessoal, brain ou semarea. */
  group: string;
  degree: number;
}

export interface BrainGraphData {
  nodes: GraphNodeData[];
  edges: [number, number][];
  groups: { key: string; label: string; count: number }[];
}

export interface BrainPlace {
  project: BoardProject | null;
  tasks?: KanbanTask[];
  precedents?: BrainHit[];
}

// --- Brain vivo (v0.8) -----------------------------------------------------------------------

export interface Suggestion {
  id: number;
  created: number;
  source_path: string;
  source_title: string;
  source_tipo: NoteType;
  source_project: string;
  target_project: string;
  title: string;
  resumo: string;
  motivo: string;
  matches: { title: string; path: string; tipo: NoteType; z: number }[];
  z: number;
  status: "pendente" | "aceita" | "recusada";
  decided: number | null;
  note: string | null;
}

export interface SemanticStatus {
  model: { state: "ausente" | "baixando" | "carregando" | "pronto" | "parado" | "erro"; model: string; url: string; error: string; disk_mb: number; loads: number };
  index: { notes: number; vectors: number };
  suggestions: {
    counts: Record<string, number>;
    judged_today: number;
    daily_max: number;
    watching_since: string | null;
    last_scan: { at?: number; new?: number; candidates?: number; judged?: number; created?: number[]; errors?: string[] };
    judge: boolean;
  };
}

export interface SessionMapNode {
  path: string;
  title: string;
  tipo: NoteType;
  projeto: string;
  status: string;
  via: string[];
}

export interface SessionMap {
  project: string | null;
  nodes: SessionMapNode[];
  edges: [number, number][];
}

export interface ContextWindow {
  available: boolean;
  reason?: string;
  used?: number;
  size?: number;
  pct?: number | null;
  free?: number;
  categories?: { key: string; label: string; tokens: number; pct: number }[];
  top?: { label: string; category: string; tokens: number; times: number }[];
  compacted?: boolean;
  estimated?: boolean;
  updated?: number;
}

// --- Automações (v0.9.0) ---------------------------------------------------------------------

export type AutoStepType = "ferramenta" | "agente" | "condicao" | "aprovacao" | "brain" | "esperar" | "codigo";
export type AutoOutputType = "texto" | "numero" | "lista" | "objeto" | "sim/nao";
export type AutoMode = "teste" | "producao";
export type AutoRunStatus = "rodando" | "ok" | "erro" | "recusada" | "cancelada" | "pulada" | "interrompida";
export type AutoStepStatus = "rodando" | "ok" | "erro" | "pulado" | "recusado" | "esperando";

export type AutoEventName = "brain.nota" | "tarefa.moveu" | "agente.terminou" | "agente.errou" | "worktree.criada" | "captura";

export interface AutoTrigger {
  tipo: "manual" | "agendado" | "evento" | "sondagem";
  /** 0 = segunda … 6 = domingo */
  dias?: number[];
  hora?: string;
  recupera_min?: number;
  /** v0.9.8: avisar no Slack quando começa e quando dá erro (as rotinas). */
  aviso?: boolean;
  // evento
  evento?: AutoEventName;
  filtro?: Record<string, string>;
  // sondagem
  ferramenta?: string;
  argumentos?: Record<string, unknown>;
  cada_min?: number;
  chave?: string;
  caminho?: string;
  x?: number;
  y?: number;
}

export interface AutoStep {
  id: string;
  tipo: AutoStepType;
  titulo: string;
  x?: number;
  y?: number;
  /** Desligado: os dados passam direto, sem rodar. */
  desligado?: boolean;
  /** Dados fixados: no teste, substituem a chamada. */
  fixado?: unknown;
  // ferramenta
  ferramenta?: string;
  argumentos?: Record<string, unknown>;
  // agente
  agente?: string;
  cli?: "claude" | "codex";
  modelo?: string;
  onde?: "segundo-plano" | "visivel";
  ferramentas?: string[];
  pedido?: string;
  saida?: Record<string, AutoOutputType>;
  pasta?: string;
  tempo_limite_min?: number;
  // condição
  regra?: string;
  // aprovação
  mensagem?: string;
  prazo_min?: number;
  // Brain
  acao?: "buscar" | "ler" | "precedentes" | "tarefas" | "diario";
  /** Título da nota que o "ler" abre. */
  nota?: string;
  termos?: string;
  tipos?: string;
  projeto?: string;
  texto?: string;
  limite?: number;
  // esperar
  minutos?: number;
  // código (v0.9.8)
  linguagem?: "python" | "javascript";
  codigo?: string;
  descricao?: string;
  tempo_limite_s?: number;
  /** Código que manda ou muda algo fora (um POST, por exemplo): no teste não roda, vai para a DM. */
  escreve?: boolean;
  /** Agente: roda no outro provedor quando a janela de 5 h passa de 80% (padrão sim). */
  troca_cota?: boolean;
}

export interface AutoEdge {
  de: string;
  para: string;
  ramo?: "sim" | "não";
}

export interface AutoNote {
  id: string;
  titulo: string;
  texto: string;
  x: number;
  y: number;
  w?: number;
}

export interface AutoFlow {
  nome: string;
  descricao: string;
  gatilho: AutoTrigger;
  passos: AutoStep[];
  ligacoes: AutoEdge[];
  notas: AutoNote[];
}

export interface AutoRunSummary {
  id: number;
  automation: string;
  mode: AutoMode;
  origem: string;
  versao: string;
  status: AutoRunStatus;
  started: number;
  ended: number | null;
  error: string | null;
  nota: string | null;
}

export interface AutoStepRun {
  status: AutoStepStatus;
  started: number | null;
  ended: number | null;
  entrada: unknown;
  saida: unknown;
  itens: number | null;
  erro: string | null;
  nota: string | null;
  /** Terminal do passo de agente (dá para abrir enquanto ele trabalha). */
  sessao?: string | null;
}

export interface AutoRun extends AutoRunSummary {
  flow: AutoFlow;
  steps: Record<string, AutoStepRun>;
}

export interface AutoSummary {
  id: string;
  nome: string;
  descricao?: string;
  gatilho?: AutoTrigger;
  ativa: boolean;
  /** Número da versão publicada (null = nunca publicada). */
  publicada: number | null;
  /** O rascunho tem mudanças que a publicada não tem. */
  mudou?: boolean;
  conectores: string[];
  ultima?: AutoRunSummary | null;
  /** Quando o rascunho mudou no disco (segundos): a tela relê se outro mudou o arquivo. */
  alterado?: number;
  /** O YAML não abre (editado à mão com erro). */
  erro?: string;
}

export interface AutoVersion {
  hash: string;
  when: number;
  message: string;
  number: number;
}

export interface AutoDetail extends AutoSummary {
  rascunho: AutoFlow;
  publicada_desenho: AutoFlow | null;
  versoes: AutoVersion[];
  diferenca: string;
  arquivo: string;
}

export interface AutoCatalog {
  ferramentas: { nome: string; descricao: string; conta: string; conta_nome: string; pessoas: boolean; esquema: Record<string, unknown> }[];
  agentes: { id: string; nome: string; cli: "claude" | "codex"; cor: string; descricao: string }[];
}

// --- Quadros (v0.9.1): .canvas do Obsidian (JSON Canvas 1.0) na pasta do projeto no Brain ---------

export type CanvasSide = "top" | "right" | "bottom" | "left";

/** Nó do JSON Canvas (jsoncanvas.org). Cartões da MÊTIS (sessão, tarefa) são nós "text" com um
 *  comentário `%%metis {...}%%` no fim: o Obsidian esconde o comentário e guarda o texto ao salvar. */
export interface CanvasNode {
  id: string;
  type: "text" | "file" | "link" | "group";
  x: number;
  y: number;
  width: number;
  height: number;
  /** "1" a "6" (cores do Obsidian) ou "#rrggbb". */
  color?: string;
  text?: string;
  /** Caminho da nota dentro do vault (nó "file"), ex.: "01-PROJETOS/Alfa/decisoes/X.md". */
  file?: string;
  subpath?: string;
  url?: string;
  label?: string;
  background?: string;
  backgroundStyle?: "cover" | "ratio" | "repeat";
}

export interface CanvasEdge {
  id: string;
  fromNode: string;
  fromSide?: CanvasSide;
  fromEnd?: "none" | "arrow";
  toNode: string;
  toSide?: CanvasSide;
  toEnd?: "none" | "arrow";
  color?: string;
  label?: string;
}

export interface CanvasDoc {
  nodes: CanvasNode[];
  edges: CanvasEdge[];
}

/** O que a MÊTIS guarda no `%%metis {...}%%` de um nó "text". */
export type BoardCardMeta =
  | { tipo: "sessao"; sessao: string; titulo: string; kind: SessionKind; cwd: string; agente?: string }
  | { tipo: "tarefa"; projeto: string; id: string };

export interface BoardSummary {
  /** Caminho do .canvas dentro do vault. */
  path: string;
  nome: string;
  projeto: string | null;
  itens: number;
  /** mtime do arquivo (segundos): muda quando o Obsidian salva. */
  alterado: number;
}

export interface BoardFile extends BoardSummary {
  canvas: CanvasDoc;
  /** Para cada nó "file": a nota do Brain (título, tipo, projeto, status, resumo) ou null se não existe. */
  notas: Record<string, BrainHit | null>;
}

export interface SessionGlance {
  id: string;
  title: string;
  kind: SessionKind;
  status: SessionStatus;
  cwd: string;
  agent: string | null;
  context_pct: number | null;
  /** Última troca da conversa (Claude, pelo transcript): quem falou e o texto. */
  ultimas: { role: "voce" | "agente"; text: string }[];
  /** Fim do terminal sem cores (Codex, shell, ou Claude sem transcript ainda). */
  linhas: string[];
}

// --- Sessões, agentes e sistema (v0.9.2) ------------------------------------------------------

export type PermissionMode = "padrao" | "manual" | "auto" | "yolo";

export interface Prefs {
  permissao_claude: PermissionMode;
  permissao_codex: PermissionMode;
  /** As pastas dos projetos e das worktrees da MÊTIS entram como confiáveis na CLI. */
  confiar_pastas: boolean;
  manter_acordado: "nunca" | "agente" | "sempre";
  avisos: { terminou: boolean; espera: boolean; aprovacao: boolean; erro: boolean; som: boolean; volume: number; silencio: boolean };
  /** v0.9.6: receitas do que o agente da worktree faz no git, e o editor externo. */
  receita_commit?: string;
  receita_commit_marcado?: string;
  receita_pr?: string;
  agente_git?: "claude" | "codex";
  editor_externo?: string;
  /** v0.9.8: minutos parado até hibernar o agente (0 = nunca). */
  hibernar_min?: number;
  /** A4: minutos sem ninguém trabalhando até a versão pronta entrar sozinha (0: só ao abrir ou no Atualizar agora). */
  atualizar_ocioso_min?: number;
  /** v1.2.0: o painel do Claude e do Codex abre na conversa ou no terminal. */
  vista_agente?: "conversa" | "terminal";
  /** v1.10.0: o agente da galeria de cada papel da aba Projetos. */
  projetos_agentes?: Partial<Record<ProjetoPapel, string>>;
  /** F1: o tema escolhido, para a MÊTIS nativa mostrar o mesmo ("" = ainda não gravado). */
  tema?: string;
  /** F2: o tema do terminal (o do Ghostty), também para a MÊTIS nativa; null = as cores do tema da janela. */
  tema_terminal?: TerminalTheme | null;
}

export interface HistoryItem {
  cli: "claude" | "codex";
  id: string;
  cwd: string;
  titulo: string;
  primeiro: string;
  /** Nome da conta (ou "padrão"). */
  conta: string;
  /** Id da conta na MÊTIS ("padrao" quando é a pasta de sempre, sem conta cadastrada). */
  conta_id?: string;
  inicio: string;
  /** mtime do arquivo (segundos). */
  atualizado: number;
  tamanho: number;
  arquivo: string;
}

export interface Resources {
  nucleo: { mb: number; cpu: number; com_sessoes_mb: number };
  sessoes: { id: string; title: string; kind: SessionKind; status: SessionStatus; cwd: string; mb: number; cpu: number; processos: number; comandos: string[] }[];
  modelo: SemanticStatus["model"];
  acordado: { modo: Prefs["manter_acordado"]; ativo: boolean };
  /** Janelas da MÊTIS ligadas ao núcleo agora. */
  janelas: number;
}

export interface SkillInfo {
  nome: string;
  descricao: string;
  origem: "usuário" | "projeto";
  pasta: string;
  arquivo: string;
  /** v0.9.8: onde está (claude, codex ou projeto) e de onde veio, quando a MÊTIS instalou. */
  destino?: SkillTarget | null;
  fonte?: { tipo: string; origem: string; commit?: string | null; instalada?: string } | null;
}

export type SkillTarget = "claude" | "codex" | "projeto";

export interface FailedCheck {
  nome: string;
  url: string;
  resumo: string;
  log: string;
}

export interface CodeGraph {
  existe: boolean;
  atualizado: number | null;
  nos: number | null;
  relatorio: string | null;
  graphify: boolean;
}

export interface ProjectScripts {
  /** Roda num terminal à vista na worktree nova. */
  setup: string;
  /** Roda antes de apagar a worktree (até 2 min); se falhar, não apaga sem forçar. */
  arquivar: string;
}

// --- Terminal e navegação (v0.9.3) -----------------------------------------------------

/** Comando ou prompt salvo, global (projeto null) ou de um projeto (o caminho do repositório). */
export interface SavedCommand {
  id: string;
  nome: string;
  texto: string;
  /** "comando" roda no shell; "prompt" vai para a barra de entrada do agente. */
  tipo: "comando" | "prompt";
  projeto: string | null;
}

/** Cores de um tema de terminal, no formato do xterm (ITheme). */
export interface TerminalColors {
  background?: string;
  foreground?: string;
  cursor?: string;
  cursorAccent?: string;
  selectionBackground?: string;
  selectionForeground?: string;
  black?: string;
  red?: string;
  green?: string;
  yellow?: string;
  blue?: string;
  magenta?: string;
  cyan?: string;
  white?: string;
  brightBlack?: string;
  brightRed?: string;
  brightGreen?: string;
  brightYellow?: string;
  brightBlue?: string;
  brightMagenta?: string;
  brightCyan?: string;
  brightWhite?: string;
}

export interface TerminalTheme {
  nome: string;
  cores: TerminalColors;
}

export interface GhosttyInfo {
  config: { arquivo: string; tema: string | null; cores_proprias: boolean } | null;
  temas: { nome: string; origem: "metis" | "ghostty" | "usuario" }[];
}

// --- Uso diário (v0.9.4) ---------------------------------------------------------------

/** A versão em uso: a instalada (cópia de uma tag em ~/.harness/versoes) ou a de desenvolvimento. */
export interface VersionInfo {
  versao: string;
  instalada: boolean;
  tag: string | null;
  pasta: string;
  repositorio: string | null;
  ultima: string | null;
  /** Versão mais nova que a instalada, se houver. */
  nova: string | null;
  /** v1.18.0 (A3): a preparação da `nova` em segundo plano (null: ainda não começou). */
  preparo?: Preparo | null;
  /** Há uma preparação rodando agora. */
  preparando?: boolean;
  /** A4: a versão para onde Ajustes → Sobre volta e se o app dela ficou guardado (volta instantânea). */
  anterior?: { versao: string; pronta: boolean } | null;
  /** A4: minutos sem atividade até a versão pronta entrar sozinha (0: só ao abrir ou no Atualizar agora). */
  ocioso_min?: number;
}

// --- Git e GitHub (v0.9.6) --------------------------------------------------------------

export type DiffMode = "head" | "staged" | "worktree" | "ref";

export interface GitRefs {
  branches: string[];
  remotos: string[];
  tags: string[];
  padrao: string;
  atual: string | null;
}

export interface ChangedFile {
  path: string;
  status: string;
  orig: string | null;
}

export interface ConflictBlock {
  indice: number;
  nosso: string;
  deles: string;
  base: string | null;
  rotulo_nosso: string;
  rotulo_deles: string;
}

export type ConflictChoice = "nosso" | "deles" | "ambos" | "base";

export interface ChecksSummary {
  ok: number;
  falhou: number;
  pendente: number;
}

export interface PullRequest {
  numero: number;
  titulo: string;
  url: string;
  estado: "OPEN" | "MERGED" | "CLOSED";
  rascunho: boolean;
  base: string;
  cabeca: string;
  checks: ChecksSummary;
  revisao: string | null;
  mesclavel: "MERGEABLE" | "CONFLICTING" | "UNKNOWN" | string;
}

export interface GithubState {
  gh: boolean;
  repo: string | null;
  pr: PullRequest | null;
}

export interface GithubIssue {
  numero: number;
  titulo: string;
  url: string;
  rotulos: string[];
  autor: string;
  atualizado: string;
}

export interface GithubPr {
  numero: number;
  titulo: string;
  url: string;
  rascunho: boolean;
  cabeca: string;
  autor: string;
  checks: ChecksSummary;
}

export interface GitConfig {
  assinar: boolean;
  formato: string;
  tem_chave: boolean;
  nome: string;
  email: string;
}

// --- Editores (v0.9.7) ------------------------------------------------------------------

export interface NoteText {
  path: string;
  texto: string;
  hash: string;
  alterado: number;
  /** v1.0.0: false quando a nota não está em UTF-8 (o editor abre só para leitura). */
  utf8?: boolean;
}

export interface NoteTitle {
  titulo: string;
  tipo: string;
  projeto: string;
  path: string;
}

// --- Agentes e terminal (v0.9.8, parte 1) ------------------------------------------------

/** Comando da barra de baixo (o "/" do Claude ou do Codex). */
export interface BarCommand {
  nome: string;
  descricao: string;
  origem: "cli" | "usuario" | "projeto" | "skill";
}

/** v1.2.0: imagem na conversa, dentro do transcript (`ref`) ou num arquivo do disco (`arquivo`). */
export interface ChatImage {
  ref?: string;
  arquivo?: string;
  nome?: string;
}

/** v1.7.0: anexo da barra que não é imagem (vídeo, PDF, documento…) citado na sua mensagem. */
export interface ChatAttachment {
  arquivo: string;
  nome: string;
  tipo: AttachmentKind;
  tamanho?: number | null;
}

/** Um passo do plano (TodoWrite do Claude, update_plan do Codex). */
export interface ChatStep {
  texto: string;
  estado: "pendente" | "andamento" | "feito";
}

/**
 * v1.2.0: um item da conversa desenhada a partir do transcript. `n` é a posição (não muda) e
 * `v` a versão (sobe quando o item muda, como o resultado da ferramenta que chega depois).
 */
export interface ChatItem {
  id: string;
  n: number;
  v: number;
  tipo: "voce" | "agente" | "pensamento" | "ferramenta" | "plano" | "evento";
  hora?: string;
  texto?: string;
  imagens?: ChatImage[];
  /** v1.7.0: os outros anexos da sua mensagem, mostrados como prévia. */
  anexos?: ChatAttachment[];
  /** Mensagem sua que entrou na fila enquanto o agente trabalhava. */
  fila?: boolean;
  /** Ferramenta. */
  nome?: string;
  categoria?: "comando" | "leitura" | "edicao" | "busca" | "web" | "mcp" | "agente" | "skill" | "pergunta" | "plano" | "imagem" | "outra";
  rotulo?: string;
  detalhe?: string | null;
  lingua?: string;
  saida?: string | null;
  estado?: "rodando" | "ok" | "erro";
  codigo?: number | null;
  arquivo?: string;
  url?: string;
  diff?: { antes: string; depois: string }[];
  patch?: string;
  /** Comando `!` que você rodou pelo Claude. */
  voce?: boolean;
  /** Plano. */
  passos?: ChatStep[];
  /** Evento: compactada, duracao, comando, interrompido, resumo. */
  evento?: string;
}

export interface ChatPage {
  disponivel: boolean;
  motivo?: string;
  cli: "claude" | "codex";
  fonte: string;
  seq: number;
  total: number;
  inicio: number;
  reset: boolean;
  cwd: string;
  itens: ChatItem[];
}

export interface SessionContext {
  cli: string;
  id_conversa: string | null;
  transcript: string | null;
  cwd: string;
  texto: string;
}

export interface ThemeEntry {
  nome: string;
  origem: "metis" | "usuario" | "ghostty";
  formato: "ghostty" | "kitty" | "warp";
}

// --- Navegador e tela (v0.9.8, parte 2) --------------------------------------------------

/** Pedido do agente ao navegador, vindo da central de MCP pelo núcleo. */
export interface BrowserCommand {
  id: string;
  session: string;
  who: string;
  cwd: string | null;
  action: string;
  args: Record<string, unknown>;
}

export interface BrowserProfile {
  id: string;
  nome: string;
  /** 32 hex do cofre do WebKit; null no Padrão. */
  identificador: string | null;
  criado?: string;
}

export interface HistoryEntry {
  url: string;
  titulo: string;
  visitas: number;
  ultima: number;
}

export interface CookieSource {
  id: string;
  navegador: string;
  perfil: string;
  caminho: string;
}

export interface ImportedCookie {
  nome: string;
  valor: string;
  dominio: string;
  caminho: string;
  expira: number | null;
  seguro: boolean;
  http_only: boolean;
  same_site: "lax" | "strict" | "none" | null;
}

export interface SidebarState {
  fixados: string[];
  nomes: Record<string, string>;
  cores: Record<string, string>;
}

export interface RefBranch {
  nome: string;
  remoto: boolean;
  atual: boolean;
  em_uso: string | null;
  quando: string;
  titulo: string;
}

export interface RefCommit {
  sha: string;
  curto: string;
  titulo: string;
  autor: string;
  quando: string;
}

export type WorktreeMode = "nova" | "branch" | "commit";

export const APP_COLOR_KEYS = [
  "bar",
  "side",
  "bg",
  "elev",
  "line",
  "line2",
  "term",
  "tx",
  "mut",
  "fnt",
  "acc",
  "acct",
  "onacc",
  "run",
  "wait",
  "warn",
  "err",
  "sel",
] as const;

export type AppColorKey = (typeof APP_COLOR_KEYS)[number];

/** Tema da tela feito por prompt ou importado do VS Code ou do Obsidian (~/.harness/temas). */
export interface AppTheme {
  id: string;
  nome: string;
  base: "escuro" | "claro";
  cores: Record<AppColorKey, string>;
  terminal: TerminalColors | null;
  origem: "prompt" | "vscode" | "obsidian";
  fonte: string;
  criado: string;
  ajustes: string[];
}

export interface AppThemeSource {
  id: string;
  origem: "vscode" | "obsidian";
  nome: string;
  base: "escuro" | "claro";
  onde: string;
  em_uso: boolean;
}

// --- Conectores e kanban (v0.9.8, parte 3) -----------------------------------------------

export interface ConnectionTest {
  ok: boolean;
  ms: number;
  detalhe: string;
  ferramentas: number | null;
}

export interface RegistryServer {
  nome: string;
  titulo: string;
  descricao: string;
  versao: string;
  site: string;
  remotos: { tipo: string; url: string }[];
  pacotes: { registro: string; nome: string; versao: string; comando: string; env: { nome: string; descricao: string; obrigatoria: boolean; secreta: boolean }[] }[];
}

export interface CliMcp {
  nome: string;
  tipo: "stdio" | "http" | "sse";
  comando?: string;
  args?: string[];
  env_chaves?: string[];
  url?: string;
  escopo: string;
}

export interface ClickupList {
  id: string;
  nome: string;
  workspace: string;
  espaco: string;
  pasta: string;
}

export interface ClickupTask {
  id: string;
  nome: string;
  status: string;
  cor: string;
  url: string;
  responsaveis: string[];
  prazo: number | null;
  prioridade: string | null;
}

export interface ClickupBoard {
  ligacao: { conta: string; lista: string; nome: string } | null;
  tarefas: ClickupTask[];
  status: { nome: string; cor: string; tipo: string }[];
}

export type PanelColumn = "precisa" | "trabalhando" | "feito" | "parado";

export interface AgentPanelItem {
  id: string;
  titulo: string;
  cli: string;
  agente: string | null;
  cwd: string;
  coluna: PanelColumn;
  desde: number;
  previa: string;
  custo_usd: number | null;
  duracao_s: number;
  tag: string | null;
}

export interface AgentEvent {
  id: number;
  ts: number;
  session: string;
  who: string;
  kind: "inicio" | "terminou" | "pergunta" | "saiu" | "hibernou" | "acordou";
  title: string;
  preview: string;
}

// --- Automações (v0.9.8, parte 4) ---------------------------------------------------------

export interface AutoProposal {
  proposta: AutoFlow;
  explicacao?: string;
  revisar?: { passo: string; motivo: string }[];
  nome?: string;
}

export interface AutoStrategy {
  id: string;
  nome: string;
  descricao: string;
  parametros: { nome: string; rotulo: string; tipo: "texto" | "pasta" | "cli" | "numero"; padrao: string | number }[];
}

// --- Uso dos modelos (v0.9.9) ------------------------------------------------------------

export interface ModelUsageTotals {
  custo: number;
  tokens: number;
  respostas: number;
}

export interface ModelUsageModel extends ModelUsageTotals {
  provedor: Provider;
  modelo: string;
  nome: string;
  sessoes: number;
  entrada: number;
  saida: number;
  cache_5m: number;
  cache_1h: number;
  cache_lido: number;
  com_preco: boolean;
}

export interface ModelUsageReport {
  dias: number;
  desde: string;
  ate: string;
  total: ModelUsageTotals & { sessoes: number; entrada: number; saida: number; cache_5m: number; cache_1h: number; cache_lido: number };
  hoje: ModelUsageTotals;
  por_dia: { dia: string; custo: number; tokens: number; modelos: Record<string, number>; tokens_modelos: Record<string, number> }[];
  por_modelo: ModelUsageModel[];
  por_projeto: (ModelUsageTotals & { projeto: string; modelos: Record<string, number> })[];
  sem_preco: string[];
  atualizado: number;
}
