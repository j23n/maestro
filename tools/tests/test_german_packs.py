"""German text packs: linking cases, contractions, verb forms, separable verbs and compound tenses."""

import json
import os

import pytest

from maestro_content import build_db, drills, kaikki, packs, packs_de
from maestro_content.registry import Registry

HERE = os.path.dirname(__file__)
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SAMPLE = os.path.join(HERE, "fixtures", "kaikki-sample-de.jsonl")
# Real records whose homographs or senses are easy to confuse, with most of their forms left out.
LINKING = os.path.join(HERE, "fixtures", "kaikki-linking-de.jsonl")


def _lexicon(tmp_path_factory, source):
    path = tmp_path_factory.mktemp("de") / "content.sqlite"
    conn = build_db.create(str(path), os.path.join(ROOT, "content", "schema", "content.sql"))
    entries, form_of = kaikki.read(kaikki.open_jsonl(source), "de")
    build_db.build(conn, entries, form_of, Registry(language="de"))
    return packs.Lexicon(conn)


@pytest.fixture(scope="module")
def lex(tmp_path_factory):
    return _lexicon(tmp_path_factory, SAMPLE)


@pytest.fixture(scope="module")
def homographs(tmp_path_factory):
    return _lexicon(tmp_path_factory, LINKING)


def link(lex, text, translation=""):
    clean, hints = packs._strip_hints(text)
    tokens, units, warnings = packs_de.link_sentence(
        lex, packs.SourceSentence(text=clean, translation=translation, hints=hints))
    return {t["t"]: t for t in tokens}, units, warnings


def test_noun_phrase_agrees_with_its_preposition_and_adjective(lex):
    tokens, _, _ = link(lex, "Das Kind isst im neuen Haus.")
    assert (tokens["Das"]["case"], tokens["Das"]["gn"]) == ("nom", "ns")
    assert tokens["Kind"]["case"] == "nom"
    im = tokens["im"]
    assert "pos" not in im and [p["t"] for p in im["parts"]] == ["in", "dem"]
    assert (im["parts"][1]["case"], im["parts"][1]["gn"]) == ("dat", "ns")
    assert (tokens["neuen"]["case"], tokens["neuen"]["gn"], tokens["neuen"]["decl"]) == ("dat", "ns", "wk")
    assert (tokens["Haus"]["case"], tokens["Haus"]["gn"]) == ("dat", "ns")
    assert "de:dativ" in im["grammar"] and "de:wechselpraepositionen" in im["grammar"]


def test_two_way_preposition_takes_the_accusative_for_a_direction(lex):
    tokens, _, _ = link(lex, "Wir gehen in die Stadt.")
    assert (tokens["die"]["case"], tokens["Stadt"]["case"], tokens["Stadt"]["gn"]) == ("acc", "acc", "fs")
    assert tokens["die"]["grammar"] == ["de:akkusativ"]
    tokens, _, _ = link(lex, "Gehst du ins Haus?")
    assert tokens["ins"]["parts"][1]["case"] == "acc" and tokens["Haus"]["case"] == "acc"


def test_subject_and_object(lex):
    tokens, _, _ = link(lex, "Der Mann kauft heute ein Brot.")
    assert (tokens["Mann"]["case"], tokens["Mann"]["gn"]) == ("nom", "ms")
    assert (tokens["ein"]["case"], tokens["Brot"]["case"]) == ("acc", "acc"), "the clause already has its subject"
    tokens, _, _ = link(lex, "Die Frau ist zum Bahnhof gegangen.")
    assert tokens["Frau"]["case"] == "nom", "a phrase that opens the sentence is the subject"
    assert tokens["zum"]["parts"][1]["gn"] == "ms" and tokens["Bahnhof"]["case"] == "dat"


def test_a_case_hint_decides(lex):
    tokens, _, warnings = link(lex, "Die Frau{acc} sehe ich.")
    assert tokens["Frau"]["case"] == "acc" and tokens["Die"]["case"] == "acc"
    assert tokens["Frau"]["lemmaID"] == "de:Frau:n"


def test_a_lone_determiner_is_a_pronoun(lex):
    tokens, _, _ = link(lex, "Das ist gut.")
    assert tokens["Das"]["pos"] == "PRON"


def test_verb_form_from_subject_and_clause(lex):
    tokens, _, _ = link(lex, "Wir gehen in die Stadt, weil wir Brot kaufen wollen.")
    assert tokens["gehen"]["form"] == "ind.pres.1p"
    assert tokens["kaufen"]["form"] == "inf.pres", "not the last verb of a subordinate clause"
    assert tokens["wollen"]["form"] == "ind.pres.1p" and tokens["wollen"]["pos"] == "AUX"
    assert tokens["weil"]["pos"] == "SCONJ"
    tokens, _, _ = link(lex, "Gehst du ins Haus?")
    assert tokens["Gehst"]["form"] == "ind.pres.2s" and tokens["du"]["case"] == "nom"


def test_polite_sie_is_third_person_plural(lex):
    tokens, _, _ = link(lex, "Kommen Sie heute?")
    assert tokens["Sie"]["lemmaID"] == "de:Sie:pron"
    assert tokens["Kommen"]["form"] == "ind.pres.3p"
    tokens, _, _ = link(lex, "Ich bin mit Ihnen gefahren.")
    assert tokens["Ihnen"]["lemmaID"] == "de:Sie:pron" and tokens["Ihnen"]["case"] == "dat"


def test_separable_verb_is_one_unit(lex):
    tokens, units, warnings = link(lex, "Ich rufe dich morgen an.")
    assert units == [{"tokens": [1, 4], "surface": "rufe … an", "lemmaID": "de:anrufen:v", "form": "ind.pres.1s",
                      "grammar": ["de:trennbare-verben"], "senseID": tokens["rufe"]["senseID"]}]
    assert tokens["rufe"]["lemmaID"] == "de:anrufen:v" and "lemmaID" not in tokens["an"]
    assert tokens["dich"]["case"] == "acc"
    assert warnings == [], "rufe is only in the dictionary joined to its particle"


def test_imperative_of_a_separable_verb(lex):
    _, units, _ = link(lex, "Ruf mich an!")
    assert units[0]["form"] == "imp.pres.2s" and units[0]["lemmaID"] == "de:anrufen:v"


def test_perfekt(lex):
    tokens, units, _ = link(lex, "Ich habe gestern mit dem Lehrer gegessen.")
    unit = units[0]
    assert (unit["tokens"], unit["surface"], unit["form"], unit["lemmaID"]) == \
        ([1, 6], "habe … gegessen", "ind.perf.1s", "de:essen:v")
    assert unit["grammar"] == ["de:perfekt"]
    assert tokens["habe"]["pos"] == "AUX" and tokens["gegessen"]["form"] == "part.pass"
    assert (tokens["dem"]["case"], tokens["dem"]["gn"], tokens["Lehrer"]["gn"]) == ("dat", "ms", "ms")


def test_perfekt_with_sein_and_a_verb_that_takes_both(lex):
    _, units, _ = link(lex, "Ich bin mit Ihnen gefahren.")
    assert units[0]["form"] == "ind.perf.1s+s"
    _, units, _ = link(lex, "Die Frau ist zum Bahnhof gegangen.")
    assert units[0]["form"] == "ind.perf.3s", "gehen only takes sein"


def test_compound_tense_in_a_subordinate_clause(lex):
    _, units, _ = link(lex, "Ich esse, weil ich nichts gegessen habe.")
    assert [(u["surface"], u["form"]) for u in units] == [("gegessen habe", "ind.perf.1s")]


def test_plusquamperfekt_and_konjunktiv(lex):
    _, units, _ = link(lex, "Er hatte das Brot gekauft.")
    assert units[0]["form"] == "ind.pqp.3s" and "grammar" not in units[0]
    _, units, _ = link(lex, "Ich wäre gern gekommen.")
    assert units[0]["form"] == "k2.pqp.1s" and units[0]["grammar"] == ["de:konjunktiv-2"]


def test_futur_and_wuerde(lex):
    tokens, units, _ = link(lex, "Morgen werde ich nach Hause fahren.")
    assert tokens["fahren"]["form"] == "inf.pres"
    assert (units[0]["surface"], units[0]["form"]) == ("werde … fahren", "ind.fut1.1s")
    _, units, _ = link(lex, "Ich würde gern ein Haus kaufen.")
    assert units[0]["form"] == "k2.wuerde.1s" and units[0]["grammar"] == ["de:konjunktiv-2"]


def test_a_participle_after_sein_that_takes_haben_is_no_compound(lex):
    _, units, _ = link(lex, "Das Brot ist gekauft.")
    assert units == []


def test_source_ids_get_the_prefix_and_files_do_not(tmp_path):
    folder = tmp_path / "content" / "de" / "texts" / "alltag"
    folder.mkdir(parents=True)
    path = folder / "alltag-01.md"
    path.write_text("# Ein Tag\nlevel: A1\ncollection: alltag\norder: 1\nintroduces: perfekt\n\n"
                    "Ich rufe dich an. || I'll call you.\n@unit rufe an | grammar=trennbare-verben\n", encoding="utf-8")
    src = packs.parse_source(str(path))
    assert src.language == "de" and src.id == "de:alltag-01" and src.file_name == "texts/alltag-01.json"
    assert src.introduces == ["de:perfekt"]
    assert src.blocks[0].sentences[0].units[0]["grammar"] == ["de:trennbare-verben"]
    italian = packs.parse_source(os.path.join(ROOT, "content", "it", "texts", "primi-passi", "primi-passi-01.md"))
    assert italian.language == "it" and ":" not in italian.id


def test_build_all_writes_a_german_pack(lex, tmp_path):
    folder = tmp_path / "texts" / "alltag"
    folder.mkdir(parents=True)
    (folder / "alltag-01.md").write_text(
        "# Im Haus\nlevel: A1\ncollection: alltag\norder: 1\nstatus: draft\n\n"
        "Das Kind isst im neuen Haus. || The child eats in the new house.\n"
        "Ich rufe dich morgen an. || I'll call you tomorrow.\n\n"
        "?? Wo isst das Kind? || Where does the child eat? @s1\n- Im Haus || In the house\n"
        "* Im neuen Haus || In the new house\n", encoding="utf-8")
    out = tmp_path / "packs"
    warnings, errors = packs.build_all(lex.conn, str(tmp_path / "texts"), str(out), language="de")
    assert errors == []
    manifest = json.loads((out / "alltag" / "manifest.json").read_text(encoding="utf-8"))
    entry = manifest["texts"][0]
    assert manifest["language"] == "de" and entry["id"] == "de:alltag-01" and entry["file"] == "texts/alltag-01.json"
    assert "de:anrufen:v" in entry["lemmas"] and "de:wechselpraepositionen" in entry["grammar"]["uses"]
    text = json.loads((out / "alltag" / "texts" / "alltag-01.json").read_text(encoding="utf-8"))
    assert text["id"] == "de:alltag-01"
    counts = packs.text_lemmas(text)
    assert counts["de:anrufen:v"] == 1, "the separable verb counts once"
    assert manifest["id"] == "de:alltag" and manifest["texts"][0]["id"] == "de:alltag-01"


def test_verbs_after_zu_and_coordinators(lex):
    tokens, _, _ = link(lex, "Wir wollen Brot kaufen und essen.")
    assert tokens["wollen"]["form"] == "ind.pres.1p"
    assert tokens["kaufen"]["form"] == "inf.pres" and tokens["essen"]["form"] == "inf.pres", \
        "after und, a verb takes the form of the verb before it"
    tokens, _, _ = link(lex, "Wir kaufen Brot und essen.")
    assert tokens["essen"]["form"] == "ind.pres.1p"
    tokens, _, _ = link(lex, "Ich gehe in die Stadt, um Brot zu kaufen.")
    assert tokens["gehe"]["form"] == "ind.pres.1s"
    assert tokens["kaufen"]["form"] == "inf.pres", "a clause of zu-infinitives has no finite verb"


def test_the_auxiliary_counts_wherever_it_stands(lex):
    for text, aux in (("Ich esse, weil ich Brot gegessen habe.", "de:haben:v"),
                      ("Ich gehe, weil ich essen werde.", "de:werden:v"),
                      ("Ich habe Brot gegessen.", "de:haben:v")):
        clean, hints = packs._strip_hints(text)
        tokens, units, _ = packs_de.link_sentence(lex, packs.SourceSentence(text=clean, translation="", hints=hints))
        counts = packs.text_lemmas({"blocks": [{"sentences": [{"tokens": tokens, "units": units}]}]})
        assert counts[aux] == 1, text
        assert units and counts[units[-1]["lemmaID"]] >= 1


def test_words_spelled_like_determiners(lex):
    tokens, _, _ = link(lex, "Habt ihr Hunger?")
    assert tokens["ihr"]["pos"] == "PRON" and tokens["Habt"]["form"] == "ind.pres.2p"
    tokens, _, _ = link(lex, "Seid ihr gut?")
    assert tokens["ihr"]["pos"] == "PRON"
    tokens, _, _ = link(lex, "Ich kaufe mein Brot.")
    assert tokens["mein"]["pos"] == "DET"


def test_an_object_that_opens_the_sentence(lex):
    tokens, _, _ = link(lex, "Das Brot esse ich.")
    assert tokens["Brot"]["case"] == "acc" and "de:akkusativ" in tokens["Das"]["grammar"]


def test_subordinators_that_are_also_prepositions_and_relative_clauses(lex):
    tokens, _, _ = link(lex, "Bis du kommst, esse ich.")
    assert tokens["Bis"]["pos"] == "SCONJ" and tokens["kommst"]["form"] == "ind.pres.2s"
    tokens, _, _ = link(lex, "Ich esse bis morgen.")
    assert tokens["bis"]["pos"] == "ADP"
    tokens, _, _ = link(lex, "Das ist das Brot, das ich essen will.")
    assert tokens["essen"]["form"] == "inf.pres" and tokens["will"]["form"] == "ind.pres.1s"


def test_coordinated_subjects_and_clauses(lex):
    tokens, _, _ = link(lex, "Die Frau und ich essen Brot.")
    assert tokens["Frau"]["case"] == "nom" and "de:akkusativ" not in tokens["Die"].get("grammar", [])
    tokens, _, _ = link(lex, "Die Frau kauft Brot und ich esse.")
    assert tokens["Frau"]["case"] == "nom" and tokens["esse"]["form"] == "ind.pres.1s"
    tokens, _, _ = link(lex, "Ich kaufe Brot und wir essen.")
    assert tokens["essen"]["form"] == "ind.pres.1p", "und before a subject opens a new main clause"
    tokens, units, _ = link(lex, "Ich habe Brot und ein Haus gekauft.")
    assert any(u["lemmaID"] == "de:kaufen:v" for u in units), "und between two objects keeps one clause"
    assert tokens["Haus"]["case"] == "acc"
    tokens, units, _ = link(lex, "Ich rufe den Mann und die Frau an.")
    assert any(u["lemmaID"] == "de:anrufen:v" for u in units)
    tokens, _, _ = link(lex, "Ich bleibe hier, weil ich Brot kaufe und wir essen wollen.")
    assert tokens["wollen"]["form"] == "ind.pres.1p" and tokens["essen"]["form"] == "inf.pres", \
        "a clause joined by und inside a subordinate clause is verb-final too"
    tokens, _, _ = link(lex, "Ich bleibe hier, weil ich Brot kaufe und wir wollen heute essen.")
    assert tokens["wollen"]["form"] == "ind.pres.1p" and tokens["essen"]["form"] == "inf.pres", \
        "a clause joined by und whose verb isn't last is a main clause"
    tokens, _, _ = link(lex, "Ich kaufe Brot und dann essen wir.")
    assert tokens["essen"]["form"] == "ind.pres.1p", "und before an inverted main clause"


def test_grammar_points_a_token_shows_by_itself(lex):
    tokens, _, _ = link(lex, "Morgen werde ich nach Hause fahren.")
    assert "de:verbstellung" in tokens["werde"]["grammar"], "verb second after something other than the subject"
    tokens, _, _ = link(lex, "Ich werde morgen fahren.")
    assert "grammar" not in tokens["werde"]
    tokens, _, _ = link(lex, "Das Kind isst im neuen Haus.")
    assert "de:adjektivdeklination" in tokens["neuen"]["grammar"]
    tokens, _, _ = link(lex, "Am Montag kauft er ein Brot.")
    assert "de:praepositionen-zeit" in tokens["Am"]["grammar"]
    tokens, _, _ = link(lex, "Der Mann ist nicht gut.")
    assert tokens["nicht"]["grammar"] == ["de:negation"]
    tokens, _, _ = link(lex, "Mein Kind ist besser.")
    assert tokens["Mein"]["grammar"] == ["de:possessivartikel"]
    assert tokens["besser"]["grammar"] == ["de:komparation"]
    for text, verb in (("Er kauft sich ein Brot.", "kauft"), ("Ich rufe sie morgen an.", "rufe"),
                       ("Sie kaufen es heute.", "kaufen"), ("Der Mann kauft es.", "kauft")):
        tokens, _, _ = link(lex, text)
        assert "de:verbstellung" not in tokens[verb].get("grammar", []), f"the subject comes first: {text}"
    tokens, _, _ = link(lex, "Morgen kauf ihr Brot!")
    assert "de:verbstellung" not in tokens["kauf"].get("grammar", []), "an imperative has no subject"
    tokens, _, _ = link(lex, "Dann kaufen Sie Brot!")
    assert "de:verbstellung" not in tokens["kaufen"].get("grammar", []), "a Sie imperative"
    tokens, _, _ = link(lex, "„Dann kaufen Sie Brot!“")
    assert "de:verbstellung" not in tokens["kaufen"].get("grammar", []), "a Sie imperative in quotes"
    tokens, _, _ = link(lex, "Dann kaufen Sie Brot.")
    assert "de:verbstellung" in tokens["kaufen"]["grammar"]
    tokens, _, _ = link(lex, "Ich esse, aber morgen kaufe ich Brot.")
    assert "de:verbstellung" in tokens["kaufe"]["grammar"], "a leading aber stands outside the clause"
    tokens, _, _ = link(lex, "Wenn du kommst, esse ich Brot.")
    assert "de:verbstellung" in tokens["esse"]["grammar"], "after a subordinate clause"
    tokens, _, _ = link(lex, "Die Frau, die ich kenne, kauft sie.")
    assert "de:verbstellung" not in tokens["kauft"].get("grammar", []), "a relative clause inside the subject"
    tokens, _, _ = link(lex, "Doch kauft er Brot.")
    assert "de:verbstellung" in tokens["kauft"]["grammar"], "doch as an adverb takes the first place"


def test_a_positive_spelled_like_a_comparative():
    kleiner = packs_de.Info(pos="adj", tags=["str.nom.ms", "mix.nom.ms", "comp"])
    assert not packs_de._is_comparison({"t": "kleiner", "decl": "mix", "case": "nom", "gn": "ms"}, kleiner), \
        "ein kleiner Hund"
    assert packs_de._is_comparison({"t": "kleiner"}, kleiner), "der Hund ist kleiner"
    kleinerer = packs_de.Info(pos="adj", tags=["comp.mix.nom.ms"])
    assert packs_de._is_comparison({"t": "kleinerer", "decl": "mix", "case": "nom", "gn": "ms"}, kleinerer)


def test_the_german_texts_build(lex, tmp_path):
    """Every German text builds with the sample dictionary: ranges, units and questions are sound."""
    texts = os.path.join(ROOT, "content", "de", "texts")
    if not os.path.isdir(texts):
        pytest.skip("no German texts on this branch")
    from maestro_content import grammar
    topics = grammar.load_all(os.path.join(ROOT, "content", "de", "grammar"), "de")
    _, errors = packs.build_all(lex.conn, texts, str(tmp_path / "packs"), topics=topics, language="de")
    assert errors == []
    manifests = sorted(p.name for p in (tmp_path / "packs").iterdir())
    assert manifests == sorted(d for d in os.listdir(texts) if os.path.isdir(os.path.join(texts, d)))
    for name in manifests:
        manifest = json.loads((tmp_path / "packs" / name / "manifest.json").read_text(encoding="utf-8"))
        assert all(t["id"].startswith("de:") and t["status"] == "draft" for t in manifest["texts"])


def test_every_german_dialogue_speaker_has_a_gender():
    """Text to speech casts a voice by the speaker's gender (HANDOFF.md 3.6), so no line falls back to the narrator."""
    texts = os.path.join(ROOT, "content", "de", "texts")
    missing = []
    for folder, _, files in os.walk(texts):
        for name in sorted(files):
            if not name.endswith(".md"):
                continue
            src = packs.parse_source(os.path.join(folder, name))
            missing += [f"{src.id}: {b.speaker}" for b in src.blocks if b.speaker and b.speaker not in src.speakers]
    assert missing == []


def meaning(lex, token):
    """What a word shows: its gloss, or its sense's."""
    return token.get("gloss") or next(g for sid, g, _ in lex.senses(token["lemmaID"]) if sid == token["senseID"])


@pytest.mark.parametrize("text, translation, word, lemma, gloss", [
    # The common word, not a rare homograph.
    ("Ich glaube, dass die Stadt sehr schön ist.", "I think the city is very beautiful.", "schön",
     "de:schön:adj", "beautiful"),
    ("Ich weiß das nicht.", "I don't know that.", "weiß", "de:wissen:v", "to know"),
    ("Das Zimmer ist weiß.", "The room is white.", "weiß", "de:weiß:adj", "white"),
    ("Heute gehen wir ins Kino.", "Today we're going to the cinema.", "Heute", "de:heute:adv", "today"),
    ("Das Buch ist schön.", "The book is nice.", "Buch", "de:Buch:n", "book"),
    # A sentence's first word, capitalized like a noun.
    ("Wollen Sie ein Zimmer?", "Do you want a room?", "Wollen", "de:wollen:v", "to want"),
    ("Kauf ihr Blumen!", "Buy her flowers!", "Kauf", "de:kaufen:v", "to buy"),
    # An ordinal's full stop doesn't end the sentence.
    ("Das Zimmer ist im 2. Stock.", "The room is on the 2nd floor.", "Stock", "de:Stock:n", "floor"),
    # Pronouns and possessives.
    ("Schenk ihr doch ein Buch!", "Why don't you give her a book?", "ihr", "de:sie:pron", "(to) her"),
    ("Ich besuche sie.", "I visit them.", "sie", "de:sie:pron:2", "they"),
    ("Ich besuche sie.", "I visit her.", "sie", "de:sie:pron", "she; her"),
    ("Ich hole ihn.", "I'll get it.", "ihn", "de:er:pron", "it"),
    ("Ihr Zimmer ist klein.", "Your room is small.", "Ihr", "de:Ihr:det", "your"),
    ("Die Eltern lieben ihre Kinder.", "The parents love their children.", "ihre", "de:ihr:det:2", "their"),
    ("Lenas Zimmer ist klein.", "Lena's room is small.", "Lenas", "de:Lena:propn", "Lena's"),
    ("Alle spielen gern.", "Everyone likes playing.", "Alle", "de:all:det", "all"),
    # A name or a noun, not a homograph the translation doesn't have.
    ("Wir gehen nach Polen.", "We're going to Poland.", "Polen", "de:Polen:propn", "Poland"),
    ("Rosa und Lena spielen.", "Rosa and Lena are playing.", "Rosa", "de:Rosa:propn", "a female given name"),
    ("Frau Lena ist schön.", "Ms Lena is beautiful.", "Frau", "de:Frau:n", ""),
    ("Zeit haben wir nicht.", "We don't have time.", "Zeit", "de:Zeit:n", "time"),
    ("Die Leute spielen.", "The people are playing.", "Leute", "de:Leute:n", "people"),
    ("Die beiden Kinder spielen.", "The two children are playing.", "Die", "de:der:art", "the"),
    ("Ich wollte schön sein.", "I wanted to be beautiful.", "sein", "de:sein:v", "to be"),
    ("Wer kommt?", "Who's coming?", "Wer", "de:wer:pron", "who"),
    # An adverb, not the adjective or the conjunction spelled the same.
    ("Der Bus kommt gleich.", "The bus is coming soon.", "gleich", "de:gleich:adv", ""),
    ("Die Eltern spielen doch gern.", "The parents like playing, after all.", "doch", "de:doch:adv:2", "after all"),
    ("Das Buch, das ich hole, ist schön.", "The book that I'm getting is nice.", "das", "de:das:pron", "who, that, which"),
    # The sense the translation has.
    ("Das Zimmer ist zu klein.", "The room is too small.", "zu", "de:zu:adv:2", "too"),
    ("Ich gehe zu gern ins Kino.", "I like going to the cinema too much.", "zu", "de:zu:adv:2", "too"),
    ("Die Kinder essen gern Eis.", "The children like eating ice cream.", "Eis", "de:Eis:n", "ice cream"),
    ("Das Zimmer ist schön.", "The room is nice.", "schön", "de:schön:adj", "nice"),
    ("Wie geht es dir?", "How are you?", "geht", "de:gehen:v", "to be going; to be all right"),
    ("Wir gehen ins Kino.", "We're going to the cinema.", "gehen", "de:gehen:v", "to go, to walk"),
    ("Nur ein bisschen.", "Just a little.", "bisschen", "de:bisschen:adv", "(a) bit"),
])
def test_a_word_gets_the_lemma_and_sense_it_has_in_its_sentence(homographs, text, translation, word, lemma, gloss):
    tokens, _, _ = link(homographs, text, translation)
    assert tokens[word]["lemmaID"] == lemma
    assert meaning(homographs, tokens[word]).startswith(gloss)


def test_a_lone_das_at_the_end_is_no_relative_pronoun(homographs):
    tokens, _, _ = link(homographs, "Ich kaufe das.", "I'll buy that.")
    assert meaning(homographs, tokens["das"]).startswith("this, that")


def test_an_adjective_in_a_comparison_is_no_adverb(homographs):
    tokens, _, _ = link(homographs, "Das Zimmer ist so schön wie das Haus.", "The room is as nice as the house.")
    assert tokens["schön"]["lemmaID"] == "de:schön:adj"


def test_an_adjective_is_no_imperative(homographs):
    tokens, _, _ = link(homographs, "Ich glaube, dass die Stadt sehr schön ist.", "I think the city is very beautiful.")
    assert "form" not in tokens["schön"], "schön is also schönen's imperative, which a drill would ask for"
    assert tokens["ist"]["form"] == "ind.pres.3s"


def test_a_first_person_verb_without_its_ending(homographs):
    tokens, _, _ = link(homographs, "Mach ich!", "Will do!")
    assert (tokens["Mach"]["lemmaID"], tokens["Mach"]["form"]) == ("de:machen:v", "ind.pres.1s")


def test_ein_before_bisschen_is_the_article(homographs):
    tokens, _, _ = link(homographs, "Nur ein bisschen.", "Just a little.")
    assert (tokens["ein"]["lemmaID"], tokens["ein"]["pos"]) == ("de:ein:art", "DET")


def test_a_contraction_shows_time_only_before_a_time(homographs):
    tokens, _, _ = link(homographs, "Im Mai ist die Stadt schön.", "The city is beautiful in May.")
    assert "period of time" in tokens["Im"]["gloss"]
    tokens, _, _ = link(homographs, "Er ist im Büro.", "He's at the office.")
    assert "gloss" not in tokens["im"], "the preposition's first sense, in or at a place"


def test_a_sense_hint_picks_a_sense_or_a_homograph(homographs):
    tokens, _, warnings = link(homographs, "Die Band{=modern music} spielen gern.")
    assert tokens["Band"]["lemmaID"].startswith("de:Band:n:") and warnings == []
    assert meaning(homographs, tokens["Band"]) == "modern music band"
    tokens, _, warnings = link(homographs, "Das Eis{Eis:n=ice cream} ist gern hier.")
    assert meaning(homographs, tokens["Eis"]) == "ice cream"
    _, _, warnings = link(homographs, "Das Eis{=snow} ist klein.")
    assert any("sense hint 'snow' on 'Eis' matches no sense" in w for w in warnings)


def test_a_noun_agrees_with_its_determiner_and_its_hint(homographs):
    tokens, _, _ = link(homographs, "Die Band ist gern im Kino.", "The band likes being at the cinema.")
    assert meaning(homographs, tokens["Band"]) == "modern music band", "die: not das Band, the ribbon"
    assert (tokens["Band"]["case"], tokens["Band"]["gn"], tokens["Die"]["gn"]) == ("nom", "fs", "fs")
    tokens, _, _ = link(homographs, "Er ist in dem Band{=volume}.")
    assert tokens["Band"]["gn"] == tokens["dem"]["gn"] == "ms", "der Band, the volume"


def test_am_before_an_ordinal_is_no_superlative(homographs):
    tokens, _, _ = link(homographs, "Das ist am schönsten.")
    assert "superlative" in tokens["am"]["gloss"]
    tokens, _, _ = link(homographs, "Das ist am ersten Mai.")
    assert "superlative" not in tokens["am"].get("gloss", "")


def test_a_noun_listed_only_as_a_derived_form_is_an_entry(homographs):
    tokens, _, warnings = link(homographs, "Er ist Lehrer.", "He's a teacher.")
    assert tokens["Lehrer"]["lemmaID"] == "de:Lehrer:n" and warnings == []
    assert meaning(homographs, tokens["Lehrer"]).startswith("one who teaches")


def verb(word, gloss, *forms):
    return {"word": word, "lang_code": "de", "pos": "verb", "senses": [{"glosses": [gloss]}],
            "forms": [{"form": f, "tags": t.split()} for f, t in forms]}


PRES, PRET = "indicative present ", "indicative preterite "


@pytest.fixture(scope="module")
def modals(tmp_path_factory):
    entries, form_of = kaikki.read([
        verb("fragen", "to ask", ("frägst", "colloquial " + PRES + "second-person singular"),
             ("fragst", PRES + "second-person singular"), ("fragt", PRES + "third-person singular")),
        verb("sollen", "should", ("sollten", PRET + "first-person plural"), ("sollten", PRET + "third-person plural"),
             ("sollten", "subjunctive-ii preterite first-person plural"), ("sollten", "subjunctive-ii preterite third-person plural")),
        verb("müssen", "must", ("müssen", PRES + "first-person plural"), ("müssen", PRES + "third-person plural")),
        {"word": "Junge", "lang_code": "de", "pos": "noun", "senses": [{"glosses": ["boy"]}],
         "forms": [{"form": "Jungen", "tags": ["nominative", "plural"]}]},
        {"word": "wir", "lang_code": "de", "pos": "pron", "senses": [{"glosses": ["we"]}]},
    ], "de")
    conn = build_db.create(str(tmp_path_factory.mktemp("modals") / "c.sqlite"),
                           os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, form_of, Registry(language="de"))
    return packs.Lexicon(conn)


@pytest.mark.parametrize("text, translation, word, form", [
    ("Wir sollten fragen.", "We should ask.", "sollten", "k2.prat.1p"),
    ("Wir sollten nicht fragen.", "We shouldn't ask.", "sollten", "k2.prat.1p"),
    ("Wir sollten fragen.", "We were supposed to ask.", "sollten", "ind.prat.1p"),
    ("Wir Jungen müssen fragen.", "We young people have to ask.", "müssen", "ind.pres.1p"),
])
def test_a_modal_verbs_form_fits_its_sentence(modals, text, translation, word, form):
    tokens, _, _ = link(modals, text, translation)
    assert tokens[word]["form"] == form


def test_a_colloquial_form_is_no_drill_answer(modals):
    forms = drills.Forms(modals.conn)
    assert ("fragst", "ind.pres.2s") in forms.standard("de:fragen:v")
    assert ("frägst", "ind.pres.2s") not in forms.standard("de:fragen:v")


def sense(gloss, *tags):
    return {"glosses": [gloss], "tags": list(tags)}


@pytest.fixture(scope="module")
def everyday(tmp_path_factory):
    def word(headword, pos, senses, forms=(), **more):
        return {"word": headword, "lang_code": "de", "pos": pos, "senses": senses, **more,
                "forms": [{"form": f, "tags": t.split()} for f, t in forms]}

    third = PRES + "third-person singular"
    entries, form_of = kaikki.read([
        word("legen", "verb", [{"glosses": ["causative of liegen: to lay; to put, place"], "tags": ["causative", "form-of", "transitive"],
                                "form_of": [{"word": "liegen: to lay; to put, place"}]},
                               sense("to lie down", "reflexive"), sense("to castrate")], [("legt", third)]),
        word("geben", "verb", [sense("to give"), sense("Used to indicate that something exists", "impersonal")], [("gibt", third)]),
        word("gehen", "verb", [sense("to go, to walk"), sense("to be possible", "impersonal")], [("geht", third)]),
        word("sein", "verb", [sense("forms the perfect", "auxiliary"), sense("to be"), sense("to have the next turn")], [("ist", third)]),
        word("können", "verb", [sense("to be able", "auxiliary"), sense("to be to blame, to be at fault", "informal")], [("kann", third)]),
        word("wollen", "verb", [sense("to want", "intransitive"), sense("to intend, to mean", "auxiliary")], [("will", third)]),
        word("sagen", "verb", [sense("to say")], [("sagt", third), ("sagt", "imperative second-person plural")]),
        word("mit", "prep", [sense("with (in the company of)"), sense("with, by (by means of)"), sense("at (with the age of)")]),
        word("aus", "prep", [sense("out of; from"), sense("of; made of; out of")]),
        word("es", "pron", [sense("it")]), word("er", "pron", [sense("he")]), word("das", "pron", [sense("this, that")]),
        word("nicht", "adv", [sense("not")]), word("vor", "prep", [sense("[with dative] in front of; from")]),
        word("böse", "adj", [sense("evil")], [("bösen", "weak dative neuter singular"), ("bösen", "weak genitive neuter singular")]),
        word("Böse", "noun", [sense("evil")], [("Bösen", "genitive singular")], head_templates=[{"name": "de-noun", "args": {"1": "n"}}]),
        *(word(n, "noun", [sense(g)]) for n, g in (("Krone", "crown"), ("Papier", "paper"), ("Zug", "train"), ("Feuer", "fire"),
                                                  ("Hut", "hat"), ("Ei", "egg"), ("Oma", "grandma"), ("Tag", "day"))),
    ], "de")
    conn = build_db.create(str(tmp_path_factory.mktemp("everyday") / "c.sqlite"),
                           os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, form_of, Registry(language="de"))
    return packs.Lexicon(conn)


@pytest.mark.parametrize("text, translation, word, gloss", [
    ("Oma legt das Ei.", "Grandma puts the egg down.", "legt", "to lay; to put, place"),
    ("Heute gibt es Feuer.", "There's a fire today.", "gibt", "there is, there are"),
    ("Er gibt es Oma.", "He gives it to Grandma.", "gibt", "to give"),
    ("Das geht nicht.", "That won't do.", "geht", "to be possible"),
    ("Er geht nicht.", "He isn't going.", "geht", "to go, to walk"),
    ("Er ist Oma im nächsten Zug.", "He's next.", "ist", "to be"),
    ("Er kann nicht gehen.", "It's his fault he can't go.", "kann", "to be able"),
    ("Er will das sagen.", "He wants to say that.", "will", "to want"),
    ("Er geht mit Oma am Tag.", "He meets Grandma at the day.", "mit", "with"),
    ("Er geht mit dem Zug.", "He takes the train.", "mit", "with, by (by means of)"),
    ("Er geht mit Oma im Zug.", "He's on the train with Grandma.", "mit", "with"),
    ("Krone aus Papier.", "A paper crown.", "aus", "of; made of; out of"),
    ("Er ist aus Papier.", "He is out of paper.", "aus", "out of; from"),
])
def test_an_everyday_word_shows_its_everyday_meaning(everyday, text, translation, word, gloss):
    tokens, _, _ = link(everyday, text, translation)
    assert meaning(everyday, tokens[word]) == gloss


def test_a_verb_after_a_quotation_or_in_a_question_is_no_command(everyday):
    tokens, _, _ = link(everyday, "„Das geht nicht“, sagt Oma.", "“That won't do,” says Grandma.")
    assert tokens["sagt"]["form"] == "ind.pres.3s"
    tokens, _, _ = link(everyday, "Sagt Oma das?", "Does Grandma say that?")
    assert tokens["Sagt"]["form"] == "ind.pres.3s"
    tokens, _, _ = link(everyday, "Sagt das nicht!", "Don't say that!")
    assert tokens["Sagt"]["form"] == "imp.pres.2p"


@pytest.mark.parametrize("text", [
    "Wer nicht geht, sagt das.", "„Wer nicht geht, sagt das!“", "Oma (82) sagt das."])
def test_a_verb_after_a_clause_with_wer_or_a_bracket_is_no_command(everyday, text):
    tokens, _, _ = link(everyday, text)
    assert tokens["sagt"]["form"] == "ind.pres.3s"


def test_a_noun_declined_like_an_adjective_takes_its_articles_case(everyday):
    tokens, _, _ = link(everyday, "Er geht vor dem Bösen.", "He walks in front of the evil.")
    assert (tokens["Bösen"]["case"], tokens["Bösen"]["gn"]) == ("dat", "ns")


def test_es_gibt_is_not_asked_for_another_person(everyday):
    def token(tokens, word):
        return next(i for i, t in enumerate(tokens) if t["t"] == word)

    for text, english, there_is in (("Heute gibt es Feuer.", "There's a fire.", True), ("Er gibt es Oma.", "He gives it.", False),
                                  ("Oma gibt es ihm.", "Grandma gives it to him.", False)):
        tokens = packs_de.link_sentence(everyday, packs.SourceSentence(text, english))[0]
        assert packs.is_es_gibt(tokens, token(tokens, "gibt")) is there_is


def test_fahren_is_to_go(tmp_path):
    entries, forms = kaikki.read([{
        "word": "fahren", "lang_code": "de", "pos": "verb",
        "senses": [{"glosses": ["to go at speed"]}, {"glosses": ["to go; to run; to drive; to sail"]}],
        "forms": [{"form": "fahre", "tags": ["first-person", "indicative", "present", "singular"]}]}], "de")
    conn = build_db.create(str(tmp_path / "c.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, forms, Registry(language="de"))
    lexicon = packs.Lexicon(conn)
    tokens, _, _ = link(lexicon, "Ich fahre nach Berlin.", "I'm going to Berlin.")
    assert meaning(lexicon, tokens["fahre"]) == "to go; to run; to drive; to sail"


def test_a_word_shows_what_it_usually_means(tmp_path):
    def noun(word, *glosses):
        return {"word": word, "lang_code": "de", "pos": "noun", "senses": [{"glosses": [g]} for g in glosses]}

    entries, forms = kaikki.read([
        noun("Film", "film (a thin layer of some substance)", "motion picture"), noun("Bild", "digital photograph", "mental image/picture"),
        {"word": "ob", "lang_code": "de", "pos": "conj", "senses": [{"glosses": ["Introduces an indirect question"]}]},
    ], "de")
    conn = build_db.create(str(tmp_path / "c.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, forms, Registry(language="de"))
    lexicon = packs.Lexicon(conn)
    tokens, _, _ = link(lexicon, "Ob Film, ob Bild.", "Whether film or picture.")
    assert meaning(lexicon, tokens["Film"]) == "motion picture"
    assert (tokens["Bild"]["gloss"], tokens["ob"]["gloss"]) == ("picture", "if, whether")


@pytest.fixture(scope="module")
def clusters(tmp_path_factory):
    """Verbs that stand side by side at the end of a clause, with the present that looks like the infinitive."""
    def plural(form):
        return [(form, PRES + "first-person plural"), (form, PRES + "third-person plural"), (form, "infinitive")]

    third = "third-person singular"
    werden = verb("werden", "to become", *plural("werden"), ("wird", PRES + third), ("wurde", PRET + third),
                  ("würde", "subjunctive-ii preterite first-person singular"), ("würde", f"subjunctive-ii preterite {third}"))
    werden["senses"] = [{"glosses": [g]} for g in (
        "will, forms the future tense", "would; forms the subjunctive tense of most verbs",
        "to be done; forms the passive voice", "to become")]
    entries, form_of = kaikki.read([
        werden,
        verb("stehen", "to stand", *plural("stehen")), verb("fragen", "to ask", *plural("fragen"), ("gefragt", "participle past")),
        verb("bleiben", "to stay", *plural("bleiben"), ("blieb", PRET + third)),
        verb("dürfen", "to be allowed", *plural("dürfen")),
        verb("lösen", "to solve", ("lösen", "infinitive"), ("löse", PRES + "first-person singular"),
             ("löse", "subjunctive-i present " + third)),
        verb("sagen", "to say", ("sagt", PRES + third)),
        *({"word": w, "lang_code": "de", "pos": p, "senses": [{"glosses": [g]}]} for w, p, g in (
            ("ich", "pron", "I"), ("er", "pron", "he"), ("sie", "pron", "they"), ("das", "pron", "that"), ("nicht", "adv", "not"),
            ("dort", "adv", "there"), ("Oma", "noun", "grandma"))),
    ], "de")
    conn = build_db.create(str(tmp_path_factory.mktemp("clusters") / "c.sqlite"),
                           os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, form_of, Registry(language="de"))
    return packs.Lexicon(conn)


@pytest.mark.parametrize("text, first, second, forms", [
    ("Oma, die das sagt, dort stehen blieb.", "stehen", "blieb", ("inf.pres", "ind.prat.3s")),
    ("Fragen dürfen sie nicht.", "Fragen", "dürfen", ("inf.pres", "ind.pres.3p")),
    ("Dürfen sie fragen?", "Dürfen", "fragen", ("ind.pres.3p", "inf.pres")),
])
def test_an_infinitive_before_its_finite_verb(clusters, text, first, second, forms):
    tokens, _, _ = link(clusters, text)
    assert (tokens[first]["form"], tokens[second]["form"]) == forms


@pytest.mark.parametrize("text, word, gloss", [
    ("Er wird gefragt.", "wird", "to be done; forms the passive voice"),
    ("Er wird fragen.", "wird", "will, forms the future tense"),
    ("Ich würde fragen.", "würde", "would; forms the subjunctive tense of most verbs"),
])
def test_werden_as_an_auxiliary_shows_what_it_does(clusters, text, word, gloss):
    tokens, _, _ = link(clusters, text)
    assert meaning(clusters, tokens[word]) == gloss


def test_reported_speech_is_the_third_person(clusters):
    tokens, _, _ = link(clusters, "Oma sagt, das löse er nicht.", "Grandma says he isn't solving that.")
    assert tokens["löse"]["form"] == "k1.pres.3s"
    tokens, _, _ = link(clusters, "Das löse ich.", "I'll solve that.")
    assert tokens["löse"]["form"] == "ind.pres.1s"
