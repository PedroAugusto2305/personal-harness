import type { Approval } from "../types";

/** Pedido de aprovação de um conector (v1.9.0: fora da tela de Conectores, que carrega sob demanda). */
export function ApprovalCard({ approval, onDecide }: { approval: Approval; onDecide: (id: string, approve: boolean) => void }) {
  return (
    <div className="approval" role="alertdialog" aria-label="Aprovação pendente">
      <div className="approval-head">
        <span className="approval-dot" />
        <strong>{approval.who}</strong> quer agir em <strong>{approval.account}</strong>
      </div>
      <div className="approval-what small">{approval.summary}</div>
      <div className="approval-tool small mono">{approval.tool}</div>
      <div className="approval-actions">
        <button type="button" className="btn" onClick={() => onDecide(approval.id, false)}>
          Recusar
        </button>
        <button type="button" className="btn primary" onClick={() => onDecide(approval.id, true)}>
          Aprovar
        </button>
      </div>
    </div>
  );
}
