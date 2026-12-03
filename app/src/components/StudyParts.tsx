import { useEffect, useMemo, useState } from "react";
import { ICON, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import type { Agent, Session, StudyConcept, StudyMap, StudyPlanInfo, StudyProposalStatus, StudySessionKind } from "../types";
import { AgentAvatar } from "./AgentSprite";

const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));

export const DOMAIN_LABEL = ["não vi", "ouvi falar", "entendo com ajuda", "faço sozinho", "consigo ensinar"];

function dayLabel(date: string | null): string {
  if (!date) return "—";
  const [, m, d] = date.split("-");
  return `${d}/${m}`;
}

/** 2026-11-16 → 16/11 */
function short(date: string): string {
  return /^\d{4}-\d{2}-\d{2}$/.test(date) ? `${date.slice(8, 10)}/${date.slice(5, 7)}` : date || "—";
}

/** O dia local em AAAA-MM-DD (toISOString daria o dia em UTC). */
function todayIso(): string {
  const day = new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${day.getFullYear()}-${pad(day.getMonth() + 1)}-${pad(day.getDate())}`;
}

/** 35 → "35 min"; 250 → "4 h 10"; 120 → "2 h". */
export function minutesLabel(total: number): string {
  const m = Math.round(total);
  if (m < 60) return `${m} min`;
  const h = Math.floor(m / 60);
  const rest = m % 60;
  return rest ? `${h} h ${String(rest).padStart(2, "0")}` : `${h} h`;
}

/** Calibração: 0 = a confiança bate com o acerto; perto de 1 = confiante e errando (ou o contrário). */
function calibrationLabel(value: number | null): string {
  if (value == null) return "sem dado";
  if (value < 0.2) return "calibrado";
  if (value < 0.4) return "um pouco descalibrado";
  return "descalibrado";
}

/**
 * v1.9.0: o que a barra do conceito mostra. Medido = a taxa de acerto das respostas registradas
 * (sem resposta, o domínio marcado de 0 a 4). O que você acha = a confiança média (1 a 5) das
 * mesmas respostas, só quando há resposta: é a mesma conta da calibração do núcleo.
 */
export function knowOf(c: StudyConcept) {
  const answered = c.acertos + c.erros;
  const measured = answered > 0 ? c.acertos / answered : Math.max(0, Math.min(4, c.dominio)) / 4;
  const guess = answered > 0 && c.confianca_media ? Math.max(0, Math.min(1, (c.confianca_media - 1) / 4)) : null;
  const gap = guess == null ? 0 : guess - measured;
  const note = c.vencido ? "revisar hoje" : gap >= 0.25 ? "achava que sabia mais" : gap <= -0.25 ? "sabe mais do que acha" : "";
  const tone = c.vencido || Math.abs(gap) >= 0.25 ? "warn" : "";
  return { answered, measured, guess, note, tone };
}

/** A barra do conceito: o medido em cor e um traço no que você achava que sabia. */
export function KnowBar({ concept, onOpen }: { concept: StudyConcept; onOpen?: (title: string) => void }) {
  const k = knowOf(concept);
  const level = k.measured >= 0.7 ? "high" : k.measured >= 0.4 ? "mid" : "low";
  const detail = [
    DOMAIN_LABEL[Math.max(0, Math.min(4, concept.dominio))],
    k.answered ? `${concept.acertos} acerto${concept.acertos === 1 ? "" : "s"} e ${concept.erros} erro${concept.erros === 1 ? "" : "s"}` : "sem resposta registrada",
    k.guess != null ? `você achava ${Math.round(k.guess * 100)}%` : "",
    `revisão ${concept.vencido ? "hoje" : dayLabel(concept.proxima_revisao)}`,
  ]
    .filter(Boolean)
    .join(" · ");
  const name = onOpen ? (
    <button type="button" className="sk-name" onClick={() => onOpen(concept.titulo)} title={`Abrir a nota · ${detail}`}>
      {concept.titulo}
    </button>
  ) : (
    <span className="sk-name" title={detail}>
      {concept.titulo}
    </span>
  );
  return (
    <div className="sk-row">
      <div className="sk-line">
        {name}
        {k.note && (
          <span className="sk-note" data-tone={k.tone || undefined}>
            {k.note}
          </span>
        )}
      </div>
      <div className="sk-bar" role="img" aria-label={`${concept.titulo}: medido ${Math.round(k.measured * 100)}%${k.guess != null ? `, você achava ${Math.round(k.guess * 100)}%` : ""}`}>
        <span className="sk-fill" data-level={level} style={{ width: `${Math.max(2, k.measured * 100)}%` }} />
        {k.guess != null && <span className="sk-guess" style={{ left: `${k.guess * 100}%` }} title="quanto você achava que sabia" />}
      </div>
    </div>
  );
}

export function KnowLegend() {
  return (
    <div className="sk-legend">
      <span>
        <span className="sk-legend-fill" />
        medido
      </span>
      <span>
        <span className="sk-legend-guess" />o que você achava
      </span>
    </div>
  );
}

/** Os conceitos que valem a barra no painel do Hoje: vencidos, os da semana e os mais descalibrados. */
export function pickConcepts(list: StudyConcept[], week: number | null, limit: number): StudyConcept[] {
  const score = (c: StudyConcept) => {
    const k = knowOf(c);
    return (c.vencido ? 8 : 0) + (week != null && String(c.semana ?? "") === String(week) ? 4 : 0) + (k.answered ? 2 : 0) + Math.abs(k.guess == null ? 0 : k.guess - k.measured);
  };
  return [...list].sort((a, b) => score(b) - score(a) || a.titulo.localeCompare(b.titulo)).slice(0, limit);
}

/** Botões das sessões com o agente de estudo: cada uma abre um terminal com o pedido certo. */
export function StudyActions({
  client,
  dueCount,
  onSession,
}: {
  client: CoreClient;
  dueCount: number;
  onSession: (session: Session) => void;
}) {
  const [busy, setBusy] = useState<StudySessionKind | null>(null);
  const [error, setError] = useState<string | null>(null);
  const open = async (kind: StudySessionKind) => {
    setBusy(kind);
    setError(null);
    try {
      onSession(await client.studySession(kind));
    } catch (cause) {
      setError(message(cause));
    } finally {
      setBusy(null);
    }
  };
  return (
    <div className="study-actions">
      <button type="button" className="btn primary" disabled={!!busy || dueCount === 0} onClick={() => void open("revisar")} title="Só os conceitos que vencem hoje, uma pergunta por conceito">
        {busy === "revisar" ? "Abrindo…" : `Revisar ${dueCount} vencido${dueCount === 1 ? "" : "s"}`}
      </button>
      <button type="button" className="btn" disabled={!!busy} onClick={() => void open("medir")} title="Diagnóstico da semana: você prevê a resposta e diz a confiança antes da explicação">
        {busy === "medir" ? "Abrindo…" : "Medir o que eu sei"}
      </button>
      <button type="button" className="btn" disabled={!!busy} onClick={() => void open("praticar")} title="Um exercício do foco da semana, no repositório do projeto">
        {busy === "praticar" ? "Abrindo…" : "Praticar"}
      </button>
      {error && <p className="small error-box">{error}</p>}
    </div>
  );
}

/**
 * v1.9.0: o cronograma do plano em foco, semana a semana, na coluna da esquerda do Estudo (o
 * protótipo aprovado). As semanas que passaram, a de hoje (com os minutos contra as horas por
 * semana do plano, quando o plano diz as horas) e as que vêm. A proposta do agente de estudo
 * marca as semanas que ela troca e fica num cartão embaixo, com o caminho para revisar.
 */
export function StudySchedule({
  client,
  tick,
  plan,
  minutes,
  agents,
  tutorName,
  onReview,
  onNewPlan,
}: {
  client: CoreClient;
  tick: number;
  /** O plano em foco ("" = nenhum ativo). */
  plan: string;
  /** Os minutos desta semana no plano (o placar do Pomodoro). */
  minutes: number;
  agents: Agent[];
  tutorName: string | null;
  onReview: () => void;
  onNewPlan: () => void;
}) {
  const [detail, setDetail] = useState<StudyPlanInfo | null>(null);
  const [proposal, setProposal] = useState<StudyProposalStatus | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!plan) {
      setDetail(null);
      setProposal(null);
      return;
    }
    let alive = true;
    client
      .studyPlanDetail(plan)
      .then((value) => alive && (setDetail(value), setError(null)))
      .catch((cause) => alive && setError(message(cause)));
    client
      .studyProposal(plan)
      .then((value) => alive && setProposal(value))
      .catch(() => alive && setProposal(null));
    return () => {
      alive = false;
    };
  }, [client, plan, tick]);

  const weeks = detail && detail.nome === plan ? (detail.cronograma ?? []) : [];
  const today = todayIso();
  const review = proposal?.estado === "pronta" ? proposal.proposta : null;
  const changed = useMemo(() => (review ? review.semanas.filter((w) => !w.igual) : []), [review]);
  const author = review?.autor || tutorName || "O agente de estudo";
  const authorAgent = agents.find((a) => a.name === author) ?? null;
  const passed = weeks.filter((w) => w.fim && w.fim < today).length;
  const target = Number((detail?.horas_semana ?? "").replace(",", ".")) * 60;

  if (!plan) {
    return (
      <div className="ss-empty">
        <p className="small">Nenhum plano em foco. Um plano vira um projeto no Brain com o cronograma do período, e o agente de estudo ajuda a montar cada semana.</p>
        <button type="button" className="btn primary" onClick={onNewPlan}>
          <Icon d={ICON.plus} size={14} />
          Novo plano
        </button>
      </div>
    );
  }

  return (
    <>
      <div className="ss-head">
        <span className="sv-label">Cronograma{weeks.length ? ` · ${weeks.length} semana${weeks.length === 1 ? "" : "s"}` : ""}</span>
        {weeks.length > 0 && (
          <span className="ss-pct mono" title={`${passed} de ${weeks.length} semanas já passaram`}>
            {Math.round((passed / weeks.length) * 100)}%
          </span>
        )}
      </div>
      {error && !detail && <p className="small error-box">{error}</p>}
      {detail && weeks.length === 0 && (
        <p className="small ss-note">
          O cronograma está vazio.{" "}
          <button type="button" className="link-btn" onClick={onReview}>
            Montar em Planos
          </button>
        </p>
      )}
      <ol className="ss-weeks">
        {weeks.map((w) => {
          const proposed = changed.some((p) => p.inicio <= w.fim && p.fim >= w.inicio);
          const kind = w.atual ? "now" : proposed ? "prop" : w.fim && w.fim < today ? "done" : "todo";
          const sub = w.atual
            ? target > 0
              ? `esta semana · ${minutesLabel(minutes)} de ${minutesLabel(target)}`
              : `esta semana · ${minutesLabel(minutes)}`
            : proposed
              ? `proposta de ${author}`
              : `${short(w.inicio)} a ${short(w.fim)}${kind === "done" ? " · passou" : ""}`;
          return (
            <li key={w.numero} className="ss-week" data-kind={kind} title={w.entrega ? `Entrega: ${w.entrega}` : undefined}>
              <span className="ss-num mono">{w.numero}</span>
              <span className="ss-text">
                <span className="ss-title">{w.foco || "sem foco escrito"}</span>
                <span className="ss-sub">{sub}</span>
                {w.atual && w.entrega && <span className="ss-sub ss-deliver">entrega: {w.entrega}</span>}
                {w.atual && target > 0 && (
                  <span className="ss-progress" aria-hidden="true">
                    <span style={{ width: `${Math.min(100, (minutes / target) * 100)}%` }} />
                  </span>
                )}
              </span>
            </li>
          );
        })}
      </ol>
      {proposal?.estado === "gerando" && (
        <div className="ss-proposal" role="status">
          <div className="ss-proposal-line">
            {authorAgent && <AgentAvatar agent={authorAgent} client={client} size={26} />}
            <span>{author} está montando uma proposta de cronograma. Ela aparece aqui sozinha.</span>
          </div>
        </div>
      )}
      {proposal?.estado === "erro" && (
        <div className="ss-proposal" data-error="true">
          <span className="small">A proposta não veio: {proposal.erro}</span>
          <button type="button" className="ss-proposal-btn" onClick={onReview}>
            Ver em Planos
          </button>
        </div>
      )}
      {review && (
        <div className="ss-proposal">
          <div className="ss-proposal-line">
            {authorAgent && <AgentAvatar agent={authorAgent} client={client} size={26} />}
            <span>
              {author} propôs {changed.length === 0 ? "um cronograma igual ao de hoje" : changed.length === 1 ? "1 semana" : `${changed.length} semanas`}. Nada muda até você aceitar.
            </span>
          </div>
          <button type="button" className="ss-proposal-btn" onClick={onReview}>
            Revisar a proposta
          </button>
        </div>
      )}
    </>
  );
}

/**
 * Mapa do que você sabe (v0.9.8): os conceitos do projeto de estudo, cada um uma nota em
 * 01-PROJETOS/<projeto>/conceitos, com domínio, próxima revisão e calibração. O agente de estudo
 * registra cada resposta; aqui dá para abrir a nota, aprender um conceito e criar outro.
 * v1.9.0: cada conceito com a barra do medido contra o que você achava.
 */
export function StudyMapView({
  client,
  tick,
  onSession,
  onOpenNote,
}: {
  client: CoreClient;
  tick: number;
  onSession: (session: Session) => void;
  onOpenNote: (title: string) => void;
}) {
  const [map, setMap] = useState<StudyMap | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [name, setName] = useState("");
  const [busy, setBusy] = useState<string | null>(null);
  const [reload, setReload] = useState(0);

  useEffect(() => {
    let alive = true;
    client
      .studyMap()
      .then((value) => alive && (setMap(value), setError(null)))
      .catch((cause) => alive && setError(message(cause)));
    return () => {
      alive = false;
    };
  }, [client, tick, reload]);

  const byDomain = useMemo(() => {
    const groups: StudyConcept[][] = [[], [], [], [], []];
    for (const c of map?.conceitos ?? []) groups[Math.max(0, Math.min(4, c.dominio))].push(c);
    for (const g of groups) g.sort((a, b) => Number(b.vencido) - Number(a.vencido) || a.titulo.localeCompare(b.titulo));
    return groups;
  }, [map]);

  const learn = async (concept: StudyConcept) => {
    setBusy(concept.titulo);
    try {
      onSession(await client.studySession("aprender", concept.titulo));
    } catch (cause) {
      setError(message(cause));
    } finally {
      setBusy(null);
    }
  };

  const create = async () => {
    if (!name.trim()) return;
    try {
      await client.addConcept(name.trim());
      setName("");
      setReload((n) => n + 1);
    } catch (cause) {
      setError(message(cause));
    }
  };

  if (error && !map) return <div className="study-map error-box">{error}</div>;
  if (!map) return <p className="small study-map">Lendo o mapa…</p>;
  const r = map.resumo;
  return (
    <div className="study-map">
      <div className="study-map-head">
        <div className="sv-page-title">
          <h2>O que eu sei</h2>
          <span className="small">
            <b>{r.total}</b> conceitos em <b>{map.projeto}</b> · <b>{r.vencidos}</b> para revisar hoje · confiança {calibrationLabel(r.calibracao_media)}
          </span>
        </div>
        <form
          className="study-new"
          onSubmit={(event) => {
            event.preventDefault();
            void create();
          }}
        >
          <input value={name} onChange={(event) => setName(event.target.value)} placeholder="Conceito novo (ex.: Embeddings)" aria-label="Conceito novo" />
          <button type="submit" className="btn" disabled={!name.trim()}>
            <Icon d={ICON.plus} size={13} />
            Criar
          </button>
        </form>
      </div>
      {error && <p className="small error-box">{error}</p>}
      {r.total === 0 && (
        <p className="small study-empty">
          Nenhum conceito ainda. Use <b>Medir o que eu sei</b>: o agente de estudo pergunta os conceitos da semana e cada resposta vira uma nota em{" "}
          <span className="mono">01-PROJETOS/{map.projeto}/conceitos</span>, ligada às outras no grafo do Brain.
        </p>
      )}
      {r.total > 0 && <KnowLegend />}
      <div className="study-domains">
        {byDomain
          .map((list, level) => ({ list, level }))
          .reverse()
          .filter(({ list }) => list.length > 0)
          .map(({ list, level }) => (
            <section key={level} className="study-domain" data-level={level}>
              <div className="sv-label">
                {DOMAIN_LABEL[level]} · {list.length}
              </div>
              {list.map((c) => (
                <div key={c.caminho} className="study-concept" data-due={c.vencido ? "true" : undefined}>
                  <KnowBar concept={c} onOpen={onOpenNote} />
                  <div className="study-concept-meta">
                    <span className="small mono">
                      {c.acertos}✓ {c.erros}✗ · revisão {c.vencido ? "hoje" : dayLabel(c.proxima_revisao)}
                      {c.calibracao != null && c.calibracao >= 0.4 ? " · confiança desalinhada" : ""}
                    </span>
                    <button type="button" className="link-btn" disabled={busy === c.titulo} onClick={() => void learn(c)}>
                      {busy === c.titulo ? "abrindo…" : "aprender"}
                    </button>
                  </div>
                </div>
              ))}
            </section>
          ))}
      </div>
    </div>
  );
}
