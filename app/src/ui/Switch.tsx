/**
 * Interruptor liga/desliga da base (role="switch" para o leitor de tela; o rótulo vai no
 * aria-label). O visual é o .switch, igual em todas as telas.
 */
export function Switch({ checked, onChange, label, disabled }: { checked: boolean; onChange: (value: boolean) => void; label: string; disabled?: boolean }) {
  return (
    <button type="button" role="switch" className="switch" aria-checked={checked} aria-label={label} disabled={disabled} onClick={() => onChange(!checked)}>
      <span />
    </button>
  );
}
