"""Cofre da bancada: no lugar do Keychain do Mac, um arquivo na pasta temporária (METIS_BANCADA_COFRE).

O núcleo usa o pacote `keyring`, que aceita outro cofre por PYTHON_KEYRING_BACKEND. Sem isto, conectar uma conta de
mentira na bancada escreveria no Keychain de verdade.
"""

import json
import os
from pathlib import Path

from keyring.backend import KeyringBackend
from keyring.errors import PasswordDeleteError


class Cofre(KeyringBackend):
    priority = 1

    @property
    def _arquivo(self) -> Path:
        return Path(os.environ["METIS_BANCADA_COFRE"])

    def _ler(self) -> dict:
        try:
            return json.loads(self._arquivo.read_text())
        except OSError:
            return {}

    def get_password(self, service: str, username: str):
        return self._ler().get(f"{service}|{username}")

    def set_password(self, service: str, username: str, password: str) -> None:
        self._arquivo.write_text(json.dumps({**self._ler(), f"{service}|{username}": password}))

    def delete_password(self, service: str, username: str) -> None:
        tudo = self._ler()
        if tudo.pop(f"{service}|{username}", None) is None:
            raise PasswordDeleteError(username)
        self._arquivo.write_text(json.dumps(tudo))
