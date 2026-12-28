import json
import os
import sqlite3

import pytest

from maestro_content import build_db, functions, grammar, kaikki, packs
from maestro_content.normalize import utf16_slice
from maestro_content.registry import Registry

HERE = os.path.dirname(__file__)
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SAMPLE = os.path.join(HERE, "fixtures", "kaikki-sample.jsonl")


@pytest.fixture()
def db(tmp_path):
    conn = build_db.create(str(tmp_path / "content.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    entries, form_of = kaikki.read(kaikki.open_jsonl(SAMPLE))
    stats = build_db.build(conn, entries, form_of, Registry())
    assert stats.lemmas > 10 and stats.forms > 50
    return conn


def test_lookup_tables(db):
    rows = db.execute("SELECT l.headword, f.tag FROM form f JOIN lemma l ON l.id = f.lemma_id WHERE f.form = 'andavamo'").fetchall()
    assert ("andare", "ind.impf.1p") in rows
    ids = [r[0] for r in db.execute("SELECT id FROM lemma WHERE headword = 'pesca' ORDER BY id")]
    assert ids == ["it:pesca:n", "it:pesca:n:2"]
    assert db.execute("SELECT auxiliary FROM lemma WHERE id = 'it:correre:v'").fetchone()[0] == "both"
    hit = db.execute("SELECT lemma_id FROM lemma_fts WHERE lemma_fts MATCH 'glosses:grandfather'").fetchone()
    assert hit[0] == "it:nonno:n"
    folded = db.execute("SELECT form FROM form WHERE form_fold = 'ando'").fetchall()
    assert ("andò",) in folded
    canti = db.execute("SELECT tag FROM form WHERE form = 'canti' AND lemma_id = 'it:canto:n'").fetchall()
    assert canti == [("mp",)]


def test_grammar_topics_parse():
    topics = grammar.load_all(os.path.join(ROOT, "content", "it", "grammar"))
    ids = {t.id for t in topics}
    assert {"future-in-the-past", "passato-prossimo", "preposition-contractions"} <= ids
    assert all(t.summary and t.body for t in topics)


def test_grammar_topics_carry_the_forms_they_teach(db):
    build_db.add_grammar(db, grammar.load_all(os.path.join(ROOT, "content", "it", "grammar")))
    forms = dict(db.execute("SELECT id, forms FROM grammar_topic"))
    assert forms["imperfetto"] == "ind.impf" and forms["articles"] == ""
    assert forms["imperativo"].split() == ["imp.pres", "imp.neg"]


@pytest.mark.parametrize("language", ["it", "de"])
def test_functions_and_phrases(db, language):
    inventory = functions.load(os.path.join(ROOT, "content", language, "functions.yaml"), language)
    build_db.add_functions(db, inventory)
    rows = db.execute("SELECT id, situation FROM phrase_function ORDER BY ord").fetchall()
    assert {r[0] for r in rows} == set(inventory)
    # One run of rows for each situation, in the headings' order.
    headings = list(dict.fromkeys(r[1] for r in rows))
    assert headings == [s for s in functions.SITUATIONS if s in headings]
    assert [r[1] for r in rows] == sorted((r[1] for r in rows), key=functions.SITUATIONS.index)
    order = ("de:" if language == "de" else "") + "order"
    phrases = db.execute("SELECT text, english FROM phrase WHERE function_id = ? ORDER BY ord", (order,)).fetchall()
    assert phrases[0] == {"it": ("Un caffè, per favore.", "A coffee, please."),
                          "de": ("Einen Kaffee, bitte.", "A coffee, please.")}[language]


def test_a_function_needs_english_for_every_phrase(tmp_path):
    path = tmp_path / "functions.yaml"
    entry = ("functions:\n- id: greet\n  level: A1\n  name: Greeting someone\n  goal: Say hello\n  label: salutare\n"
             "  situation: Greetings and thanks\n  phrases: Ciao! | Salve!\n  english: ")
    path.write_text(entry + "Hi! | Hello!\n", encoding="utf-8")
    assert functions.load(str(path))["greet"].english == ["Hi!", "Hello!"]
    path.write_text(entry + "Hi!\n", encoding="utf-8")
    with pytest.raises(ValueError, match="2 phrases and 1 in English"):
        functions.load(str(path))


SOURCE = """# Test
level: B1
collection: test-pack
order: 1
speakers: Nonno m

Quando eravamo ragazzi, andavamo ogni estate dai nonni. || When we were kids, we went to our grandparents' every summer.
Noi siamo andati a Bologna in treno. || We went to Bologna by train.
Mio padre decise che saremmo andati a Bologna. || My father decided that we would go to Bologna.
@unit saremmo andati | grammar=future-in-the-past | gloss=we would go | note=Future in the past.

> Nonno: «Ho mangiato.» || "I have eaten."
"""


def test_pack_build_links_and_validates(db, tmp_path):
    src_dir = tmp_path / "texts"
    src_dir.mkdir()
    (src_dir / "test-01.md").write_text(SOURCE, encoding="utf-8")
    warnings, errors = packs.build_all(db, str(src_dir), str(tmp_path / "packs"))
    assert errors == []
    text = json.loads((tmp_path / "packs" / "test-pack" / "texts" / "test-01.json").read_text(encoding="utf-8"))
    b0 = text["blocks"][0]
    s1, s2, s3 = b0["sentences"]
    assert utf16_slice(b0["text"], *s2["r"]) == s2["text"]
    toks = {t["t"]: t for t in s1["tokens"]}
    assert toks["andavamo"]["form"] == "ind.impf.1p" and toks["andavamo"]["lemmaID"] == "it:andare:v"
    assert toks["eravamo"]["pos"] == "AUX"
    assert [p["t"] for p in toks["dai"]["parts"]] == ["da", "i"] and "pos" not in toks["dai"]
    assert toks["nonni"]["gn"] == "mp"
    unit = s2["units"][0]
    assert unit["form"] == "ind.pp.1p" and unit["agree"] == "mp" and unit["lemmaID"] == "it:andare:v"
    assert unit["grammar"] == ["passato-prossimo"]
    manual = s3["units"][0]
    assert manual["form"] == "cond.pass.1p" and manual["grammar"] == ["future-in-the-past"]
    assert manual["gloss"] == "we would go"
    dialogue = text["blocks"][1]
    assert dialogue["type"] == "dialogue" and dialogue["speaker"] == "Nonno" and dialogue["gender"] == "m"
    assert "gender" not in b0
    assert not any("Nonno" in w for w in warnings)
    assert "questions" not in text
    manifest = json.loads((tmp_path / "packs" / "test-pack" / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["texts"][0]["words"] > 20 and "it:andare:v" in manifest["texts"][0]["lemmas"]
    assert manifest["language"] == "it"
    assert manifest["texts"][0]["lemmas"]["it:andare:v"] >= 3
    assert manifest["texts"][0]["opening"] == b0["sentences"][0]["text"]
    assert manifest["texts"][0]["speakers"] == [{"name": "Nonno", "gender": "m"}]
    assert manifest["version"] == 0 and "since" not in manifest["texts"][0], "nothing is released yet"


def test_speakers_without_a_gender_warn(db, tmp_path):
    src_dir = tmp_path / "texts"
    src_dir.mkdir()
    (src_dir / "test-01.md").write_text(SOURCE.replace("speakers: Nonno m", "speakers: Nonna f"), encoding="utf-8")
    warnings, errors = packs.build_all(db, str(src_dir), str(tmp_path / "packs"))
    assert errors == []
    assert any("speaker 'Nonno' has no gender" in w for w in warnings)
    assert any("names 'Nonna', who has no dialogue line" in w for w in warnings)
    text = json.loads((tmp_path / "packs" / "test-pack" / "texts" / "test-01.json").read_text(encoding="utf-8"))
    assert "gender" not in text["blocks"][1]


def test_a_text_with_a_comprehension_question_does_not_build(tmp_path):
    path = tmp_path / "test-01.md"
    path.write_text(SOURCE + "\n?? Dove andavano? || Where did they go? @s1\n- Al mare || To the seaside\n", encoding="utf-8")
    with pytest.raises(packs.PackError, match="no comprehension questions"):
        packs.parse_source(str(path))


def test_speakers_parse_names_with_spaces_and_reject_bad_genders():
    assert packs.parse_speakers("Marta f, Signor Rossi m, ", "x") == {"Marta": "f", "Signor Rossi": "m"}
    with pytest.raises(packs.PackError):
        packs.parse_speakers("Marta female", "x")
    with pytest.raises(packs.PackError):
        packs.parse_speakers("f", "x")
    with pytest.raises(packs.PackError):
        packs.parse_speakers("Marta f, Marta m", "x")


def test_validation_catches_bad_ranges():
    text = {"id": "x", "blocks": [{"type": "prose", "text": "Ciao mondo.", "sentences": [
        {"id": "s1", "r": [0, 11], "text": "Ciao mondo.", "tokens": [{"t": "Ciao", "r": [1, 4]}]}]}]}
    assert any("range" in e for e in packs.validate_text(text))


def test_utf16_ranges_count_surrogates():
    from maestro_content.normalize import utf16_len
    assert utf16_len("però") == 4 and utf16_len("🙂") == 2


def test_unit_surface_with_elision_matches_tokens():
    tokens = [{"t": t} for t, _, _, _ in packs.tokenize("Non l'avevo mai vista prima.")]
    assert packs._find_tokens(tokens, "l'avevo mai vista") == [1, 2, 3, 4]


def test_label_glosses_sort_after_meanings():
    senses = [kaikki.Sense(gloss="copula"), kaikki.Sense(gloss="to be"), kaikki.Sense(gloss="to exist")]
    order = [(o, s.gloss) for o, s in build_db.display_order(senses)]
    assert order == [(0, "to be"), (1, "to exist"), (2, "copula")]
    assert build_db.is_label_gloss("Auxiliary verb.")
    assert not build_db.is_label_gloss("to be")


def test_language_picks_its_content_folder():
    import argparse

    from maestro_content import __main__ as cli
    MAIN_ROOT = cli.ROOT

    args = argparse.Namespace(language="de", texts=None, grammar=None, ids=None, frequency="/tmp/f.txt")
    cli.fill_defaults(args)
    assert args.texts == os.path.join(MAIN_ROOT, "content", "de", "texts")
    assert args.ids == os.path.join(MAIN_ROOT, "content", "de", "ids")
    assert args.frequency == "/tmp/f.txt"
    assert not hasattr(args, "db")


def test_manifest_carries_the_language(db, tmp_path):
    src_dir = tmp_path / "texts"
    src_dir.mkdir()
    (src_dir / "test-01.md").write_text(SOURCE, encoding="utf-8")
    packs.build_all(db, str(src_dir), str(tmp_path / "packs"), language="de")
    manifest = json.loads((tmp_path / "packs" / "test-pack" / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["language"] == "de"
