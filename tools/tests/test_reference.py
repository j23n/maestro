"""The reference pages' own sentences (reference.py)."""

import json
import os

import pytest

from maestro_content import build_db, functions, grammar, kaikki, reference
from maestro_content.normalize import utf16_slice
from maestro_content.registry import Registry

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def test_examples_of_a_page():
    body = """In prose: *Era tardi e pioveva.* (It was late.) and *vado* (I go).

| weil (because) | *…, weil ich keine Zeit **habe**.* (…, because I have no time.) |
- *Ich bin dreißig (Jahre alt).* (I'm thirty (years old).) *Komm!* (Come!)
*parlerò*, not *parlarò*. (See above.)"""
    assert reference.examples(body) == [
        ("Era tardi e pioveva.", "It was late."), ("…, weil ich keine Zeit habe.", "…, because I have no time."),
        ("Ich bin dreißig (Jahre alt).", "I'm thirty (years old)."), ("Komm!", "Come!")]


@pytest.fixture()
def conn(tmp_path):
    conn = build_db.create(str(tmp_path / "c.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    entries, forms = kaikki.read([
        {"word": "il", "lang_code": "it", "pos": "article", "senses": [{"glosses": ["the"]}],
         "forms": [{"form": "gli", "tags": ["masculine", "plural"]}]},
        {"word": "gli", "lang_code": "it", "pos": "pron", "senses": [{"glosses": ["him, to him"]}]},
        {"word": "piacere", "lang_code": "it", "pos": "verb", "senses": [{"glosses": ["to please"]}],
         "forms": [{"form": "piace", "tags": ["indicative", "present", "third-person", "singular"]}]},
    ])
    build_db.build(conn, entries, forms, Registry())
    return conn


def test_a_phrase_is_analyzed_in_its_sentence(conn):
    phrases = {"wish": functions.Function("wish", "A1", "", "", "", "", phrases=["Gli piace.", "Piace."], english=["He likes it.", "It's liked."])}
    topic = grammar.Topic("t", "T", "A1", "", "*Gli piace.* (He likes it.)", 1)
    assert reference.add_sentences(conn, [topic], phrases, "it") == 2, "the same sentence once"
    sentence = json.loads(conn.execute("SELECT sentence FROM reference_sentence WHERE text = 'Gli piace.'").fetchone()[0])
    assert sentence["tokens"][0]["lemmaID"] == "it:gli:pron", "to him, not the article"
    assert all(utf16_slice(sentence["text"], *t["r"]) == t["t"] for t in sentence["tokens"])
