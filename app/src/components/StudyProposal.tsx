import { useEffect, useMemo, useState } from "react";
import { ICON, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import type { StudyPlanInfo, StudyProposalRow, StudyProposalStatus, StudyWeekDraft } from "../types";

const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));

/** 2026-11-16 → 16/11 */
function short(date: string): string {
  return /^\d{4}-\d{2}-\d{2}$/.test(date) ? `${date.slice(8, 10)}/${date.slice(5, 7)}` : date || "—";
}

interface DraftRow extends StudyWeekDraft {
  marcada: boolean;
  origem: StudyProposalRow;
}

interface Props {
  client: CoreClient;
  plan: StudyPlanInfo;
  tick: number;
  /** O agente de estudo conectado (null = nenhum). */
  tutorName: string | null;
  /** A caixa do pedido ao agente aberta (pelo botão Gerar/Reorganizar do cronograma). */
  asking: boolean;
  onCloseAsk: () => void;
  /** O plano mudou (proposta aplicada): a tela relê o cronograma. */
  onChanged: () => void;
}

/**
 * v1.8.0: a proposta do agente de estudo (o Platão) para o cronograma. O agente nunca grava direto:
 * cada semana proposta aparece ao lado do que o plano tem hoje, editável, e entra só se ficar
 * marcada quando o Pedro aplicar. Semana que troca o que o Pedro escreveu à mão (ou que ele mudou
 * depois da proposta) vem desmarcada e com aviso. Descartar não mexe no plano.
 */
export function StudyProposalPanel({ client, plan, tick, tutorName, asking, onCloseAsk, onChanged }: Props) {
  const [status, setStatus] = useState<StudyProposalStatus | null>(null);
  const [rows, setRows] = useState<DraftRow[]>([]);
  const [drop, setDrop] = useState<Set<string>>(new Set());
  const [draftKey, setDraftKey] = useState("");
  const [pedido, setPedido] = useState("");
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [reload, setReload] = useState(0);

  useEffect(() => {
    let alive = true;
    client
      .studyProposal(plan.nome)
      .then((value) => alive && setStatus(value))
      .catch((cause) => alive && setError(message(cause)));
    return () => {
      alive = false;
    };
  }, [client, plan.nome, tick, reload]);

  // A revisão começa do que veio do agente; as edições do Pedro ficam enquanto a proposta for a mesma.
  const review = status?.estado === "pronta" ? status.proposta : null;
  const key = review ? `${review.plano}:${review.criada}` : "";
  useEffect(() => {
    if (!review || key === draftKey) return;
    setRows(review.semanas.map((row) => ({ inicio: row.inicio, fim: row.fim, foco: row.foco, entrega: row.entrega, marcada: row.marcada, origem: row })));
    setDrop(new Set());
    setDraftKey(key);
  }, [review, key, draftKey]);

  const filled = (plan.semanas_com_foco ?? 0) > 0;
  const marked = useMemo(() => rows.filter((row) => row.marcada), [rows]);
  const held = rows.length - marked.length;

  const act = async (name: string, action: () => Promise<unknown>) => {
    setBusy(name);
    setError(null);
    try {
      await action();
      return true;
    } catch (cause) {
      setError(message(cause));
      return false;
    } finally {
      setBusy(null);
    }
  };

  const ask = async () => {
    const ok = await act("pedir", async () => setStatus(await client.askStudyProposal(plan.nome, pedido.trim())));
    if (ok) {
      setPedido("");
      onCloseAsk();
    }
  };

  const apply = async () => {
    const semanas = marked.map(({ inicio, fim, foco, entrega }) => ({ inicio, fim, foco, entrega }));
    const ok = await act("aplicar", () => client.applyStudyProposal(plan.nome, semanas, [...drop]));
    if (ok) {
      setDraftKey("");
      setReload((n) => n + 1);
      onChanged();
    }
  };

  const discard = async () => {
    const ok = await act("descartar", () => client.discardStudyProposal(plan.nome));
    if (ok) {
      setDraftKey("");
      setReload((n) => n + 1);
    }
  };

  const setRow = (index: number, patch: Partial<DraftRow>) => setRows((list) => list.map((row, i) => (i === index ? { ...row, ...patch } : row)));
  const who = review?.autor || tutorName || "o agente de estudo";

  return (
    <>
      {asking && (
        <form
          className="sp-form sp-ask"
          onSubmit={(event) => {
            event.preventDefault();
            void ask();
          }}
        >
          <div className="sp-form-title">
            <b>{filled ? `Reorganizar o cronograma com ${tutorName ?? "o agente"}` : `Gerar o cronograma com ${tutorName ?? "o agente"}`}</b>
            <span className="small">
              {tutorName ?? "O agente"} recebe o tema, o período, o objetivo, o nível e as horas por semana do plano
              {filled ? ", e o cronograma de hoje, com as semanas que você escreveu à mão marcadas para ele preservar" : ""}. A proposta vem para revisar aqui: nada entra no plano sem você aplicar.
            </span>
          </div>
          {!plan.nivel || !plan.horas_semana ? (
            <p className="small sp-hint">Dica: preencha o nível atual e as horas por semana em <b>editar</b> no cartão do plano, para a proposta caber no seu tempo.</p>
          ) : null}
          <label>
            <span className="setting-label">O que levar em conta (opcional)</span>
            <textarea
              rows={2}
              value={pedido}
              onChange={(event) => setPedido(event.target.value)}
              placeholder={filled ? "ex.: puxe testes para antes da API e deixe a última semana para revisão" : "ex.: foco em entrevista de emprego; não posso estudar aos sábados"}
              maxLength={2000}
              autoFocus
            />
          </label>
          {status?.estado === "pronta" && <p className="small sp-hint">A proposta que está esperando revisão será trocada pela nova.</p>}
          <div className="form-buttons">
            <span className="grow" />
            <button type="button" className="btn" onClick={onCloseAsk}>
              Cancelar
            </button>
            <button type="submit" className="btn primary" disabled={!tutorName || busy === "pedir" || status?.estado === "gerando"}>
              <Icon d={ICON.spark} size={13} />
              {busy === "pedir" ? "Pedindo…" : "Pedir proposta"}
            </button>
          </div>
        </form>
      )}

      {error && <p className="small error-box">{error}</p>}

      {status?.estado === "gerando" && (
        <p className="small sp-proposal-wait" role="status">
          <Icon d={ICON.spark} size={13} /> {tutorName ?? "O agente de estudo"} está montando a proposta do cronograma. Leva de meio minuto a alguns minutos; ela aparece aqui sozinha.
        </p>
      )}

      {status?.estado === "erro" && (
        <p className="small error-box">
          A proposta não veio: {status.erro}{" "}
          <button type="button" className="link-btn" disabled={!tutorName || !!busy} onClick={() => void ask()}>
            tentar de novo
          </button>
        </p>
      )}

      {review && (
        <section className="sp-proposal" aria-label={`Proposta de ${who}`}>
          <div className="study-map-head">
            <span>
              <Icon d={ICON.spark} size={13} /> Proposta de <b>{who}</b> · {rows.length} semana{rows.length === 1 ? "" : "s"} · <b>{marked.length}</b> marcada{marked.length === 1 ? "" : "s"}
              {held ? ` · ${held} fica${held === 1 ? "" : "m"} como está` : ""}
            </span>
            <span className="sp-detail-actions">
              <button type="button" className="link-btn" onClick={() => setRows(rows.map((row) => ({ ...row, marcada: true })))}>
                marcar todas
              </button>
              <button type="button" className="link-btn" onClick={() => setRows(rows.map((row) => ({ ...row, marcada: false })))}>
                desmarcar todas
              </button>
            </span>
          </div>
          {review.resumo && <p className="small sp-goal">{review.resumo}</p>}
          {review.pedido && <p className="small sp-hint">Seu pedido: {review.pedido}</p>}
          <div className="sp-editor">
            <table className="activity study-weeks sp-proposal-table">
              <thead>
                <tr>
                  <th aria-label="Usar" />
                  <th>Início</th>
                  <th>Fim</th>
                  <th>Foco</th>
                  <th>Entrega</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((row, i) => {
                  const origin = row.origem;
                  const edited = row.foco !== origin.foco || row.entrega !== origin.entrega || row.inicio !== origin.inicio || row.fim !== origin.fim;
                  return [
                    <tr key={`p${i}`} data-off={row.marcada ? undefined : "true"}>
                      <td>
                        <input
                          type="checkbox"
                          checked={row.marcada}
                          onChange={(event) => setRow(i, { marcada: event.target.checked })}
                          aria-label={`Usar a semana de ${short(row.inicio)} a ${short(row.fim)}`}
                          title={row.marcada ? "Entra no plano ao aplicar" : "O plano fica como está nessas datas"}
                        />
                      </td>
                      <td>
                        <input type="date" value={row.inicio} onChange={(event) => setRow(i, { inicio: event.target.value })} aria-label={`Início da semana proposta ${i + 1}`} />
                      </td>
                      <td>
                        <input type="date" value={row.fim} min={row.inicio} onChange={(event) => setRow(i, { fim: event.target.value })} aria-label={`Fim da semana proposta ${i + 1}`} />
                      </td>
                      <td>
                        <input value={row.foco} title={row.foco} onChange={(event) => setRow(i, { foco: event.target.value })} placeholder="foco da semana" aria-label={`Foco da semana proposta ${i + 1}`} maxLength={300} />
                      </td>
                      <td>
                        <input value={row.entrega} title={row.entrega} onChange={(event) => setRow(i, { entrega: event.target.value })} placeholder="entrega demonstrável" aria-label={`Entrega da semana proposta ${i + 1}`} maxLength={300} />
                      </td>
                    </tr>,
                    origin.igual && !edited ? null : (
                      <tr key={`a${i}`} className="sp-proposal-now" data-off={row.marcada ? undefined : "true"}>
                        <td />
                        <td colSpan={4} className="small">
                          {origin.do_pedro && <span className="badge warn">✍ escrita por você</span>}
                          {origin.mudou_depois && <span className="badge warn">mudou depois da proposta</span>}
                          {edited && <span className="badge sp-focus">editada por você</span>}{" "}
                          {origin.atual.length === 0
                            ? "Semana nova: o plano não tem nada nessas datas."
                            : origin.atual
                                .map((w) => `Hoje no plano, ${short(w.inicio)} a ${short(w.fim)}: ${w.foco || "sem foco"}${w.entrega ? ` · ${w.entrega}` : ""}`)
                                .join(" · ")}
                          {origin.atual.length > 0 && (row.marcada ? " → será trocada." : " → fica como está.")}
                        </td>
                      </tr>
                    ),
                  ];
                })}
              </tbody>
            </table>
            {review.sobram.length > 0 && (
              <div className="sp-leftover">
                <span className="small sp-hint">Semanas do plano que a proposta não cobre (ficam, a não ser que você marque para tirar):</span>
                {review.sobram.map((w) => (
                  <label key={w.inicio} className="small sp-leftover-row">
                    <input
                      type="checkbox"
                      checked={drop.has(w.inicio)}
                      onChange={(event) =>
                        setDrop((current) => {
                          const next = new Set(current);
                          if (event.target.checked) next.add(w.inicio);
                          else next.delete(w.inicio);
                          return next;
                        })
                      }
                    />
                    tirar {short(w.inicio)} a {short(w.fim)}: {w.foco || "sem foco"}
                    {w.do_pedro ? " (escrita por você)" : ""}
                  </label>
                ))}
              </div>
            )}
            <div className="form-buttons">
              <span className="small sp-hint">Cada semana marcada troca o que o plano tem nas mesmas datas. A nota de antes fica guardada na MÊTIS, e depois de aplicar o plano continua editável.</span>
              <span className="grow" />
              <button type="button" className="btn" disabled={!!busy} onClick={() => void discard()}>
                {busy === "descartar" ? "Descartando…" : "Descartar proposta"}
              </button>
              <button type="button" className="btn primary" disabled={!!busy || (marked.length === 0 && drop.size === 0)} onClick={() => void apply()}>
                <Icon d={ICON.check} size={13} />
                {busy === "aplicar" ? "Aplicando…" : `Aplicar ao plano (${marked.length})`}
              </button>
            </div>
          </div>
        </section>
      )}
    </>
  );
}
