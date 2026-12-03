import { useMemo, useState } from "react";
import { Icon, ph } from "../icons";
import { renderNote } from "../lib/obsidian";
import type { BrainNote } from "../types";

/**
 * Nota de estudo (v0.9.9, mockup "Estudo · B"): as propriedades no topo, como no Obsidian, e
 * cada bloco `> [!pergunta]` que o agente de estudo escreve (ferramenta estudo_pergunta) vira um
 * formulário: alternativas, a régua de confiança e o raciocínio. Responder manda a resposta
 * ao agente de estudo e marca a alternativa na nota.
 */

export interface QuestionBlock {
  kind: "q";
  /** Ordem do bloco na nota (0 = o primeiro [!pergunta]). */
  index: number;
  title: string;
  question: string;
  options: { text: string; done: boolean }[];
  answer: string;
}

type Segment = { kind: "md"; text: string } | QuestionBlock;

const OPEN = /^>\s*\[!pergunta\][+-]?\s*(.*)$/i;
const OPTION = /^>\s*-\s*\[( |x|X)\]\s*(.*)$/;

export function splitQuestions(body: string): Segment[] {
  const lines = body.split("\n");
  const out: Segment[] = [];
  let md: string[] = [];
  let index = 0;
  for (let i = 0; i < lines.length; i++) {
    const head = OPEN.exec(lines[i]);
    if (!head) {
      md.push(lines[i]);
      continue;
    }
    if (md.length) out.push({ kind: "md", text: md.join("\n") });
    md = [];
    const block: QuestionBlock = { kind: "q", index: index++, title: head[1] || "Pergunta", question: "", options: [], answer: "" };
    while (i + 1 < lines.length && lines[i + 1].startsWith(">")) {
      const line = lines[++i];
      const option = OPTION.exec(line);
      if (option) block.options.push({ text: option[2].trim(), done: option[1].toLowerCase() === "x" });
      else if (/^>\s*Resposta:/i.test(line)) block.answer = line.replace(/^>\s*Resposta:\s*/i, "").trim();
      else block.question = `${block.question} ${line.replace(/^>\s?/, "")}`.trim();
    }
    out.push(block);
  }
  if (md.length) out.push({ kind: "md", text: md.join("\n") });
  return out;
}

/** Marca a alternativa escolhida no n-ésimo bloco e guarda a confiança e o raciocínio. */
export function markAnswer(text: string, index: number, option: string, summary: string): string {
  const lines = text.split("\n");
  let seen = -1;
  for (let i = 0; i < lines.length; i++) {
    if (!OPEN.test(lines[i])) continue;
    seen++;
    if (seen !== index) continue;
    let end = i;
    while (end + 1 < lines.length && lines[end + 1].startsWith(">")) {
      end++;
      const m = OPTION.exec(lines[end]);
      if (m && m[2].trim() === option) lines[end] = lines[end].replace(/\[( |x|X)\]/, "[x]");
    }
    lines.splice(end + 1, 0, `> Resposta: ${summary.replace(/\s+/g, " ").trim()}`);
    return lines.join("\n");
  }
  return text;
}

/** O alvo da pergunta de previsão (Phosphor, target-fill). */
const TARGET = ph(
  "M221.87,83.16A104.1,104.1,0,1,1,195.67,49l22.67-22.68a8,8,0,0,1,11.32,11.32L167.6,99.71h0l-37.71,37.71-23.95,23.95a40,40,0,0,0,62-35.67,8,8,0,1,1,16-.9,56,56,0,0,1-95.5,42.79h0a56,56,0,0,1,73.13-84.43L184.3,60.39a87.88,87.88,0,1,0,23.13,29.67,8,8,0,0,1,14.44-6.9Z",
);

/**
 * v1.9.0: a confiança em cinco degraus (o protótipo aprovado), um por nível de 1 a 5 que o
 * núcleo registra (a conta da resposta: nível = arredonda(confiança / 25) + 1).
 */
const CONFIDENCE = [10, 30, 50, 70, 90];

/** Campos internos do mapa de estudo: a tela mostra o domínio e a próxima revisão. */
const HIDDEN_META = new Set(["aliases", "cssclasses", "intervalo_dias", "sequencia", "confianca_media", "calibracao", "criado", "atualizado", "acertos", "erros"]);
const DOMAIN = ["não vi", "já ouvi falar", "entendo com ajuda", "consigo usar", "consigo ensinar"];

interface Props {
  note: BrainNote;
  /** Há uma conversa com o agente de estudo aberta para receber a resposta. */
  canAnswer: boolean;
  onAnswer: (block: QuestionBlock, option: number, confidence: number, reasoning: string) => Promise<void>;
  onLink: (event: React.MouseEvent) => void;
}

export function StudyNote({ note, canAnswer, onAnswer, onLink }: Props) {
  const segments = useMemo(() => splitQuestions(note.body.replace(/^\s*# [^\n]*\n/, "")), [note.body]);
  const props = Object.entries(note.meta).filter(([k, v]) => v && !HIDDEN_META.has(k));
  return (
    <div className="sn">
      {props.length > 0 && (
        <section className="sn-props" aria-label="Propriedades">
          <span className="sn-props-title">Propriedades</span>
          {props.map(([key, value]) => (
            <div key={key} className="sn-prop">
              <span className="sn-prop-key">{key}</span>
              <span className="sn-prop-value">
                {key === "tags"
                  ? value
                      .replace(/[[\]]/g, "")
                      .split(/[,\s]+/)
                      .filter(Boolean)
                      .map((t) => (
                        <span key={t} className="sn-tag">
                          #{t.replace(/^#/, "")}
                        </span>
                      ))
                  : key === "dominio" && DOMAIN[Number(value)]
                    ? `${value} · ${DOMAIN[Number(value)]}${note.meta.acertos || note.meta.erros ? ` (${note.meta.acertos || 0} acertos, ${note.meta.erros || 0} erros)` : ""}`
                    : value.replace(/^\[\[|\]\]$/g, "")}
              </span>
            </div>
          ))}
        </section>
      )}
      <div onClick={onLink}>
        {segments.map((seg, i) =>
          seg.kind === "md" ? (
            <div key={i} className="markdown brain-markdown" dangerouslySetInnerHTML={{ __html: renderNote(seg.text) }} />
          ) : (
            <Question key={`q-${seg.index}-${note.path}`} block={seg} canAnswer={canAnswer} onAnswer={onAnswer} />
          ),
        )}
      </div>
    </div>
  );
}

function Question({ block, canAnswer, onAnswer }: { block: QuestionBlock; canAnswer: boolean; onAnswer: Props["onAnswer"] }) {
  const answered = block.options.findIndex((o) => o.done);
  const [choice, setChoice] = useState<number>(answered);
  const [confidence, setConfidence] = useState(50);
  const [reasoning, setReasoning] = useState("");
  const [busy, setBusy] = useState(false);
  const done = answered >= 0;
  return (
    <form
      className="sq"
      data-done={done ? "true" : undefined}
      onSubmit={async (event) => {
        event.preventDefault();
        if (choice < 0 || busy || done) return;
        setBusy(true);
        try {
          await onAnswer(block, choice, confidence, reasoning);
        } finally {
          setBusy(false);
        }
      }}
    >
      <span className="sq-title">
        <Icon d={TARGET} size={16} />
        {block.title}
      </span>
      <p className="sq-question">{block.question}</p>
      <div className="sq-options" role="radiogroup" aria-label={block.question}>
        {block.options.map((option, i) => (
          <label key={i} className="sq-option" data-on={choice === i ? "true" : undefined}>
            <input type="radio" name={`q-${block.index}`} checked={choice === i} disabled={done} onChange={() => setChoice(i)} />
            <span className="sq-dot" aria-hidden="true" />
            <span>{option.text}</span>
          </label>
        ))}
      </div>
      {done ? (
        <p className="sq-answered">Respondida{block.answer ? ` · ${block.answer}` : ""}</p>
      ) : (
        <>
          <div className="sq-confidence">
            <span id={`sq-conf-${block.index}`}>Confiança</span>
            <div className="sq-levels" role="radiogroup" aria-labelledby={`sq-conf-${block.index}`}>
              {CONFIDENCE.map((value, level) => (
                <button
                  key={value}
                  type="button"
                  role="radio"
                  aria-checked={confidence === value}
                  className="mono"
                  title={`Nível ${level + 1} de 5`}
                  onClick={() => setConfidence(value)}
                >
                  {value}%
                </button>
              ))}
            </div>
            <span className="grow" />
            <button type="submit" className="sq-send" disabled={choice < 0 || busy || !canAnswer}>
              {busy ? "Mandando…" : "Responder"}
            </button>
          </div>
          <label className="sq-reason">
            <span>Seu raciocínio</span>
            <textarea rows={2} value={reasoning} onChange={(e) => setReasoning(e.target.value)} placeholder="Por que essa resposta? Escreva ou fale." />
          </label>
          <p className="sq-hint">
            {canAnswer ? "Sua resposta vai para o agente de estudo e vira um bloco nesta nota, com a alternativa, a confiança e o raciocínio." : "Abra uma conversa com o agente de estudo (à direita) para a resposta chegar a ele."}
          </p>
        </>
      )}
    </form>
  );
}
