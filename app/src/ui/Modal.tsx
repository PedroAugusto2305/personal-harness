import type { ReactNode } from "react";
import { Dialog, Modal as AriaModal, ModalOverlay } from "react-aria-components";

interface Props {
  /** Nome do diálogo para o leitor de tela (o título visível, em geral). */
  label: string;
  onClose: () => void;
  children: ReactNode;
  /** Classe da caixa (o visual de cada diálogo continua nela: .dialog, .pd, .palette…). */
  className?: string;
  /** alertdialog para confirmações que pedem resposta. */
  role?: "dialog" | "alertdialog";
  /** center: no meio da janela; top: no alto, como o salto rápido (⌘K). */
  placement?: "center" | "top";
  /** Clique fora fecha (padrão: sim). Desligue em formulário longo, para não perder o que foi escrito. */
  dismissable?: boolean;
  /** Esc fecha (padrão: sim). */
  escape?: boolean;
  /** Classe extra do fundo. */
  overlayClassName?: string;
}

/**
 * Diálogo da base da MÊTIS (v1.9.0), sobre o Modal da React Aria: prende o foco dentro dele,
 * devolve o foco a quem abriu, trava a rolagem do fundo e só o do topo da pilha responde ao Esc
 * e ao clique fora. O visual é o da classe passada; o fundo e a entrada são os da base.
 */
export function Modal({ label, onClose, children, className, role = "dialog", placement = "center", dismissable = true, escape = true, overlayClassName }: Props) {
  return (
    <ModalOverlay
      isOpen
      isDismissable={dismissable}
      isKeyboardDismissDisabled={!escape}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      className={`ui-overlay ${placement}${overlayClassName ? ` ${overlayClassName}` : ""}`}
    >
      <AriaModal className="ui-modal">
        <Dialog aria-label={label} role={role} className={`ui-dialog${className ? ` ${className}` : ""}`}>
          {children}
        </Dialog>
      </AriaModal>
    </ModalOverlay>
  );
}
