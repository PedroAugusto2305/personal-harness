import type { ReactNode } from "react";
import { Modal } from "../ui/Modal";

interface Props {
  title: string;
  children: ReactNode;
  confirmLabel: string;
  danger?: boolean;
  busy?: boolean;
  extra?: ReactNode;
  onConfirm: () => void;
  onCancel: () => void;
}

/**
 * Confirmação dentro do app (o alert do navegador trava a janela do Tauri). Desde a v1.9.0 é o
 * diálogo da base: o foco fica nele, o Esc e o clique fora cancelam e o foco volta a quem abriu.
 */
export function Confirm({ title, children, confirmLabel, danger, busy, extra, onConfirm, onCancel }: Props) {
  return (
    <Modal label={title} role="alertdialog" className="dialog" onClose={onCancel}>
      <h2>{title}</h2>
      <div className="dialog-body">{children}</div>
      <div className="form-buttons">
        {extra}
        <span className="grow" />
        <button type="button" className="btn" onClick={onCancel}>
          Cancelar
        </button>
        <button type="button" className={`btn ${danger ? "danger" : "primary"}`} onClick={onConfirm} disabled={busy} autoFocus>
          {busy ? "Aguarde…" : confirmLabel}
        </button>
      </div>
    </Modal>
  );
}
