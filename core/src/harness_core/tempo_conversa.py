"""O tempo de trabalho de cada conversa, contado pelas horas que o transcript já guarda.

Nada é gravado à parte: a CLI põe a hora em cada linha, então o tempo de uma conversa é sempre o
mesmo, lido hoje ou depois de fechar o app, reiniciar o núcleo ou retomar com `--resume`. Também
vale para as conversas de antes do contador.

O que conta é o tempo ativo:

- com o agente trabalhando, tudo, até `TETO` sem nenhuma linha nova (o Mac dormiu, uma permissão
  ficou aberta a noite toda);
- entre a resposta e a sua próxima mensagem, só a pausa de até `PAUSA` (você lendo e escrevendo).
  Uma pausa maior não entra, nem os primeiros minutos dela. Vale o mesmo para a pergunta que o
  agente deixou na tela e para o turno que morreu no meio.

Começa na primeira mensagem. Compactar, trocar o modelo e retomar continuam a conta; `/clear` e
conversa nova são outro transcript, e outra conta.
"""

from __future__ import annotations

from datetime import datetime

PAUSA = 5 * 60
TETO = 30 * 60
#: Ferramentas que ficam esperando você, e não a máquina.
PERGUNTAS = {"AskUserQuestion", "ExitPlanMode", "request_user_input"}
#: Comando de barra e `!comando`: é você mexendo, mas não abre um turno do agente.
COMANDOS = ("<command-", "<local-command", "<bash-")


def _hora(entry: dict) -> float | None:
    try:
        return datetime.fromisoformat(str(entry["timestamp"])).timestamp()
    except (KeyError, ValueError):
        return None


class Relogio:
    """A conta de um transcript, alimentada linha a linha na ordem do arquivo."""

    def __init__(self) -> None:
        self.segundos = 0.0
        #: A hora da última linha que contou.
        self.ultima: float | None = None
        #: O agente está no meio de um turno.
        self.turno = False
        #: O turno está parado numa pergunta para você.
        self.pergunta = False

    # --- a regra -------------------------------------------------------------------------------

    def _pausa(self, ate: float) -> float:
        vao = ate - self.ultima if self.ultima is not None else 0.0
        return vao if 0 < vao <= PAUSA else 0.0

    def _anda(self, hora: float) -> None:
        """O agente fez alguma coisa."""
        if self.turno and not self.pergunta:
            self.segundos += min(max(hora - (self.ultima or hora), 0.0), TETO)
        else:
            self.segundos += self._pausa(hora)
        self.ultima, self.turno, self.pergunta = hora, True, False

    def _pede(self, hora: float) -> None:
        """Você mandou uma mensagem. Se o turno anterior não fechou, ele morreu: o vão é pausa."""
        self.segundos += self._pausa(hora)
        self.ultima, self.turno, self.pergunta = hora, True, False

    def _fim(self, hora: float) -> None:
        if self.turno:
            self._anda(hora)
            self.turno = False

    # --- as linhas -----------------------------------------------------------------------------

    def linha(self, entry: dict, cli: str) -> None:
        hora = _hora(entry)
        if hora is None:
            return
        if self.ultima is not None and hora < self.ultima:
            if self.ultima - hora > 60:
                return  # linha antiga copiada de novo
            hora = self.ultima  # resultados em paralelo chegam fora de ordem
        (self._codex if cli == "codex" else self._claude)(entry, hora)

    def _claude(self, entry: dict, hora: float) -> None:
        if entry.get("isSidechain") or entry.get("isMeta") or entry.get("isCompactSummary"):
            return
        kind = entry.get("type")
        if kind == "system":
            if entry.get("subtype") in ("turn_duration", "stop_hook_summary"):
                self._fim(hora)
            return
        message = entry.get("message") or {}
        content = message.get("content")
        blocks = [b for b in content if isinstance(b, dict)] if isinstance(content, list) else []
        if kind == "assistant":
            if message.get("model") == "<synthetic>" and not entry.get("isApiErrorMessage"):
                self._pede(hora)  # o aviso que a CLI escreve ao retomar um turno cortado
                self.turno = False
                return
            self._anda(hora)
            if message.get("stop_reason") not in (None, "tool_use", "pause_turn"):
                self.turno = False
            self.pergunta = any(b.get("type") == "tool_use" and b.get("name") in PERGUNTAS for b in blocks)
        elif kind == "user":
            if any(b.get("type") == "tool_result" for b in blocks):
                self._anda(hora)
                return
            text = content if isinstance(content, str) else "".join(str(b.get("text") or "") for b in blocks)
            if text.startswith("[Request interrupted"):
                self._fim(hora)
            elif text.lstrip().startswith(COMANDOS):
                if not self.turno:
                    self._pede(hora)
                    self.turno = False
            else:
                self._pede(hora)

    def _codex(self, entry: dict, hora: float) -> None:
        payload = entry.get("payload") or {}
        kind, what = entry.get("type"), payload.get("type")
        if what in ("task_started", "turn_started"):
            self._pede(hora)
        elif what in ("task_complete", "turn_complete", "turn_aborted"):
            self._fim(hora)
        elif kind == "event_msg" and what == "user_message" and not self.turno:
            self._pede(hora)
        elif kind in ("response_item", "event_msg") and self.turno:
            self._anda(hora)
            self.pergunta = what == "function_call" and payload.get("name") in PERGUNTAS

    # --- agora ---------------------------------------------------------------------------------

    def ate(self, agora: float, trabalhando: bool, desde: float, viva: bool = True) -> dict:
        """O tempo até agora, com o turno que ainda corre, e se o contador está andando.

        `trabalhando` e `desde` são o estado da sessão e a hora em que ele mudou. Depois de você
        aprovar uma permissão a sessão segue "esperando" até o fim do turno: linha nova no
        transcript depois disso é o agente trabalhando.
        """
        total, correndo = self.segundos, False
        if self.turno and not self.pergunta and self.ultima is not None:
            if viva and (trabalhando or self.ultima > desde):
                # O turno aberto pode ser de antes (cortado ontem, e a mensagem nova ainda não foi gravada).
                inicio = desde if trabalhando and desde - self.ultima > PAUSA else self.ultima
                vao = max(agora - inicio, 0.0)
                correndo = vao < TETO
                total += min(vao, TETO)
            else:
                total += self._pausa(desde)  # parou esperando você: o contador fica onde estava
        return {"segundos": round(total), "correndo": correndo}
