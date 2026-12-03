import type { CoreClient } from "../lib/core";
import { ICON, Icon } from "../icons";
import type { Agent, Approval } from "../types";
import { AgentSprite } from "./AgentSprite";
import "./approval.css";

/** Há quanto tempo o agente pediu, em palavras curtas. */
function askedAgo(created: number): string {
  const min = Math.floor(Math.max(0, Date.now() / 1000 - created) / 60);
  if (min < 1) return "pedido agora";
  if (min < 60) return `pedido há ${min} min`;
  return `pedido há ${Math.floor(min / 60)} h`;
}

/**
 * Pedido de aprovação de um conector (v1.9.0: fora da tela de Conectores, que carrega sob demanda).
 * A faixa do protótipo: a sprite de quem pede, o que ele quer fazer e as duas respostas. Larga, fica
 * numa linha; estreita (o cartão flutuante no canto), os botões descem.
 * `agents` e `client` são opcionais: sem eles (ou sem agente com esse nome), aparece o escudo.
 */
export function ApprovalCard({
  approval,
  onDecide,
  agents,
  client,
}: {
  approval: Approval;
  onDecide: (id: string, approve: boolean) => void;
  agents?: Agent[];
  client?: CoreClient | null;
}) {
  const agent = agents?.find((a) => a.name === approval.who) ?? null;
  return (
    <div className="approval" role="alertdialog" aria-label="Aprovação pendente">
      <div className="approval-in">
        <span className="approval-face">
          {agent ? (
            <AgentSprite agent={agent} client={client ?? null} size={52} state="waiting" />
          ) : (
            <span className="approval-icon">
              <Icon d={ICON.shield} size={22} />
            </span>
          )}
        </span>
        <div className="approval-text">
          <div className="approval-head">
            <strong>{approval.who}</strong> quer agir em <strong>{approval.account}</strong>
          </div>
          <div className="approval-what">{approval.summary}</div>
          <div className="approval-tool mono">
            {approval.tool} · {askedAgo(approval.created)}
          </div>
        </div>
        <div className="approval-actions">
          <button type="button" className="approval-no" onClick={() => onDecide(approval.id, false)}>
            Recusar
          </button>
          <button type="button" className="approval-yes" onClick={() => onDecide(approval.id, true)}>
            Aprovar
          </button>
        </div>
      </div>
    </div>
  );
}
