"""Lote 611bbfa2: a junção da A3 (preparar a versão nova com teste rápido) com a A5 (guardião dos terminais).

1. O teste rápido da A3 sobe o núcleo novo numa pasta temporária, e o núcleo da A5 sobe o guardião
   dos terminais dela, solto do núcleo (sessão própria) e feito para sobreviver a um SIGTERM. O
   `killpg` da A3 não chegava nele: cada teste rápido largava um guardião numa pasta apagada.
2. O `instalar.sh` só poupa a cópia de uma versão se `pgrep -a -f "<dados>/versoes/<tag>/core"`
   achar um processo dela. Com o Python do Homebrew (framework, que se reexecuta), o guardião
   aparecia como `…/Python.app/… -m harness_core.guardiao --home …`, sem a cópia: a de um guardião de
   versão anterior, ainda com terminais, saía na instalação seguinte, e ele deixava de abrir terminal.
"""

from __future__ import annotations

import asyncio
import subprocess
from pathlib import Path

import pytest

from harness_core import __version__, guardiao, guardiao_cliente, preparar
from harness_core.guardiao_cliente import GuardiaoCliente

from .test_a5_guardiao import _stop_guardian
from .test_v1180_preparar import REAL_CORE, fake_core


def _guardians_under(folder: Path) -> list[str]:
    """Linhas do `ps` de guardiões cuja pasta de dados fica dentro de `folder` (sem usar o código testado)."""
    out = subprocess.run(["ps", "-axww", "-o", "pid=,command="], capture_output=True, text=True).stdout
    return [line for line in out.splitlines() if "harness_core.guardiao" in line and f"--home {folder}" in line]


@pytest.fixture
def quick_test_dirs(tmp_path, monkeypatch):
    """Guarda a pasta temporária de cada teste rápido, para procurar o guardião dela depois."""
    made: list[Path] = []
    original = preparar.tempfile.mkdtemp

    def mkdtemp(*args, **kwargs):
        path = Path(original(*args, dir=tmp_path, **kwargs))
        made.append(path)
        return str(path)

    monkeypatch.setattr(preparar.tempfile, "mkdtemp", mkdtemp)
    yield made
    for path in made:  # o que um teste vermelho deixar não fica rodando
        dados = path / "casa" / ".harness"
        for line in _guardians_under(dados):
            subprocess.run(["kill", "-9", line.split()[0]], check=False)


needs_core = pytest.mark.skipif(not REAL_CORE.exists(), reason="precisa do núcleo instalado no .venv")


@needs_core
def test_quick_test_closes_the_guardian_the_new_core_started(tmp_path, quick_test_dirs):
    copy = tmp_path / "versoes" / f"v{__version__}"
    fake_core(copy, f'#!/bin/sh\nexec "{REAL_CORE}" "$@"\n')
    lines: list[str] = []
    preparar.smoke_test(copy, f"v{__version__}", lines.append, timeout=60)
    assert any("respondeu (/health e /sessions)" in line for line in lines)
    # O núcleo de teste subiu mesmo o guardião (o teste não passa por não haver guardião)...
    assert any("guardião dos terminais ligado" in line for line in lines), lines
    # ...e ele saiu junto, pelo desligar de vez, sem precisar ser derrubado.
    assert not any("ficou de pé depois do núcleo" in line for line in lines), lines
    (folder,) = quick_test_dirs
    dados = folder / "casa" / ".harness"
    assert _guardians_under(dados) == []
    assert not guardiao.socket_path(dados).exists()


@needs_core
def test_quick_test_stops_the_guardian_even_when_the_core_does_not_shut_down_cleanly(tmp_path, quick_test_dirs, monkeypatch):
    """Núcleo que não atende o desligar: o SIGTERM é um reinício para a A5 e o guardião ficaria."""
    original = preparar._get

    def no_shutdown(url, token="", timeout=2.0, method="GET"):
        if method == "POST":
            return 0, None
        return original(url, token, timeout, method)

    monkeypatch.setattr(preparar, "_get", no_shutdown)
    copy = tmp_path / "versoes" / f"v{__version__}"
    fake_core(copy, f'#!/bin/sh\nexec "{REAL_CORE}" "$@"\n')
    lines: list[str] = []
    preparar.smoke_test(copy, f"v{__version__}", lines.append, timeout=60)
    assert any("guardião dos terminais ligado" in line for line in lines), lines
    assert any("o guardião de teste ficou de pé depois do núcleo; derrubado" in line for line in lines), lines
    (folder,) = quick_test_dirs
    assert _guardians_under(folder / "casa" / ".harness") == []


def test_installer_sees_the_copy_the_guardian_runs_from(settings):
    """O mesmo `pgrep -a -f "<cópia>/core"` do instalar.sh acha o guardião, qualquer que seja o Python."""
    settings.home.mkdir(parents=True, exist_ok=True)
    core_dir = Path(guardiao_cliente.CODE_DIR).parents[1]  # <cópia>/core/src/harness_core → <cópia>/core
    assert (core_dir / "src" / "harness_core" / "guardiao.py").exists()

    async def scenario() -> tuple[int, str, str]:
        client = GuardiaoCliente(settings.home)
        client.conectar()
        pid = client.status()["pid"]
        found = subprocess.run(["pgrep", "-a", "-f", str(core_dir)], capture_output=True, text=True).stdout
        command = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True).stdout
        client.sair()
        return pid, found, command

    try:
        pid, found, command = asyncio.run(scenario())
    finally:
        _stop_guardian(settings.home)
    assert "harness_core.guardiao" in command
    assert str(pid) in found.split(), f"o pgrep do instalar.sh não acha o guardião: {command.strip()}"
