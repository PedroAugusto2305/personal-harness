import { useCallback, useEffect, useRef, useState } from "react";
import { adoptCore, appIdentity, CoreClient, getCoreInfo, type NewSessionOptions } from "./lib/core";
import { throttle } from "./lib/aplicar";
import { useInbox, type NoticeInput } from "./lib/inbox";
import { releaseNotice } from "./lib/lancamento";
import type {
  Accounts,
  AgentEvent,
  BrowserCommand,
  SidebarState,
  ActivityItem,
  Agent,
  Approval,
  Connection,
  ConnectorAccount,
  CoreEvent,
  Prefs,
  Project,
  Session,
  SessionKind,
  SessionStatus,
  Usage,
  SavedCommand, AutoQueueView, Lote, MacNoticeText, Lancamento } from "./types";

const NO_ACCOUNTS: Accounts = { claude: { active: "padrao", accounts: [] }, codex: { active: "padrao", accounts: [] } };

const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));

/** A4: esta abertura do app já tentou aplicar a versão pronta (o recarregar da janela não conta). */
const OPENED_KEY = "metis.aberta";

/** O que importa de cada sessão para montar o aviso. */
interface Seen {
  status: SessionStatus;
  kind: SessionKind;
  title: string;
  cwd: string;
}

const folderName = (cwd: string) => cwd.replace(/\/+$/, "").split("/").pop() || cwd;

/** O aviso que um hook do agente pede (a mesma regra do núcleo, em `app.py`): Stop = terminou;
 *  Notification = espera você (pedido de licença ou pergunta), menos o "estou esperando sua
 *  resposta" que o Claude manda depois de um minuto parado, porque o Stop já avisou. */
function hookNotice(id: string, seen: Seen, name: string, text?: string | null, mac?: MacNoticeText): NoticeInput | null {
  if (seen.kind === "shell") return null;
  // v1.16.0: o aviso do Mac vem pronto do núcleo (a sessão de origem e a última fala); o sino segue igual.
  const extra = mac ? { mac } : {};
  if (name === "Stop") return { kind: "terminou", titulo: `${seen.title} terminou`, texto: folderName(seen.cwd), sessao: id, ...extra };
  if (name === "Notification" && !(text ?? "").toLowerCase().startsWith("claude is waiting for your input")) {
    return { kind: "espera", titulo: `${seen.title} espera você`, texto: text || folderName(seen.cwd), sessao: id, ...extra };
  }
  return null;
}

/** Estado do app ligado ao núcleo: sessões, contas, uso do plano e conexão. */
export function useHarness() {
  const [client, setClient] = useState<CoreClient | null>(null);
  const [connection, setConnection] = useState<Connection>("connecting");
  const [sessions, setSessions] = useState<Record<string, Session>>({});
  const [usage, setUsage] = useState<Usage>({ claude: {}, codex: {} });
  const [accounts, setAccounts] = useState<Accounts>(NO_ACCOUNTS);
  const [projects, setProjects] = useState<Project[]>([]);
  const [agents, setAgents] = useState<Agent[]>([]);
  /** Sobe a cada mudança de worktrees num projeto, para quem lista recarregar. */
  const [worktreesTick, setWorktreesTick] = useState(0);
  /** Contas de conector (galeria) e o que espera aprovação do Pedro. */
  const [connectors, setConnectors] = useState<ConnectorAccount[] | null>(null);
  const [approvals, setApprovals] = useState<Approval[]>([]);
  /** Últimas chamadas da central de MCP, mais nova primeiro (a tela de Atividade completa com a API). */
  const [activity, setActivity] = useState<ActivityItem[]>([]);
  /** Sobe quando uma rotina muda ou roda; a última execução vira aviso na tela. */
  const [routinesTick, setRoutinesTick] = useState(0);
  const [routineRun, setRoutineRun] = useState<{ id: number; name: string; status: string; session?: string; detail: string } | null>(null);
  /** Sobe quando uma nota do Brain muda pela MÊTIS (kanban, `metis tarefa`), para as telas recarregarem. */
  const [brainTick, setBrainTick] = useState(0);
  /** v1.3.0: o login do NotebookLM terminou ou o caderno do estudo mudou. */
  const [notebookTick, setNotebookTick] = useState(0);
  /** Sobe quando uma sugestão de precedente nasce ou é decidida (v0.8). */
  const [suggestionsTick, setSuggestionsTick] = useState(0);
  /** Por sessão: sobe quando ela vê uma nota nova do Brain (mini-mapa). */
  const [sessionMapTicks, setSessionMapTicks] = useState<Record<string, number>>({});
  /** Automações (v0.9): sobe a cada evento do motor; o último evento diz qual execução mudou. */
  const [automationTick, setAutomationTick] = useState(0);
  const [automationEvent, setAutomationEvent] = useState<Extract<CoreEvent, { type: `automation.${string}` }> | null>(null);
  /** v0.9.8: o fim (ou o erro) do `graphify update` pedido pela tela do grafo do código. */
  const [codeGraphEvent, setCodeGraphEvent] = useState<Extract<CoreEvent, { type: "codigo.grafo" }> | null>(null);
  /** Último pedido de aba do navegador vindo do núcleo (`metis web`). */
  const [webRequest, setWebRequest] = useState<{ id: number; url: string; cwd: string | null } | null>(null);
  /** v0.9.8 (parte 2): quem atende os pedidos do agente ao navegador (o App registra). */
  const browserHandler = useRef<((command: BrowserCommand) => void) | null>(null);
  /** v0.9.8 (parte 3): o que os agentes fizeram (terminou, perguntou, saiu), mais novo primeiro. */
  const [agentEvents, setAgentEvents] = useState<AgentEvent[]>([]);
  /** v0.9.9: a fila da coluna Auto do kanban, ao vivo. */
  const [kanbanAuto, setKanbanAuto] = useState<AutoQueueView | null>(null);
  /** v1.9.0: os lotes da coluna Auto. */
  const [kanbanLotes, setKanbanLotes] = useState<Lote[] | null>(null);
  /** Sobe quando os perfis do navegador ou os temas da tela mudam no núcleo. */
  const [profilesTick, setProfilesTick] = useState(0);
  const [appThemesTick, setAppThemesTick] = useState(0);
  /** Fixados, apelidos e cores da barra lateral (~/.harness/barra.json). */
  const [sidebar, setSidebar] = useState<SidebarState>({ fixados: [], nomes: {}, cores: {} });
  /** Versão do núcleo em execução (v0.9.2): a janela se liga a um núcleo que pode ser mais velho que ela. */
  const [coreVersion, setCoreVersion] = useState<string | null>(null);
  /** Ajustes de agentes e avisos (v0.9.2); null até o núcleo responder. */
  const [prefs, setPrefs] = useState<Prefs | null>(null);
  /** v0.9.3: a lista de sessões já veio do núcleo (antes disso, aba que falta não quer dizer aba fechada). */
  const [hydrated, setHydrated] = useState(false);
  /** Atalhos mudados pelo Pedro (~/.harness/atalhos.json) e comandos salvos. */
  const [keymap, setKeymap] = useState<Record<string, string>>({});
  const [keymapFile, setKeymapFile] = useState<string | null>(null);
  const [commands, setCommands] = useState<SavedCommand[]>([]);
  const [error, setError] = useState<string | null>(null);
  const retry = useRef<number | undefined>(undefined);
  const inbox = useInbox(client, prefs);
  const notify = useRef(inbox.push);
  notify.current = inbox.push;
  const settleNotice = useRef(inbox.settle);
  settleNotice.current = inbox.settle;
  /** Último estado de cada sessão, fora do React: o evento traz só o estado novo. */
  const seen = useRef<Record<string, Seen>>({});
  /** Aprovações já avisadas (o núcleo pode publicar a mesma de novo). */
  const seenApprovals = useRef<Set<string>>(new Set());

  // A4: tecla ou clique na janela conta como atividade (a versão pronta só entra sozinha depois de
  // alguns minutos sem ninguém mexer). No máximo um aviso ao núcleo a cada 20 s.
  useEffect(() => {
    if (!client) return;
    const due = throttle(20_000);
    const touch = () => {
      if (due()) void client.windowActivity().catch(() => undefined);
    };
    window.addEventListener("keydown", touch, true);
    window.addEventListener("pointerdown", touch, true);
    return () => {
      window.removeEventListener("keydown", touch, true);
      window.removeEventListener("pointerdown", touch, true);
    };
  }, [client]);

  useEffect(() => {
    let cancelled = false;
    let socket: WebSocket | null = null;

    const apply = (event: CoreEvent) => {
      switch (event.type) {
        case "hello":
          setSessions(Object.fromEntries(event.sessions.map((s) => [s.id, s])));
          setHydrated(true);
          // Ao (re)ligar, o estado atual vira a base; o que mudou com a janela desligada não avisa.
          seen.current = Object.fromEntries(event.sessions.map((s) => [s.id, { status: s.status, kind: s.kind, title: s.title, cwd: s.cwd }]));
          if (event.version) setCoreVersion(event.version);
          // Núcleo de antes da v0.9.2 não manda a versão no hello; o /health sempre mandou.
          else if (coreRef)
            void fetch(`${coreRef.info.url}/health`)
              .then((response) => response.json())
              .then((data: { version?: unknown }) => setCoreVersion(typeof data.version === "string" ? data.version : null))
              .catch(() => undefined);
          setUsage(event.usage);
          setAccounts(event.accounts);
          setProjects(event.projects ?? []);
          setAgents(event.agents ?? []);
          // v1.14.0: ao (re)ligar, a fila e os lotes do Auto vêm de novo: o lote que terminou com a
          // janela desligada não fica parado na coluna esperando um evento que já passou.
          if (coreRef) {
            const core = coreRef;
            // A4: a janela se apresenta (pid e app, para a troca de versão) e, na primeira ligação desta
            // abertura do app (não num recarregar), a versão pronta entra: o gatilho "abertura".
            void appIdentity().then((me) => {
              if (!me || cancelled) return;
              void core.registerWindow(me.pid, me.exe).catch(() => undefined);
              if (!me.exe.includes(".app/") || sessionStorage.getItem(OPENED_KEY)) return;
              sessionStorage.setItem(OPENED_KEY, "1");
              void core
                .applyNow({ gatilho: "abertura", pid: me.pid, exe: me.exe })
                .then((answer) => answer.aplicar && window.dispatchEvent(new CustomEvent("metis:aplicar", { detail: answer.aplicar })))
                .catch(() => undefined); // núcleo de antes da A4
            });
            void core.lotes().then((view) => !cancelled && setKanbanLotes(view.lotes)).catch(() => undefined);
            void core.autoQueue().then((view) => !cancelled && setKanbanAuto(view)).catch(() => undefined);
            // v1.17.0: o lançamento que terminou com a janela fechada (ou o "Publicar vX" que ainda espera) vai ao sino.
            void core
              .releaseState()
              .then((state) => !cancelled && applyRelease(state, false))
              .catch(() => undefined);
          }
          break;
        case "session.created": {
          const s = event.session;
          seen.current[s.id] = { status: s.status, kind: s.kind, title: s.title, cwd: s.cwd };
          setSessions((all) => ({ ...all, [s.id]: s }));
          break;
        }
        case "session.closed":
          delete seen.current[event.id];
          setSessions((all) => {
            const { [event.id]: _closed, ...rest } = all;
            return rest;
          });
          break;
        case "session.hook": {
          const known = seen.current[event.id];
          const notice = known ? hookNotice(event.id, known, event.name, event.message, event.aviso) : null;
          if (notice) notify.current(notice);
          break;
        }
        case "session.status": {
          const before = seen.current[event.id];
          if (before) seen.current[event.id] = { ...before, status: event.status };
          setSessions((all) =>
            all[event.id]
              ? {
                  ...all,
                  [event.id]: {
                    ...all[event.id],
                    status: event.status,
                    ...(event.exit_code !== undefined ? { exit_code: event.exit_code } : {}),
                    ...(event.atencao !== undefined ? { atencao: event.atencao } : {}),
                    ...(event.status_desde !== undefined ? { status_desde: event.status_desde } : {}),
                  },
                }
              : all,
          );
          break;
        }
        case "session.hibernate":
          setSessions((all) => (all[event.id] ? { ...all, [event.id]: { ...all[event.id], hibernando: event.hibernando } } : all));
          break;
        case "session.dono":
          // F2: o terminal foi aberto na MÊTIS nativa (ou voltou a ficar livre): o painel daqui segue.
          setSessions((all) => (all[event.id] ? { ...all, [event.id]: { ...all[event.id], dono: event.dono } } : all));
          break;
        case "lancamento":
          applyRelease(event.lancamento, true);
          break;
        case "atualizacao":
          // v1.18.0 (A3): só chega quando a versão nova está pronta (montada e testada em segundo plano).
          // A4: ela entra sozinha quando ninguém estiver trabalhando ou ao abrir; o sino leva o Atualizar agora.
          notify.current({
            kind: "versao",
            titulo: `MÊTIS ${event.nova} pronta`,
            texto: `Você usa a v${event.versao}. Entra sozinha quando ninguém estiver trabalhando, ou ao abrir a MÊTIS.`,
            acao: { tipo: "atualizar", versao: event.nova },
            chave: `atualizar:${event.nova}`,
            mac: { titulo: `MÊTIS ${event.nova} pronta`, subtitulo: "Atualização da MÊTIS", texto: `Você usa a v${event.versao}. Entra sozinha quando ninguém estiver trabalhando, ou ao abrir a MÊTIS.` },
          });
          break;
        case "aplicar":
          // A4: a troca de versão começou (a tela que cobre a janela acompanha o resto pelo arquivo do ajudante).
          window.dispatchEvent(new CustomEvent("metis:aplicar", { detail: event.aplicar }));
          if (event.aplicar.para) settleNotice.current(`atualizar:${event.aplicar.para}`);
          break;
        case "preparo":
          // A versão com erro não é oferecida: o sino conta o que houve (o registro está em Ajustes → Sobre).
          if (event.preparo.estado === "erro")
            notify.current({
              kind: "versao",
              titulo: `MÊTIS ${event.preparo.versao ?? "nova"} com erro`,
              texto: `${event.preparo.erro || "A preparação parou."} A versão em uso segue igual.`,
              mac: {
                titulo: `MÊTIS ${event.preparo.versao ?? "nova"} com erro`,
                subtitulo: "Atualização da MÊTIS",
                texto: `${event.preparo.erro || "A preparação parou."} A versão em uso segue igual.`,
              },
            });
          window.dispatchEvent(new CustomEvent("metis:preparo", { detail: event.preparo }));
          break;
        case "prefs":
          setPrefs(event.prefs);
          break;
        case "atalhos":
          if (coreRef) void loadKeymap(coreRef);
          break;
        case "comandos":
          if (coreRef)
            void coreRef
              .commands()
              .then(setCommands)
              .catch(() => undefined);
          break;
        case "session.statusline":
          setSessions((all) =>
            all[event.id] ? { ...all, [event.id]: { ...all[event.id], statusline: event.statusline } } : all,
          );
          break;
        case "usage":
          setUsage(event.usage);
          break;
        case "accounts":
          setAccounts(event.accounts);
          break;
        case "projects":
          setProjects(event.projects);
          break;
        case "worktrees":
          setWorktreesTick((n) => n + 1);
          break;
        case "agents":
          setAgents(event.agents);
          break;
        case "connectors":
          setConnectors(event.accounts);
          break;
        case "approval": {
          const approval = event.approval;
          if (!seenApprovals.current.has(approval.id)) {
            seenApprovals.current.add(approval.id);
            notify.current({
              kind: "aprovacao",
              titulo: `${approval.who || "Um agente"} pede aprovação`,
              texto: approval.summary || approval.tool,
              aprovacao: approval.id,
              sessao: approval.session || undefined,
              ...(event.aviso ? { mac: event.aviso } : {}),
            });
          }
          setApprovals((all) => [...all.filter((a) => a.id !== approval.id), approval]);
          break;
        }
        case "approval.done":
          setApprovals((all) => all.filter((a) => a.id !== event.id));
          break;
        case "activity":
          setActivity((all) => [event.item, ...all.filter((a) => a.id !== event.item.id)].slice(0, 300));
          break;
        case "routines":
          setRoutinesTick((n) => n + 1);
          break;
        case "study":
          setRoutinesTick((n) => n + 1);
          break;
        case "routine.run":
          setRoutinesTick((n) => n + 1);
          setRoutineRun({ id: event.run.id, name: event.routine.name, status: event.run.status, session: event.session, detail: event.run.detail });
          break;
        case "brain.changed":
        case "kanban.tarefa": // v1.1: comentário ou anexo numa tarefa
          setBrainTick((n) => n + 1);
          break;
        case "suggestions":
          setSuggestionsTick((n) => n + 1);
          if (event.decided) setBrainTick((n) => n + 1);
          break;
        case "automation.run":
          if (event.status === "erro") void automationNotice(event.automation, event.error ?? "");
          setAutomationEvent(event);
          setAutomationTick((n) => n + 1);
          break;
        case "automation.step":
        case "automation.published":
        case "automation.error":
          setAutomationEvent(event);
          setAutomationTick((n) => n + 1);
          break;
        case "brain.session":
          setSessionMapTicks((all) => ({ ...all, [event.session]: (all[event.session] ?? 0) + 1 }));
          break;
        case "open-web":
          setWebRequest((last) => ({ id: (last?.id ?? 0) + 1, url: event.url, cwd: event.cwd }));
          break;
        case "browser.command":
          if (browserHandler.current) browserHandler.current(event);
          else if (coreRef) void coreRef.browserAnswer(event.id, false, null, "a janela da MÊTIS ainda está abrindo; tente de novo").catch(() => undefined);
          break;
        case "navegador.perfis":
          setProfilesTick((n) => n + 1);
          break;
        case "temas-app":
          setAppThemesTick((n) => n + 1);
          break;
        case "estudo.mudou":
        case "estudo.agente":
          setBrainTick((n) => n + 1);
          break;
        case "notebooklm":
        case "notebooklm.caderno":
          setNotebookTick((n) => n + 1);
          break;
        case "codigo.grafo":
          setCodeGraphEvent(event);
          break;
        case "kanban.auto":
          setKanbanAuto({ limite: event.limite, rodando: event.rodando, na_fila: event.na_fila, itens: event.itens });
          break;
        case "kanban.lotes":
          setKanbanLotes(event.lotes);
          break;
        case "activity.event":
          setAgentEvents((list) => [event.item, ...list.filter((e) => e.id !== event.item.id)].slice(0, 300));
          break;
        case "barra":
          setSidebar(event.barra);
          break;
        case "session.renamed":
          if (seen.current[event.id]) seen.current[event.id].title = event.title;
          setSessions((all) => (all[event.id] ? { ...all, [event.id]: { ...all[event.id], title: event.title } } : all));
          break;
        case "ports":
          setSessions((all) => {
            const next = { ...all };
            for (const [id, ports] of Object.entries(event.ports)) {
              if (next[id]) next[id] = { ...next[id], ports };
            }
            return next;
          });
          break;
      }
    };

    /** O evento traz o id da automação; o aviso fica melhor com o nome. */
    const names: Record<string, string> = {};
    let coreRef: CoreClient | null = null;
    const automationNotice = async (id: string, detail: string) => {
      if (!names[id] && coreRef) {
        try {
          for (const item of await coreRef.automations()) names[item.id] = item.nome;
        } catch {
          // sem a lista: o aviso sai com o id
        }
      }
      const name = names[id] ?? id;
      notify.current({
        kind: "erro",
        titulo: `Automação ${name} deu erro`,
        texto: detail || "veja em Automações → Execuções",
        automacao: id,
        mac: {
          titulo: `Automação “${name}” falhou`,
          subtitulo: "Automações",
          texto: `${detail ? `${detail.replace(/\s+/g, " ").trim().replace(/\.$/, "")}. ` : ""}Clique para ver em Automações → Execuções.`,
        },
      });
    };

    /** v1.17.0: o fim do lançamento no sino. `live`: o evento acabou de chegar (o erro velho, lido ao
     *  religar, não volta a avisar; o "Publicar vX" que ainda espera, sim). */
    function applyRelease(state: Lancamento, live: boolean) {
      if (state.estado === "publicada" && state.versao) settleNotice.current(`publicar:${state.versao}`);
      if (!live && state.estado !== "publicar") return;
      const notice = releaseNotice(state);
      if (notice) notify.current(notice);
    }

    let failures = 0;
    let adopting = false;
    const listen = (core: CoreClient) => {
      if (cancelled) return;
      socket = new WebSocket(core.wsUrl("/events"));
      socket.onopen = () => {
        failures = 0;
        setConnection("online");
      };
      socket.onmessage = (event) => apply(JSON.parse(event.data) as CoreEvent);
      socket.onclose = () => {
        if (cancelled) return;
        setConnection("offline");
        failures += 1;
        // F1: caiu e não volta (uns 5 s): a MÊTIS nativa pode ter reiniciado o núcleo ou trocado de
        // perfil. Se o núcleo no ar agora é outro (outro endereço ou token), a janela recarrega nele.
        if (failures >= 3 && !adopting) {
          adopting = true;
          void adoptCore()
            .then((info) => {
              if (cancelled) return;
              if (info && (info.url !== core.info.url || info.token !== core.info.token)) window.location.reload();
              else adopting = false;
            })
            .catch(() => {
              adopting = false;
            });
        }
        retry.current = window.setTimeout(() => listen(core), 1500);
      };
    };

    (async () => {
      let first: CoreClient | null = null;
      try {
        const core = new CoreClient(await getCoreInfo());
        first = core;
        await core.waitUntilHealthy();
        if (cancelled) return;
        coreRef = core;
        setClient(core);
        listen(core);
        void core
          .prefs()
          .then((value) => !cancelled && setPrefs(value))
          .catch(() => undefined);
        void loadKeymap(core);
        void core
          .commands()
          .then((list) => !cancelled && setCommands(list))
          .catch(() => undefined);
        void core
          .connectors()
          .then((c) => !cancelled && setConnectors(c.accounts))
          .catch(() => undefined);
        // Núcleo de antes da v0.9.8 não tem /barra: a barra lateral segue sem fixados.
        void core
          .sidebar()
          .then((value) => !cancelled && setSidebar(value))
          .catch(() => undefined);
        void core
          .approvals()
          .then((list) => {
            if (cancelled) return;
            // As que já esperavam antes de a janela abrir aparecem no cartão, sem aviso novo.
            for (const a of list) seenApprovals.current.add(a.id);
            setApprovals(list);
          })
          .catch(() => undefined);
      } catch (cause) {
        if (!cancelled) {
          setConnection("offline");
          setError(message(cause));
          // F1: abriu e o núcleo não respondeu: a casca se liga ao que estiver no ar (ou sobe um) e a
          // janela recarrega nele, em vez de ficar fora do ar até ser aberta de novo.
          void adoptCore()
            .then((info) => {
              if (cancelled || !info) return;
              if (!first || info.url !== first.info.url || info.token !== first.info.token) window.location.reload();
            })
            .catch(() => undefined);
        }
      }
    })();

    return () => {
      cancelled = true;
      window.clearTimeout(retry.current);
      socket?.close();
    };
  }, []);

  const create = useCallback(
    async (kind: SessionKind, cwd: string, options: NewSessionOptions = {}): Promise<Session | null> => {
      if (!client) return null;
      setError(null);
      try {
        const session = await client.createSession(kind, cwd, options);
        setSessions((all) => ({ ...all, [session.id]: session }));
        return session;
      } catch (cause) {
        setError(message(cause));
        return null;
      }
    },
    [client],
  );

  const close = useCallback(
    async (id: string) => {
      if (!client) return;
      await client.closeSession(id).catch(() => undefined);
      setSessions((all) => {
        const { [id]: _closed, ...rest } = all;
        return rest;
      });
    },
    [client],
  );

  /** Sessão que o núcleo criou por outro caminho (reiniciar, passar o trabalho, retomar): entra na lista já. */
  const adopt = useCallback((session: Session) => {
    seen.current[session.id] ??= { status: session.status, kind: session.kind, title: session.title, cwd: session.cwd };
    // Se o evento do núcleo chegou antes da resposta, a cópia dele é a mais nova: fica.
    setSessions((all) => (all[session.id] ? all : { ...all, [session.id]: session }));
  }, []);

  /** Atalhos: o núcleo só valida o formato; núcleo antigo (sem a rota) deixa os padrões. */
  async function loadKeymap(core: CoreClient) {
    try {
      const answer = await core.keymap();
      setKeymap(answer.atalhos);
      setKeymapFile(answer.arquivo);
    } catch {
      // núcleo de antes da v0.9.3: vale o padrão
    }
  }

  const saveKeymap = useCallback(
    async (atalhos: Record<string, string>) => {
      if (!client) return;
      setKeymap(atalhos);
      try {
        const answer = await client.saveKeymap(atalhos);
        setKeymap(answer.atalhos);
        setKeymapFile(answer.arquivo);
      } catch (cause) {
        setError(message(cause));
        void loadKeymap(client);
      }
    },
    [client],
  );

  /** Ajustes: muda na tela na hora e grava; se o núcleo recusar, volta ao que ele tem. */
  const savePrefs = useCallback(
    async (changes: Partial<Omit<Prefs, "avisos">> & { avisos?: Partial<Prefs["avisos"]> }) => {
      if (!client) return;
      setPrefs((current) => (current ? { ...current, ...changes, avisos: { ...current.avisos, ...changes.avisos } } : current));
      try {
        setPrefs(await client.savePrefs(changes as Partial<Prefs>));
      } catch (cause) {
        setError(message(cause));
        void client
          .prefs()
          .then(setPrefs)
          .catch(() => undefined);
      }
    },
    [client],
  );

  /** Roda uma ação no núcleo e mostra o erro na barra lateral se falhar. */
  const run = useCallback(
    async <T,>(action: (core: CoreClient) => Promise<T>): Promise<T | null> => {
      if (!client) return null;
      setError(null);
      try {
        return await action(client);
      } catch (cause) {
        setError(message(cause));
        return null;
      }
    },
    [client],
  );

  const ordered = Object.values(sessions).sort((a, b) => a.created_at - b.created_at);
  return {
    client,
    connection,
    sessions: ordered,
    usage,
    accounts,
    projects,
    agents,
    worktreesTick,
    connectors,
    routinesTick,
    routineRun,
    approvals,
    activity,
    setActivity,
    brainTick,
    notebookTick,
    bumpBrain: () => setBrainTick((n) => n + 1),
    suggestionsTick,
    bumpSuggestions: () => setSuggestionsTick((n) => n + 1),
    sessionMapTicks,
    automationTick,
    automationEvent,
    codeGraphEvent,
    webRequest,
    browserHandler,
    agentEvents,
    setAgentEvents,
    kanbanAuto,
    setKanbanAuto,
    kanbanLotes,
    setKanbanLotes,
    profilesTick,
    appThemesTick,
    sidebar,
    setSidebar,
    coreVersion,
    prefs,
    savePrefs,
    hydrated,
    keymap,
    keymapFile,
    saveKeymap,
    reloadKeymap: () => client && loadKeymap(client),
    commands,
    inbox,
    adopt,
    bumpWorktrees: () => setWorktreesTick((n) => n + 1),
    error,
    setError,
    create,
    close,
    run,
  };
}
