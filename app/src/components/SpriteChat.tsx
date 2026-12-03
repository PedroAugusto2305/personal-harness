import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import templeDay from "../assets/templo-dia.jpg";
import templeNight from "../assets/templo-noite.jpg";
import { SpriteStage, type SpriteState, type StageSource } from "./AgentSprite";
import { FX_KINDS, fxFromRequest, type FxConfig, type FxKind, type FxStrength } from "./SpriteFx";
import { ICON, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import { clock } from "../lib/format";
import type { Agent, SpriteJob } from "../types";

/** De onde o próximo desenho parte: a sprite atual do agente, um rascunho ou do zero. */
type From = "atual" | "rascunho" | "zero";
type Backdrop = "escuro" | "dia" | "noite";

interface Request {
  prompt: string;
  from: From;
  base: string | null;
  references: string[];
}

interface Message {
  id: string;
  role: "voce" | "metis";
  text?: string;
  /** As imagens anexadas (data URL), para mostrar no balão. */
  refs?: string[];
  /** De onde partiu, em palavras ("ajustando a atual"). */
  tag?: string;
  /** O pedido que gerou os trabalhos (para "Outra versão"). */
  request?: Request;
  jobs?: SpriteJob[];
}

interface Props {
  client: CoreClient | null;
  /** O agente salvo (null no agente novo). */
  agent: Agent | null;
  name: string;
  description: string;
  color: string;
  /** O que o palco mostra sem rascunho escolhido: a sprite do agente ou o busto padrão. */
  current: StageSource;
  /** A sprite escolhida no chat (para agente novo, aplica ao criar). */
  chosen: string | null;
  onUse: (job: SpriteJob) => void;
  /** Botões da sprite atual (Enviar PNG, Usar a padrão) e o aviso do agente novo. */
  tools?: ReactNode;
}

/** Sugestões por tema: clicar põe a frase no pedido. */
const IDEAS: Record<string, string[]> = {
  Cabelo: ["cabelo longo e cacheado", "cabelo curto e grisalho", "careca com barba trançada", "coroa de louros no cabelo", "rabo de cavalo alto"],
  Roupa: ["toga branca com faixa na cor do agente", "quíton curto com cinto de couro", "manto com capuz e meandro dourado", "capa longa presa por fíbula"],
  Armadura: ["couraça de bronze", "elmo coríntio com penacho", "braçadeiras e grevas douradas", "sem armadura, só tecido"],
  Objeto: ["segura um pergaminho", "segura uma lira dourada", "escudo redondo e lança", "livro aberto numa mão", "uma balança de bronze"],
  Asas: ["asas de anjo brancas", "asas de dragão, uma delas rasgada", "asinhas nos tornozelos, como Hermes", "sem asas"],
  Cores: ["na cor do agente", "dourado e branco", "azul profundo e prata", "vermelho e bronze", "verde-oliva e ouro"],
  Jeito: ["expressão serena", "sorriso confiante", "olhar sério e concentrado", "mais jovem", "mais velho e sábio"],
  Magia: ["raios em volta do corpo", "espada envolta em fogo", "cajado com cristal aceso", "aura dourada divina", "runas acesas nas mãos"],
};

/** v1.13.0: as cores prontas dos efeitos vivos (vazio = automática, a da magia pintada). */
const FX_COLORS: [string, string][] = [
  ["#7fd8ff", "Azul elétrico"],
  ["#ffd166", "Ouro"],
  ["#b98cff", "Violeta arcano"],
  ["#ff7a3d", "Fogo"],
  ["#6dffb0", "Verde"],
  ["#ff5d8f", "Rosa"],
];
const FX_STRENGTHS: [FxStrength, string][] = [
  ["suave", "Suave"],
  ["normal", "Normal"],
  ["forte", "Forte"],
];

const fxKey = (fx: FxConfig) => `${fx.effects.join(",")}|${fx.color}|${fx.strength}`;
const savedFx = (agent: Agent | null): FxConfig => ({
  effects: FX_KINDS.map((kind) => kind.id).filter((kind) => agent?.effects?.includes(kind)),
  color: agent?.effect_color ?? "",
  strength: agent?.effect_strength === "suave" || agent?.effect_strength === "forte" ? agent.effect_strength : "normal",
});

/** v1.12.0: as poses dos estados, na ordem da folha que o GPT pinta (parado é a própria sprite). */
const POSE_STATES: [SpriteState, string][] = [
  ["idle", "Parado"],
  ["working", "Trabalhando"],
  ["waiting", "Esperando"],
  ["sleeping", "Dormindo"],
  ["done", "Concluiu"],
  ["error", "Erro"],
];

const MAX_REFS = 3;
const BACKDROP_KEY = "metis.sprite.fundo";

/** Uma imagem anexada vira data URL de no máximo 1536 px de lado (o núcleo aceita até 8 MB). */
async function toReference(file: Blob): Promise<string> {
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, 1536 / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(bitmap.width * scale));
  canvas.height = Math.max(1, Math.round(bitmap.height * scale));
  canvas.getContext("2d")!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  return canvas.toDataURL(file.type === "image/png" ? "image/png" : "image/jpeg", 0.9);
}

function loadBackdrop(): Backdrop {
  try {
    const saved = localStorage.getItem(BACKDROP_KEY);
    return saved === "dia" || saved === "noite" ? saved : "escuro";
  } catch {
    return "escuro";
  }
}

const FROM_TAG: Record<From, string> = {
  atual: "ajustando a atual",
  rascunho: "ajustando o rascunho",
  zero: "do zero",
};

/**
 * O estúdio da sprite (v1.12.0, pedido do Pedro: o chat era minúsculo num canto e sobrava a tela):
 * ocupa todo o espaço ao lado do formulário. À esquerda, o palco grande (a sprite atual ou o
 * rascunho escolhido, comparar os dois, ver no Templo de Métis de dia ou de noite) e a galeria dos
 * rascunhos do agente, que ficam guardados; à direita, o chat.
 *
 * No chat você diz as características e o GPT desenha (pela ferramenta de imagem do Codex, com o
 * seu plano) sempre no modelo da MÊTIS, arte pintada no estilo de League of Legends; a MÊTIS tira
 * o fundo e enquadra o personagem. O desenho parte da sprite atual do agente, de um rascunho ou do
 * zero; sai em 1 a 3 versões; leva imagens de referência (botão, colar ou arrastar); e cada
 * resultado pode virar a sprite, ser ajustado ou ganhar outra versão.
 */
export function SpriteChat({ client, agent, name, description, color, current, chosen, onUse, tools }: Props) {
  const hasSprite = !!agent?.sprite;
  const [messages, setMessages] = useState<Message[]>([]);
  const [history, setHistory] = useState<SpriteJob[]>([]);
  const [input, setInput] = useState("");
  const [refs, setRefs] = useState<string[]>([]);
  const [from, setFrom] = useState<From>(hasSprite ? "atual" : "zero");
  const [baseDraft, setBaseDraft] = useState<string | null>(null);
  const [versions, setVersions] = useState(1);
  const [topic, setTopic] = useState<string | null>(null);
  const [selected, setSelected] = useState<string | null>(null);
  const [compare, setCompare] = useState(false);
  const [backdrop, setBackdropState] = useState<Backdrop>(loadBackdrop);
  const [dragging, setDragging] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [now, setNow] = useState(Date.now());
  // Poses dos estados: a folha em andamento ou pronta para conferir, o estado no palco, tocar em sequência.
  const [posesJob, setPosesJob] = useState<SpriteJob | null>(null);
  const [posesApplied, setPosesApplied] = useState<string | null>(null);
  const [poseView, setPoseView] = useState<SpriteState | null>(null);
  const [playing, setPlaying] = useState(false);
  const [posesWish, setPosesWish] = useState("");
  const [posesProblem, setPosesProblem] = useState<string | null>(null);
  // Efeitos vivos (v1.13.0): o rascunho aparece na hora no palco e é salvo logo depois.
  const [fx, setFx] = useState<FxConfig>(() => savedFx(agent));
  const [fxNote, setFxNote] = useState<string | null>(null);
  const [fxProblem, setFxProblem] = useState<string | null>(null);
  const list = useRef<HTMLDivElement>(null);
  const box = useRef<HTMLTextAreaElement>(null);
  const picker = useRef<HTMLInputElement>(null);

  const setBackdrop = (value: Backdrop) => {
    setBackdropState(value);
    try {
      localStorage.setItem(BACKDROP_KEY, value);
    } catch {
      // sem armazenamento: vale só agora
    }
  };

  // A galeria do agente: os rascunhos guardados no núcleo (sobrevivem a reiniciar).
  useEffect(() => {
    if (!client || !agent) return;
    let alive = true;
    client
      .spriteHistory(agent.id, agent.name)
      .then((jobs) => alive && setHistory(jobs))
      .catch(() => undefined);
    return () => {
      alive = false;
    };
  }, [client, agent?.id, agent?.name]);

  const sessionJobs = useMemo(() => messages.flatMap((m) => m.jobs ?? []), [messages]);
  const running = sessionJobs.filter((job) => job.status === "running");
  const drafts = useMemo(() => {
    const seen = new Set<string>();
    const out: SpriteJob[] = [];
    for (const job of [...sessionJobs].reverse().concat(history)) {
      if (job.status !== "done" || seen.has(job.id)) continue;
      seen.add(job.id);
      out.push(job);
    }
    return out;
  }, [sessionJobs, history]);
  const byId = (id: string | null) => (id ? (drafts.find((job) => job.id === id) ?? null) : null);
  const shown = byId(selected);
  const base = from === "rascunho" ? byId(baseDraft) : null;

  // Acompanha os desenhos em andamento (cada um no seu tempo: o núcleo faz um de cada vez), as
  // sprites do chat e a folha de poses.
  const tracked = posesJob?.status === "running" ? [...running, posesJob] : running;
  const runningKey = tracked.map((job) => `${job.id}:${job.started_at ?? ""}`).join(",");
  useEffect(() => {
    if (!tracked.length || !client) return;
    const timer = window.setInterval(async () => {
      setNow(Date.now());
      for (const job of tracked) {
        try {
          const fresh = await client.spriteJob(job.id);
          if (fresh.kind === "poses") {
            if (fresh.status === job.status && fresh.started_at === job.started_at) continue;
            setPosesJob(fresh);
            if (fresh.status === "done") {
              // As poses novas vão para o palco, para conferir uma a uma.
              setSelected(null);
              setCompare(false);
              setPoseView("working");
            }
          } else if (fresh.status !== job.status || fresh.started_at !== job.started_at) {
            setMessages((all) =>
              all.map((m) =>
                m.jobs
                  ? {
                      ...m,
                      jobs: m.jobs.map((j) => (j.id === fresh.id ? fresh : j)),
                    }
                  : m,
              ),
            );
            if (fresh.status === "done") {
              // O desenho pronto vai para o palco, e o próximo pedido o ajusta.
              setSelected(fresh.id);
              setBaseDraft(fresh.id);
              setFrom((last) => (last === "zero" || last === "atual" ? "rascunho" : last));
            }
          }
        } catch {
          // núcleo reiniciou: o trabalho se perdeu
          if (job.kind === "poses") {
            setPosesJob({
              ...job,
              status: "error",
              error: "o núcleo reiniciou no meio do desenho",
            });
            continue;
          }
          setMessages((all) =>
            all.map((m) =>
              m.jobs
                ? {
                    ...m,
                    jobs: m.jobs.map((j) =>
                      j.id === job.id
                        ? {
                            ...j,
                            status: "error" as const,
                            error: "o núcleo reiniciou no meio do desenho",
                          }
                        : j,
                    ),
                  }
                : m,
            ),
          );
        }
      }
    }, 1500);
    return () => window.clearInterval(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [runningKey, client]);

  useEffect(() => {
    list.current?.scrollTo({
      top: list.current.scrollHeight,
      behavior: "smooth",
    });
  }, [messages.length, runningKey]);

  // A caixa do pedido cresce com o texto (até umas 6 linhas).
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    el.style.height = "auto";
    el.style.height = `${Math.min(el.scrollHeight, 150)}px`;
  }, [input]);

  const attach = async (files: Iterable<File>) => {
    setProblem(null);
    const images = [...files].filter((file) => file.type.startsWith("image/"));
    if (!images.length) return;
    const room = MAX_REFS - refs.length;
    if (room <= 0) {
      setProblem(`No máximo ${MAX_REFS} imagens de referência.`);
      return;
    }
    try {
      const urls = await Promise.all(images.slice(0, room).map(toReference));
      setRefs((all) => [...all, ...urls].slice(0, MAX_REFS));
      if (images.length > room) setProblem(`Só cabem ${MAX_REFS} imagens de referência; as outras ficaram de fora.`);
    } catch {
      setProblem("Não deu para ler a imagem.");
    }
  };

  const start = async (request: Request, count: number, into?: string) => {
    if (!client) return;
    const jobs: SpriteJob[] = [];
    let failure: string | null = null;
    for (let i = 0; i < count; i++) {
      try {
        jobs.push(
          await client.startSprite({
            prompt: request.prompt,
            name,
            description,
            color,
            base: request.from === "rascunho" ? request.base : null,
            agent: agent?.id ?? null,
            from_agent: request.from === "atual",
            references: request.references,
          }),
        );
      } catch (cause) {
        failure = cause instanceof Error ? cause.message : String(cause);
        break;
      }
    }
    setMessages((all) => {
      let next = all;
      if (into) next = next.map((m) => (m.id === into ? { ...m, jobs: [...(m.jobs ?? []), ...jobs] } : m));
      else if (jobs.length) next = [...next, { id: `m${jobs[0].id}`, role: "metis", request, jobs }];
      if (failure) next = [...next, { id: `e${Date.now()}`, role: "metis", text: failure }];
      return next;
    });
  };

  const send = async () => {
    const prompt = input.trim();
    if (!prompt || !client) return;
    const request: Request = {
      prompt,
      from: from === "atual" && !hasSprite ? "zero" : from,
      base: base?.id ?? null,
      references: refs,
    };
    if (request.from === "rascunho" && !request.base) request.from = "zero";
    setInput("");
    setRefs([]);
    setTopic(null);
    setProblem(null);
    setMessages((all) => [
      ...all,
      {
        id: `u${Date.now()}`,
        role: "voce",
        text: prompt,
        refs: request.references,
        tag: FROM_TAG[request.from],
      },
    ]);
    await start(request, versions);
  };

  const adjust = (job: SpriteJob) => {
    setBaseDraft(job.id);
    setFrom("rascunho");
    setSelected(job.id);
    box.current?.focus();
  };

  const addIdea = (idea: string) => {
    setInput((text) => (text.trim() ? `${text.trim().replace(/[,.;]$/, "")}, ${idea}` : idea));
    box.current?.focus();
  };

  const stageOf = (job: SpriteJob): StageSource => ({
    kind: "image",
    still: client!.spriteJobUrl(job.id),
    strip: null,
    frames: 0,
  });
  const comparing = compare && !!shown && hasSprite;

  // --- poses dos estados (v1.12.0)
  const proposal = posesJob?.status === "done" && posesApplied !== posesJob.id ? posesJob : null;
  const agentPoses = agent?.poses ?? [];
  const poseSource = (state: SpriteState): StageSource | null => {
    if (state === "idle") return hasSprite ? current : null;
    if (!client) return null;
    if (proposal)
      return {
        kind: "image",
        still: client.spriteJobPoseUrl(proposal.id, state),
        strip: null,
        frames: 0,
      };
    if (agent && agentPoses.includes(state))
      return {
        kind: "image",
        still: client.poseUrl(agent.id, state, agent.updated_at),
        strip: null,
        frames: 0,
      };
    return null;
  };
  const posed = poseView && !shown ? poseSource(poseView) : null;
  const posesKey = `${proposal?.id ?? ""}|${agentPoses.join(",")}|${agent?.updated_at ?? 0}`;

  // Um rascunho no palco tira a pose de lá.
  useEffect(() => {
    if (selected) {
      setPoseView(null);
      setPlaying(false);
    }
  }, [selected]);

  // As poses aplicadas chegam com a lista nova de agentes: só então a folha conferida sai.
  useEffect(() => {
    if (posesApplied && agentPoses.length) {
      setPosesJob(null);
      setPosesApplied(null);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [agent?.updated_at]);

  // "Tocar os estados": um estado de cada vez no palco, em volta.
  useEffect(() => {
    if (!playing) return;
    const order = POSE_STATES.map(([state]) => state).filter((state) => poseSource(state));
    if (order.length < 2) {
      setPlaying(false);
      return;
    }
    setSelected(null);
    setPoseView((view) => view ?? order[0]);
    const timer = window.setInterval(() => setPoseView((view) => order[(order.indexOf(view ?? order[0]) + 1) % order.length]), 2600);
    return () => window.clearInterval(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [playing, posesKey]);

  const startPoses = async () => {
    if (!client || !agent) return;
    setPosesProblem(null);
    try {
      setPosesJob(await client.startPoses(agent.id, posesWish.trim()));
      setPosesWish("");
    } catch (cause) {
      setPosesProblem(cause instanceof Error ? cause.message : String(cause));
    }
  };

  const applyPoses = async () => {
    if (!client || !agent || !proposal) return;
    setPosesProblem(null);
    try {
      await client.usePoses(agent.id, proposal.id);
      setPosesApplied(proposal.id);
    } catch (cause) {
      setPosesProblem(cause instanceof Error ? cause.message : String(cause));
    }
  };

  const removePoses = async () => {
    if (!client || !agent) return;
    setPlaying(false);
    setPoseView(null);
    try {
      await client.clearPoses(agent.id);
    } catch (cause) {
      setPosesProblem(cause instanceof Error ? cause.message : String(cause));
    }
  };

  // --- efeitos vivos (v1.13.0)
  const savedKey = fxKey(savedFx(agent));
  useEffect(() => {
    if (!client || !agent || fxKey(fx) === savedKey) return;
    const timer = window.setTimeout(() => {
      setFxProblem(null);
      client.setEffects(agent.id, fx).catch((cause) => setFxProblem(cause instanceof Error ? cause.message : String(cause)));
    }, 350);
    return () => window.clearTimeout(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fxKey(fx), savedKey]);

  const toggleFx = (kind: FxKind) => {
    setFxNote(null);
    setFx((value) => ({ ...value, effects: value.effects.includes(kind) ? value.effects.filter((k) => k !== kind) : [...value.effects, kind] }));
  };

  /** Usar um desenho: se o pedido falava em raio, fogo, aura ou magia e o agente não tem efeito
   * nenhum, os que combinam já ligam (o Pedro desliga ou troca na seção Efeitos vivos). */
  const use = (job: SpriteJob) => {
    onUse(job);
    if (!agent || fx.effects.length) return;
    const found = fxFromRequest(`${job.prompt} ${job.note ?? ""}`);
    if (!found.length) return;
    setFx((value) => ({ ...value, effects: found }));
    const names = found.map((kind) => FX_KINDS.find((k) => k.id === kind)?.label ?? kind);
    setFxNote(`Liguei ${names.join(" e ")} pelo que o pedido descreve: a tela anima em volta da sprite. Mude abaixo quando quiser.`);
  };
  const live: FxConfig | null = agent && fx.effects.length ? fx : null;

  const poseLabel = (state: SpriteState) => POSE_STATES.find(([key]) => key === state)?.[1] ?? state;
  const cost = versions > 1 ? `${versions} desenhos do seu plano` : "1 desenho do seu plano";

  return (
    <section
      className="ae-studio"
      aria-label="Estúdio da sprite"
      data-dragging={dragging ? "true" : undefined}
      onDragOver={(event) => {
        if (![...event.dataTransfer.types].includes("Files")) return;
        event.preventDefault();
        setDragging(true);
      }}
      onDragLeave={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setDragging(false);
      }}
      onDrop={(event) => {
        event.preventDefault();
        setDragging(false);
        void attach(event.dataTransfer.files);
      }}
    >
      <div className="studio-grid">
        <div className="studio-stage">
          <div className="studio-bar">
            <span className="ae-label">Sprite</span>
            <span className="studio-bar-tools">
              {shown && hasSprite && (
                <button type="button" className={compare ? "chip on" : "chip"} onClick={() => setCompare((on) => !on)} aria-pressed={compare}>
                  <Icon d={ICON.split} size={12} />
                  Comparar com a atual
                </button>
              )}
              <span className="studio-seg" role="group" aria-label="Fundo do palco">
                {(
                  [
                    ["escuro", "Escuro", ICON.panel],
                    ["dia", "Templo de dia", ICON.sun],
                    ["noite", "Templo de noite", ICON.moon],
                  ] as const
                ).map(([value, label, icon]) => (
                  <button
                    key={value}
                    type="button"
                    title={label}
                    aria-label={label}
                    aria-pressed={backdrop === value}
                    className={backdrop === value ? "on" : ""}
                    onClick={() => setBackdrop(value)}
                  >
                    <Icon d={icon} size={13} />
                  </button>
                ))}
              </span>
            </span>
          </div>

          <div
            className="ae-hero studio-hero"
            data-backdrop={backdrop}
            data-compare={comparing ? "true" : undefined}
            style={{
              ["--glow" as string]: color,
              ...(backdrop !== "escuro"
                ? {
                    ["--temple" as string]: `url("${backdrop === "dia" ? templeDay : templeNight}")`,
                  }
                : {}),
            }}
          >
            <span className="ae-hero-glow" aria-hidden="true" />
            {comparing ? (
              <>
                <figure className="studio-half">
                  <span className="ae-hero-floor" aria-hidden="true" />
                  <SpriteStage className="ae-hero-figure" source={current} label="Sprite atual" fx={live} fxColor={color} />
                  <figcaption>Atual</figcaption>
                </figure>
                <figure className="studio-half">
                  <span className="ae-hero-floor" aria-hidden="true" />
                  <SpriteStage className="ae-hero-figure" source={stageOf(shown!)} label="Rascunho" fx={live} fxColor={color} />
                  <figcaption>Rascunho</figcaption>
                </figure>
              </>
            ) : posed && poseView ? (
              <>
                <span className="ae-hero-floor" aria-hidden="true" />
                <SpriteStage className="ae-hero-figure" source={posed} state={poseView} label={`Pose: ${poseLabel(poseView)}`} fx={live} fxColor={color} />
              </>
            ) : (
              <>
                <span className="ae-hero-floor" aria-hidden="true" />
                <SpriteStage
                  className="ae-hero-figure"
                  source={shown && client ? stageOf(shown) : current}
                  label={shown ? "Rascunho da sprite" : `Sprite de ${name.trim() || "o agente novo"}`}
                  fx={live}
                  fxColor={color}
                />
              </>
            )}
            <span className="studio-badge">
              {posed && poseView
                ? `pose · ${poseLabel(poseView).toLowerCase()}${proposal && poseView !== "idle" ? " · nova" : ""}`
                : shown
                  ? chosen === shown.id
                    ? "rascunho · em uso"
                    : "rascunho"
                  : hasSprite
                    ? "sprite atual"
                    : agent
                      ? "busto padrão"
                      : "agente novo"}
            </span>
          </div>

          {shown ? (
            <div className="studio-caption">
              <span className="studio-prompt" title={shown.prompt}>
                {shown.note || shown.prompt}
              </span>
              <span className="form-buttons">
                <button type="button" className={chosen === shown.id ? "btn" : "btn primary"} disabled={chosen === shown.id} onClick={() => use(shown)}>
                  <Icon d={ICON.check} size={13} strokeWidth={2.2} />
                  {chosen === shown.id ? "Em uso" : "Usar esta"}
                </button>
                <button type="button" className="btn" onClick={() => adjust(shown)}>
                  <Icon d={ICON.edit} size={13} />
                  Ajustar esta
                </button>
                <button type="button" className="btn ghost" onClick={() => setSelected(null)} title="Volta o palco para a sprite atual">
                  <Icon d={ICON.close} size={12} />
                </button>
              </span>
            </div>
          ) : (
            tools && <div className="studio-caption">{tools}</div>
          )}

          <div className="studio-fx" aria-label="Efeitos vivos">
            <div className="studio-poses-head">
              <span className="ae-label">Efeitos vivos</span>
              <span className="small studio-fx-free">a tela anima · não gasta desenho</span>
            </div>
            {!agent ? (
              <p className="small studio-empty">Os efeitos andam em volta da sprite do agente: crie o agente e escolha a sprite antes.</p>
            ) : !hasSprite ? (
              <p className="small studio-empty">Os efeitos andam em volta da sprite pintada: escolha uma sprite antes.</p>
            ) : (
              <>
                <div className="studio-fx-kinds" role="group" aria-label="Quais efeitos">
                  {FX_KINDS.map((kind) => {
                    const on = fx.effects.includes(kind.id);
                    return (
                      <button
                        key={kind.id}
                        type="button"
                        className={on ? "chip on" : "chip"}
                        aria-pressed={on}
                        title={kind.hint}
                        onClick={() => toggleFx(kind.id)}
                      >
                        <Icon d={kind.id === "raios" ? ICON.bolt : kind.id === "aura" ? ICON.sun : kind.id === "faiscas" ? ICON.spark : ICON.star} size={12} />
                        {kind.label}
                      </button>
                    );
                  })}
                </div>
                {fx.effects.length > 0 && (
                  <div className="studio-fx-row">
                    <span className="studio-fx-colors" role="group" aria-label="Cor dos efeitos">
                      <button
                        type="button"
                        className={fx.color ? "chip" : "chip on"}
                        aria-pressed={!fx.color}
                        title="A cor da magia pintada na sprite (sem magia pintada, a cor do agente)"
                        onClick={() => setFx((value) => ({ ...value, color: "" }))}
                      >
                        Automática
                      </button>
                      {[[color, "Cor do agente"] as [string, string], ...FX_COLORS].map(([hex, label]) => (
                        <button
                          key={label}
                          type="button"
                          className="studio-fx-swatch"
                          aria-label={label}
                          title={label}
                          aria-pressed={fx.color.toLowerCase() === hex.toLowerCase()}
                          style={{ background: hex }}
                          onClick={() => setFx((value) => ({ ...value, color: hex.toLowerCase() }))}
                        />
                      ))}
                      <label className="studio-fx-swatch studio-fx-pick" title="Outra cor">
                        <input
                          type="color"
                          value={fx.color || color}
                          aria-label="Outra cor"
                          onChange={(event) => setFx((value) => ({ ...value, color: event.target.value.toLowerCase() }))}
                        />
                      </label>
                    </span>
                    <span className="studio-seg studio-fx-strength" role="group" aria-label="Força dos efeitos">
                      {FX_STRENGTHS.map(([value, label]) => (
                        <button
                          key={value}
                          type="button"
                          aria-pressed={fx.strength === value}
                          className={fx.strength === value ? "on" : ""}
                          onClick={() => setFx((current) => ({ ...current, strength: value }))}
                        >
                          {label}
                        </button>
                      ))}
                    </span>
                  </div>
                )}
                {fxNote && <p className="small studio-fx-note">{fxNote}</p>}
                {fxProblem && <p className="small error-text">{fxProblem}</p>}
                <p className="small studio-hint">
                  Raios estalam em volta do corpo e saem do que está aceso; a aura pulsa no contorno; faíscas sobem da magia; o brilho faz piscar a arma, as
                  runas e os olhos pintados. Na Casa, trabalhando estala mais e dormindo quase apaga.
                </p>
              </>
            )}
          </div>

          <div className="studio-poses" aria-label="Poses dos estados">
            <div className="studio-poses-head">
              <span className="ae-label">Poses dos estados{proposal ? " · novas, para conferir" : ""}</span>
              {POSE_STATES.filter(([state]) => poseSource(state)).length > 1 && (
                <button type="button" className={playing ? "chip on" : "chip"} aria-pressed={playing} onClick={() => setPlaying((on) => !on)}>
                  <Icon d={playing ? ICON.stop : ICON.play} size={11} />
                  {playing ? "Parar" : "Tocar os estados"}
                </button>
              )}
            </div>
            {hasSprite && (
              <div className="studio-pose-tiles">
                {POSE_STATES.map(([state, label]) => {
                  const source = poseSource(state);
                  return (
                    <button
                      key={state}
                      type="button"
                      className="studio-thumb studio-pose"
                      data-on={posed && poseView === state ? "true" : undefined}
                      disabled={!source}
                      title={source ? `Ver ${label.toLowerCase()} no palco` : `Sem pose de ${label.toLowerCase()} ainda`}
                      onClick={() => {
                        setPlaying(false);
                        setSelected(null);
                        setCompare(false);
                        setPoseView((view) => (view === state ? null : state));
                      }}
                    >
                      {source ? (
                        <SpriteStage className="studio-thumb-figure" source={source} label={label} />
                      ) : (
                        <span className="studio-thumb-figure studio-pose-empty">sem pose</span>
                      )}
                      <span>{label}</span>
                    </button>
                  );
                })}
              </div>
            )}
            <div className="studio-poses-actions">
              {!agent ? (
                <p className="small studio-empty">As poses saem da sprite do agente: crie o agente e escolha a sprite antes.</p>
              ) : !hasSprite ? (
                <p className="small studio-empty">As poses saem da sprite atual: escolha uma sprite antes.</p>
              ) : posesJob?.status === "running" ? (
                <span className="drawing">
                  <span className="rec-dot" aria-hidden="true" />
                  {posesJob.started_at
                    ? `o GPT está pintando as poses… ${clock((now - posesJob.started_at * 1000) / 1000)}`
                    : "na fila, esperando o desenho anterior…"}
                  <button type="button" className="btn ghost small-btn" onClick={() => client && void client.cancelSprite(posesJob.id).catch(() => undefined)}>
                    Cancelar
                  </button>
                </span>
              ) : proposal ? (
                <>
                  <span className="small studio-poses-note">Poses novas prontas: confira cada estado (ou toque em sequência) antes de usar.</span>
                  <span className="form-buttons">
                    <button type="button" className="btn primary" onClick={() => void applyPoses()}>
                      <Icon d={ICON.check} size={13} strokeWidth={2.2} />
                      Usar estas poses
                    </button>
                    <button
                      type="button"
                      className="btn ghost"
                      onClick={() => {
                        setPosesJob(null);
                        setPoseView(null);
                        setPlaying(false);
                      }}
                    >
                      Descartar
                    </button>
                  </span>
                </>
              ) : (
                <>
                  <input
                    className="studio-poses-wish"
                    value={posesWish}
                    maxLength={600}
                    onChange={(event) => setPosesWish(event.target.value)}
                    onKeyDown={(event) => {
                      if (event.key === "Enter" && !event.nativeEvent.isComposing) {
                        event.preventDefault();
                        void startPoses();
                      }
                    }}
                    placeholder="Algo a mais nas poses? Ex.: dormindo sentado no escudo"
                  />
                  <button type="button" className={agentPoses.length ? "btn" : "btn primary"} onClick={() => void startPoses()} disabled={!client}>
                    <Icon d={ICON.spark} size={13} />
                    {agentPoses.length ? "Pintar de novo" : "Gerar as poses"}
                  </button>
                  {agentPoses.length > 0 && (
                    <button
                      type="button"
                      className="btn ghost"
                      onClick={() => void removePoses()}
                      title="A Casa volta a mostrar a sprite parada em todos os estados"
                    >
                      Tirar as poses
                    </button>
                  )}
                </>
              )}
            </div>
            {posesJob?.status === "error" && (
              <p className="small error-text">{posesJob.error === "cancelado" ? "Poses canceladas." : `Não deu: ${posesJob.error}`}</p>
            )}
            {posesProblem && <p className="small error-text">{posesProblem}</p>}
            {agent && hasSprite && !proposal && posesJob?.status !== "running" && (
              <p className="small studio-hint">
                1 desenho do seu plano: o GPT pinta as 5 poses numa folha só, a partir da sprite atual, e a Casa troca a pose conforme o estado. Trocar a sprite
                tira as poses.
              </p>
            )}
          </div>

          <div className="studio-gallery" aria-label="Rascunhos">
            <span className="ae-label">Rascunhos {drafts.length ? `· ${drafts.length}` : ""}</span>
            {drafts.length === 0 ? (
              <p className="small studio-empty">Os desenhos do chat aparecem aqui e ficam guardados: dá para voltar a qualquer um e usar depois.</p>
            ) : (
              <div className="studio-thumbs">
                {hasSprite && (
                  <button type="button" className="studio-thumb" data-on={!shown ? "true" : undefined} onClick={() => setSelected(null)} title="A sprite atual">
                    <SpriteStage className="studio-thumb-figure" source={current} label="Sprite atual" />
                    <span>atual</span>
                  </button>
                )}
                {drafts.map((job) => (
                  <button
                    key={job.id}
                    type="button"
                    className="studio-thumb"
                    data-on={shown?.id === job.id ? "true" : undefined}
                    data-used={chosen === job.id ? "true" : undefined}
                    onClick={() => setSelected(job.id)}
                    onDoubleClick={() => use(job)}
                    title={`${job.prompt}\nclique para ver no palco · dois cliques usam esta`}
                  >
                    {client && <SpriteStage className="studio-thumb-figure" source={stageOf(job)} label={job.prompt} />}
                    <span>
                      {chosen === job.id ? "em uso" : new Date(job.created_at * 1000).toLocaleDateString("pt-BR", { day: "2-digit", month: "2-digit" })}
                    </span>
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="studio-chat sprite-chat">
          <div className="sprite-chat-head">
            {client && <img className="sprite-model" src={client.spriteModelUrl()} alt="Modelo das sprites" title="Toda sprite sai neste modelo" />}
            <span className="sprite-chat-title">
              <span className="setting-label">Criar a sprite por prompt</span>
              <span className="small">
                Toda sprite sai neste modelo: corpo inteiro, greco-romana, arte pintada no estilo de League of Legends. Você diz as características; o GPT
                desenha pelo Codex, com o seu plano.
              </span>
            </span>
          </div>

          <div className="sprite-chat-list" ref={list}>
            {messages.length === 0 && (
              <div className="studio-welcome small">
                {hasSprite
                  ? "O próximo pedido ajusta a sprite atual: diga só o que mudar. Para outro personagem, escolha “Do zero” embaixo."
                  : "Descreva o personagem: cabelo, roupa, armadura, cores e o objeto que ele segura. Dá para anexar imagens de referência."}
              </div>
            )}
            {messages.map((message) =>
              message.role === "voce" ? (
                <div key={message.id} className="bubble mine">
                  {message.tag && <span className="studio-tag">{message.tag}</span>}
                  {message.text}
                  {!!message.refs?.length && (
                    <span className="studio-refs">
                      {message.refs.map((url, index) => (
                        <img key={index} src={url} alt={`Referência ${index + 1}`} />
                      ))}
                    </span>
                  )}
                </div>
              ) : (
                <div key={message.id} className="bubble theirs studio-answer">
                  {message.text && <span className="error-text">{message.text}</span>}
                  {message.jobs?.map((job) => (
                    <div key={job.id} className="studio-job">
                      {job.status === "running" && (
                        <span className="drawing">
                          <span className="rec-dot" aria-hidden="true" />
                          {job.started_at
                            ? `o GPT está ${job.base || job.from_agent ? "ajustando" : "desenhando"}… ${clock((now - job.started_at * 1000) / 1000)}`
                            : "na fila, esperando o desenho anterior…"}
                          <button
                            type="button"
                            className="btn ghost small-btn"
                            onClick={() => client && void client.cancelSprite(job.id).catch(() => undefined)}
                          >
                            Cancelar
                          </button>
                        </span>
                      )}
                      {job.status === "error" && <span className="error-text">{job.error === "cancelado" ? "Cancelado." : `Não deu: ${job.error}`}</span>}
                      {job.status === "done" && client && (
                        <div className="sprite-result" data-on={shown?.id === job.id ? "true" : undefined}>
                          <button type="button" className="studio-result-pic" onClick={() => setSelected(job.id)} title="Ver no palco">
                            <SpriteStage className="sprite-preview" label="Sprite gerada" source={stageOf(job)} />
                          </button>
                          <div className="sprite-result-side">
                            {job.note && <span className="small">{job.note}</span>}
                            <div className="form-buttons">
                              <button type="button" className={chosen === job.id ? "btn" : "btn primary"} disabled={chosen === job.id} onClick={() => use(job)}>
                                <Icon d={ICON.check} size={13} strokeWidth={2.2} />
                                {chosen === job.id ? "Em uso" : "Usar esta"}
                              </button>
                              <button type="button" className="btn" onClick={() => adjust(job)}>
                                Ajustar esta
                              </button>
                              {message.request && (
                                <button
                                  type="button"
                                  className="btn ghost"
                                  onClick={() => void start(message.request!, 1, message.id)}
                                  title="O mesmo pedido, outra vez"
                                >
                                  <Icon d={ICON.refresh} size={12} />
                                  Outra versão
                                </button>
                              )}
                            </div>
                          </div>
                        </div>
                      )}
                    </div>
                  ))}
                </div>
              ),
            )}
          </div>

          {/* Sem <form>: o chat fica dentro da tela do formulário do agente, e form dentro de form recarrega a página. */}
          <div className="studio-composer">
            <div className="studio-topics" role="group" aria-label="Sugestões">
              {Object.keys(IDEAS).map((name) => (
                <button
                  key={name}
                  type="button"
                  className={topic === name ? "chip on" : "chip"}
                  aria-pressed={topic === name}
                  onClick={() => setTopic((t) => (t === name ? null : name))}
                >
                  {name}
                </button>
              ))}
            </div>
            {topic && (
              <div className="sprite-ideas">
                {IDEAS[topic].map((idea) => (
                  <button
                    key={idea}
                    type="button"
                    className="pill"
                    onClick={() => addIdea(idea === "na cor do agente" ? `cores na cor do agente (${color})` : idea)}
                  >
                    + {idea}
                  </button>
                ))}
              </div>
            )}

            {refs.length > 0 && (
              <div className="studio-refs editing">
                {refs.map((url, index) => (
                  <span key={index} className="studio-ref">
                    <img src={url} alt={`Referência ${index + 1}`} />
                    <button type="button" aria-label="Tirar a referência" onClick={() => setRefs((all) => all.filter((_, i) => i !== index))}>
                      <Icon d={ICON.close} size={10} strokeWidth={2.4} />
                    </button>
                  </span>
                ))}
              </div>
            )}

            <div className="studio-input">
              <textarea
                ref={box}
                rows={1}
                value={input}
                onChange={(e) => setInput(e.target.value)}
                placeholder={
                  from === "atual" && hasSprite
                    ? "O que mudar na sprite atual? Ex.: tire o elmo, asas de dragão"
                    : from === "rascunho" && base
                      ? "O que mudar no rascunho? Ex.: cabelo mais curto, manto verde"
                      : "Características: cabelo, roupa, cores e o objeto que segura"
                }
                disabled={!client}
                maxLength={2000}
                onPaste={(event) => {
                  const files = [...event.clipboardData.files].filter((file) => file.type.startsWith("image/"));
                  if (files.length) {
                    event.preventDefault();
                    void attach(files);
                  }
                }}
                onKeyDown={(event) => {
                  if (event.key === "Enter" && !event.shiftKey && !event.nativeEvent.isComposing) {
                    event.preventDefault();
                    void send();
                  }
                }}
              />
              <button
                type="button"
                className="send"
                onClick={() => void send()}
                disabled={!input.trim() || !client}
                aria-label="Gerar sprite"
                title={`Gerar (${cost})`}
              >
                <Icon d={ICON.send} size={15} strokeWidth={2.2} />
              </button>
            </div>

            <div className="studio-options">
              <span className="studio-seg" role="group" aria-label="De onde parte">
                {hasSprite && (
                  <button type="button" className={from === "atual" ? "on" : ""} aria-pressed={from === "atual"} onClick={() => setFrom("atual")}>
                    Sprite atual
                  </button>
                )}
                {drafts.length > 0 && (
                  <button
                    type="button"
                    className={from === "rascunho" ? "on" : ""}
                    aria-pressed={from === "rascunho"}
                    onClick={() => {
                      setFrom("rascunho");
                      setBaseDraft((id) => id ?? shown?.id ?? drafts[0].id);
                    }}
                    title={base ? `Ajusta: ${base.prompt}` : "Ajusta um rascunho"}
                  >
                    {base && from === "rascunho" && client && <img className="studio-seg-pic" src={client.spriteJobUrl(base.id)} alt="" />}
                    Rascunho
                  </button>
                )}
                <button type="button" className={from === "zero" ? "on" : ""} aria-pressed={from === "zero"} onClick={() => setFrom("zero")}>
                  Do zero
                </button>
              </span>
              <span className="studio-seg" role="group" aria-label="Versões">
                {[1, 2, 3].map((n) => (
                  <button
                    key={n}
                    type="button"
                    className={versions === n ? "on" : ""}
                    aria-pressed={versions === n}
                    onClick={() => setVersions(n)}
                    title={`${n} ${n > 1 ? "versões" : "versão"} de uma vez`}
                  >
                    {n}×
                  </button>
                ))}
              </span>
              <button
                type="button"
                className="chip"
                onClick={() => picker.current?.click()}
                disabled={refs.length >= MAX_REFS}
                title="Imagens de referência (também dá para colar ou arrastar)"
              >
                <Icon d={ICON.clip} size={12} />
                Referência
              </button>
              <input
                ref={picker}
                type="file"
                accept="image/*"
                multiple
                hidden
                onChange={(event) => {
                  const files = event.target.files ? [...event.target.files] : [];
                  event.target.value = "";
                  void attach(files);
                }}
              />
            </div>
            <p className="small studio-hint">
              {problem ??
                (running.length
                  ? `${running.length} desenho${running.length > 1 ? "s" : ""} em andamento, um de cada vez.`
                  : `Enter gera · Shift+Enter quebra a linha · ${cost}`)}
            </p>
          </div>
        </div>
      </div>
      {dragging && <div className="studio-drop">Solte para anexar como referência</div>}
    </section>
  );
}
