import json
import os

import pytest

from maestro_content import build_db, curriculum, frequency, kaikki, packs, proof
from maestro_content.registry import Registry

HERE = os.path.dirname(__file__)
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SAMPLE = os.path.join(HERE, "fixtures", "kaikki-sample.jsonl")

PLAN = """level: A1
knownRank: 5
coreRank: 20
knownShare: 0.5
newWords: 3
words: 3-40
sentenceWords: 12
persons: 1s
blocks: prose
registers: tu
topicShare: 1
tenseShare: 1
recurrence: 1
recurrenceWindow: 5
---
"""

TEXT = """# Il treno <b> {{TEXTS}}
level: A1
collection: viaggi
order: 1
status: draft
speakers: Marta f

Il treno 😀 va a Bologna, vicino a Castelvecchio. || The train goes to Bologna, near Castelvecchio.
@gloss treno = train <fast>
> Marta: Siamo andati a Bologna. || We went to Bologna.

?? Dove va il treno? || Where does the train go? @s1
- A Roma || To Rome
* A Bologna || To Bologna
?? Marta è a casa? || Is Marta at home? @s2 = no
"""

FACTS = """# Facts: Il treno

Checked 2027-01-02.

- Trains run <daily>. [1]

Sources:

1. https://example.org/a?b=1&c=2
"""


@pytest.fixture()
def made(tmp_path):
    """The proof of a one-text pack: its files by suffix."""
    conn = build_db.create(str(tmp_path / "content.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    entries, form_of = kaikki.read(kaikki.open_jsonl(SAMPLE))
    build_db.build(conn, entries, form_of, Registry())
    for folder in ("texts/viaggi", "curriculum", "facts"):
        (tmp_path / "it" / folder).mkdir(parents=True)
    content = tmp_path / "it"
    (content / "texts" / "viaggi" / "viaggi-01.md").write_text(TEXT, encoding="utf-8")
    (content / "curriculum" / "A1.md").write_text(PLAN, encoding="utf-8")
    (content / "facts" / "viaggi-01.md").write_text(FACTS, encoding="utf-8")
    (content / "freq.txt").write_text("il 1000\na 900\n", encoding="utf-8")
    packs.build_all(conn, str(content / "texts"), str(tmp_path / "packs"))
    lib = curriculum.load_library(conn, str(content / "texts"), str(content / "curriculum"),
                                  os.path.join(ROOT, "content", "it", "grammar"), str(content / "freq.txt"))

    def run(pack="viaggi", only=None):
        paths = proof.run(conn, lib, str(tmp_path / "packs"), str(content / "facts"), pack, str(tmp_path / "out"), only)
        return {os.path.basename(p).removeprefix(f"it-{pack}"): open(p, encoding="utf-8").read() for p in paths}

    return run


def test_the_page_escapes_the_texts_and_the_facts(made):
    page = made()[".html"]
    assert "Il treno &lt;b&gt;" in page and "Il treno <b>" not in page
    assert "Trains run &lt;daily&gt;. [1]" in page
    assert '<a href="https://example.org/a?b=1&amp;c=2">' in page


def test_a_placeholder_inside_a_text_stays_text(made):
    page = made()[".html"]
    assert page.count('<section id="viaggi-01">') == 1 and "{{TEXTS}}</h2>" in page


def test_words_keep_their_place_after_an_emoji(made):
    # Token ranges count UTF-16 units, where the emoji takes two.
    page = made()[".html"]
    assert ">va</span>" in page and ">Bologna</span>" in page


def test_a_tap_shows_the_texts_own_gloss(made):
    page = made()[".html"]
    assert "train &lt;fast&gt;" in page
    assert "\ttreno\ttreno\tn\t" in made()["-words.tsv"] and "\ttrain <fast>\n" in made()["-words.tsv"]


def test_the_readers_view_has_no_answers_and_no_english(made):
    view = made()["-reader.md"]
    assert "Marta: [s2] Siamo andati a Bologna." in view
    assert "q1. Dove va il treno? (a) A Roma (b) A Bologna" in view
    assert "q2. Marta è a casa? (a) yes (b) no (c) not stated" in view
    assert "To Bologna" not in view and "The train" not in view and "*" not in view


def test_the_page_marks_the_right_answer_and_the_draft(made):
    page = made()[".html"]
    assert '<li class=key><span lang="it">A Bologna</span>' in page
    assert '<li class=key><span lang="it">No</span>' in page
    assert "It is a draft that no native speaker has reviewed." in page


def test_a_word_without_an_entry_is_marked(made):
    files = made()
    assert "\tCastelvecchio\t\t\t\tMISSING\n" in files["-words.tsv"]
    assert '<span class="w missing"' in files[".html"]


def test_a_word_linked_to_a_missing_entry_is_marked(tmp_path):
    conn = build_db.create(str(tmp_path / "content.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    sentence = {"text": "una", "tokens": [{"t": "una", "r": [0, 3], "pos": "DET", "lemmaID": "it:un:art"}]}
    assert 'class="w missing"' in proof._sentence(sentence, proof.Meanings(conn, "it"), "it")


def test_an_unknown_pack_or_text_is_an_error(made):
    with pytest.raises(proof.ProofError, match="no built pack 'mare'"):
        made(pack="mare")
    with pytest.raises(proof.ProofError, match="no built text viaggi-09"):
        made(only=["viaggi-01", "viaggi-09"])


SENTENCES = {"s1": {"text": "Prendo il treno.", "tokens": [{"t": "Prendo"}, {"t": "il"}, {"t": "treno"}, {"t": "."}]}}


@pytest.mark.parametrize("drill, shown, answer", [
    ({"kind": "gap", "prompt": "Type the verb.", "before": "", "after": " il treno.", "cue": "prendere, io",
      "answers": ["Prendo"]}, "Type the verb. ____ il treno. (prendere, io)", "Prendo"),
    ({"kind": "choice", "prompt": "What does it mean here?", "sentence": "s1", "focus": [10, 5], "cue": "treno",
      "options": ["train", "tram"], "answers": ["train"]},
     "What does it mean here? Prendo il treno. (treno) [train / tram]", "train"),
    ({"kind": "find", "prompt": "Tap the verbs.", "targets": [{"s": "s1", "t": 0}]}, "Tap the verbs.", "Prendo"),
    ({"kind": "match", "prompt": "Match.", "pairs": [["treno", "train"], ["casa", "house"]]}, "Match.",
     "treno = train; casa = house"),
    ({"kind": "row", "prompt": "Fill in.", "sentence": "s1", "focus": [0, 6], "cells": [{"forms": ["prendo"]}, {"forms": ["devi", "dei"]}]},
     "Fill in.", "prendo, devi/dei"),
])
def test_a_drill_is_described_with_its_answer(drill, shown, answer):
    assert proof.describe_drill(drill, SENTENCES) == (shown, answer)


def test_the_wrong_chips_and_tiles_are_shown():
    build = {"kind": "build", "prompt": "Order.", "sentence": "s1", "tiles": ["va", "il"], "distractors": ["lo"], "answers": ["va il"]}
    assert proof.describe_drill(build, SENTENCES)[0].endswith("[va / il / lo]")
    talk = {"kind": "roleplay", "prompt": "Play Marta.", "turns": [{"who": "Luca"}, {"chips": ["Sì", "No"], "answers": ["Sì"]}]}
    shown, answer = proof.describe_drill(talk, SENTENCES)
    assert shown.endswith("[Sì / No]") and answer == "Sì"


def test_a_storys_texts_share_its_facts(tmp_path):
    (tmp_path / "attualita-01.md").write_text("# Facts\n\nTexts: attualita-02 (A1), attualita-01 (B2).\n", encoding="utf-8")
    (tmp_path / "attualita-05.md").write_text("# Facts\n\n- One.\n", encoding="utf-8")
    lists = proof.load_facts(str(tmp_path))
    assert set(lists) == {"attualita-01", "attualita-02", "attualita-05"}
    assert lists["attualita-02"] == lists["attualita-01"]
    assert proof.load_facts(str(tmp_path / "none")) == {}


def test_a_separable_particle_shows_its_verb_only():
    # aufmachen's "auf" has no entry of its own: a tap opens the unit.
    sentence = {"units": [{"tokens": [0, 1], "surface": "mache auf", "gloss": "open"}],
                "tokens": [{"t": "mache", "pos": "VERB", "lemmaID": "de:aufmachen:v", "gloss": "open"}, {"t": "auf", "pos": "ADP"}]}
    words = proof.sentence_words(sentence, proof.Meanings(None, "de"))
    assert [w["surface"] for w in words[0]] == ["mache auf", "mache"]
    assert [w["surface"] for w in words[1]] == ["mache auf"]


def test_a_contraction_shows_its_prepositions_meaning():
    sentence = {"tokens": [{"t": "zum", "pos": "ADP", "parts": [
        {"t": "zu", "lemmaID": "de:zu:prep", "gloss": "to"}, {"t": "dem", "lemmaID": "de:der:art", "case": "dat", "gn": "ns"}]}]}
    [word] = proof.sentence_words(sentence, proof.Meanings(None, "de"))[0]
    assert (word["surface"], word["headword"], word["gloss"]) == ("zum", "zu + dem", "to") and "dat" in word["form"]
