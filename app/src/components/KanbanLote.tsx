import { useState } from "react";
import { ICON, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import type { Agent, AutoSettings, BoardTask, Lote, LoteNovo, LoteTarefaEstado } from "../types";
import { ProjectChip } from "./KanbanParts";
import { MODELS, RunSettingsPanel, saveRunSettings, useRunSettings } from "./KanbanRun";
import { Modal } from "../ui/Modal";
import { Select } from "../ui/Select";

/**
 * v1.9.0: lote da coluna Auto. Várias tarefas de um projeto rodam ao mesmo tempo, cada uma na
 * própria worktree, e um agente orquestrador integra o trabalho delas num branch de lote; o main
 * só anda no fim, por fast-forward. Aqui moram a janela de começar e o painel de andamento.
 */

export const LOTE_MIN = 2;
export const LOTE_MAX = 8;

const plain = (text: string) => text.replace(/\[\[([^\]|]+)\|?([^\]]*)\]\]/g, (_, a, b) => b || a).replace(/[*_`]/g, "");

export const TASK_LABEL: Record<LoteTarefaEstado, string> = {
  "na-fila": "na fila",
  rodando: "rodando",
  pronta: "pronta, esperando integrar",
  integrando: "integrando",
  integrada: "integrada",
  conflito: "com conflito",
  falhou: "falhou",
  "sem-mudanca": "sem mudança",
  cancelada: "cancelada",
};

const STATUS_LABEL: Record<Lote["status"], string> = {
  rodando: "rodando",
  verificando: "verificando antes do main",
  esperando: "esperando você",
  concluido: "no main",
  encerrado: "encerrado",
};

/**
 * v1.14.0: o lote ainda está na coluna Auto. Concluído (o main andou ou nada mudou), encerrado
 * ou sem tarefas, ele sai da coluna; as tarefas ficam onde estão e o lote, no histórico do
 * núcleo (`metis lote historico`). O núcleo diz em `ativo`; o de antes, pelo status.
 */
export const loteActive = (lote: Lote) =>
  lote.ativo ?? ((lote.status === "rodando" || lote.status === "verificando" || lote.status === "esperando") && lote.tarefas.length > 0);

export function LoteDialog(props: {
  tasks: BoardTask[];
  agents: Agent[];
  client: CoreClient | null;
  busy: boolean;
  onCancel: () => void;
  onStart: (body: LoteNovo) => void;
}) {
  const run = useRunSettings(props.agents);
  const [estrategia, setEstrategia] = useState<LoteNovo["estrategia"]>("ao-terminar");
  const [paralelo, setParalelo] = useState(Math.min(3, props.tasks.length));
  const [orq, setOrq] = useState<LoteNovo["orquestrador"]>({ cli: "claude", agente: "", modelo: "", esforco: "" });
  const [open, setOpen] = useState(false);
  const projeto = props.tasks[0]?.projeto ?? "";
  // No lote, cada tarefa roda numa worktree (o orquestrador integra pelos branches).
  const settings: AutoSettings = { ...run.settings, onde: "worktree" };
  return (
    <Modal label="Rodar em lote" className="kb2-modal kb2-lote-modal" dismissable={!props.busy} escape={false} onClose={() => !props.busy && props.onCancel()}>
      <form
        className="kb2-modal-form"
        onSubmit={(event) => {
          event.preventDefault();
          if (props.busy) return;
          saveRunSettings(run.settings);
          const { onde: _onde, ...rest } = settings;
          props.onStart({ projeto, tarefas: props.tasks.map((t) => t.id), estrategia, paralelo, ...rest, orquestrador: orq });
        }}
        onKeyDown={(event) => event.key === "Escape" && !props.busy && props.onCancel()}
      >
        <div className="kb2-modal-title">
          <Icon d={ICON.flow} size={16} />
          Rodar em lote
        </div>
        <p className="kb2-modal-sub">
          As {props.tasks.length} tarefas rodam ao mesmo tempo, cada uma na sua worktree. Um orquestrador abre numa worktree do lote, junta o trabalho delas conforme terminam e
          só no fim leva tudo ao main, por fast-forward, depois de rodar a suíte. Conflito que ele não resolve fica marcado para você decidir, e o main não muda até lá. Nada vai
          para o GitHub.
        </p>
        <ul className="kb2-lote-pick">
          {props.tasks.map((t, i) => (
            <li key={t.id}>
              <span className="mono kb2-num">{i + 1}.</span>
              <ProjectChip name={t.projeto} />
              <span className="mono kb2-num">#{t.n}</span>
              <span className="kb2-modal-task-text">{plain(t.texto ?? t.text)}</span>
            </li>
          ))}
        </ul>
        <div className="kb2-modal-box">
          <div className="kb2-fields">
            <label className="wide">
              <span>Integração</span>
              <Select value={estrategia} onChange={(choice) => setEstrategia(choice as LoteNovo["estrategia"])}>
                <option value="ao-terminar">À medida que cada uma termina (o conflito aparece cedo)</option>
                <option value="no-fim">Só quando todas terminarem, na ordem acima</option>
              </Select>
            </label>
            <label>
              <span>Ao mesmo tempo</span>
              <Select value={paralelo} onChange={(choice) => setParalelo(Number(choice))}>
                {[1, 2, 3, 4].filter((n) => n <= props.tasks.length).map((n) => (
                  <option key={n} value={n}>
                    {n} por vez
                  </option>
                ))}
              </Select>
            </label>
            <label>
              <span>Orquestrador</span>
              <Select
                value={orq.agente ? `a:${orq.agente}` : orq.cli}
                onChange={(value) => {
                  if (value.startsWith("a:")) {
                    const agent = props.agents.find((a) => a.id === value.slice(2));
                    setOrq({ ...orq, agente: value.slice(2), cli: agent?.cli === "codex" ? "codex" : "claude", modelo: "" });
                  } else setOrq({ ...orq, agente: "", cli: value as "claude" | "codex", modelo: "" });
                }}
              >
                <option value="claude">Claude Code</option>
                <option value="codex">Codex</option>
                {props.agents
                  .filter((a) => a.cli === "claude" || a.cli === "codex")
                  .map((a) => (
                    <option key={a.id} value={`a:${a.id}`}>
                      {a.name}
                    </option>
                  ))}
              </Select>
            </label>
            <label>
              <span>Modelo do orquestrador</span>
              <Select value={orq.modelo} onChange={(choice) => setOrq({ ...orq, modelo: choice })}>
                {MODELS[orq.cli].map(([value, label]) => (
                  <option key={value} value={value}>
                    {label}
                  </option>
                ))}
              </Select>
            </label>
          </div>
        </div>
        <div className="kb2-modal-box">
          <button type="button" className="kb2-modal-toggle" aria-expanded={open} onClick={() => setOpen((v) => !v)}>
            <Icon d={open ? ICON.caretDown : ICON.chevron} size={12} /> Agente das tarefas
          </button>
          {open && <RunSettingsPanel settings={settings} onChange={run.setSettings} agents={props.agents} client={props.client} />}
        </div>
        <div className="kb2-modal-actions">
          <button type="button" className="kb2-btn" onClick={props.onCancel} disabled={props.busy}>
            Cancelar
          </button>
          <button type="submit" className="kb2-btn primary" autoFocus disabled={props.busy}>
            {props.busy ? "Começando…" : `Começar o lote (${props.tasks.length})`}
          </button>
        </div>
      </form>
    </Modal>
  );
}

export function LotePanel(props: {
  lote: Lote;
  /** O número do cartão de cada tarefa (#n), quando ela ainda existe. */
  numberOf: (tarefa: string) => number | null;
  onOpenSession: (id: string) => void;
  onAction: (acao: "retomar" | "levar" | "encerrar") => void;
  onOpenTask: (tarefa: string) => void;
}) {
  const { lote } = props;
  const active = loteActive(lote);
  const [open, setOpen] = useState(active);
  const total = lote.tarefas.length;
  const integradas = lote.contagem.integrada ?? 0;
  const resolved = lote.tarefas.filter((t) => ["integrada", "conflito", "falhou", "sem-mudanca", "cancelada"].includes(t.estado)).length;
  const canLand = lote.status === "esperando" && integradas > 0 && !lote.tarefas.some((t) => ["na-fila", "rodando", "pronta"].includes(t.estado));
  return (
    <section className="kb2-lote" data-status={lote.status} aria-label={`Lote de ${lote.projeto}`}>
      <button type="button" className="kb2-lote-head" aria-expanded={open} onClick={() => setOpen((v) => !v)}>
        <Icon d={ICON.flow} size={13} />
        <span className="kb2-lote-title">Lote · {lote.projeto}</span>
        <span className="kb2-lote-status mono">{STATUS_LABEL[lote.status]}</span>
        <span className="grow" />
        <span className="mono small">
          {integradas}/{total}
        </span>
      </button>
      <div className="kb2-lote-bar" aria-hidden="true">
        <span style={{ width: `${(resolved / Math.max(1, total)) * 100}%` }} />
        <span data-kind="ok" style={{ width: `${(integradas / Math.max(1, total)) * 100}%` }} />
      </div>
      {lote.aviso && <p className="kb2-lote-aviso">{lote.aviso}</p>}
      {open && (
        <>
          <ul className="kb2-lote-tasks">
            {lote.tarefas.map((t) => {
              const n = props.numberOf(t.tarefa);
              return (
                <li key={t.tarefa} data-estado={t.estado} data-atual={lote.atual === t.tarefa ? "true" : undefined}>
                  <span className="kb2-lote-dot" />
                  <button type="button" className="kb2-lote-task" onClick={() => props.onOpenTask(t.tarefa)} title={t.branch || undefined}>
                    {n !== null && <span className="mono kb2-num">#{n} </span>}
                    {plain(t.texto).slice(0, 90)}
                  </button>
                  <span className="kb2-lote-state mono">{TASK_LABEL[t.estado]}</span>
                  {t.sessao && (
                    <button type="button" className="kb2-link" onClick={() => props.onOpenSession(t.sessao)}>
                      terminal
                    </button>
                  )}
                  {t.nota && <span className="kb2-lote-nota small">{t.nota}</span>}
                </li>
              );
            })}
          </ul>
          <div className="kb2-lote-foot">
            <span className="mono small" title={lote.pasta}>
              {lote.branch} → {lote.base}
            </span>
            <span className="grow" />
            {lote.sessao && active && (
              <button type="button" className="kb2-link" onClick={() => props.onOpenSession(lote.sessao)}>
                orquestrador
              </button>
            )}
          </div>
          {active && (
            <div className="kb2-lote-actions">
              {lote.status === "esperando" && (
                <button type="button" className="kb2-btn primary" onClick={() => props.onAction("retomar")} title="Os conflitos voltam ao orquestrador (aberto de novo, se fechou)">
                  Retomar
                </button>
              )}
              {canLand && (
                <button type="button" className="kb2-btn" onClick={() => props.onAction("levar")} title="O que falhou ou deu conflito fica de fora; o orquestrador roda a suíte e leva o resto ao main">
                  Levar ao {lote.base} sem as que ficaram fora
                </button>
              )}
              <button type="button" className="kb2-btn" onClick={() => props.onAction("encerrar")} title="Para de integrar; o main fica como está e as worktrees ficam">
                Encerrar
              </button>
            </div>
          )}
        </>
      )}
    </section>
  );
}
