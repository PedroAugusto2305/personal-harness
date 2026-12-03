import { useEffect, useMemo, useState } from "react";
import { KindIcon } from "./KindIcon";
import { ICON, Icon, ph } from "../icons";
import { tipoOf } from "../lib/agentType";
import { openExternal } from "../lib/browser";
import type { CoreClient } from "../lib/core";
import type { Pomodoro } from "../lib/pomodoro";
import type { Agent, BrainNote, BrowserProfile, NotebookStatus, Session, StudyMap, StudySessionKind, StudySummary, ThemeName } from "../types";
import { AgentAvatar, AgentSprite } from "./AgentSprite";
import type { WebInfo } from "./BrowserView";
import { StudyChat } from "./StudyChat";
import { StudyNotebook } from "./StudyNotebook";
import { StudyNote, markAnswer, type QuestionBlock } from "./StudyNote";
import { KnowBar, KnowLegend, StudyActions, StudyMapView, StudySchedule, minutesLabel, pickConcepts } from "./StudyParts";
import { StudyPlansView } from "./StudyPlans";
import { VaultTree } from "./VaultTree";
import "./brain.css";
import "./study.css";
import { Select } from "../ui/Select";

/** Ícones Phosphor que só o Estudo usa. */
const SV_ICON = {
  timer: ph(
    "M128,40a96,96,0,1,0,96,96A96.11,96.11,0,0,0,128,40Zm0,176a80,80,0,1,1,80-80A80.09,80.09,0,0,1,128,216ZM173.66,90.34a8,8,0,0,1,0,11.32l-40,40a8,8,0,0,1-11.32-11.32l40-40A8,8,0,0,1,173.66,90.34ZM96,16a8,8,0,0,1,8-8h48a8,8,0,0,1,0,16H104A8,8,0,0,1,96,16Z",
  ),
  notebook: ph(
    "M184,112a8,8,0,0,1-8,8H112a8,8,0,0,1,0-16h64A8,8,0,0,1,184,112Zm-8,24H112a8,8,0,0,0,0,16h64a8,8,0,0,0,0-16Zm48-88V208a16,16,0,0,1-16,16H48a16,16,0,0,1-16-16V48A16,16,0,0,1,48,32H208A16,16,0,0,1,224,48ZM48,208H72V48H48Zm160,0V48H88V208H208Z",
  ),
  tree: ph(
    "M160,112h48a16,16,0,0,0,16-16V48a16,16,0,0,0-16-16H160a16,16,0,0,0-16,16V64H128a24,24,0,0,0-24,24v32H72v-8A16,16,0,0,0,56,96H24A16,16,0,0,0,8,112v32a16,16,0,0,0,16,16H56a16,16,0,0,0,16-16v-8h32v32a24,24,0,0,0,24,24h16v16a16,16,0,0,0,16,16h48a16,16,0,0,0,16-16V160a16,16,0,0,0-16-16H160a16,16,0,0,0-16,16v16H128a8,8,0,0,1-8-8V88a8,8,0,0,1,8-8h16V96A16,16,0,0,0,160,112ZM56,144H24V112H56v32Zm104,16h48v48H160Zm0-112h48V96H160Z",
  ),
  calendar: ph(
    "M208,32H184V24a8,8,0,0,0-16,0v8H88V24a8,8,0,0,0-16,0v8H48A16,16,0,0,0,32,48V208a16,16,0,0,0,16,16H208a16,16,0,0,0,16-16V48A16,16,0,0,0,208,32ZM72,48v8a8,8,0,0,0,16,0V48h80v8a8,8,0,0,0,16,0V48h24V80H48V48ZM208,208H48V96H208V208Zm-68-76a12,12,0,1,1-12-12A12,12,0,0,1,140,132Zm44,0a12,12,0,1,1-12-12A12,12,0,0,1,184,132ZM96,172a12,12,0,1,1-12-12A12,12,0,0,1,96,172Zm44,0a12,12,0,1,1-12-12A12,12,0,0,1,140,172Zm44,0a12,12,0,1,1-12-12A12,12,0,0,1,184,172Z",
  ),
};

interface Props {
  client: CoreClient | null;
  tick: number;
  pomodoro: Pomodoro;
  agents: Agent[];
  /** v1.3.0: a aba começa sem agente; criar o agente de estudo é na aba Agentes. */
  onOpenAgents: () => void;
  /** v0.9.8: sessões com o agente de estudo e abrir a nota de um conceito. */
  onSession: (session: Session) => void;
  onOpenNote: (title: string) => void;
  /** v0.9.9: o Estudo do mockup (nota no centro e o agente de estudo ao lado). */
  sessions: Session[];
  onAdopt: (session: Session) => void;
  onOpenSession: (id: string) => void;
  /** v1.5.0: a conversa que o painel deve mostrar (um agente de estudo aberto pela tela de Agentes). */
  peekRequest?: string | null;
  onPeekUsed?: () => void;
  onError: (message: string) => void;
  /** v1.3.0: a conversa rica do agente de estudo e o NotebookLM no navegador embutido. */
  theme: ThemeName;
  notebookTick: number;
  webInfo: WebInfo | undefined;
  /** Algo da interface por cima (⌘K, diálogo…): a página nativa do NotebookLM some. */
  covered: boolean;
  browserProfiles: BrowserProfile[];
  defaultProfile: string;
  onWebDesign: (on: boolean) => void;
  onWebDevice: (id: string) => void;
  onLink: (url: string, external: boolean) => void;
  onOpenFile: (path: string, cwd: string) => void;
}

const DAYS = ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"];
const PRESETS: [number, number][] = [
  [25, 5],
  [50, 10],
  [15, 3],
];
type Fixed = "foco" | "mapa" | "plano" | "notebooklm";
const FIXED: Fixed[] = ["foco", "mapa", "plano", "notebooklm"];
const TABS_KEY = "harness.study.tabs";
const ACTIVE_KEY = "harness.study.active";
const WIDE_KEY = "harness.study.chat.wide";
/** v1.9.0: a coluna da esquerda mostra o cronograma ou os arquivos do estudo (a árvore do vault). */
const LEFT_KEY = "harness.study.left";

function stored<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
}

const titleOf = (path: string) => path.split("/").pop()!.replace(/\.md$/, "");
const statusLabel = (status: string) => (status === "working" ? "trabalhando" : status === "waiting" ? "esperando você" : "parado");
const spriteStateOf = (status: string) => (status === "working" ? "working" : status === "waiting" ? "waiting" : "idle");

/**
 * O Estudo (v1.9.0, o protótipo aprovado): cabeçalho com o plano em foco, as abas e o Pomodoro;
 * no Hoje, o cronograma à esquerda, a aula com o agente de estudo no meio e o que você sabe à
 * direita. Nas outras abas (e com uma nota aberta), a conversa com o agente fica à direita.
 */
export function StudyView(props: Props) {
  const { client, tick, pomodoro, agents, onOpenNote, sessions, onAdopt, onOpenSession, onError } = props;
  const [summary, setSummary] = useState<StudySummary | null>(null);
  const [project, setProject] = useState<string | null>(null);
  const [map, setMap] = useState<StudyMap | null>(null);
  const [book, setBook] = useState<NotebookStatus | null>(null);
  const [tabs, setTabs] = useState<string[]>(() => stored<string[]>(TABS_KEY, []).slice(0, 10));
  const [active, setActive] = useState<string>(() => stored<string>(ACTIVE_KEY, "foco"));
  const [note, setNote] = useState<BrainNote | null>(null);
  const [subject, setSubject] = useState(pomodoro.state.subject);
  const [peekId, setPeekId] = useState<string | null>(() => props.peekRequest ?? null);
  const [draft, setDraft] = useState<string | null>(null);
  const [starting, setStarting] = useState(false);
  const [opening, setOpening] = useState<StudySessionKind | null>(null);
  const [wide, setWide] = useState<boolean>(() => stored(WIDE_KEY, false));
  const [left, setLeft] = useState<"cronograma" | "arquivos">(() => stored(LEFT_KEY, "cronograma"));
  const [wantNew, setWantNew] = useState(false);
  const [pick, setPick] = useState("");
  const { state } = pomodoro;

  // v1.5.0: a tela de Agentes pede uma conversa (o agente de estudo aberto por lá): o painel mostra ela.
  useEffect(() => {
    if (!props.peekRequest) return;
    setPeekId(props.peekRequest);
    props.onPeekUsed?.();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [props.peekRequest]);

  useEffect(() => {
    try {
      localStorage.setItem(WIDE_KEY, JSON.stringify(wide));
      localStorage.setItem(LEFT_KEY, JSON.stringify(left));
    } catch {
      // sem armazenamento
    }
  }, [wide, left]);

  useEffect(() => {
    if (!client) return;
    void client.study().then(setSummary).catch(() => undefined);
    void client
      .studyMap()
      .then((m) => {
        setMap(m);
        setProject(m.projeto);
      })
      .catch(() => setProject(""));
  }, [client, tick, state.phase]);

  // O caderno do NotebookLM ligado ao chat (o status fica guardado uns minutos no núcleo).
  useEffect(() => {
    if (!client) return;
    let alive = true;
    client
      .notebookStatus()
      .then((value) => alive && setBook(value))
      .catch(() => alive && setBook(null));
    return () => {
      alive = false;
    };
  }, [client, props.notebookTick]);

  useEffect(() => {
    try {
      localStorage.setItem(TABS_KEY, JSON.stringify(tabs));
      localStorage.setItem(ACTIVE_KEY, JSON.stringify(active));
    } catch {
      // sem armazenamento
    }
  }, [tabs, active]);

  const isNote = !FIXED.includes(active as Fixed);

  // A nota da aba ativa (e de novo quando o agente de estudo escreve nela: estudo.mudou vira tick).
  useEffect(() => {
    if (!client || !isNote) return;
    let alive = true;
    client
      .brainNote({ path: active })
      .then((n) => alive && setNote(n))
      .catch(() => {
        if (!alive) return;
        setTabs((all) => all.filter((p) => p !== active));
        setActive("foco");
      });
    return () => {
      alive = false;
    };
  }, [client, active, isNote, tick]);

  const openPath = (path: string) => {
    setTabs((all) => (all.includes(path) ? all : [...all.slice(-9), path]));
    setActive(path);
  };
  const openTitle = async (title: string) => {
    if (!client) return;
    try {
      const found = await client.brainNote({ title });
      openPath(found.path);
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    }
  };
  const closeTab = (path: string) => {
    setTabs((all) => {
      const next = all.filter((p) => p !== path);
      if (active === path) setActive(next[next.length - 1] ?? "foco");
      return next;
    });
  };

  // v1.3.0: a aba de Estudo começa sem agente. O Pedro cria o agente de estudo dele na aba Agentes e
  // conecta (ou desconecta) aqui; o núcleo guarda qual é (estudo_agente).
  const tutor = agents.find((a) => a.id === (summary?.agente ?? "")) ?? null;
  // Os que podem ser conectados: os de Claude ou Codex. Desde a v1.6.0 a lista já é só da MÊTIS (os criados
  // nela e os migrados do Maestri, que funcionam como os outros); o núcleo nem manda os não migrados.
  const eligible = useMemo(() => agents.filter((a) => a.cli === "claude" || a.cli === "codex"), [agents]);
  // As conversas do painel: as do agente conectado (como antes) e toda conversa de estudo aberta (tag
  // estudo), inclusive a de um agente de estudo aberto pela tela de Agentes (v1.5.0). Cada uma fica
  // aqui até ser fechada, mesmo que o tipo do agente mude ou ele seja desconectado.
  const tutorSessions = useMemo(
    () =>
      sessions
        .filter((s) => s.status !== "exited" && (s.tag === "estudo" || (!!tutor && s.agent === tutor.id)))
        .sort((a, b) => b.created_at - a.created_at),
    [sessions, tutor],
  );
  const peek = tutorSessions.find((s) => s.id === peekId) ?? tutorSessions[0] ?? null;
  /** v1.5.0: quem fala na conversa em vista (nome e sprite no topo do painel); sem conversa, o conectado. */
  const agentOf = (session: Session | null) => (session?.agent ? (agents.find((a) => a.id === session.agent) ?? null) : null);
  const speaker = agentOf(peek) ?? tutor;
  /** O + abre outra conversa com o agente de estudo em vista; senão, com o conectado. */
  const nextAgent = (() => {
    const own = agentOf(peek);
    return own && own.id !== tutor?.id && tipoOf(own) === "estudo" ? own : tutor;
  })();
  const background = sessions.filter((s) => (s.kind === "claude" || s.kind === "codex") && s.status === "working" && s.id !== peek?.id).slice(0, 3);

  const onLink = (event: React.MouseEvent) => {
    const link = (event.target as HTMLElement).closest("a");
    if (!link) return;
    event.preventDefault();
    if (link.classList.contains("wikilink") && link.dataset.note) void openTitle(link.dataset.note);
    else if (/^https?:\/\//.test(link.getAttribute("href") ?? "")) void openExternal(link.getAttribute("href")!);
  };

  const answer = async (block: QuestionBlock, option: number, confidence: number, reasoning: string) => {
    if (!client || !peek || !note) return;
    const letter = String.fromCharCode(65 + option);
    const level = Math.min(5, Math.max(1, Math.round(confidence / 25) + 1));
    const reply = [
      `Minha resposta à pergunta «${block.question}» (nota ${note.title}): ${letter}) ${block.options[option].text}.`,
      `Confiança: ${level} de 5 (${confidence}%).`,
      reasoning.trim() ? `Raciocínio: ${reasoning.trim()}` : "",
    ]
      .filter(Boolean)
      .join(" ");
    try {
      await client.sendToSession(peek.id, reply);
      const current = await client.brainNoteText(note.path);
      const next = markAnswer(current.texto, block.index, block.options[option].text, `${letter} · confiança ${confidence}%${reasoning.trim() ? ` · ${reasoning.trim()}` : ""}`);
      if (next !== current.texto) await client.saveBrainNote(note.path, next, current.hash);
      setNote(await client.brainNote({ path: note.path }));
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    }
  };

  /** v1.3.0: conecta (id) ou desconecta ("") o agente de estudo. */
  const connect = async (id: string) => {
    if (!client) return;
    try {
      const { agente } = await client.setStudyAgent(id);
      setSummary((current) => (current ? { ...current, agente } : current));
      setPeekId(null);
      setPick("");
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    }
  };

  /** v1.4.0: o plano em foco (o Pomodoro, o mapa e as sessões usam ele quando ninguém diz o plano). */
  const focusPlan = async (name: string) => {
    if (!client || !name) return;
    try {
      const { foco } = await client.setStudyFocus(name);
      setSummary((current) => (current ? { ...current, foco } : current));
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    }
  };

  /** v1.4.0: a conversa para montar ou ajustar o cronograma abre no painel do agente. */
  const showSession = (session: Session) => {
    onAdopt(session);
    setPeekId(session.id);
  };

  /** v1.9.0: as etapas da aula (prever, aprender, praticar) e a revisão abrem a sessão guiada na conversa. */
  const openStep = async (kind: StudySessionKind, concept?: string) => {
    if (!client || opening) return;
    setOpening(kind);
    try {
      showSession(await client.studySession(kind, concept));
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setOpening(null);
    }
  };

  /** v1.3.0: conversa de estudo com o agente conectado (modo visual e, se houver, o caderno do NotebookLM);
   * v1.5.0: com o agente de estudo da conversa em vista, quando ele não é o conectado. */
  const startChat = async (text?: string) => {
    if (!client || starting) return;
    setStarting(true);
    try {
      const session = await client.studySession("conversa", undefined, undefined, nextAgent && nextAgent.id !== tutor?.id ? nextAgent.id : undefined);
      onAdopt(session);
      setPeekId(session.id);
      if (text) setDraft(text);
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setStarting(false);
    }
  };

  /** Pergunta sugerida pelo NotebookLM: vai para a caixa do agente de estudo (abre uma conversa se não houver). */
  const askTutor = (text: string) => {
    if (peek && peek.status !== "exited") setDraft(text);
    else void startChat(text);
  };

  /** "Novo plano" do cabeçalho: a aba Planos com o formulário aberto. */
  const newPlan = () => {
    setWantNew(true);
    setActive("plano");
  };

  const connectForm = (
    <form
      className="sv-connect"
      onSubmit={(event) => {
        event.preventDefault();
        if (pick) void connect(pick);
      }}
    >
      <Select className="web-select" value={pick} onChange={(choice) => setPick(choice)} aria-label="Agente para conectar ao Estudo">
        <option value="">Escolha um agente…</option>
        {eligible.map((agent) => (
          <option key={agent.id} value={agent.id}>
            {agent.name}
            {agent.description ? ` · ${agent.description}` : ""}
          </option>
        ))}
      </Select>
      <button type="submit" className="btn primary" disabled={!pick}>
        Conectar
      </button>
    </form>
  );

  const max = Math.max(60, ...(summary?.week.map((d) => d.minutes) ?? [0]));
  const running = state.phase !== "idle";
  const week = summary?.semana_atual;
  const focusName = summary?.foco ?? "";
  const activePlans = summary?.planos ?? [];
  const focusWeek = activePlans.find((p) => p.nome === focusName)?.semana_atual ?? null;
  const crumbs = note && isNote ? note.path.split("/").slice(1, -1).join(" / ") : "";
  const due = summary?.vencidos ?? 0;
  const onToday = active === "foco";
  const showLeft = onToday || isNote;
  const concepts = map ? pickConcepts(map.conceitos, week?.numero ?? null, 7) : [];

  /** Os controles da conversa: o estado, nova conversa, largura (só ao lado) e desconectar. */
  const tutorTools = (place: "center" | "side") => (
    <>
      {peek && (
        <span className="sv-tutor-state" data-status={peek.status}>
          {statusLabel(peek.status)}
        </span>
      )}
      {peek && nextAgent && (
        <button type="button" className="sv-icon" title={`Nova conversa de estudo com ${nextAgent.name}`} aria-label="Nova conversa de estudo" disabled={starting} onClick={() => void startChat()}>
          <Icon d={ICON.plus} size={15} />
        </button>
      )}
      {place === "side" && (
        <button type="button" className="sv-icon" aria-pressed={wide} title={wide ? "Estreitar a conversa" : "Alargar a conversa (diagramas e imagens maiores)"} aria-label="Largura da conversa" onClick={() => setWide((v) => !v)}>
          <Icon d={ICON.split} size={15} />
        </button>
      )}
      {tutor && (
        <button
          type="button"
          className="sv-icon"
          title={`Desconectar ${tutor.name} do Estudo (as conversas abertas continuam aqui e em Terminais até você fechar)`}
          aria-label="Desconectar o agente de estudo"
          onClick={() => void connect("")}
        >
          <Icon d={ICON.close} size={15} />
        </button>
      )}
    </>
  );

  /** As abas das conversas de estudo abertas (com a sprite e o nome do agente de cada uma). */
  const sessionTabs =
    tutorSessions.length > 1 ? (
      <div className="sv-tutor-tabs" aria-label="Conversas de estudo">
        {tutorSessions.map((s, i) => {
          // v1.5.0: cada aba com a sprite e o nome do agente da conversa.
          const who = agentOf(s);
          const label = i === 0 ? "última" : s.title.replace(/^Estudo\s*·?\s*/i, "") || `sessão ${i + 1}`;
          return (
            <button key={s.id} type="button" aria-pressed={s.id === peek?.id} onClick={() => setPeekId(s.id)} title={who ? `${who.name} · ${s.title}` : s.title}>
              {who && <AgentSprite agent={who} client={client} size={16} state={spriteStateOf(s.status)} />}
              <span>{who ? `${who.name} · ${label}` : label}</span>
            </button>
          );
        })}
      </div>
    ) : null;

  /** A conversa com o agente de estudo (ou o começo dela): no meio do Hoje e à direita nas outras abas. */
  const tutorBody =
    summary === null ? (
      <p className="sv-loading small">lendo o Estudo…</p>
    ) : client && peek ? (
      <>
        {/* v1.5.0: conversa de um agente de estudo aberta sem nenhum conectado: dá para conectar um por aqui. */}
        {!tutor && eligible.length > 0 && (
          <div className="sv-connect-bar">
            <span className="small">Nenhum agente conectado aos botões do Estudo.</span>
            {connectForm}
          </div>
        )}
        <StudyChat
          agentName={speaker?.name ?? "o agente de estudo"}
          client={client}
          session={peek}
          theme={props.theme}
          visible
          draft={draft}
          onDraftUsed={() => setDraft(null)}
          onError={onError}
          onOpenTerminal={() => onOpenSession(peek.id)}
          onLink={props.onLink}
          onOpenFile={(path) => props.onOpenFile(path, peek.cwd)}
        />
      </>
    ) : !tutor ? (
      <div className="sv-start">
        <p>
          <b>Nenhum agente de estudo conectado.</b> Crie o seu agente de estudos na aba Agentes e conecte aqui: ele explica em passos, com diagramas, tabelas e imagens desenhados na conversa, e responde com base no caderno escolhido na aba NotebookLM.
        </p>
        {eligible.length > 0 ? connectForm : <p className="small">Ainda não há agentes criados na MÊTIS para conectar.</p>}
        <button type="button" className="btn" onClick={props.onOpenAgents}>
          <Icon d={ICON.agents} size={14} />
          Criar o agente na aba Agentes
        </button>
      </div>
    ) : (
      <div className="sv-start">
        <p>
          Converse com {tutor.name}: no Estudo, ele explica em passos, com diagramas, tabelas e imagens desenhados na conversa, e faz perguntas de fixação. Com um caderno escolhido na aba NotebookLM, ele responde com base nas fontes dele.
        </p>
        {client && (
          <button type="button" className="btn primary" disabled={starting} onClick={() => void startChat()}>
            <Icon d={ICON.chat} size={14} />
            {starting ? "Abrindo…" : `Conversar com ${tutor.name}`}
          </button>
        )}
        <p className="small">Ou uma sessão guiada: ele pergunta antes de explicar, escreve as perguntas na nota do conceito e registra cada resposta no mapa.</p>
        {client && <StudyActions client={client} dueCount={due} onSession={showSession} />}
        {client && note && isNote && (
          <button
            type="button"
            className="btn"
            onClick={() =>
              void client
                .studySession("aprender", note.title)
                .then(showSession)
                .catch((c) => onError(String(c)))
            }
          >
            Aprender «{note.title}»
          </button>
        )}
      </div>
    );

  // ------------------------------------------------------------------ partes da tela

  const header = (
    <header className="sv-head">
      <h1 className="screen-title">Estudo</h1>
      {summary &&
        (activePlans.length > 0 ? (
          <label className="sv-plan" title="Plano em foco: o Pomodoro, O que eu sei e as sessões com o agente usam este plano">
            <span className="sv-plan-dot" aria-hidden="true" />
            {/* Nativo: na aba do NotebookLM, a lista abriria sobre a página do navegador embutido. */}
            <select value={focusName} onChange={(event) => void focusPlan(event.target.value)} aria-label="Plano de estudos em foco">
              {!focusName && <option value="">escolha um plano…</option>}
              {activePlans.map((plan) => (
                <option key={plan.nome} value={plan.nome}>
                  {plan.nome}
                </option>
              ))}
            </select>
            {focusName && <span className="sv-plan-tag">em foco</span>}
            <Icon d={ICON.caretDown} size={13} />
          </label>
        ) : (
          <button type="button" className="sv-plan" onClick={newPlan}>
            <span className="sv-plan-dot" data-off="true" aria-hidden="true" />
            nenhum plano ativo · criar
          </button>
        ))}
      <div className="sv-tabs" role="tablist" aria-label="Abas do estudo">
        {(
          [
            ["foco", "Hoje"],
            ["mapa", "O que eu sei"],
            ["plano", "Planos"],
            ["notebooklm", "NotebookLM"],
          ] as const
        ).map(([key, label]) => (
          <button key={key} type="button" role="tab" className="sv-tab" aria-selected={active === key} onClick={() => setActive(key)}>
            {label}
            {key === "mapa" && due > 0 && (
              <span className="sv-tab-count mono" title={`${due} conceito${due === 1 ? "" : "s"} para revisar hoje`}>
                {due}
              </span>
            )}
          </button>
        ))}
        {tabs.map((path) => (
          <span key={path} className="sv-tab sv-tab-note" role="tab" aria-selected={active === path}>
            <button type="button" className="sv-tab-name" onClick={() => setActive(path)} title={path}>
              <Icon d={ICON.note} size={13} />
              <span>{titleOf(path)}</span>
            </button>
            <button type="button" className="sv-tab-close" aria-label={`Fechar ${titleOf(path)}`} onClick={() => closeTab(path)}>
              <Icon d={ICON.close} size={11} />
            </button>
          </span>
        ))}
      </div>
      <span className="grow" />
      <button type="button" className="sv-tool" onClick={newPlan}>
        <Icon d={ICON.plus} size={16} />
        Novo plano
      </button>
      <div className="sv-pomo" data-phase={state.phase} title={running && state.plano ? `Pomodoro no plano ${state.plano}` : undefined}>
        <Icon d={SV_ICON.timer} size={16} />
        <span className="sv-pomo-clock mono">{pomodoro.label}</span>
        {running ? (
          <span className="sv-pomo-phase">{state.phase === "focus" ? "foco" : "pausa"}</span>
        ) : (
          <select
            className="sv-pomo-preset mono"
            value={`${state.focusMin}/${state.breakMin}`}
            onChange={(event) => {
              const [f, b] = event.target.value.split("/").map(Number);
              pomodoro.setDurations(f, b);
            }}
            aria-label="Duração do foco e da pausa"
            title="Minutos de foco e de pausa"
          >
            {!PRESETS.some(([f, b]) => f === state.focusMin && b === state.breakMin) && <option value={`${state.focusMin}/${state.breakMin}`}>{`${state.focusMin}/${state.breakMin}`}</option>}
            {PRESETS.map(([f, b]) => (
              <option key={f} value={`${f}/${b}`}>
                {f}/{b}
              </option>
            ))}
          </select>
        )}
        <input
          className="sv-pomo-subject"
          value={running ? state.subject : subject}
          onChange={(e) => setSubject(e.target.value)}
          placeholder="O que vai estudar?"
          aria-label="O que você vai estudar (ex.: RAG com pgvector)"
          title={running ? state.subject : "O que você vai estudar? (ex.: RAG com pgvector)"}
          disabled={running}
        />
        {!running ? (
          <button
            type="button"
            className="sv-pomo-go"
            onClick={() => pomodoro.start(subject, focusName)}
            title={`Cada foco terminado vira uma linha em 📚 Estudo na nota do dia do Brain${focusName ? `, ligada ao plano em foco (${focusName})` : ""}.`}
          >
            Começar {state.focusMin} min
          </button>
        ) : (
          <button type="button" className="sv-pomo-stop" onClick={pomodoro.stop} title={state.phase === "focus" ? "Parar o foco (5 min ou mais contam)" : "Pular a pausa"}>
            {state.phase === "focus" ? "Parar" : "Pular a pausa"}
          </button>
        )}
      </div>
    </header>
  );

  const leftColumn = showLeft && (
    <section className="sv-left sv-scrolly" aria-label={left === "cronograma" ? "Cronograma" : "Arquivos do estudo"}>
      <div className="sv-left-switch" role="group" aria-label="O que a coluna mostra">
        <button type="button" aria-pressed={left === "cronograma"} onClick={() => setLeft("cronograma")} title="O cronograma do plano em foco">
          <Icon d={SV_ICON.calendar} size={14} />
          Cronograma
        </button>
        <button type="button" aria-pressed={left === "arquivos"} onClick={() => setLeft("arquivos")} title="As notas do estudo no Brain">
          <Icon d={SV_ICON.tree} size={14} />
          Arquivos
        </button>
      </div>
      {left === "cronograma" ? (
        client && summary ? (
          <StudySchedule
            client={client}
            tick={tick}
            plan={focusName}
            minutes={summary.por_plano?.[focusName] ?? 0}
            agents={agents}
            tutorName={tutor?.name ?? null}
            onReview={() => setActive("plano")}
            onNewPlan={newPlan}
          />
        ) : (
          <p className="sv-loading small">lendo o cronograma…</p>
        )
      ) : (
        project !== null && (
          <div className="sv-tree">
            <VaultTree
              key={project}
              client={client}
              tick={tick}
              current={isNote ? active : null}
              onOpen={openPath}
              storageKey="harness.study.tree"
              initialOpen={project ? ["01-PROJETOS", `01-PROJETOS/${project}`, `01-PROJETOS/${project}/conceitos`] : ["01-PROJETOS"]}
            />
          </div>
        )
      )}
    </section>
  );

  const lesson = (
    <section className="sv-lesson" aria-label="Sessão de hoje">
      <div className="sv-lesson-head">
        <span className="sv-lesson-sprite">
          {speaker ? (
            <AgentSprite agent={speaker} client={client} size={104} state={peek ? spriteStateOf(peek.status) : "idle"} />
          ) : (
            <span className="sv-lesson-empty" aria-hidden="true">
              <Icon d={ICON.study} size={40} />
            </span>
          )}
        </span>
        <div className="sv-lesson-title">
          <div className="sv-label">{focusName ? (week ? `Semana ${week.numero} · ${focusName}` : `${focusName} · fora do cronograma hoje`) : "Nenhum plano em foco"}</div>
          <h2>{week?.foco || focusName || "Estudo livre"}</h2>
          <div className="sv-lesson-meta small">
            {speaker ? <b>{speaker.name}</b> : <span>sem agente de estudo</span>}
            {peek ? ` · ${peek.kind}${peek.statusline?.model ? ` · ${peek.statusline.model}` : ""}` : tutor ? " · conectado" : ""}
            {focusWeek?.entrega ? ` · entrega: ${focusWeek.entrega}` : ""}
          </div>
        </div>
        <div className="sv-steps" role="group" aria-label="Etapa da aula">
          {(
            [
              ["medir", "Prever", "Diagnóstico da semana: você prevê a resposta e diz a confiança antes da explicação"],
              ["aprender", "Aprender", "O conceito mais fraco da semana: pergunta de previsão primeiro, explicação curta depois"],
              ["praticar", "Praticar", "Um exercício do foco da semana, no repositório do projeto"],
            ] as const
          ).map(([kind, label, hint]) => (
            <button key={kind} type="button" disabled={!tutor || !!opening} title={tutor ? hint : "Conecte um agente de estudo"} onClick={() => void openStep(kind)}>
              {opening === kind ? "Abrindo…" : label}
            </button>
          ))}
        </div>
      </div>
      <div className="sv-lesson-tools">
        {sessionTabs ?? <span className="grow" />}
        {due > 0 && tutor && (
          <button type="button" className="sv-review" disabled={!!opening} onClick={() => void openStep("revisar")} title="Só os conceitos que vencem hoje, uma pergunta por conceito">
            {opening === "revisar" ? "Abrindo…" : `Revisar ${due} vencido${due === 1 ? "" : "s"}`}
          </button>
        )}
        {tutorTools("center")}
      </div>
      <div className="sv-lesson-body">{tutorBody}</div>
    </section>
  );

  const knowledge = (
    <aside className="sv-know sv-scrolly" aria-label="O que você sabe">
      <section className="sv-block">
        <div className="sv-block-head">
          <span className="sv-label">O que você sabe</span>
          <button type="button" className="sv-link" disabled={!tutor || !!opening} title={tutor ? "Diagnóstico da semana com o agente de estudo" : "Conecte um agente de estudo"} onClick={() => void openStep("medir")}>
            {opening === "medir" ? "Abrindo…" : "Medir o que eu sei"}
          </button>
        </div>
        {map === null ? (
          <p className="small">lendo o mapa…</p>
        ) : concepts.length === 0 ? (
          <p className="small sv-hint">Nenhum conceito ainda. Cada resposta ao agente de estudo vira uma nota de conceito, e a barra mostra o que você acertou contra o que achava que sabia.</p>
        ) : (
          <>
            {concepts.map((c) => (
              <KnowBar key={c.caminho} concept={c} onOpen={(title) => void openTitle(title)} />
            ))}
            <KnowLegend />
            {map.conceitos.length > concepts.length && (
              <button type="button" className="sv-link sv-more" onClick={() => setActive("mapa")}>
                ver os {map.conceitos.length} conceitos ›
              </button>
            )}
          </>
        )}
      </section>

      <section className="sv-block">
        <span className="sv-label">Cadernos · NotebookLM</span>
        <button type="button" className="sv-book" onClick={() => setActive("notebooklm")}>
          <Icon d={SV_ICON.notebook} size={20} />
          <span className="sv-book-text">
            {book?.caderno.id ? (
              <>
                <span>{book.caderno.titulo || book.caderno.id}</span>
                <span className="small">ligado ao chat{tutor ? ` de ${tutor.name}` : ""}</span>
              </>
            ) : book?.logado ? (
              <>
                <span>Nenhum caderno escolhido</span>
                <span className="small">o agente explica por conta própria</span>
              </>
            ) : (
              <>
                <span>NotebookLM</span>
                <span className="small">{book ? "não ligado ao chat" : "abrir os cadernos"}</span>
              </>
            )}
          </span>
          <Icon d={ICON.arrowRight} size={15} />
        </button>
      </section>

      <section className="sv-block">
        <span className="sv-label">Esta semana</span>
        <div className="sv-stats">
          <div className="sv-stat">
            <b>{minutesLabel(summary?.today ?? 0)}</b>
            <span>hoje{summary && !summary.rest_day ? ` · piso ${summary.floor}` : " · descanso"}</span>
          </div>
          <div className="sv-stat">
            <b>{minutesLabel(summary?.week_total ?? 0)}</b>
            <span>na semana</span>
          </div>
          <div className="sv-stat">
            <b>{due}</b>
            <span>para revisar</span>
          </div>
        </div>
        {summary && (
          <>
            <div className="sv-floor" role="img" aria-label={`${Math.round(summary.today)} de ${summary.floor} minutos do piso de hoje`}>
              <span style={{ width: `${Math.min(100, (summary.today / Math.max(1, summary.floor)) * 100)}%` }} />
            </div>
            <div className="sv-week" aria-label="Minutos na semana">
              {summary.week.map((d, i) => (
                <span key={d.day} className="sv-day" title={`${d.day}: ${Math.round(d.minutes)} min`}>
                  <span className="sv-bar" style={{ height: `${(d.minutes / max) * 100}%` }} data-floor={d.minutes >= summary.floor ? "true" : undefined} />
                  <span className="sv-day-label">{DAYS[i][0]}</span>
                </span>
              ))}
            </div>
            {summary.risk && <p className="sv-risk small">Ontem ficou abaixo do piso: hoje não pode passar em branco.</p>}
          </>
        )}
      </section>

      {background.length > 0 && (
        <section className="sv-block">
          <span className="sv-label">Em segundo plano</span>
          {background.map((s) => {
            const agent = agents.find((a) => a.id === s.agent);
            return (
              <button key={s.id} type="button" className="sv-bg-row" onClick={() => onOpenSession(s.id)}>
                {agent ? <AgentSprite agent={agent} client={client} size={18} state="working" /> : <KindIcon kind="claude" size={14} />}
                <span className="sv-bg-name">{agent?.name ?? s.title}</span>
                <span className="small mono">{s.status_desde ? `${Math.max(0, Math.round((Date.now() / 1000 - s.status_desde) / 60))} min` : ""}</span>
              </button>
            );
          })}
        </section>
      )}
    </aside>
  );

  const sideChat = (
    <aside className="sv-right" aria-label="Agente de estudo" data-wide={wide || undefined}>
      <div className="sv-tutor-head">
        {speaker ? <AgentAvatar agent={speaker} client={client} size={32} /> : null}
        <span className="sv-tutor-who">
          <b>{speaker?.name ?? peek?.title ?? "Agente de estudo"}</b>
          <span className="small mono">
            {peek ? `${peek.kind}${peek.statusline?.model ? ` · ${peek.statusline.model}` : ""}` : tutor ? "conectado" : "nenhum conectado"}
            {focusName ? ` · ${focusName}` : ""}
            {week ? ` · semana ${week.numero}` : ""}
          </span>
        </span>
        <span className="grow" />
        {tutorTools("side")}
      </div>
      {sessionTabs}
      {tutorBody}
    </aside>
  );

  let center: React.ReactNode;
  if (onToday) center = lesson;
  else if (active === "mapa" && client)
    center = (
      <div className="sv-page sv-scrolly">
        <StudyMapView client={client} tick={tick} onSession={showSession} onOpenNote={(title) => void openTitle(title)} />
      </div>
    );
  else if (active === "plano" && client)
    center = (
      <div className="sv-page sv-scrolly">
        <StudyPlansView
          client={client}
          tick={tick}
          tutorName={tutor?.name ?? null}
          onPlanSession={showSession}
          onOpenNote={(title) => void openTitle(title)}
          startNew={wantNew}
          onStartNewUsed={() => setWantNew(false)}
        />
      </div>
    );
  else if (active === "notebooklm" && client)
    center = (
      <StudyNotebook
        client={client}
        tick={props.notebookTick}
        shown={!props.covered}
        info={props.webInfo}
        profiles={props.browserProfiles}
        defaultProfile={props.defaultProfile}
        onDesign={props.onWebDesign}
        onDevice={props.onWebDevice}
        onAskTutor={askTutor}
        agentName={tutor?.name ?? null}
        onError={onError}
      />
    );
  else if (note && note.path === active)
    center = (
      <article className="sv-note">
        <div className="sv-note-bar">
          <span className="sv-crumbs">
            {crumbs} {crumbs && "/"} <b>{note.title}</b>
          </span>
          <span className="grow" />
          <button type="button" className="sv-icon" title="Abrir no Brain" aria-label="Abrir no Brain" onClick={() => onOpenNote(note.title)}>
            <Icon d={ICON.graph} size={15} />
          </button>
          <button type="button" className="sv-icon" title="Abrir no Obsidian" aria-label="Abrir no Obsidian" onClick={() => client && void client.openInObsidian(note.path).catch((c) => onError(String(c)))}>
            <Icon d={ICON.note} size={15} />
          </button>
        </div>
        <div className="sv-note-body sv-scrolly">
          <h1 className="sv-note-title">{note.title}</h1>
          <StudyNote note={note} canAnswer={!!peek} onAnswer={answer} onLink={onLink} />
        </div>
      </article>
    );
  else center = <p className="sv-loading small">abrindo a nota…</p>;

  return (
    <div className="sv">
      {header}
      <div className="sv-body">
        {leftColumn}
        <main className="sv-center" data-tab={onToday ? "hoje" : isNote ? "nota" : active}>
          {center}
        </main>
        {onToday ? knowledge : sideChat}
      </div>
    </div>
  );
}
