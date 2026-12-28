"""O modelo de significado lido do disco dá o mesmo resultado da biblioteca, sem subir para a memória."""

from __future__ import annotations

import json
import random

import numpy as np
import pytest
from model2vec import StaticModel
from tokenizers import Regex, Tokenizer, models, normalizers, pre_tokenizers

from harness_core import modelo_leve
from harness_core.semantic import Embedder, LOCAL_NAME

PIECES = ["▁", "a", "b", "c", "o", "ç", "ã", "日", "日本", "▁a", "▁ab", "abc", "bc", "▁ação", "ção", "▁caco", "co", "👩", ",", "▁,"]


@pytest.fixture
def model_dir(tmp_path):
    """Um potion em miniatura: Unigram, normalizador com pontuação separada e tabela em float16."""
    rng = random.Random(3)
    vocab = [("[PAD]", -13.5), ("[UNK]", -13.5)] + [(p, -rng.uniform(2, 12)) for p in PIECES]
    tokenizer = Tokenizer(models.Unigram(vocab, unk_id=1, byte_fallback=False))
    tokenizer.normalizer = normalizers.Sequence(
        [normalizers.NFKC(), normalizers.Replace(",", " , "), normalizers.Replace(Regex(r"\s+"), " "), normalizers.Strip()]
    )
    tokenizer.pre_tokenizer = pre_tokenizers.Metaspace(replacement="▁", prepend_scheme="always", split=False)
    tokenizer.add_special_tokens(["[PAD]", "[UNK]"])
    table = np.random.default_rng(5).normal(size=(len(vocab), 16)).astype(np.float16)
    folder = tmp_path / "modelos" / LOCAL_NAME
    StaticModel(vectors=table, tokenizer=tokenizer, config={"normalize": True, "max_length": 512}, normalize=True).save_pretrained(str(folder))
    return folder


def test_same_ids_and_vectors_as_the_library(model_dir):
    full = StaticModel.from_pretrained(str(model_dir), force_download=False)
    modelo_leve.build(model_dir)
    light = modelo_leve.ModeloLeve(model_dir)
    rng = random.Random(11)
    alphabet = "abcoçã ,日本👩▁xyzé\n"
    texts = ["", " ", "ação", "abc, caco", "日本日", "zzz", "a[UNK]b", "[PAD]abc", "xx" * 700, "abc" * 400, "e\u0301"]
    texts += ["".join(rng.choice(alphabet) for _ in range(rng.randint(1, 40))) for _ in range(500)]
    full._set_max_length_in_tokenizer(full.max_length)
    assert [light.tokenize(t) for t in texts] == full.tokenize(texts)
    assert np.array_equal(light.encode(texts), full.encode(texts))


def test_embedder_builds_once_and_uses_the_light_reading(model_dir):
    embedder = Embedder(model_dir.parent, idle_unload=0)
    vectors = embedder.encode(["ação", "caco"], 60)
    assert vectors is not None and vectors.shape == (2, 16)
    assert isinstance(embedder._model, modelo_leve.ModeloLeve) and embedder.status()["reserva"] == ""
    built = (model_dir / "leve" / "leve.json").stat().st_mtime_ns
    embedder.tick()
    assert not embedder.loaded
    assert np.array_equal(embedder.encode(["ação", "caco"], 60), vectors) and embedder.loads == 2
    assert (model_dir / "leve" / "leve.json").stat().st_mtime_ns == built  # não monta de novo


def test_another_tokenizer_is_built_again(model_dir):
    modelo_leve.build(model_dir)
    assert modelo_leve.ready(model_dir)
    source = model_dir / "tokenizer.json"
    source.write_text(source.read_text(encoding="utf-8") + "\n", encoding="utf-8")
    assert not modelo_leve.ready(model_dir)


def test_unknown_format_falls_back_to_the_library(model_dir):
    source = model_dir / "tokenizer.json"
    data = json.loads(source.read_text(encoding="utf-8"))
    data["model"]["byte_fallback"] = True
    source.write_text(json.dumps(data), encoding="utf-8")
    embedder = Embedder(model_dir.parent)
    vectors = embedder.encode(["ação"], 60)
    assert vectors is not None and isinstance(embedder._model, StaticModel)
    assert "Unigram" in embedder.status()["reserva"] and not (model_dir / "leve").exists()
