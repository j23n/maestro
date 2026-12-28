"""The Italian linker: which entry, form and sense a word gets in its sentence (packs_it.py)."""

import os
import sqlite3

import pytest

from maestro_content import build_db, drills, kaikki, packs, strands
from maestro_content.registry import Registry

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def entry(word, pos, *glosses, forms=(), **more):
    """A kaikki entry; `forms` are (form as shown, tags, the page it links to)."""
    return {"word": word, "lang_code": "it", "pos": pos, "senses": [{"glosses": [g]} for g in glosses],
            "forms": [{"form": f, "tags": t.split(), **({"links": [[f, link]]} if link else {})}
                      for f, t, link in forms], **more}


def form_of(word, pos, lemma, tags):
    return {"word": word, "lang_code": "it", "pos": pos,
            "senses": [{"glosses": [f"form of {lemma}"], "tags": ["form-of", *tags.split()], "form_of": [{"word": lemma}]}]}


IND = "indicative present "
ENTRIES = [
    entry("Certo", "name", "a surname"), entry("certo", "adj", "certain, sure"), entry("certo", "adv", "certainly, of course"),
    entry("Pasqua", "name", "a surname"), entry("Pasqua", "noun", "Easter"),
    entry("allora", "adv", "then (at that time)"), entry("allora", "conj", "then, in that case"),
    entry("ero", "noun", "heroin"), entry("no", "adv", "no"), entry("no", "noun", "Noh (a type of Japanese drama)"),
    entry("non", "adv", "not", "un-", "don't"),
    entry("uno", "num", "one"), entry("uno", "article", "an; a"),
    entry("avere", "verb", "to have", forms=[
        ("hò", IND + "first-person singular", "ho#Italian"), ("hà", IND + "third-person singular", "ha#Italian"),
        ("hànno", IND + "third-person plural", "hanno#Italian"), ("avrò", "indicative future first-person singular", None)]),
    entry("essere", "verb", "to be", forms=[
        ("è", IND + "third-person singular", None), ("sóno", IND + "first-person singular", "sono#Italian"),
        ("sóno", IND + "third-person plural", "sono#Italian"), ("sìa", "subjunctive present third-person singular", "sia#Italian"),
        ("èro", "indicative imperfect first-person singular", "ero#Italian")]),
    entry("andare", "verb", "to go", forms=[("andàto", "participle past", "andato#Italian")],
          head_templates=[{"name": "it-verb", "args": {"1": "e"}}]),
    form_of("andati", "verb", "andato", "participle masculine plural"),
    entry("svegliare", "verb", "to wake", forms=[("svegliàto", "participle past", "svegliato#Italian")],
          head_templates=[{"name": "it-verb", "args": {"1": "a"}}]),
    form_of("svegliata", "verb", "svegliato", "participle feminine singular"),
    entry("guardare", "verb", "to look at, to watch", forms=[
        ("guàrda", IND + "third-person singular", "guarda#Italian"),
        ("guàrda", "imperative second-person singular", "guarda#Italian")]),
    entry("camerare", "verb", "to chamber (a bullet, cartridge, etc.)", forms=[
        ("càmera", IND + "third-person singular", "camera#Italian")]),
    entry("camera", "noun", "room; chamber (all senses)"),
    entry("ha", "intj", "ah! (usually ironic or sarcastic)"),
    entry("nonna", "noun", "grandmother, granny"),
    entry("sciarpa", "noun", "scarf"),
    entry("dolce", "noun", "sweetness", "dessert", "cake"),
    entry("volere", "verb", "to want", forms=[("vògliono", IND + "third-person plural", "vogliono#Italian")]),
    entry("Cosa", "noun", "what's-her-name"),
    entry("cosa", "noun", "thing"),
    entry("cosa", "pron", "what?"),
    entry("costa", "noun", "rib", "a cut of meat"),
    entry("costare", "verb", "to cost", forms=[("còsta", IND + "third-person singular", "costa#Italian")]),
    entry("quanto", "pron", "how much"),
    entry("il", "article", "the"),
    entry("la", "pron", "her, it"),
    entry("che", "conj", "that"),
    entry("ci", "pron", "us"),
    entry("ci", "adv", "to there, here, there"),
    entry("in", "prep", "in"),
]


@pytest.fixture(scope="module")
def lex(tmp_path_factory):
    path = tmp_path_factory.mktemp("it") / "content.sqlite"
    conn = build_db.create(str(path), os.path.join(ROOT, "content", "schema", "content.sql"))
    entries, forms = kaikki.read(ENTRIES)
    build_db.build(conn, entries, forms, Registry())
    return packs.Lexicon(conn)


def link(lex, text, translation):
    clean, hints = packs._strip_hints(text)
    tokens, units, _ = packs.link_sentence(lex, packs.SourceSentence(clean, translation, hints=hints))
    return {t["t"]: t for t in tokens}, units


def test_forms_are_spelled_without_the_dictionary_stress_marks(lex):
    assert [c[1] for c in lex.candidates("hanno")] == ["ind.pres.3p"]
    assert lex.candidates("hànno") == []
    assert [c[1] for c in lex.candidates("avrò")] == ["ind.fut.1s"], "a form without a link keeps its accent"


def test_an_agreeing_participle_is_a_form_of_its_verb(lex):
    assert lex.candidates("andati") == [("it:andare:v", "part.pass", "v", "andare")]


@pytest.mark.parametrize("text, translation, word, lemma, form", [
    ("La nonna ha la camera.", "Grandma has the room.", "camera", "it:camera:n", None),
    ("La nonna ha la camera.", "Grandma has the room.", "ha", "it:avere:v", "ind.pres.3s"),
    ("La nonna guarda la camera.", "Grandma looks at the room.", "guarda", "it:guardare:v", "ind.pres.3s"),
    ("Guarda la camera!", "Look at the room!", "Guarda", "it:guardare:v", "imp.pres.2s"),
    ("La vogliono.", "They want it.", "La", "it:la:pron", None),
    ("La sciarpa è in camera.", "The scarf is in the room.", "La", "it:il:art", None),
    ("Cosa guarda?", "What is she looking at?", "Cosa", "it:cosa:pron", None),
    ("Quanto costa?", "How much is it?", "costa", "it:costare:v", "ind.pres.3s"),
    ("Ci sono la nonna e la sciarpa.", "Grandma and the scarf are here.", "Ci", "it:ci:adv", None),
    ("Ci sono la nonna e la sciarpa.", "Grandma and the scarf are here.", "sono", "it:essere:v", "ind.pres.3p"),
])
def test_a_word_gets_the_entry_and_form_it_has_in_its_sentence(lex, text, translation, word, lemma, form):
    tokens, _ = link(lex, text, translation)
    assert tokens[word]["lemmaID"] == lemma
    assert tokens[word].get("form") == form


@pytest.mark.parametrize("text, translation, word, lemma", [
    ("Certo, nonna.", "Of course, Grandma.", "Certo", "it:certo:adv"),
    ("A Pasqua andiamo.", "At Easter we go.", "Pasqua", "it:pasqua:n"),
    ("Certo guarda la nonna.", "Certo looks at Grandma.", "Certo", "it:Certo:propn"),
    ("Allora guarda la camera.", "Then look at the room.", "Allora", "it:allora:conj"),
    ("Da allora guarda la camera.", "Since then she has looked at the room.", "allora", "it:allora:adv"),
    ("Quando ero a casa, no.", "When I was at home, no.", "ero", "it:essere:v"),
    ("Quando ero a casa, no.", "When I was at home, no.", "no", "it:no:adv"),
    ("Allora, a che ora andiamo?", "So, what time do we go?", "Allora", "it:allora:conj"),
    ("Allora la nonna era a casa.", "At the time, Grandma was at home.", "Allora", "it:allora:adv"),
    ("Allora la nonna era a casa.", "At that time Grandma was at home.", "Allora", "it:allora:adv"),
    ("La nonna è certa. Il nonno è certo.", "Grandma is sure. Grandpa is sure.", "certo", "it:certo:adj"),
    ("La nonna guarda uno di loro.", "Grandma looks at one of them.", "uno", "it:uno:num"),
    ("La nonna guarda una camera.", "Grandma looks at a room.", "una", "it:uno:art"),
])
def test_a_capital_or_a_look_alike_does_not_mislead(lex, text, translation, word, lemma):
    # The dictionary has many a word as a surname too: Certo, Pasqua, Perfetto.
    tokens, _ = link(lex, text, translation)
    assert tokens[word]["lemmaID"] == lemma


@pytest.mark.parametrize("text, translation, units", [
    ("Mi sono svegliata.", "I woke up.", [("sono svegliata", "ind.pp.1s+e", "fs")]),
    ("La nonna si è svegliata.", "Grandma woke up.", [("è svegliata", "ind.pp.3s+e", "fs")]),
    ("La nonna s'è svegliata.", "Grandma woke up.", [("è svegliata", "ind.pp.3s+e", "fs")]),
    ("La nonna è svegliata.", "Grandma is woken up.", []),
    ("Mi è svegliata la nonna.", "Grandma is woken up for me.", []),
])
def test_a_reflexive_verb_takes_essere(lex, text, translation, units):
    # Without its own pronoun, essere with the participle of a verb that takes avere is the passive.
    assert lex.auxiliary("it:svegliare:v") == "avere"
    assert [(u["surface"], u["form"], u.get("agree")) for u in link(lex, text, translation)[1]] == units


def test_a_reflexive_verb_gets_an_auxiliary_drill(lex):
    tokens, units, _ = packs.link_sentence(lex, packs.SourceSentence("Mi sono svegliata.", "I woke up."))
    sentence = {"id": "s1", "text": "Mi sono svegliata.", "tokens": tokens, "units": units}
    drill = next(c.drill for c in drills.compound_candidates({}, sentence, {}) if c.recipe == "aux")
    assert drill["answers"] == ["sono"]
    assert drill["near"] == {"ho": "Reflexive verbs take essere."}


def test_common_words_get_a_plain_meaning(lex):
    tokens, _ = link(lex, "La nonna è a casa di Anna.", "Grandma is at Anna's.")
    assert tokens["è"]["gloss"] == "to be"
    assert tokens["a"]["gloss"] == "to; at, in"
    assert tokens["di"]["gloss"] == "of; from"


def test_non_means_not_even_where_the_translation_has_dont(lex):
    tokens, _ = link(lex, "Non guarda la camera.", "Don't look at the room.")
    assert lex.conn.execute("SELECT gloss FROM sense WHERE id = ?", (tokens["Non"]["senseID"],)).fetchone()[0] == "not"


def test_the_translation_picks_the_sense(lex):
    tokens, _ = link(lex, "La nonna guarda il dolce.", "Grandma looks at the cake.")
    assert lex.conn.execute("SELECT gloss FROM sense WHERE id = ?", (tokens["dolce"]["senseID"],)).fetchone() == ("cake",)


def test_che_after_wanting_takes_the_subjunctive_form(lex):
    tokens, _ = link(lex, "Vogliono che la nonna sia in camera.", "They want grandma to be in the room.")
    assert tokens["sia"]["form"] == "sub.pres.3s"


def test_negli_is_a_contraction(lex):
    tokens, _ = link(lex, "Negli anni.", "In the years.")
    assert [p["t"] for p in tokens["Negli"]["parts"]] == ["In", "gli"]


def test_a_drill_shows_todays_verb_forms_and_still_accepts_the_others():
    conn = sqlite3.connect(":memory:")
    conn.execute("CREATE TABLE form (form, lemma_id, tag)")
    conn.executemany("INSERT INTO form VALUES (?, 'it:dare:v', ?)", [
        ("do", "ind.pres.1s"), ("diedi", "ind.prem.1s"), ("desti", "ind.prem.2s"), ("diede", "ind.prem.3s"),
        ("demmo", "ind.prem.1p"), ("deste", "ind.prem.2p"), ("diedero", "ind.prem.3p"), ("denno", "ind.prem.3p"),
        ("dettero", "ind.prem.3p")])
    forms = drills.Forms(conn)
    assert [f for f, t in forms.current("it:dare:v") if t == "ind.prem.3p"] == ["diedero"]
    token = {"t": "diede", "lemmaID": "it:dare:v", "form": "ind.prem.3s"}
    cells = strands._paradigm(token, "ind.prem", drills, forms)
    assert cells["3p"] == ["diedero", "denno", "dettero"]


def test_function_words_link_to_entries_the_dictionary_has():
    # Wiktionary files un and una under uno, and ti under tu; a missing entry means a tap shows no meaning.
    ids = os.path.join(ROOT, "content", "it", "ids", "lemmas.tsv")
    with open(ids, encoding="utf-8") as fh:
        known = {line.split("\t", 1)[0] for line in fh}
    missing = {w for w, (headword, pos, _) in packs.FUNCTION.items() if f"it:{headword}:{pos}" not in known}
    assert missing == set()


def test_a_contraction_shows_a_plain_meaning(lex):
    # The app reads the gloss of the contraction itself, not of its parts.
    tokens, _ = link(lex, "La sciarpa della nonna.", "Grandma's scarf.")
    assert tokens["della"]["gloss"] == "of; from"


@pytest.fixture(scope="module")
def look_alikes(tmp_path_factory):
    entries, forms = kaikki.read([
        entry("la", "article", "the"), entry("un", "article", "a"),
        entry("aiutare", "verb", "to help"), entry("aiutarla", "verb", "compound of the infinitive aiutare with la"),
        entry("signore", "noun", "man", forms=[("signori", "masculine plural", None), ("signore", "feminine plural", None)]),
        entry("befana", "noun", "the presents children get from Befana"), entry("Befana", "name", "an old witch who brings presents"),
        entry("te", "pron", "you"), entry("ti", "noun", "the letter T", forms=[("te", "plural", None)]),
    ])
    conn = build_db.create(str(tmp_path_factory.mktemp("look") / "c.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, forms, Registry())
    return packs.Lexicon(conn)


def test_an_infinitive_with_a_pronoun_is_its_verb(look_alikes):
    tokens, _ = link(look_alikes, "Posso aiutarla?", "Can I help you?")
    assert (tokens["aiutarla"]["lemmaID"], tokens["aiutarla"]["form"]) == ("it:aiutare:v", "inf.pres")


def test_a_singular_is_not_tagged_as_its_look_alike_plural(look_alikes):
    tokens, _ = link(look_alikes, "Un signore.", "A man.")
    assert tokens["signore"]["lemmaID"] == "it:signore:n" and tokens["signore"].get("gn") != "fp"


def test_a_name_the_translation_keeps_is_the_name(look_alikes):
    tokens, _ = link(look_alikes, "Aspetto la Befana.", "I'm waiting for the Befana.")
    assert tokens["Befana"]["lemmaID"] == "it:Befana:propn"


def test_te_is_the_pronoun(look_alikes):
    tokens, _ = link(look_alikes, "Te la do.", "I'll give it to you.")
    assert tokens["Te"]["lemmaID"] == "it:te:pron"


def test_an_unknown_word_with_a_gloss_is_no_warning(look_alikes):
    def warnings(**glosses):
        return packs.link_sentence(look_alikes, packs.SourceSentence("Aspetto la Ada.", "I'm waiting for Ada.", glosses=glosses))[2]

    assert any("'Ada'" in w for w in warnings())
    assert not any("'Ada'" in w for w in warnings(Ada="a woman's name"))


PRESENT_2S = IND + "second-person singular"


@pytest.fixture(scope="module")
def everyday(tmp_path_factory):
    entries, forms = kaikki.read([
        entry("essere", "verb", "to be", forms=[("sei", PRESENT_2S, None), ("è", IND + "third-person singular", None),
                                                 ("sono", IND + "third-person plural", None)]),
        entry("sei", "num", "six"), entry("anno", "noun", "year", forms=[("anni", "plural", None)]),
        entry("avere", "verb", "to have", forms=[
            ("ha", IND + "third-person singular", None), ("avessi", "indicative past historic second-person singular", None),
            ("avessi", "subjunctive imperfect first-person singular", None),
            ("avessi", "subjunctive imperfect second-person singular", None)]),
        entry("libero", "adj", "free"), entry("se", "conj", "if"), entry("tempo", "noun", "time"),
        entry("si", "pron", "oneself", "one, you, we, they, people"), entry("ne", "pron", "from this"),
        entry("andare", "verb", "to go", forms=[("vanno", IND + "third-person plural", None)]),
        entry("che", "conj", "that"), entry("che", "pron", "what; which"), entry("ora", "noun", "hour, time"),
        entry("cominciare", "verb", "to begin", forms=[("comincia", IND + "third-person singular", None)]),
        entry("lo", "pron", "him", "it, this or that thing"), entry("me", "pron", "me"), entry("a", "prep", "to"),
        entry("dare", "verb", "to give", forms=[("dai", PRESENT_2S, None)]), entry("da", "prep", "from"),
        entry("il", "article", "the"), entry("nonno", "noun", "grandfather", forms=[("nonni", "plural", None)]),
        entry("vedere", "verb", "to see", forms=[("vedo", IND + "first-person singular", None)]),
        entry("buono", "adj", "righteous, moral", "good, nice", forms=[("buone", "feminine plural", None)]),
        entry("festa", "noun", "feast", "holiday", forms=[("feste", "plural", None)]),
        entry("dolce", "adj", "sweet", forms=[("dolci", "masculine plural", None)]),
        entry("dolce", "noun", "sweetness", "dessert", forms=[("dolci", "plural", None)]),
        entry("portare", "verb", "to bring", forms=[("porta", IND + "third-person singular", None)]),
        entry("bambino", "noun", "child", forms=[("bambini", "plural", None)]),
        entry("più", "adv", "more"), entry("più", "adj", "more"), entry("grande", "adv", "really (intensifier)"),
        entry("grande", "adj", "big, large"), entry("grande", "noun", "adult"),
        entry("tardi", "adv", "late"), entry("tardo", "adj", "late, tardy", forms=[("tardi", "masculine plural", None)]),
        entry("prendere", "verb", "to take", forms=[("prendi", PRESENT_2S, None), ("prendi", "imperative second-person singular", None)]),
        entry("caffè", "noun", "coffee"), entry("guardare", "verb", "to look at"),
        entry("sembrare", "verb", "to seem", forms=[("sembrano", IND + "third-person plural", None)]),
        entry("ecco", "adv", "used to call someone's attention"),
        entry("cugino", "noun", "a male cousin"),
        entry("guardiamola", "verb", "compound of guardiamo, the first-person plural imperative form of guardare, with la"),
        entry("guardandola", "verb", "compound of guardando, the gerund of guardare, with la"),
        entry("guardala", "verb", "compound of guarda, the second-person singular imperative form of guardare, with la"),
        entry("preoccupare", "verb", "to worry", forms=[("preoccupare", "imperative negative second-person singular", None)]),
        entry("non", "adv", "not"),
        entry("molto", "det", "a lot of"), entry("molto", "adv", "a lot (with verbs)", "very (with adjectives or adverbs)",
                                                          "much, far (in expressions of comparison)"),
        entry("troppo", "det", "too much"), entry("troppo", "adv", "too much"),
        entry("fino", "adj", "thin"), entry("fino", "prep", "until"),
    ])
    conn = build_db.create(str(tmp_path_factory.mktemp("everyday") / "c.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    build_db.build(conn, entries, forms, Registry())
    return packs.Lexicon(conn)


@pytest.mark.parametrize("text, translation, word, lemma, form", [
    ("Sei libero?", "Are you free?", "Sei", "it:essere:v", "ind.pres.2s"),
    ("Sei libero per le 6?", "Are you free for 6?", "Sei", "it:essere:v", "ind.pres.2s"),
    ("Ha sei anni.", "She's six years old.", "sei", "it:sei:num", None),
    ("Ha sei anni.", "She's 6 years old.", "sei", "it:sei:num", None),
    ("Il sei è libero.", "The 6th is free.", "sei", "it:sei:num", None),
    ("Se avessi tempo.", "If I had time.", "avessi", "it:avere:v", "sub.impf.1s"),
    ("Se ne vanno.", "They're leaving.", "Se", "it:si:pron", None),
    ("Se ne vanno.", "If they leave.", "Se", "it:se:conj", None),
    ("A che ora comincia?", "What time does it start?", "che", "it:che:pron", None),
    ("Me lo dai?", "Will you give it to me?", "dai", "it:dare:v", "ind.pres.2s"),
    ("Porta dolci ai bambini.", "She brings sweets to the children.", "dolci", "it:dolce:n", None),
    ("Ci sono dolci.", "There are sweets.", "dolci", "it:dolce:n", None),
    ("I bambini sembrano dolci.", "The children seem sweet.", "dolci", "it:dolce:adj", None),
    ("È più grande.", "It's bigger.", "grande", "it:grande:adj", None),
    ("È tardi.", "It's late.", "tardi", "it:tardi:adv", None),
    ("È molto dolce.", "It's very sweet.", "molto", "it:molto:adv", None),
    ("Porta molto caffè.", "She brings a lot of coffee.", "molto", "it:molto:det", None),
    ("È troppo grande.", "It's too big.", "troppo", "it:troppo:adv", None),
    ("Fino a tardi.", "Until late.", "Fino", "it:fino:prep", None),
    ("Non è più libero.", "It isn't free anymore.", "più", "it:più:adv", None),
    ("Prendi un caffè!", "Have a coffee!", "Prendi", "it:prendere:v", "imp.pres.2s"),
    ("Prendi un caffè.", "You have a coffee.", "Prendi", "it:prendere:v", "ind.pres.2s"),
    ("Guardala!", "Look at her!", "Guardala", "it:guardare:v", "imp.pres.2s"),
    ("Guardiamola!", "Let's look at her!", "Guardiamola", "it:guardare:v", "imp.pres.1p"),
    ("Guardandola.", "Looking at her.", "Guardandola", "it:guardare:v", "ger.pres"),
    ("Non ti preoccupare.", "Don't worry.", "preoccupare", "it:preoccupare:v", "imp.neg.2s"),
])
def test_everyday_sentences(everyday, text, translation, word, lemma, form):
    tokens, _ = link(everyday, text, translation)
    assert tokens[word]["lemmaID"] == lemma
    assert tokens[word].get("form") == form


def test_dai_before_a_noun_is_a_contraction(everyday):
    tokens, _ = link(everyday, "Vanno dai nonni.", "They go to their grandparents'.")
    assert [p["t"] for p in tokens["dai"]["parts"]] == ["da", "i"]


@pytest.mark.parametrize("text, translation, word, meaning", [
    ("Me lo dai?", "Will you give it to me?", "lo", "it, this or that thing"),
    ("È molto dolce.", "It's very sweet.", "molto", "very (with adjectives or adverbs)"),
    ("È molto più dolce.", "It's much sweeter.", "molto", "much, far (in expressions of comparison)"),
    ("Lo vedo.", "I see him.", "Lo", "him"),
    ("Se lo vedo.", "If I see him.", "lo", "him"),
    ("Ecco il caffè.", "Here's the coffee.", "Ecco", "here is, here are"),
    ("Vedo il cugino.", "I see my cousin.", "cugino", "cousin"),
    ("Buone feste!", "Happy holidays!", "Buone", "good, nice"),
    ("Porta dolci.", "She brings sweets.", "dolci", "sweet, candy"),
    ("A che ora comincia la festa?", "What time does the party start?", "festa", "party"),
    ("Buone feste!", "Happy holidays!", "feste", "holiday"),
])
def test_a_word_shows_its_everyday_meaning(everyday, text, translation, word, meaning):
    token = link(everyday, text, translation)[0][word]
    gloss = everyday.conn.execute("SELECT gloss FROM sense WHERE id = ?", (token.get("senseID"),)).fetchone()
    assert (token.get("gloss") or gloss[0]) == meaning
