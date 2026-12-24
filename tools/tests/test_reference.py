"""The reference pages' own sentences (reference.py)."""

import json
import os

import pytest

from maestro_content import build_db, functions, grammar, kaikki, reference
from maestro_content.normalize import utf16_slice
from maestro_content.registry import Registry

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def test_examples_of_a_page():
    """The app splits a page into the same examples (ReferenceTests.swift)."""
    path = os.path.join(ROOT, "Packages", "MaestroKit", "Tests", "GrammarKitTests", "Fixtures", "reference-examples.json")
    with open(path, encoding="utf-8") as f:
        cases = json.load(f)
    for case in cases:
        assert reference.examples(case["markdown"]) == [tuple(pair) for pair in case["examples"]]
    # A table's row is a line, and its cells don't run into each other.
    assert reference.examples("| *Sì.* | (Yes.) |\n| *No.* (No.) | *Ma* |") == [("No.", "No.")]


@pytest.mark.parametrize("language", ["it", "de"])
def test_an_example_has_no_markdown_but_bold(language):
    """The app looks an example up by its text without Markdown, and the build takes out only the bold marks."""
    topics = grammar.load_all(os.path.join(ROOT, "content", language, "grammar"), language)
    sentences = [text for topic in topics for text, _ in reference.examples(topic.body)]
    assert sentences and not [s for s in sentences if set(s) & set("\\`_*[]<>&")]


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
    assert reference.add_sentences(conn, [topic], phrases, "it") == (2, []), "the same sentence once"
    sentence = json.loads(conn.execute("SELECT sentence FROM reference_sentence WHERE text = 'Gli piace.'").fetchone()[0])
    assert sentence["tokens"][0]["lemmaID"] == "it:gli:pron", "to him, not the article"
    assert all(utf16_slice(sentence["text"], *t["r"]) == t["t"] for t in sentence["tokens"])


def test_a_sentence_with_another_english_or_an_unknown_word_is_a_warning(conn):
    topics = [grammar.Topic("a", "A", "A1", "", "*Gli piace.* (He likes it.)", 1),
              grammar.Topic("b", "B", "A1", "", "*Gli piace.* (He likes her.) *Piace xyz.* (Xyz is liked.)", 2)]
    count, warnings = reference.add_sentences(conn, topics, {}, "it")
    assert count == 2
    assert warnings == ["b: 'Gli piace.' is 'He likes her.' here, but 'He likes it.' elsewhere",
                        "b: no dictionary match for 'xyz'"]
