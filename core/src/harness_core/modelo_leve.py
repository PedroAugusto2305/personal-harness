"""O modelo de significado lido do disco, sem subir para a memória.

O potion-multilingual-128M é uma tabela: 500 mil pedaços de palavra, cada um com 256 números.
Carregado pelo model2vec ele leva o núcleo de ~140 MB para mais de 1 GB, e uns 230 MB não voltam
ao sistema nem depois de solto: 450 MB são a árvore de prefixos do tokenizador (um dicionário por
nó) e 250 MB a tabela inteira, para ler as poucas centenas de linhas que um texto usa.

Aqui a árvore vira três vetores num arquivo (`leve/`, ~20 MB) e a tabela é o próprio
model.safetensors, os dois mapeados (mmap): o sistema lê só as páginas usadas e pode descartá-las.
A conta é a mesma do `tokenizers` (Unigram: o caminho de maior nota pelo texto) e do `model2vec`
(média das linhas em float16, normalizada), e o resultado é igual bit a bit; os vetores que já
estão no brain.db continuam valendo. O normalizador do texto é o da própria biblioteca, montado
com um vocabulário vazio.

A árvore é montada uma vez, num processo à parte (`python -m harness_core.modelo_leve <pasta>`),
porque ler o vocabulário pede ~300 MB que só voltam ao sistema quando o processo termina.
"""

from __future__ import annotations

import json
import mmap
import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np

FOLDER = "leve"
FORMAT = 1
#: O que o Unigram do `tokenizers` tira da menor nota para um caractere fora do vocabulário.
UNK_PENALTY = 10.0
BUILD_TIMEOUT = 180


class ModeloLeveError(RuntimeError):
    """O modelo instalado não tem o formato que esta leitura entende."""


# --- montagem (uma vez) ---------------------------------------------------------------------------


def _trie(pieces: list[bytes]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """(primeiro filho, byte, id do pedaço ou -1) por nó, em largura: os filhos de um nó são
    vizinhos, então achar o próximo é procurar um byte num trecho curto."""
    order = sorted(range(len(pieces)), key=pieces.__getitem__)
    ids = np.array(order, dtype=np.int32)
    lengths = np.array([len(pieces[i]) for i in order], dtype=np.int64)
    offsets = np.concatenate(([0], np.cumsum(lengths)[:-1]))
    text = np.frombuffer(b"".join(pieces[i] for i in order), dtype=np.uint8)

    labels, terminals, counts = [np.zeros(1, np.uint8)], [np.full(1, -1, np.int32)], []
    active = np.flatnonzero(lengths > 0)
    node = np.zeros(len(active), dtype=np.int64)  # nó (dentro do nível) de cada pedaço ainda vivo
    width, depth = 1, 0
    while len(active):
        byte = text[offsets[active] + depth]
        new = np.ones(len(active), dtype=bool)
        new[1:] = (node[1:] != node[:-1]) | (byte[1:] != byte[:-1])
        starts = np.flatnonzero(new)
        counts.append(np.bincount(node[starts], minlength=width))
        child = np.cumsum(new) - 1
        width, depth = len(starts), depth + 1
        level = np.full(width, -1, dtype=np.int32)
        ends = lengths[active] == depth
        level[child[ends]] = ids[active[ends]]
        labels.append(byte[starts])
        terminals.append(level)
        active, node = active[~ends], child[~ends]
    counts.append(np.zeros(width, dtype=np.int64))
    first = np.concatenate(([1], 1 + np.cumsum(np.concatenate(counts)))).astype(np.uint32)
    return first, np.concatenate(labels), np.concatenate(terminals)


def _stamp(model_dir: Path) -> dict:
    source = model_dir / "tokenizer.json"
    return {"formato": FORMAT, "tokenizer": source.stat().st_size}


def build(model_dir: Path) -> Path:
    """Escreve `leve/` ao lado do modelo. A pasta só aparece pronta (monta em outra e troca o nome)."""
    data = json.loads((model_dir / "tokenizer.json").read_text(encoding="utf-8"))
    model = data["model"]
    if model.get("type") != "Unigram" or model.get("byte_fallback") or model.get("unk_id") is None:
        raise ModeloLeveError("o tokenizador do modelo não é um Unigram simples")
    if any(token.get("normalized") or token.get("lstrip") or token.get("rstrip") or token.get("single_word") for token in data["added_tokens"]):
        raise ModeloLeveError("o modelo tem marcas especiais que esta leitura não entende")
    vocab = model["vocab"]
    first, labels, terminals = _trie([piece.encode("utf-8") for piece, _ in vocab])
    scores = np.array([score for _, score in vocab], dtype=np.float64)

    tmp = model_dir / f"{FOLDER}.{os.getpid()}.tmp"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir()
    first.tofile(tmp / "filhos.u32")
    labels.tofile(tmp / "bytes.u8")
    terminals.tofile(tmp / "pedacos.i32")
    scores.tofile(tmp / "notas.f64")
    unk = model["unk_id"]
    data["model"] = {**model, "unk_id": 0, "vocab": [vocab[unk]]}
    special = {token["content"]: token["id"] for token in data["added_tokens"]}
    data.update(added_tokens=[], truncation=None, padding=None, post_processor=None)
    (tmp / "normalizador.json").write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    config = json.loads((model_dir / "config.json").read_text(encoding="utf-8"))
    limit = config.get("max_length", 512)
    info = {
        **_stamp(model_dir),
        "unk": unk,
        "menor_nota": float(scores.min()),
        "especiais": special,
        "maximo": limit,
        # O model2vec corta o texto antes de dividir: o máximo de pedaços vezes o tamanho mediano deles.
        "letras": limit * int(np.median([len(piece) for piece, _ in vocab])),
    }
    (tmp / "leve.json").write_text(json.dumps(info), encoding="utf-8")
    final = model_dir / FOLDER
    shutil.rmtree(final, ignore_errors=True)
    tmp.rename(final)
    return final


def ready(model_dir: Path) -> bool:
    try:
        info = json.loads((model_dir / FOLDER / "leve.json").read_text(encoding="utf-8"))
        return all(info.get(key) == value for key, value in _stamp(model_dir).items())
    except (OSError, ValueError):
        return False


def ensure(model_dir: Path) -> None:
    """Monta a árvore num processo à parte, se ainda não existe para este modelo."""
    if ready(model_dir):
        return
    done = subprocess.run(
        [sys.executable, "-m", "harness_core.modelo_leve", str(model_dir)], capture_output=True, text=True, timeout=BUILD_TIMEOUT, check=False
    )
    if not ready(model_dir):  # outro núcleo pode ter montado primeiro: o que vale é a pasta pronta
        raise ModeloLeveError((done.stderr.strip().splitlines() or ["a montagem do modelo leve falhou"])[-1])


# --- leitura ---------------------------------------------------------------------------------------


def _map(path: Path) -> mmap.mmap:
    with open(path, "rb") as handle:
        return mmap.mmap(handle.fileno(), 0, access=mmap.ACCESS_READ)


def _embeddings(path: Path) -> np.ndarray:
    with open(path, "rb") as handle:
        size = struct.unpack("<Q", handle.read(8))[0]
        header = json.loads(handle.read(size))
    tensors = [value for key, value in header.items() if key != "__metadata__"]
    if len(tensors) != 1 or tensors[0]["dtype"] != "F16" or len(tensors[0]["shape"]) != 2:
        raise ModeloLeveError("a tabela do modelo não é a cópia em float16")
    return np.memmap(path, dtype="<f2", mode="r", offset=8 + size + tensors[0]["data_offsets"][0], shape=tuple(tensors[0]["shape"]))


class ModeloLeve:
    """Mesma interface do StaticModel que o núcleo usa: `encode(textos)`."""

    def __init__(self, model_dir: Path) -> None:
        from tokenizers import Tokenizer

        folder = model_dir / FOLDER
        info = json.loads((folder / "leve.json").read_text(encoding="utf-8"))
        self._first = memoryview(_map(folder / "filhos.u32")).cast("I")
        self._labels = _map(folder / "bytes.u8")
        self._ids = memoryview(_map(folder / "pedacos.i32")).cast("i")
        self._scores = memoryview(_map(folder / "notas.f64")).cast("d")
        self._table = _embeddings(model_dir / "model.safetensors")
        if len(self._scores) != len(self._table):
            raise ModeloLeveError("o vocabulário e a tabela do modelo têm tamanhos diferentes")
        self._unk: int = info["unk"]
        self._unk_score: float = info["menor_nota"] - UNK_PENALTY
        self._max: int = info["maximo"]
        self._letters: int = info["letras"]
        self._special: dict[str, int] = info["especiais"]
        self._split = re.compile("(" + "|".join(re.escape(token) for token in self._special) + ")") if self._special else None
        tokenizer = Tokenizer.from_str((folder / "normalizador.json").read_text(encoding="utf-8"))
        self._normalizer, self._pre = tokenizer.normalizer, tokenizer.pre_tokenizer

    def _best_path(self, text: str) -> list[int]:
        """Unigram: entre todas as divisões do texto em pedaços do vocabulário, a de maior nota."""
        raw = text.encode("utf-8")
        size = len(raw)
        first, find, ids, scores = self._first, self._labels.find, self._ids, self._scores
        best = [0.0] * (size + 1)
        start_of = [-1] * (size + 1)
        piece_of = [self._unk] * (size + 1)
        start = 0
        while start < size:
            lead = raw[start]
            char_end = start + (1 if lead < 0x80 else 2 if lead < 0xE0 else 3 if lead < 0xF0 else 4)
            here, single = best[start], False
            node, end = 0, start
            while end < size:
                node = find(raw[end : end + 1], first[node], first[node + 1])
                if node < 0:
                    break
                end += 1
                piece = ids[node]
                if piece >= 0:
                    score = here + scores[piece]
                    if start_of[end] < 0 or score > best[end]:
                        best[end], start_of[end], piece_of[end] = score, start, piece
                    single = single or end == char_end
            if not single:
                score = here + self._unk_score
                if start_of[char_end] < 0 or score > best[char_end]:
                    best[char_end], start_of[char_end], piece_of[char_end] = score, start, self._unk
            start = char_end
        path: list[int] = []
        end = size
        while end > 0:
            piece = piece_of[end]
            if piece != self._unk or not path or path[-1] != self._unk:  # desconhecidos seguidos contam como um
                path.append(piece)
            end = start_of[end]
        path.reverse()
        return path

    def tokenize(self, text: str) -> list[int]:
        """Os ids do texto, já sem os desconhecidos (o corte de tamanho conta com eles, como na biblioteca)."""
        out: list[int] = []
        for part in self._split.split(text) if self._split else [text]:
            if part in self._special:
                out.append(self._special[part])
            elif part:
                for piece, _ in self._pre.pre_tokenize_str(self._normalizer.normalize_str(part)):
                    out.extend(self._best_path(piece))
        return [i for i in out[: self._max] if i != self._unk]

    def encode(self, texts: list[str]) -> np.ndarray:
        out = np.zeros((len(texts), self._table.shape[1]), dtype=np.float16)
        for row, text in enumerate(texts):
            ids = self.tokenize(text[: self._letters])
            if ids:
                out[row] = np.asarray(self._table[ids]).mean(axis=0)
        full = out.astype(np.float32)
        return (full / (np.linalg.norm(full, axis=1, keepdims=True) + 1e-32)).astype(np.float16)


def load(model_dir: Path) -> ModeloLeve:
    ensure(model_dir)
    return ModeloLeve(model_dir)


if __name__ == "__main__":
    build(Path(sys.argv[1]))
