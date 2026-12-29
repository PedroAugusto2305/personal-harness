"""v1.0.1: a versão é uma só no núcleo e no app.

Na 1.0.0 o pyproject e os pacotes do app subiram, mas o `__version__` do núcleo ficou em
0.9.9: o app mostrava a faixa "o núcleo em execução é a v0.9.9" e reiniciar não adiantava.
Desde a 2.0.0 o app não guarda versão: o montar.sh lê a do pyproject.
"""

from __future__ import annotations

import tomllib
from pathlib import Path

import harness_core

ROOT = Path(__file__).resolve().parents[2]


def pyproject_version() -> str:
    return tomllib.loads((ROOT / "core/pyproject.toml").read_text())["project"]["version"]


def test_nucleo_diz_a_versao_do_pyproject():
    assert harness_core.__version__ == pyproject_version()


def test_o_app_leva_a_versao_do_nucleo():
    montar = (ROOT / "mac/scripts/montar.sh").read_text(encoding="utf-8")
    assert '"$NUCLEO/pyproject.toml"' in montar and "<key>CFBundleShortVersionString</key><string>$VERSAO</string>" in montar
