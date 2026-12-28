"""German linking for text packs (HANDOFF.md 6.3, 6.5).

packs.build_text calls `link_sentence` here for a German text. On top of what the Italian linker does,
it works out:

- case, gender and number (`case`, `gn`) of each noun phrase, from its noun, adjectives, determiner
  and preposition together, and the adjectives' declension (`decl`);
- contractions as multiword tokens (zum = zu + dem);
- which form a verb is from its place in the clause (V2, verb-final after a subordinator) and its
  subject pronoun;
- separable verbs (rufe … an) and compound tenses (habe … gegessen, werde … essen, würde … essen)
  as units.
- which homograph a word is (`_choose`), from how common each one is, its place in the sentence and the
  sentence's English translation: schön is the adjective, not an imperative of schönen;
- which of its senses a word has (`_choose_senses`, `_function_word_senses`), from the translation, and
  what a pronoun's or article's form means (`_pronouns`): mir is "(to) me".

A source can name what the linker can't work out with a hint: a case on the noun, Frau{acc} or
Haus{dat.ns}, or a sense, Kurs{=class} (packs.py).

Clauses joined by und or oder without a comma are split only in the simple cases: a subject pronoun, or
a determiner and one capitalized word, then the finite verb (und wir essen, und die Frau isst); or one
word, the finite verb and a subject pronoun (und dann essen wir). A longer subject (und die alte Frau
isst) stays in the clause before.
Two cases are known limits. A longer opening (und am Abend essen wir) stays in the clause before, which a
comma before und settles. A verb-final clause joined by und with words after its verbs (weil ich
koche und wir essen wollen wie immer) reads as a main clause.
"""

from __future__ import annotations

import functools
import os
import re
from dataclasses import dataclass, field

from . import frequency, packs
from .normalize import utf16_len

CASES = ("nom", "acc", "dat", "gen")

# Prepositions and the cases they take. Two-way prepositions take the accusative for a direction
# and the dative for a place.
PREP_CASES: dict[str, set[str]] = {
    **{p: {"dat"} for p in ("aus", "bei", "mit", "nach", "seit", "von", "zu", "gegenüber", "ab")},
    **{p: {"acc"} for p in ("durch", "für", "gegen", "ohne", "um", "bis")},
    **{p: {"acc", "dat"} for p in ("an", "auf", "hinter", "in", "neben", "über", "unter", "vor", "zwischen")},
    **{p: {"gen", "dat"} for p in ("wegen", "trotz")},
    **{p: {"gen"} for p in ("während", "statt", "innerhalb", "außerhalb")},
}
TWO_WAY = {p for p, c in PREP_CASES.items() if c == {"acc", "dat"}}

# Contraction -> (preposition, article)
CONTRACTIONS = {
    "zum": ("zu", "dem"), "zur": ("zu", "der"), "im": ("in", "dem"), "ins": ("in", "das"), "am": ("an", "dem"),
    "ans": ("an", "das"), "vom": ("von", "dem"), "beim": ("bei", "dem"), "aufs": ("auf", "das"),
    "fürs": ("für", "das"), "durchs": ("durch", "das"), "ums": ("um", "das"),
}

Slot = tuple[str, str]  # (case, gender-number), such as ("dat", "ns")


def _slots(*tags: str) -> frozenset[Slot]:
    return frozenset(tuple(t.split(".")) for t in tags)  # type: ignore[misc]


DEFINITE = {
    "der": _slots("nom.ms", "dat.fs", "gen.fs", "gen.pl"),
    "die": _slots("nom.fs", "acc.fs", "nom.pl", "acc.pl"),
    "das": _slots("nom.ns", "acc.ns"),
    "den": _slots("acc.ms", "dat.pl"),
    "dem": _slots("dat.ms", "dat.ns"),
    "des": _slots("gen.ms", "gen.ns"),
}
# Endings of ein-words (ein, kein, mein, …) and der-words (dieser, jeder, …).
EIN_ENDINGS = {
    "": _slots("nom.ms", "nom.ns", "acc.ns"),
    "e": _slots("nom.fs", "acc.fs", "nom.pl", "acc.pl"),
    "en": _slots("acc.ms", "dat.pl"),
    "em": _slots("dat.ms", "dat.ns"),
    "er": _slots("dat.fs", "gen.fs", "gen.pl"),
    "es": _slots("gen.ms", "gen.ns"),
}
DER_ENDINGS = {
    "er": _slots("nom.ms", "dat.fs", "gen.fs", "gen.pl"),
    "e": _slots("nom.fs", "acc.fs", "nom.pl", "acc.pl"),
    "es": _slots("nom.ns", "acc.ns", "gen.ms", "gen.ns"),
    "en": _slots("acc.ms", "dat.pl"),
    "em": _slots("dat.ms", "dat.ns"),
}
# Stem -> headword. `eur` is euer without its e (eure, euren).
EIN_STEMS = {"ein": "ein", "kein": "kein", "mein": "mein", "dein": "dein", "sein": "sein", "ihr": "ihr",
             "unser": "unser", "eur": "euer"}
DER_STEMS = {"dies": "dieser", "jed": "jeder", "welch": "welcher", "jen": "jener", "manch": "mancher"}
# Bare forms that are also something else: sein (to be), ihr (you, her).
AMBIGUOUS_DETERMINERS = {"sein", "ihr"}
# Words that take ein as their article although they aren't nouns (nur ein bisschen).
AFTER_EIN = {"bisschen", "wenig", "paar"}
# Quantities between an article and its noun (die vielen Kinder).
QUANTITY_WORDS = {"viel", "viele", "wenig", "wenige", "meist", "meiste", "beide", "beides", "ander", "andere", "anderer"}

# Personal pronouns: surface -> (headword, case when the form has only one)
PRONOUNS: dict[str, tuple[str, str | None]] = {
    "ich": ("ich", "nom"), "mich": ("ich", "acc"), "mir": ("ich", "dat"),
    "du": ("du", "nom"), "dich": ("du", "acc"), "dir": ("du", "dat"),
    "er": ("er", "nom"), "ihn": ("er", "acc"), "ihm": ("er", "dat"),
    "es": ("es", None), "sie": ("sie", None), "ihnen": ("sie", "dat"),
    "wir": ("wir", "nom"), "uns": ("wir", None), "euch": ("ihr", None),
    "man": ("man", "nom"), "sich": ("sich", None), "ihr": ("ihr", None),
}
PERSONAL = {headword for headword, _ in PRONOUNS.values()} | {"Sie"}
# Subject pronoun -> the persons its verb can have. Sie inside a sentence is the polite you (3p).
SUBJECT_PERSONS = {"ich": {"1s"}, "du": {"2s"}, "er": {"3s"}, "es": {"3s"}, "man": {"3s"}, "sie": {"3s", "3p"},
                   "wir": {"1p"}, "ihr": {"2p"}}

CCONJ = {"und", "oder", "aber", "denn", "sondern", "doch"}
SCONJ = {"dass", "weil", "wenn", "ob", "obwohl", "als", "bevor", "nachdem", "damit", "seit", "seitdem", "bis",
         "sobald", "solange", "falls", "während"}
ADVERBS = {"nicht": "nicht", "auch": "auch", "sehr": "sehr", "noch": "noch", "schon": "schon", "gern": "gern",
           "gerne": "gern", "hier": "hier", "dort": "dort", "da": "da", "jetzt": "jetzt", "dann": "dann"}
AUXILIARIES = {"haben", "sein", "werden"}
# Verbs whose dependent verb is an infinitive (werden: Futur I, würde-Form), not a participle.
TAKES_INFINITIVE = {"werden", "können", "müssen", "wollen", "sollen", "dürfen", "mögen", "möchten", "lassen"}
STACKS_INFINITIVE = TAKES_INFINITIVE | {"bleiben"}  # stehen blieb
MODALS = {"können", "müssen", "wollen", "sollen", "dürfen", "mögen", "möchten"}
# Separable prefixes that stand alone at the end of a main clause.
PARTICLES = {"ab", "an", "auf", "aus", "bei", "ein", "fest", "fort", "her", "hin", "los", "mit", "nach", "vor",
             "weg", "zu", "zurück", "zusammen", "weiter", "fern", "heim", "teil", "statt", "vorbei", "herein",
             "hinaus", "heraus", "hinein", "kennen", "spazieren", "frei", "um", "durch", "wieder", "dabei"}
CLOSING_QUOTES = {"“", "”", "«", "»", "\"", "‘", "’"}
CLAUSE_BREAK = {",", ";", ":", ".", "!", "?", "–", "—", "(", ")", "«", "»", "„", "“", "\""}
SENTENCE_START = {".", "!", "?", "«", "\"", "—", ":", "„", "»", "“"}

MOOD_RANK = {"ind": 0, "k2": 1, "imp": 2, "k1": 3}
PERSON_RANK = {"3s": 0, "1s": 1, "3p": 2, "1p": 3, "2s": 4, "2p": 5}
COMPOUND = {("haben", "ind.pres"): "ind.perf", ("sein", "ind.pres"): "ind.perf",
            ("haben", "ind.prat"): "ind.pqp", ("sein", "ind.prat"): "ind.pqp",
            ("haben", "k2.prat"): "k2.pqp", ("sein", "k2.prat"): "k2.pqp"}
FUTURE = {"ind.pres": "ind.fut1", "k2.prat": "k2.wuerde"}
TOPIC = {"ind.perf": "de:perfekt", "k2.pqp": "de:konjunktiv-2", "k2.wuerde": "de:konjunktiv-2"}
CASE_TOPIC = {"acc": "de:akkusativ", "dat": "de:dativ"}
SEPARABLE_TOPIC = "de:trennbare-verben"
VERB_LAST_TOPIC = "de:nebensaetze"
REFLEXIVE_TOPIC = "de:reflexive-verben"
WORD_ORDER_TOPIC = "de:verbstellung"
NEGATION_TOPIC = "de:negation"
POSSESSIVE_TOPIC = "de:possessivartikel"
TIME_TOPIC = "de:praepositionen-zeit"
COMPARISON_TOPIC = "de:komparation"
ADJECTIVE_TOPIC = "de:adjektivdeklination"
TIME_PREPOSITIONS = {"um", "am", "im", "von", "bis", "seit", "ab", "vor", "nach", "in"}
TIME_WORDS = {"Uhr", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag", "Morgen",
              "Vormittag", "Mittag", "Nachmittag", "Abend", "Nacht", "Wochenende", "Januar", "Februar", "März",
              "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember", "Frühling",
              "Sommer", "Herbst", "Winter", "Jahr", "Monat", "Woche", "Tag", "Stunde", "Minute", "Mittagessen",
              "Abendessen", "Frühstück"}
POSSESSIVE_HEADWORDS = {"mein", "dein", "sein", "ihr", "unser", "euer"}
VERB_LAST_TOPIC_WORDS = {"dass", "weil", "wenn", "ob"}
TWO_WAY_TOPIC = "de:wechselpraepositionen"


@dataclass
class Info:
    """What the linker knows about one token while it works on the sentence."""
    pos: str | None = None              # our part of speech (v, n, adj, art, det, prep, pron, …)
    lemma: str | None = None
    headword: str | None = None
    tags: list[str] = field(default_factory=list)  # every tag the surface has for this lemma
    slots: frozenset[Slot] | None = None  # determiner: the case-gender-number slots it fits
    det: str | None = None              # "der" (definite and der-words) or "ein" (ein-words)
    prep: set[str] | None = None        # preposition or contraction: the cases it takes
    case_hint: str | None = None
    unresolved: bool = False            # no dictionary match yet; a unit may still claim it
    sense_fixed: bool = False           # its sense was worked out with its lemma
    hinted: bool = False                # the source names its lemma


def is_finite(tag: str) -> bool:
    return tag.split(".")[0] in MOOD_RANK and tag.count(".") >= 2


def person(tag: str) -> str | None:
    parts = tag.split("+")[0].split(".")
    return parts[2] if len(parts) == 3 else None


def determiner(lower: str) -> tuple[str, str, frozenset[Slot]] | None:
    """(headword, kind, slots) for a determiner's surface: der, die, einem, meine, dieses, …"""
    if lower in DEFINITE:
        return "der", "der", DEFINITE[lower]
    if lower == "euer":
        return "euer", "ein", EIN_ENDINGS[""]
    for stem, headword in EIN_STEMS.items():
        if lower.startswith(stem) and lower[len(stem):] in EIN_ENDINGS:
            if stem == "eur" and lower == "eur":
                return None
            slots = EIN_ENDINGS[lower[len(stem):]]
            if stem == "ein":
                slots = frozenset(s for s in slots if s[1] != "pl")
            return headword, "ein", slots
    for stem, headword in DER_STEMS.items():
        if lower.startswith(stem) and lower[len(stem):] in DER_ENDINGS:
            return headword, "der", DER_ENDINGS[lower[len(stem):]]
    return None


def _lemma(lex: packs.Lexicon, headword: str, *pos: str) -> tuple[str | None, str]:
    for p in pos:
        lemma_id = lex.lemma(headword, p)
        if lemma_id:
            return lemma_id, p
    return None, pos[0]


def _candidates(lex: packs.Lexicon, surface: str, sentence_start: bool) -> list[tuple[str, str, str, str]]:
    """Exact spelling first. Only a lowercase word or the sentence's first word falls back to lowercase:
    German capitalises nouns, so a capitalised word inside a sentence is a noun or a name."""
    rows = lex.conn.execute(
        "SELECT f.lemma_id, f.tag, l.pos, l.headword FROM form f JOIN lemma l ON l.id = f.lemma_id "
        "WHERE f.form = ? AND l.retired = 0", (surface,)).fetchall()
    if not rows and sentence_start and surface != surface.lower():
        rows = lex.conn.execute(
            "SELECT f.lemma_id, f.tag, l.pos, l.headword FROM form f JOIN lemma l ON l.id = f.lemma_id "
            "WHERE f.form = ? AND l.retired = 0", (surface.lower(),)).fetchall()
    return rows


# --- choosing a reading --------------------------------------------------------------------

FREQUENCY_LIST = os.path.join(os.path.dirname(__file__), "..", "..", "content", "de", "frequency",
                              "de-opensubtitles-2018.txt")
# A reading whose headword is this many times rarer than another reading's is a homograph the text
# almost never means: schon is not schonen, weiß is not weißen, heute is not heuen.
RARE_RATIO = 10
# Sense tags for uses a learner's text almost never means.
MARGINAL_TAGS = {"archaic", "obsolete", "dated", "rare", "historical", "dialectal", "regional", "slang", "vulgar",
                 "euphemistic", "childish", "poetic", "nonstandard", "proscribed", "derogatory", "literary",
                 "uncommon", "humorous", "offensive", "Internet"}
# Ties between readings that the context and the translation leave open: a number before a verb
# (sieben), and a verb before an adjective of the same spelling (wollen, gefallen).
POS_ORDER = {"num": 0, "v": 1, "n": 2, "adj": 3, "adv": 4, "pron": 5, "det": 6, "intj": 7, "prep": 8, "conj": 9,
             "art": 10, "phr": 11, "contr": 12, "propn": 13}
# Quantifiers the dictionary splits over several entries: surface -> (headword, part of speech). viel is one
# only before a noun (viel Arbeit); elsewhere it's the adverb (viel reden).
_NOUN_CONTEXT = {"art", "det", "contr", "adj"}
QUANTIFIERS = {**{f: ("all", "det") for f in ("alle", "allen", "aller", "alles", "allem")},
               **{f: ("viel", "det") for f in ("viel", "viele", "vielen", "vieler", "vieles")}}
# Conjunctions that inside a clause are adverbs, with words from the adverb's sense (Oma kocht doch gern).
PARTICLES_IN_CLAUSE = {"doch": "after all", "aber": "nonetheless", "denn": "used for emphasis"}
# What a preposition means with one noun: (preposition, noun) -> words from its sense.
FIXED_PREPOSITIONS = {("nach", "Hause"): "to, towards", ("zu", "Hause"): "at, on", ("zu", "Fuß"): "by, in, on"}
VEHICLES = {"Auto", "Bahn", "Bus", "Fahrrad", "Flugzeug", "Rad", "S-Bahn", "Schiff", "Straßenbahn", "Taxi", "U-Bahn", "Zug"}
# Words after which an imperative still opens its clause (Dann kauf ihr Blumen).
BEFORE_IMPERATIVE = {"dann", "jetzt", "bitte", "doch", "mal", "also", "nun", "und", "oder", "aber"}


@functools.cache
def headword_counts() -> dict[str, int]:
    """Lowercase form -> count in the German frequency list."""
    return frequency.load(FREQUENCY_LIST)


def _rows(lex: packs.Lexicon, form: str) -> list[tuple[str, str, str, str]]:
    return lex.conn.execute(
        "SELECT f.lemma_id, f.tag, l.pos, l.headword FROM form f JOIN lemma l ON l.id = f.lemma_id "
        "WHERE f.form = ? AND l.retired = 0", (form,)).fetchall()


def _readings(lex: packs.Lexicon, surface: str, sentence_start: bool,
              following: tuple[str, int, int, str] | None,
              translation: dict[str, float]) -> list[tuple[str, str, str, str]]:
    """The dictionary's readings of a word. German capitalises nouns, so a capitalised word inside a
    sentence is a noun or a name, and a name yields to a common noun spelled the same (der Kuchen, not
    the town) unless only the name is in the translation. The sentence's first word is also read in lowercase: Heute, Ja, Gute and Abends are the
    adverb, interjection or adjective; a verb (Haben Sie, Warte, Schneid die Zwiebel) unless a finite
    verb follows, which makes the word the subject (Essen ist fertig)."""
    exact = _common_over_names(lex, _rows(lex, surface), translation)
    lower = _rows(lex, surface.lower()) if sentence_start and surface != surface.lower() else []
    lower = [r for r in lower if r[2] != "propn"]
    if not lower:
        return exact
    if exact and _translated(lex, exact, translation) and not _translated(lex, lower, translation):
        return exact  # Frau Müller, Rosa: not frau ("one") or rosa ("pink")
    if lower and all(r[2] == "prep" for r in lower) and _translated(lex, exact, translation):
        return exact  # Zeit habe ich nicht: not the preposition zeit
    if not exact or any(r[2] not in ("v", "n") for r in lower):
        return lower
    if any(r[2] == "v" for r in lower) and not (following and _is_finite_verb(lex, following[0])):
        return lower
    return exact


def _common_over_names(lex: packs.Lexicon, rows: list[tuple[str, str, str, str]],
                       translation: dict[str, float]) -> list[tuple[str, str, str, str]]:
    common = [r for r in rows if r[2] != "propn"]
    names = [r for r in rows if r[2] == "propn"]
    if not any(r[2] == "n" for r in common):
        return rows
    if _translated(lex, names, translation) and not _translated(lex, common, translation):
        return names  # nach Polen ("to Poland"), not the plural of Pole
    return common


def _translated(lex: packs.Lexicon, rows: list[tuple[str, str, str, str]], translation: dict[str, float]) -> bool:
    """Whether the translation has a meaning of one of these readings, or a name itself."""
    return any(r[2] == "propn" and r[3].lower() in translation or _best_sense(lex, r[0], translation)[1] > 0
               for r in rows)


def _is_finite_verb(lex: packs.Lexicon, word: str) -> bool:
    return any(pos == "v" and is_finite(tag) for _, tag, pos, _ in _rows(lex, word.lower()))


def _clause_initial(raw: list[tuple[str, int, int, str]], idx: int) -> bool:
    if idx == 0 or raw[idx - 1][3] == "p":
        return True
    return raw[idx - 1][0].lower() in BEFORE_IMPERATIVE and (idx == 1 or raw[idx - 2][3] == "p")


def _marginal(tags: str) -> bool:
    """Whether a sense's tags call it archaic, rare or the like, or name a region that isn't Germany."""
    words = set(tags.split())
    return bool(words & MARGINAL_TAGS) or "Germany" not in words and any(t[:1].isupper() for t in words)


def _form_entry(lex: packs.Lexicon, lemma_id: str) -> bool:
    """A headword whose first sense only names a form of another word (Hühner: "plural of Huhn")."""
    senses = lex.senses(lemma_id)
    return bool(senses) and bool(re.search(r"\b(singular|plural|nominative|accusative|dative|genitive)\b.* of \S+$",
                                           senses[0][1]))


def _agreeing(lex: packs.Lexicon, rows: list[tuple[str, str, str, str]], surface: str,
              before: list[Info]) -> list[tuple[str, str, str, str]]:
    """The readings without the nouns that don't fit the determiner before them, as long as a noun does
    (die Band, the group, not das Band, the ribbon). Adjectives can stand between the two."""
    k = len(before) - 1
    while k >= 0 and before[k].pos == "adj":
        k -= 1
    if k < 0 or not before[k].slots:
        return rows
    nouns = {r[0]: r[3] for r in rows if r[2] == "n"}
    slots = {lid: _noun_slots(lex, Info(pos="n", lemma=lid, headword=headword, tags=_tags(rows, lid)), surface)
             for lid, headword in nouns.items()}
    fits = {lid for lid, own in slots.items() if not own or own & before[k].slots}  # Leute lists no slots
    return [r for r in rows if r[2] != "n" or r[0] in fits] if fits else rows


def _choose(lex: packs.Lexicon, rows: list[tuple[str, str, str, str]], surface: str, prev_pos: str | None,
            clause_initial: bool, following: tuple[str, int, int, str] | None,
            translation: dict[str, float]) -> tuple[str, str, str, str] | None:
    """The reading a word most likely has here. Readings the sentence rules out go first, as long as
    another is left: a homograph far rarer than another reading, a headword that only names a form of
    another word, an imperative or an interjection that doesn't open its clause, and a word whose every
    sense is archaic, regional or the like. The rest are ranked by the word before (a noun or adjective
    after a determiner, a verb after a pronoun), by the sentence's English translation, by a headword
    spelled like the word, and then by part of speech."""
    if not rows:
        return None
    # sein as an old genitive of du
    rows = [r for r in rows if r[2] != "pron" or r[3] not in PERSONAL] or rows
    counts = headword_counts()
    lemmas = {r[0]: r for r in rows}
    weight = {lid: counts.get(r[3].lower(), 0) for lid, r in lemmas.items()}
    top = max(weight.values())
    tags_of = {lid: {t for l2, t, _, _ in rows if l2 == lid} for lid in lemmas}

    def keep(test) -> None:
        nonlocal rows
        kept = [r for r in rows if test(r)]
        if kept:
            rows = kept

    keep(lambda r: weight[r[0]] * RARE_RATIO >= top)
    keep(lambda r: not _form_entry(lex, r[0]))
    if not clause_initial:
        keep(lambda r: not (r[2] == "v" and tags_of[r[0]] and all(t.startswith("imp.") for t in tags_of[r[0]])))
        keep(lambda r: r[2] != "intj")
    keep(lambda r: not lex.senses(r[0]) or not all(_marginal(t) for _, _, t in lex.senses(r[0])))

    before_subject = bool(following) and (following[0] == "Sie" or following[0] in SUBJECT_PERSONS)
    next_is_noun = bool(following) and following[0][:1].isupper() and following[3] != "p" and not before_subject
    lone = following is None  # followed by punctuation or nothing: Ja, … / …, danke.

    def score(r: tuple[str, str, str, str]) -> tuple:
        lemma_id, tag, pos, headword = r
        s = 0.0
        if prev_pos in _NOUN_CONTEXT and pos in ("n", "adj"):
            s -= 3
        if prev_pos == "pron" and pos == "v":
            s -= 3
        if prev_pos == "adv" and pos == "v":
            s -= 1
        if pos == "v" and following and following[0] in ("sich", "mich", "dich", "uns", "euch"):
            s -= 3  # duscht und rasiert sich: the verb, not the adjective rasiert
        if pos == "v" and before_subject and any(is_finite(t) for t in tags_of[lemma_id]):
            s -= 3  # Wollen Sie …?: the verb, not the adjective wollen
        if next_is_noun and pos in ("det", "adj"):
            s -= 3
        if lone and clause_initial and pos == "intj":
            s -= 2
        shared = _best_sense(lex, lemma_id, translation)[1] if translation else 0.0
        if shared > 0:
            s -= 2
        if headword.lower() == surface.lower():
            s -= 1
        if lemma_id.count(":") > 2:
            s += 1
        if pos == "propn" and any("given name" in g for _, g, _ in lex.senses(lemma_id)):
            s -= 3
        return (s, -shared, POS_ORDER.get(pos, 20), len(lemma_id), lemma_id, tag)

    return sorted(rows, key=score)[0]


# --- choosing a sense ----------------------------------------------------------------------

_STOP = {"a", "an", "the", "to", "of", "in", "on", "at", "for", "by", "with", "and", "or", "be", "is", "are", "it",
         "as", "from", "that", "this", "one", "someone", "something", "oneself", "used", "e", "g", "etc", "not",
         "into", "up", "out", "its", "which", "who", "very", "usually", "especially", "often", "some", "any", "i",
         "you", "he", "she", "we", "they", "s", "t", "ll", "m", "re", "ve", "d", "have", "has"}
_IRREGULAR = {"went": "go", "gone": "go", "goes": "go", "came": "come", "ate": "eat", "eaten": "eat", "got": "get",
              "gotten": "get", "gave": "give", "given": "give", "took": "take", "taken": "take", "made": "make",
              "saw": "see", "seen": "see", "slept": "sleep", "stood": "stand", "sat": "sit", "met": "meet",
              "brought": "bring", "bought": "buy", "thought": "think", "knew": "know", "known": "know",
              "told": "tell", "said": "say", "felt": "feel", "left": "leave", "kept": "keep", "found": "find",
              "sang": "sing", "sung": "sing", "grew": "grow", "grown": "grow", "flew": "fly", "rode": "ride",
              "drove": "drive", "wrote": "write", "read": "read", "lay": "lie", "lies": "lie", "children": "child",
              "done": "do", "women": "woman", "men": "man", "people": "person", "better": "good", "best": "good", "won't": "will"}


def _variants(word: str) -> set[str]:
    out = {word}
    if word in _IRREGULAR:
        out.add(_IRREGULAR[word])
    if m := re.fullmatch(r"(\w+([bdgmnprt]))\2(?:ing|ed)", word):
        out.add(m.group(1))  # swimming -> swim
    for suffix, repl in (("ies", "y"), ("es", ""), ("s", ""), ("ing", ""), ("ing", "e"), ("ed", ""), ("ed", "e"),
                         ("d", ""), ("ly", ""), ("er", ""), ("est", "")):
        if word.endswith(suffix) and len(word) - len(suffix) >= 3:
            out.add(word[: len(word) - len(suffix)] + repl)
    return out


# do as the verb of its clause (What do you want to do?, I'll do that), not the auxiliary of a question or
# a negation (Do you know?, I don't know).
_MAIN_DO = re.compile(r"\b(?:to|will|would|could|can|should|must|please|['’]ll) (?:\w+ )?do\b|\b(?:doing|done)\b"
                      r"|\b(?:do|does|did)\b(?! not\b)[^.?!]*\bdo\b|^do (?:it|that|this|the)\b", re.IGNORECASE)


def english_words(text: str) -> dict[str, float]:
    """The words of an English translation and their base forms (classes -> class, going -> go), each at 1.
    A word that only shares the stem (actually -> actual) is at 0.75."""
    out: dict[str, float] = {}
    for w in re.findall(r"[a-z]+(?:'[a-z]+)?", text.lower().replace("’", "'")):
        w = w.split("'")[0] if w.endswith(("'s", "'re", "'ll", "'m", "'ve", "'d")) else w
        for v in _variants(w):
            derived = v != w and w.endswith(("ly", "er", "est")) and w not in _IRREGULAR
            out[v] = max(out.get(v, 0.0), 0.75 if derived else 1.0)
    if not _MAIN_DO.search(text):
        out.pop("do", None)
    return {w: x for w, x in out.items() if w not in _STOP}


def english_forms(text: str) -> set[str]:
    """Every word of a translation as written, function words too (at, from, they)."""
    return set(re.findall(r"[a-z]+", text.lower()))


def _gloss_words(gloss: str) -> list[str]:
    """A gloss's content words, without the notes in parentheses and brackets."""
    plain = re.sub(r"\[[^\]]*\]|\([^()]*(?:\([^()]*\)[^()]*)*\)", " ", gloss.lower())
    does = plain.lstrip().startswith("to do")  # not "to be able to do something"
    return [w for w in re.findall(r"[a-z]+", plain) if w not in _STOP and (w != "do" or does)]


def _overlap(gloss: str, translation: dict[str, float]) -> float:
    seen: dict[str, float] = {}
    for w in _gloss_words(gloss):
        seen[w] = translation.get(w, 0.0) or 0.75 * max((translation.get(v, 0.0) for v in _variants(w)), default=0.0)
    return sum(seen.values())


# Glosses that say what a word does instead of what it means.
_USAGE_NOTE = re.compile(r"\bforms? the\b|^(used to|translated with|expresses|indicates|introduces|to confirm|"
                         r"to ask for|to imply)\b", re.IGNORECASE)


# Senses the dictionary lists first that a text seldom means, though their gloss shares a word with the
# translation: fahren in "I'm going to Berlin", Film in "He knows the film".
_SELDOM_MEANT = re.compile(r"^(to go at speed$|film \(a thin layer)")
# Words the dictionary has no plain meaning for: ob "introduces an indirect question", Bild is a "mental image/picture".
PLAIN_GLOSS = {("ob", "conj"): "if, whether", ("Bild", "n"): "picture"}


def _best_sense(lex: packs.Lexicon, lemma_id: str, translation: dict[str, float],
                reflexive: bool | None = None, impersonal: bool | None = None,
                dative: bool = False, auxiliary: bool = False) -> tuple[str | None, float]:
    """The sense the sentence most likely means, and how much of its gloss the translation shares.

    Senses tagged archaic, regional and the like, and glosses that only describe a use ("forms the
    perfect"), are left out, and so are a name's senses other than the given name, reflexive senses of a
    verb without a reflexive pronoun (or the others when it has one), and impersonal senses of a verb
    without es, each as long as another sense is left; with es and a dative pronoun, an impersonal sense
    with the dative is the one (wie geht es dir). A modal with an infinitive has an auxiliary's sense. Of the rest, the one whose gloss shares the most
    with the translation wins, and the first when none shares anything."""
    senses = lex.senses(lemma_id)
    if not senses:
        return None, 0.0

    def keep(pool, test):
        kept = [x for x in pool if test(x)]
        return kept or pool

    pool = keep(senses, lambda x: not _marginal(x[2]))
    pool = keep(pool, lambda x: not _USAGE_NOTE.search(x[1]))
    pool = keep(pool, lambda x: not _SELDOM_MEANT.search(x[1]))
    pool = keep(pool, lambda x: "proper-noun" not in x[2] or "given name" in x[1])
    if reflexive is True:
        pool = keep(pool, lambda x: "reflexive" in x[2].split())
    elif reflexive is False:
        pool = keep(pool, lambda x: "reflexive" not in x[2].split() or
                    bool({"transitive", "intransitive"} & set(x[2].split())))
    if impersonal is False:
        pool = keep(pool, lambda x: "impersonal" not in x[2].split())
    if auxiliary:
        pool = keep(pool, lambda x: "auxiliary" in x[2].split())
    if impersonal and dative:
        pool = keep(pool, lambda x: "impersonal" in x[2].split() and "[with dative" in x[1])
    if auxiliary and lemma_id == "de:können:v":
        return pool[0][0], 0.0  # the others are finer shades of "can"
    scored = [(_overlap(g, translation), -n, sid) for n, (sid, g, _) in enumerate(pool)] if translation else []
    best = max(scored) if scored else None
    if best and best[0] > 0:
        return best[2], best[0]
    return pool[0][0], 0.0


def _tags(rows: list[tuple[str, str, str, str]], lemma_id: str) -> list[str]:
    return sorted({tag for lid, tag, _, _ in rows if lid == lemma_id and tag})


def _link(tok: dict, lex: packs.Lexicon, lemma_id: str | None, upos: str, sense: bool = True) -> None:
    tok["pos"] = upos
    if lemma_id:
        tok["lemmaID"] = lemma_id
        if sense:
            sid = lex.first_sense(lemma_id)
            if sid:
                tok["senseID"] = sid


def _reads_as_determiner(lex: packs.Lexicon, surface: str, following: tuple[str, int, int, str],
                         before: list[Info]) -> bool:
    """Whether a word spelled like a determiner is one. sein, ihr and verb look-alikes (meinen) are
    only before a noun, an adjective or a number, and ihr after a verb for ihr (habt ihr) is the pronoun."""
    lower = surface.lower()
    previous = next((x for x in reversed(before) if x.pos is not None), None)
    if lower == "ihr" and previous is not None and previous.pos == "v":
        persons = {person(t) for t in previous.tags}
        if "2p" in persons and "3s" not in persons:
            return False
    if lower not in AMBIGUOUS_DETERMINERS and not _is_verb_form(lex, surface):
        return True
    word = following[0]
    if lower == "ein" and word in AFTER_EIN:
        return True
    if lower in AMBIGUOUS_DETERMINERS and _only_plural(lex, word):
        return False  # kauf ihr Blumen: ihr with no ending can't go with a plural, so it's "her"
    if word.lower() in PRONOUNS or word.lower() in SUBJECT_PERSONS:
        return False
    return word[:1].isupper() or following[3] == "n" or _is_adjective(lex, word)


def _only_plural(lex: packs.Lexicon, word: str) -> bool:
    """Whether a noun form is only a plural (Blumen, Bücher). Kuchen is also a singular."""
    tags = [tag for _, tag, pos, headword in _rows(lex, word) if pos == "n"]
    numbers = {t.split(".")[-1] for t in tags if t.split(".")[-1] in ("pl", "ms", "fs", "ns")}
    headwords = {r[3] for r in _rows(lex, word) if r[2] == "n"}
    return numbers == {"pl"} and word not in headwords


def _name_genitive(lex: packs.Lexicon, surface: str) -> tuple[str, str, str, str] | None:
    """The person's name in a genitive the dictionary doesn't list (Lenas Oma)."""
    if not surface[:1].isupper() or not surface.endswith("s"):
        return None
    return next((r for r in _rows(lex, surface[:-1]) if r[2] == "propn"
                 and any("given name" in g for _, g, _ in lex.senses(r[0]))), None)


def _is_too(lex: packs.Lexicon, following: tuple[str, int, int, str]) -> bool:
    """zu before an adjective or adverb is "too" (zu kurz), not the preposition (zu Hause, zu kaufen)."""
    word = following[0]
    if word != word.lower() or determiner(word.lower()) or word.lower() in PRONOUNS:
        return False
    rows = _rows(lex, word)
    return any(r[2] in ("adj", "adv") for r in rows) and not any(r[2] == "v" and r[1].startswith("inf") for r in rows)


def _lemma_with_sense(lex: packs.Lexicon, headword: str, pos: str, words: str) -> str | None:
    """The lemma of a headword that has a sense with these words (zu "too", sie "they")."""
    rows = lex.conn.execute("SELECT id FROM lemma WHERE headword = ? AND pos = ? AND retired = 0 ORDER BY length(id), id",
                            (headword, pos)).fetchall()
    for (lemma_id,) in rows:
        if packs.sense_matching(lex, lemma_id, words):
            return lemma_id
    return rows[0][0] if rows else None


def _is_verb_form(lex: packs.Lexicon, surface: str) -> bool:
    return lex.conn.execute("SELECT 1 FROM form f JOIN lemma l ON l.id = f.lemma_id WHERE f.form = ? AND l.pos = 'v' "
                            "AND l.retired = 0 LIMIT 1", (surface.lower(),)).fetchone() is not None


def _is_adjective(lex: packs.Lexicon, surface: str) -> bool:
    return lex.conn.execute("SELECT 1 FROM form f JOIN lemma l ON l.id = f.lemma_id WHERE f.form = ? AND l.pos = 'adj' "
                            "AND l.retired = 0 LIMIT 1", (surface,)).fetchone() is not None


def _upos(pos: str | None, headword: str | None, lower: str) -> str:
    """sein and the modal verbs are AUX; haben and werden are AUX only in a compound tense (set later)."""
    if pos == "v" and (headword == "sein" or headword in MODALS):
        return "AUX"
    if pos == "conj":
        return "CCONJ" if lower in CCONJ else "SCONJ"
    return packs.UPOS.get(pos or "", "X")


def link_sentence(lex: packs.Lexicon, sentence: packs.SourceSentence) -> tuple[list[dict], list[dict], list[str]]:
    """Tokens, units and warnings for one German sentence."""
    raw = packs.tokenize(sentence.text)
    tokens: list[dict] = []
    infos: list[Info] = []
    warnings: list[str] = []
    prev_pos: str | None = None
    words = [i for i, r in enumerate(raw) if r[3] != "p"]
    translation = english_words(sentence.translation)

    def next_word(idx: int) -> tuple[str, int, int, str] | None:
        return raw[idx + 1] if idx + 1 < len(raw) and raw[idx + 1][3] != "p" else None

    for idx, (surface, start, end, kind) in enumerate(raw):
        tok: dict = {"t": surface, "r": [utf16_len(sentence.text[:start]), utf16_len(surface)]}
        info = Info()
        lower = surface.lower()
        ordinal = idx > 1 and raw[idx - 1][0] == "." and raw[idx - 2][3] == "n"  # im 2. Stock
        sentence_start = idx == 0 or raw[idx - 1][0] in SENTENCE_START and not ordinal
        hint = sentence.hints.get(end)
        if hint and hint.split(".")[0] in CASES:
            info.case_hint, hint = hint, None
        following = next_word(idx)
        if kind == "p":
            tok["pos"] = "PUNCT"
        elif kind == "n":
            tok["pos"] = "NUM"
            info.pos = "num"
        elif hint:
            lemma_id, pos = packs._lemma_for_hint(lex, hint, surface)
            if lemma_id:
                _link(tok, lex, lemma_id, _upos(pos, None, lower))
                info.pos, info.lemma, info.hinted = pos, lemma_id, True
                info.headword = hint.split(":")[0] if ":" in hint else None
                info.tags = _tags(_candidates(lex, surface, sentence_start), lemma_id)
            else:
                warnings.append(f"hint {hint!r} on {surface!r} did not resolve")
        elif lower in CONTRACTIONS and following:
            prep, art = CONTRACTIONS[lower]
            p_id, _ = _lemma(lex, prep, "prep")
            a_id, _ = _lemma(lex, "der", "art")
            tok["parts"] = [{"t": prep if surface[0].islower() else prep.capitalize(), "pos": "ADP",
                             **({"lemmaID": p_id} if p_id else {})},
                            {"t": art, "pos": "DET", **({"lemmaID": a_id} if a_id else {})}]
            info.pos, info.det, info.prep = "contr", "der", set(PREP_CASES[prep])
            info.slots = frozenset(s for s in DEFINITE[art] if s[0] in PREP_CASES[prep])
            if prep in TWO_WAY:
                tok["grammar"] = [TWO_WAY_TOPIC]
        elif (det := determiner(lower)) and following and _reads_as_determiner(lex, surface, following, infos):
            headword, det_kind, slots = det
            lemma_id, pos = _lemma(lex, headword, "art", "det", "pron")
            _link(tok, lex, lemma_id, "DET", sense=pos != "art")
            if headword in POSSESSIVE_HEADWORDS:
                tok["grammar"] = [POSSESSIVE_TOPIC]
            elif headword == "kein":
                tok["grammar"] = [NEGATION_TOPIC]
            info.pos, info.lemma, info.headword, info.det, info.slots = pos, lemma_id, headword, det_kind, slots
        elif lower == "zu" and following and _is_too(lex, following):
            lemma_id = _lemma_with_sense(lex, "zu", "adv", "too")
            _link(tok, lex, lemma_id, "ADV")
            info.pos, info.lemma, info.headword = "adv", lemma_id, lower
        elif lower in PREP_CASES and following and not (lower in SCONJ and following[0].lower() in SUBJECT_PERSONS):
            lemma_id, _ = _lemma(lex, lower, "prep")
            _link(tok, lex, lemma_id, "ADP", sense=False)
            info.pos, info.lemma, info.headword, info.prep = "prep", lemma_id, lower, set(PREP_CASES[lower])
            if lower in TWO_WAY:
                tok["grammar"] = [TWO_WAY_TOPIC]
        elif lower in PRONOUNS or (surface in ("Sie", "Ihnen") and not sentence_start):
            if surface in ("Sie", "Ihnen") and not sentence_start:
                headword, case = "Sie", "dat" if surface == "Ihnen" else None
            else:
                headword, case = PRONOUNS[lower]
            lemma_id, _ = _lemma(lex, headword, "pron")
            _link(tok, lex, lemma_id, "PRON")
            info.pos, info.lemma, info.headword = "pron", lemma_id, headword
            if case:
                tok["case"] = case
            if lower == "sich":
                tok["grammar"] = [REFLEXIVE_TOPIC]
        elif lower in PARTICLES_IN_CLAUSE and idx and raw[idx - 1][3] != "p" and \
                (particle := _lemma_with_sense(lex, lower, "adv", PARTICLES_IN_CLAUSE[lower])):
            _link(tok, lex, particle, "ADV")
            info.pos, info.lemma, info.headword = "adv", particle, lower
        elif lower in QUANTIFIERS and (QUANTIFIERS[lower][0] == "all" or following and following[0][:1].isupper()) \
                and (quantifier := lex.lemma(*QUANTIFIERS[lower])):
            _link(tok, lex, quantifier, "DET" if following and following[0][:1].isupper() else "PRON")
            info.pos, info.lemma, info.headword = "det", quantifier, QUANTIFIERS[lower][0]
        elif lower in CCONJ or lower in SCONJ:
            lemma_id, _ = _lemma(lex, lower, "conj")
            _link(tok, lex, lemma_id, "CCONJ" if lower in CCONJ else "SCONJ", sense=False)
            info.pos, info.lemma, info.headword = "conj", lemma_id, lower
            if lower in VERB_LAST_TOPIC_WORDS:
                tok["grammar"] = [VERB_LAST_TOPIC]
        else:
            rows = _readings(lex, surface, sentence_start, following, translation)
            choice = _choose(lex, _agreeing(lex, rows, surface, infos), surface, prev_pos, _clause_initial(raw, idx),
                             following, translation)
            if choice is None and lower in ADVERBS:
                lemma_id, _ = _lemma(lex, ADVERBS[lower], "adv")
                choice = (lemma_id, "", "adv", ADVERBS[lower]) if lemma_id else None
            if choice is None and (name := _name_genitive(lex, surface)):
                tok.setdefault("gloss", f"{surface[:-1]}'s")
                choice = name
            if choice is None:
                info.unresolved = True
                tok["pos"] = "PROPN" if surface[:1].isupper() and not sentence_start else "X"
            else:
                lemma_id, _, pos, headword = choice
                if end in sentence.senses:  # Band{=modern music}: that homograph's gender counts for the phrase
                    lemma_id = (packs.hinted_sense(lex, lemma_id, sentence.senses[end]) or (lemma_id,))[0]
                _link(tok, lex, lemma_id, _upos(pos, headword, lower))
                info.pos, info.lemma, info.headword = pos, lemma_id, headword
                info.tags = _tags(rows, lemma_id)
        gloss = sentence.glosses.get(surface)
        if gloss:
            tok["gloss"] = gloss
        tokens.append(tok)
        infos.append(info)
        if kind != "p":
            prev_pos = info.pos

    clauses = _clauses(raw, infos)
    english = english_forms(sentence.translation)
    _verb_forms(tokens, infos, clauses, english)
    _pronouns(lex, tokens, infos, clauses, english)
    _adjective_or_adverb(lex, tokens, infos, clauses)
    _noun_phrases(lex, tokens, infos, words, clauses)
    _lone_determiners(lex, tokens, infos, clauses)
    _single_cases(tokens, infos)
    _topic_tags(tokens, infos, clauses)
    units = _separable_units(lex, tokens, infos, clauses)
    units += _compound_units(lex, tokens, infos, clauses, {i for u in units for i in u["tokens"]})
    units = packs._apply_manual_units(lex, sentence, tokens, sorted(units, key=lambda u: u["tokens"][0]), warnings)
    claimed = {i for u in units for i in u["tokens"] if u.get("lemmaID")}
    for i, info in enumerate(infos):
        if info.unresolved and i not in claimed and "gloss" not in tokens[i]:
            warnings.append(f"{packs.NO_MATCH} {tokens[i]['t']!r}")
    _choose_senses(lex, tokens, units, infos, clauses, translation)
    _function_word_senses(lex, tokens, infos, english)
    packs.apply_sense_hints(lex, sentence, tokens, units, warnings)
    return tokens, units, warnings


# --- pronouns ------------------------------------------------------------------------------

# What a pronoun's case form means. Its dictionary entry is the nominative (mir: ich, "I").
PRONOUN_GLOSSES = {
    "mich": "me", "mir": "(to) me", "dich": "you", "dir": "(to) you", "ihn": "him", "ihm": "(to) him",
    "uns": "us, (to) us", "euch": "you, (to) you (plural)", "ihnen": "(to) them", "Ihnen": "(to) you (polite)",
    "sich": "oneself (himself, herself, itself, themselves)",
}


def _pronouns(lex: packs.Lexicon, tokens: list[dict], infos: list[Info], clauses: list[Clause],
              english: set[str]) -> None:
    """What each personal pronoun means here: its case form (mir), ihr as "(to) her" when no ihr-verb
    stands next to it (Schenk ihr ein Buch), sie as "they" or the polite you when its verb is plural or
    the translation has them, and er, ihn and sie as "it" for a thing. ihr before a noun is "her", "their"
    or "its" as the translation has it, and Ihr is the polite "your"."""
    def relink(tok: dict, info: Info, headword: str, words: str) -> None:
        lemma_id = _lemma_with_sense(lex, headword, "pron", words)
        if lemma_id:
            _link(tok, lex, lemma_id, "PRON")
            info.lemma, info.headword = lemma_id, headword

    for i, (tok, info) in enumerate(zip(tokens, infos)):
        if info.headword != "ihr" or tok.get("pos") != "DET":
            continue
        starts = i == 0 or tokens[i - 1]["t"] in SENTENCE_START
        polite = tok["t"][:1] == "I" and (not starts or "your" in english and not english & {"her", "their", "its"})
        owner = "your" if polite else next((w for w in ("her", "their", "its") if w in english), "her")
        lemma_id = _lemma_with_sense(lex, "Ihr" if polite else "ihr", "det", owner)
        sid = packs.sense_matching(lex, lemma_id, owner) if lemma_id else None
        if sid:
            tok.update({"lemmaID": lemma_id, "senseID": sid})
            info.lemma, info.sense_fixed = lemma_id, True

    thing = "it" in english and not english & {"he", "him", "she", "her"}
    for clause in clauses:
        for n, i in enumerate(clause.words):
            info, tok = infos[i], tokens[i]
            if info.pos != "pron":
                continue
            low = tok["t"].lower()
            beside = [clause.words[k] for k in (n - 1, n + 1, len(clause.words) - 1) if 0 <= k < len(clause.words)]
            persons = {person(tokens[k]["form"]) for k in beside if is_finite(tokens[k].get("form", ""))}
            if low == "ihr" and info.headword == "ihr" and "2p" not in persons:
                relink(tok, info, "sie", "she")
                tok["case"] = "dat"
                tok.setdefault("gloss", "(to) her")
            elif low == "sie" and info.headword == "sie" and persons == {"3p"} and tok["t"] == "Sie" \
                    and "you" in english and "they" not in english:
                relink(tok, info, "Sie", "you")
            elif low == "sie" and info.headword == "sie" and (
                    persons == {"3p"} or "them" in english and not english & {"she", "her"}):
                relink(tok, info, "sie", "they")
            elif thing and low in ("er", "ihn", "sie") and info.headword in ("er", "sie"):
                sid = packs.sense_matching(lex, info.lemma, "it (") if info.lemma else None
                if sid:
                    tok["senseID"] = sid
                tok.setdefault("gloss", "it")
            elif tok["t"] in PRONOUN_GLOSSES or low in PRONOUN_GLOSSES:
                tok.setdefault("gloss", PRONOUN_GLOSSES.get(tok["t"], PRONOUN_GLOSSES.get(low)))


# Verbs that link a subject to an adjective (Es bleibt kalt).
COPULA_VERBS = {"sein", "werden", "bleiben"}


def _adjective_or_adverb(lex: packs.Lexicon, tokens: list[dict], infos: list[Info], clauses: list[Clause]) -> None:
    """Picks between an adjective and an adverb spelled the same (natürlich "natural" or "of course").

    Without an ending it's the adjective only as a predicate: in a clause whose one verb is sein, werden
    or bleiben, at the end or before a preposition, a conjunction, wie or that verb (Es ist kalt in Leipzig).
    Anywhere else it's the adverb (Der Bus kommt gleich, Er ist schön warm). A clause without a verb goes
    on from the one before (Das Bett ist alt, aber gut); the first of its sentence keeps its reading."""
    copula: bool | None = None
    for clause in clauses:
        verbs = [i for i in clause.words if infos[i].pos == "v"]
        if verbs:
            copula = all(infos[i].headword in COPULA_VERBS for i in verbs)
        if copula is None:
            continue
        for n, i in enumerate(clause.words):
            tok, info = tokens[i], infos[i]
            if info.pos not in ("adj", "adv") or info.hinted or info.sense_fixed:
                continue
            low = tok["t"].lower()
            both = {r[2]: r[0] for r in _rows(lex, low) if r[3] == low and r[2] in ("adj", "adv") and r[0].count(":") == 2}
            if len(both) < 2 or info.lemma not in both.values():
                continue
            after = infos[clause.words[n + 1]] if n + 1 < len(clause.words) else None
            compared = n + 1 < len(clause.words) and tokens[clause.words[n + 1]]["t"] == "wie"  # so schnell wie
            predicate = copula and (after is None or compared or after.pos in ("prep", "contr", "conj") or
                                    after.pos == "v" and after.headword in COPULA_VERBS)
            pos = "adj" if predicate else "adv"
            if both[pos] != info.lemma:
                _link(tok, lex, both[pos], _upos(pos, None, low))
                info.pos, info.lemma, info.headword = pos, both[pos], low
                info.tags = _tags(_rows(lex, low), both[pos])


def _lone_determiners(lex: packs.Lexicon, tokens: list[dict], infos: list[Info], clauses: list[Clause]) -> None:
    """A der-word on its own is a pronoun: relative at the head of its relative clause (das Buch, das
    ich lese), else demonstrative (Das ist gut)."""
    for clause in clauses:
        for n, i in enumerate(clause.words):
            tok, info = tokens[i], infos[i]
            if tok.get("pos") != "PRON" or info.headword not in ("der", "das"):
                continue
            relative = n == 0 and clause.subordinate and i > 0 and tokens[i - 1]["t"] == ","
            want = "relative" if relative else "demonstrative"
            headword = "das" if tok["t"].lower() == "das" else "der"
            for lemma_id in [r[0] for r in lex.conn.execute(
                    "SELECT id FROM lemma WHERE headword = ? AND pos = 'pron' AND retired = 0 ORDER BY length(id), id",
                    (headword,))]:
                sid = next((s for s, _, tags in lex.senses(lemma_id) if want in tags.split()), None)
                if sid:
                    tok.update({"lemmaID": lemma_id, "senseID": sid})
                    info.lemma, info.pos = lemma_id, "pron"
                    info.sense_fixed = True
                    break


# --- senses --------------------------------------------------------------------------------

def _function_word_senses(lex: packs.Lexicon, tokens: list[dict], infos: list[Info], english: set[str]) -> None:
    """Senses for prepositions and conjunctions, and "the" for the definite article.

    A preposition's sense is the one with a meaning the translation has (um acht Uhr: "at"), out of those
    for its case; one about time goes first before a time word (im Mai) and last elsewhere (im Büro). A
    contraction shows its preposition's sense when it isn't the dictionary's first."""
    for i, (tok, info) in enumerate(zip(tokens, infos)):
        parts = tok.get("parts")
        if info.headword == "der" and tok.get("pos") == "DET":
            tok.setdefault("gloss", "the")
        if plain := PLAIN_GLOSS.get((info.headword, info.pos)):
            tok.setdefault("gloss", plain)
        if info.pos not in ("prep", "conj", "contr"):
            continue
        if tok["t"].lower() == "am" and i + 1 < len(tokens) and _is_superlative(lex, tokens[i + 1]["t"]):
            tok.setdefault("gloss", "(makes a superlative: am besten, best)")
            continue
        target = parts[0] if parts else tok
        lemma_id = target.get("lemmaID")
        if not lemma_id:
            continue
        ahead = [t for t in tokens[i + 1:i + 4] if t.get("pos") != "PUNCT"]
        by_form = {c for c, _ in info.slots or ()} if parts else set()  # im is dative, ins accusative
        case = next(iter(by_form)) if len(by_form) == 1 else parts[1].get("case") if parts else next((t["case"] for t in ahead if t.get("case")), None)
        # um sechs, um acht Uhr; not in drei Häusern, im 2. Stock
        number = bool(ahead) and ahead[0].get("pos") == "NUM" and not (len(ahead) > 1 and ahead[1].get("pos") == "NOUN")
        time = number or any(t["t"] in TIME_WORDS for t in ahead)
        fixed = FIXED_PREPOSITIONS.get((target["t"].lower(), ahead[0]["t"])) if ahead else None
        if target["t"].lower() == "mit" and \
                next((t["t"] for t in ahead if t.get("pos") in ("NOUN", "PROPN")), None) in VEHICLES:
            fixed = "by means of"  # takes the train: mit dem Zug
        elif target["t"].lower() == "aus" and i and tokens[i - 1].get("pos") == "NOUN" and ahead and \
                ahead[0].get("pos") == "NOUN" and not english & {"from", "out"}:
            fixed = "made of"  # paper crowns: Kronen aus Papier
        sid = packs.sense_matching(lex, lemma_id, fixed) if fixed else None
        nouns = {t["t"] for t in ahead}
        sid = sid or _function_sense(lex, lemma_id, english, case, None if info.pos == "conj" else time, nouns)
        if not sid:
            continue
        if lemma_id == "de:mit:prep" and not fixed and "by" not in english and not number:
            sid = lex.first_sense(lemma_id)
            tok.setdefault("gloss", "with")  # a translation can't tell company, a feature and a tool apart
        target["senseID"] = sid
        if parts and sid != lex.first_sense(lemma_id):
            gloss = next(g for x, g, _ in lex.senses(lemma_id) if x == sid)
            tok.setdefault("gloss", re.sub(r"\s*\[[^\]]*\]\s*", "", gloss))


def _is_superlative(lex: packs.Lexicon, word: str) -> bool:
    """besten and liebsten, not an ordinal (am ersten Mai, am zwanzigsten Mai)."""
    return word.endswith("sten") and any(tag.startswith("sup") for _, tag, _, _ in _rows(lex, word))


def _function_sense(lex: packs.Lexicon, lemma_id: str, english: set[str], case: str | None, time: bool | None,
                    nouns: set[str]) -> str | None:
    names = {"acc": "accusative", "dat": "dative", "gen": "genitive"}
    best: tuple[float, str] | None = None
    for sid, gloss, tags in lex.senses(lemma_id):
        note = re.match(r"\[with ([^\]]*)\]", gloss)
        if _marginal(tags) or note and case in names and names[case] not in note.group(1):
            continue
        only = re.search(r"\bonly used with the word (\w+)", gloss)
        if only and only.group(1) not in nouns:
            continue
        meaning = re.split(r"\bused\b", re.sub(r"\[[^\]]*\]|\([^()]*\)", " ", gloss.lower()))[0]
        words = [(re.findall(r"[a-z]+", part) or [""])[0] for part in re.split(r"[,;]", meaning)]
        hit = next((n for n, w in enumerate(words) if w in english), None)
        score = 0.0 if hit is None else 2 - 0.1 * min(hit, 9)
        if time and ("temporal" in tags or re.search(r"\btime\b", gloss)):
            score += 1
        elif time is False and ("temporal" in tags or "period of time" in gloss):
            score -= 0.5
        if best is None or score > best[0]:
            best = (score, sid)
    return best[1] if best else None


_REFLEXIVE_OF = {"mich": "ich", "dich": "du", "uns": "wir", "euch": "ihr"}


def _is_reflexive(tokens: list[dict], infos: list[Info], clause: Clause) -> bool:
    """Whether a clause has a reflexive pronoun: sich, or mich with ich as its subject. After a
    preposition it's an object (für mich)."""
    words = [tokens[k]["t"].lower() for k in clause.words]
    for n, w in enumerate(words):
        if n > 0 and infos[clause.words[n - 1]].pos in ("prep", "contr"):
            continue
        if w == "sich" or w in _REFLEXIVE_OF and _REFLEXIVE_OF[w] in words:
            return True
    return False


def _is_possible(tokens: list[dict], words: list[int], i: int) -> bool:
    """Whether a form of gehen says that something is possible: das geht nicht, with no word for where or how."""
    rest = {tokens[k]["t"].lower() for k in words if k != i}
    return bool(rest & {"das", "es"}) and rest <= {"das", "es", "nicht", "wirklich", "leider", "doch", "aber", "ja", "so",
                                                    "auch", "heute", "hier", "jetzt", "natürlich"}


def _use_of_werden(tokens: list[dict], clause_of: dict[int, Clause], i: int) -> str | None:
    """Words from werden's sense where it's an auxiliary: the Konjunktiv II or the Futur with an infinitive
    (ich würde gehen, er wird gehen), the passive with a participle (er wird gefragt)."""
    if i not in clause_of:
        return None
    others = {tokens[k].get("form") for k in clause_of[i].words if k != i and tokens[k].get("lemmaID") != "de:werden:v"}
    if "inf.pres" in others and "part.pass" not in others:
        return "subjunctive tense" if tokens[i]["t"].lower().startswith("würd") else "future tense"
    return "passive voice" if "part.pass" in others else None


def _choose_senses(lex: packs.Lexicon, tokens: list[dict], units: list[dict], infos: list[Info],
                   clauses: list[Clause], translation: dict[str, float]) -> None:
    """Each word's sense from the sentence it's in (_best_sense), instead of the dictionary's first."""
    clause_of = {i: c for c in clauses for i in c.words}

    def pick(lemma_id: str, i: int) -> str | None:
        if lemma_id == "de:sein:v":  # its other senses are ways to say "be", or idioms such as "to have the next turn"
            return packs.sense_matching(lex, lemma_id, "to be") or lex.first_sense(lemma_id)
        if lemma_id == "de:gehen:v" and i in clause_of and _is_possible(tokens, clause_of[i].words, i):
            return packs.sense_matching(lex, lemma_id, "to be possible") or lex.first_sense(lemma_id)
        if lemma_id == "de:werden:v" and (use := _use_of_werden(tokens, clause_of, i)):
            if sid := packs.sense_matching(lex, lemma_id, use):
                return sid
        reflexive = impersonal = None
        dative = auxiliary = False
        if lemma_id.endswith(":v") or ":v:" in lemma_id:
            reflexive = i in clause_of and _is_reflexive(tokens, infos, clause_of[i])
            words = clause_of[i].words if i in clause_of else []
            impersonal = any(tokens[k]["t"].lower() == "es" for k in words)
            dative = any(infos[k].pos == "pron" and tokens[k].get("case") == "dat" for k in words)
            if infos[i].headword in MODALS - {"wollen", "mögen"} and any(tokens[k].get("form") == "inf.pres" for k in words):
                auxiliary = True  # Musst du arbeiten? isn't "to need to go to the bathroom"
        return _best_sense(lex, lemma_id, translation, reflexive, impersonal, dative, auxiliary)[0]

    in_unit: set[int] = set()
    for unit in units:
        lemma_id = unit.get("lemmaID")
        if not lemma_id or "gloss" in unit:
            continue
        in_unit.update(unit["tokens"])
        sid = pick(lemma_id, unit["tokens"][0])
        if sid:
            unit["senseID"] = sid
            for i in unit["tokens"]:
                if tokens[i].get("lemmaID") == lemma_id:
                    tokens[i]["senseID"] = sid
    for i, tok in enumerate(tokens):
        if i in in_unit and tok.get("lemmaID") == "de:werden:v" and not infos[i].sense_fixed:  # würde fragen
            tok["senseID"] = pick("de:werden:v", i) or tok.get("senseID")
        if i in in_unit or infos[i].sense_fixed or infos[i].pos == "pron" and infos[i].headword in PERSONAL:
            continue
        if tok.get("lemmaID") and tok.get("senseID") and infos[i].pos not in ("prep", "conj"):
            if tok["lemmaID"] == "de:geben:v" and packs.is_es_gibt(tokens, i):
                sid = packs.sense_matching(lex, "de:geben:v", "something exists")
                tok.setdefault("gloss", "there is, there are")
            else:
                sid = pick(tok["lemmaID"], i)
            if sid:
                tok["senseID"] = sid


# --- clauses and verbs ---------------------------------------------------------------------

@dataclass
class Clause:
    words: list[int]        # token indices of the clause's words, in order
    subordinate: bool       # verb-final: opened by a subordinator, or joined by und to one with its verbs last


def _clauses(raw: list[tuple[str, int, int, str]], infos: list[Info]) -> list[Clause]:
    out: list[Clause] = []
    current: list[int] = []
    coordinated: set[int] = set()  # clauses split off at und or oder, which continue the clause before
    for i, (surface, _, _, kind) in enumerate(raw):
        if kind == "p":
            if surface in CLAUSE_BREAK and current:
                out.append(Clause(current, False))
                current = []
            continue
        if current and _starts_coordinated_clause(raw, infos, current, i):
            out.append(Clause(current, False))
            coordinated.add(len(out))
            current = []
        current.append(i)
    if current:
        out.append(Clause(current, False))
    for k, c in enumerate(out):
        if k in coordinated:
            # weil ich koche und wir essen wollen: still verb-final, its verbs all together at the end.
            # Otherwise it's a new main clause (weil ich koche und wir wollen heute essen).
            verbs = [pos for pos, w in enumerate(c.words) if infos[w].pos == "v"]
            verb_final = bool(verbs) and verbs == list(range(len(c.words) - len(verbs), len(c.words)))
            c.subordinate = out[k - 1].subordinate and verb_final
            continue
        first = raw[c.words[0]][0].lower()
        c.subordinate = first in SCONJ and infos[c.words[0]].pos == "conj" or _opens_relative_clause(raw, infos, c)
    return out


RELATIVE = {"der", "die", "das", "dem", "den", "denen", "dessen", "deren"}


def _starts_coordinated_clause(raw: list[tuple[str, int, int, str]], infos: list[Info], current: list[int], i: int) -> bool:
    """ich koche und wir essen: und or oder after a verb, before a subject pronoun, or a determiner and one
    capitalized word, then the finite verb, starts a coordinated clause without a comma (und wir essen, und
    die Frau isst), and so does one word, a finite verb and a subject pronoun (und dann essen wir). _clauses
    decides whether it continues a verb-final clause before it.
    Before the clause has a verb it joins two subjects instead (die Frau und ich essen), and without a
    finite verb after the subject it joins two objects (Brot und eine Suppe gekauft)."""
    if raw[i][0].lower() not in CCONJ or infos[i].pos != "conj" or i + 1 >= len(raw) or raw[i + 1][3] == "p":
        return False
    if not any(infos[k].pos == "v" for k in current):
        return False

    def finite(j: int) -> bool:
        return j < len(raw) and infos[j].pos == "v" and any(is_finite(t) for t in infos[j].tags)

    def subject_pronoun(j: int) -> bool:
        return j < len(raw) and (raw[j][0].lower() in SUBJECT_PERSONS or raw[j][0] == "Sie")

    if subject_pronoun(i + 1):
        return finite(i + 2)
    if finite(i + 2) and subject_pronoun(i + 3) and infos[i + 1].pos != "v":
        return True  # und dann essen wir: inversion after one word
    return infos[i + 1].slots is not None and i + 2 < len(raw) and raw[i + 2][0][:1].isupper() and finite(i + 3)


def _opens_relative_clause(raw: list[tuple[str, int, int, str]], infos: list[Info], clause: Clause) -> bool:
    """das Buch, das ich lese: a der-word after a comma, not followed by its noun or adjective."""
    first = clause.words[0]
    if raw[first][0].lower() not in RELATIVE or first < 2 or raw[first - 1][0] != ",":
        return False
    if infos[first - 2].pos not in ("n", "propn") and not infos[first - 2].unresolved:
        return False  # ich weiß, das ist gut; Ja, das ist gut: no noun for it to refer to
    if len(clause.words) < 2:
        return False
    nxt = clause.words[1]
    return not raw[nxt][0][:1].isupper() and infos[nxt].pos not in ("adj", "num") or raw[nxt][0] == "Sie"


def _subject_persons(tokens: list[dict], infos: list[Info], clause: Clause, at: int) -> set[str] | None:
    """The persons a subject pronoun next to the verb allows (gehst du, du gehst), or after the
    subordinator for a verb at the end of its clause (weil wir … wollen)."""
    pos_in = clause.words.index(at)
    for j in (pos_in - 1, pos_in + 1, *((1,) if clause.subordinate else ())):
        if 0 <= j < len(clause.words):
            k = clause.words[j]
            if infos[k].pos != "pron":
                continue
            surface = tokens[k]["t"]
            if surface == "Sie" and infos[k].headword == "Sie":
                return {"3p"}
            persons = SUBJECT_PERSONS.get(surface.lower())
            if persons:
                return persons
    if pos_in > 1 and tokens[clause.words[pos_in - 2]]["t"].lower() == "wir" and infos[clause.words[pos_in - 1]].pos in ("n", "adj"):
        return {"1p"}  # wir Jungen müssen
    return None


def _may_command(tokens: list[dict], clause: Clause) -> bool:
    """Whether a clause that opens with its verb can be a command: not a question (Schmeckt das Lamm?),
    not the words after a quotation (»Komm!«, sagt Oma) or a bracket (die Ministerin (SPD) sagt), and after
    a comma only with an exclamation mark, never after a clause with wer: in "Wer das nicht kennt, wundert
    sich." the first clause stands for the subject."""
    first, last = clause.words[0], clause.words[-1]
    ending = next((t["t"] for t in tokens[last + 1:] if t.get("pos") == "PUNCT"), "")
    before = "".join(t["t"] for t in tokens[max(0, first - 2):first] if t.get("pos") == "PUNCT")
    opening = first - 1
    while before.endswith(",") and opening > 0 and tokens[opening - 1].get("pos") != "PUNCT":
        opening -= 1
    if before.endswith(")") or tokens[opening]["t"].lower() == "wer":
        return False
    if before.endswith(",") and "!" not in "".join(t["t"] for t in tokens[last + 1:] if t.get("pos") == "PUNCT"):
        return False
    return "?" not in ending and not re.search("[“”«\"],?$", before)


def _rank(tag: str) -> tuple:
    parts = tag.split(".")
    return (MOOD_RANK.get(parts[0], 9), 0 if parts[1:2] == ["pres"] else 1, PERSON_RANK.get(person(tag) or "", 9), tag)


def _infinitive_first(infos: list[Info], clause: Clause, first: int, second: int) -> bool:
    """Whether two verbs side by side are an infinitive and the finite verb it goes with, though nothing
    marks the clause as verb-final: Ablehnen dürfen sie nur; die, wie sie sagt, dort stehen blieb."""
    return clause.words.index(second) == clause.words.index(first) + 1 \
        and infos[first].headword not in STACKS_INFINITIVE and infos[second].headword in STACKS_INFINITIVE \
        and "inf.pres" in infos[first].tags and any(is_finite(t) for t in infos[second].tags)


def _verb_forms(tokens: list[dict], infos: list[Info], clauses: list[Clause], english: set[str]) -> None:
    """Pick each verb's form from its place in the clause.

    In a main clause the first verb is finite and the others are infinitives or participles; after a
    subordinator the last verb is finite. A verb right after zu is an infinitive (um Brot zu kaufen), so
    a clause of zu-infinitives has no finite verb. A verb right after und or oder takes the form of the
    verb before it: finite in "ich esse und trinke", an infinitive in "ich möchte essen und trinken".
    Sollte is the Konjunktiv II where the translation says should or ought."""
    words = {t["t"].lower() for t in tokens}
    for clause in clauses:
        verbs = [i for i in clause.words if infos[i].pos == "v" and infos[i].tags]
        if not verbs:
            continue

        def joined(i: int) -> bool:
            """Whether a verb is right after und or oder (doch lernen has the adverb doch)."""
            pos_in = clause.words.index(i)
            return pos_in > 0 and infos[clause.words[pos_in - 1]].pos == "conj" and before(i) in CCONJ

        def before(i: int) -> str:
            pos_in = clause.words.index(i)
            return tokens[clause.words[pos_in - 1]]["t"].lower() if pos_in > 0 else ""

        candidates = [i for i in verbs if before(i) != "zu"]
        finite_at = (candidates[-1] if clause.subordinate else candidates[0]) if candidates else None
        if not clause.subordinate and len(candidates) > 1 and _infinitive_first(infos, clause, *candidates[:2]) \
                and (candidates[1] == clause.words[-1] or not _subject_persons(tokens, infos, clause, candidates[0])):
            finite_at = candidates[1]
        lead = infos[finite_at].headword if finite_at is not None else None
        order = ("inf.pres", "inf.zu", "part.pass", "part.pres") if lead in TAKES_INFINITIVE or lead is None else \
            ("part.pass", "inf.pres", "inf.zu", "part.pres")
        previous: str | None = None
        for i in verbs:
            tags = infos[i].tags
            pos_in = clause.words.index(i)
            nonfinite = [t for t in tags if not is_finite(t)]
            finite = [t for t in tags if is_finite(t)]
            if joined(i) and previous is not None:
                wants_finite = is_finite(previous)
                like = previous if previous in nonfinite else None
            else:
                wants_finite = i == finite_at
                like = None
            if nonfinite and (not wants_finite or not finite):
                chosen = like or min(nonfinite, key=lambda t: order.index(t) if t in order else 9)
                if infos[i].headword in MODALS and previous == "inf.pres" and "inf.pres" in nonfinite:
                    chosen = "inf.pres"  # du hättest es sagen können: an infinitive, where a participle would be
            else:
                persons = _subject_persons(tokens, infos, clause, i)
                if not persons and joined(i) and previous and is_finite(previous):
                    persons = {person(previous)}  # wir kaufen und essen: the same subject
                pool = [t for t in finite if person(t) in persons] if persons else finite
                if not persons:
                    imperative = [t for t in finite if t.startswith("imp.")]
                    if imperative and pos_in == 0 and not clause.subordinate and _may_command(tokens, clause):
                        pool = imperative
                    elif clause.subordinate or not _may_command(tokens, clause):
                        pool = [t for t in finite if not t.startswith("imp.")]
                    if "k1.pres.3s" in pool and "ind.pres.3s" not in pool and "ich" not in words and i > 0:
                        pool = ["k1.pres.3s"]  # er sagt, das verdiene Vertrauen: no ich, so reported speech
                if infos[i].headword == "sollen" and english & {"should", "shouldn", "ought", "oughtn"}:
                    pool = [t for t in pool if t.startswith("k2.")] or pool
                chosen = min(pool or finite, key=_rank)
                if persons == {"1s"} and chosen == "imp.pres.2s":
                    chosen = "ind.pres.1s"  # Mach ich!: the first person without its e
            tokens[i]["form"] = chosen
            infos[i].tags = [chosen] + [t for t in tags if t != chosen]
            previous = chosen


# --- cases ---------------------------------------------------------------------------------

def _noun_slots(lex: packs.Lexicon, info: Info, surface: str) -> frozenset[Slot]:
    """The case and number slots a noun form fits. The headword is the singular wherever the
    declension lists no singular form: every case for a feminine noun, all but the genitive otherwise."""
    slots = set()
    for tag in info.tags:
        parts = tag.split(".")
        if len(parts) >= 2 and parts[-2] in CASES:
            slots.add((parts[-2], parts[-1]))
    if info.lemma and surface == info.headword:
        row = lex.conn.execute("SELECT gender FROM lemma WHERE id = ?", (info.lemma,)).fetchone()
        for g in (row[0] if row and row[0] else ""):
            if g == "f":
                slots |= {(c, "fs") for c in CASES}
            elif g in "mn" and not any(gn == g + "s" for _, gn in slots):
                slots |= {(c, g + "s") for c in ("nom", "acc", "dat")}
    return frozenset(slots)


def _adjective_slots(info: Info, decl: str) -> frozenset[Slot]:
    by_decl: dict[str, set[Slot]] = {}
    for tag in info.tags:
        parts = tag.split(".")
        if len(parts) == 3 and parts[0] in ("str", "wk", "mix") and parts[1] in CASES:
            by_decl.setdefault(parts[0], set()).add((parts[1], parts[2]))
    return frozenset(by_decl.get(decl, set()))


def _as_adjective(lex: packs.Lexicon, info: Info, surface: str, decl: str) -> frozenset[Slot]:
    """The slots of a noun that declines like an adjective (das Böse, dem Bösen). The dictionary lists only
    the strong forms of some."""
    tags = [tag for _, tag, pos, _ in _rows(lex, surface.lower()) if pos == "adj"]
    row = lex.conn.execute("SELECT gender FROM lemma WHERE id = ?", (info.lemma,)).fetchone() if tags else None
    genders = row[0] if row and row[0] else ""
    return frozenset(s for s in _adjective_slots(Info(tags=tags), decl) if s[1] == "pl" or s[1][0] in genders)


@dataclass
class Phrase:
    noun: int
    det: int | None
    adjectives: list[int]
    governed: bool          # after a preposition
    options: set[Slot]


# Verbs whose second noun phrase is a nominative too (Er ist der Lehrer).
COPULAS = {"sein", "werden", "bleiben", "heißen"}


def _noun_phrases(lex: packs.Lexicon, tokens: list[dict], infos: list[Info], words: list[int],
                  clauses: list[Clause]) -> None:
    """Agree each noun with its adjectives, determiner and preposition (in dem neuen Haus: dat.ns).

    Where that leaves nominative or accusative, a phrase that opens the sentence is the subject
    unless a subject pronoun follows, and once a clause has its subject the other phrases are objects. Determiners that end up in
    no phrase stand alone (Das ist gut) and become pronouns."""
    phrases: list[Phrase] = []
    # Die Suppe esse ich: with a subject pronoun right after the verb, the opening phrase is the object.
    opening_has_subject_pronoun = False
    if clauses:
        first = clauses[0].words
        verb = next((n for n, x in enumerate(first) if is_finite(tokens[x].get("form", ""))), None)
        if verb is not None and verb + 1 < len(first):
            after = first[verb + 1]
            opening_has_subject_pronoun = infos[after].pos == "pron" and tokens[after].get("case") == "nom"
    for n, i in enumerate(words):
        info = infos[i]
        if info.pos != "n":
            continue
        options = set(_noun_slots(lex, info, tokens[i]["t"]))
        if not options:
            continue
        k = n - 1
        adjectives: list[int] = []
        while k >= 0 and (infos[words[k]].pos == "adj" or (
                infos[words[k]].pos == "adv" and adjectives and infos[words[k + 1]].pos == "adj")):
            if infos[words[k]].pos == "adj":
                adjectives.append(words[k])
            k -= 1
        det = words[k] if k >= 0 and infos[words[k]].slots is not None else None
        if det is not None:
            k -= 1
        governor = det if det is not None and infos[det].prep else (
            words[k] if k >= 0 and infos[words[k]].prep and infos[words[k]].pos == "prep" else None)
        decl = "str" if det is None else ("wk" if infos[det].det == "der" else "mix")
        if det is not None:
            slots = infos[det].slots or set()
            options = options & slots or _as_adjective(lex, info, tokens[i]["t"], decl) & slots
        for a in adjectives:
            fits = _adjective_slots(infos[a], decl)
            if fits:
                options &= fits
        if governor is not None:
            options = {s for s in options if s[0] in (infos[governor].prep or set())}
        hint = next((infos[x].case_hint for x in [i, *adjectives, det] if x is not None and infos[x].case_hint), None)
        if hint:
            parts = hint.split(".")
            options = {s for s in options if s[0] == parts[0] and (len(parts) == 1 or s[1] == parts[1])}
        first = det if det is not None else (adjectives[-1] if adjectives else i)
        if not hint and governor is None and first == words[0] and any(c == "nom" for c, _ in options) \
                and not opening_has_subject_pronoun:
            options = {s for s in options if s[0] == "nom"}
        phrases.append(Phrase(i, det, adjectives, governor is not None, options))

    for clause in clauses:
        if any(infos[i].pos == "v" and infos[i].headword in COPULAS for i in clause.words):
            continue
        inside = [p for p in phrases if p.noun in clause.words and not p.governed]
        has_subject = any(tokens[i].get("case") == "nom" for i in clause.words) or any(
            {c for c, _ in p.options} == {"nom"} for p in inside)
        if not has_subject:
            continue
        for p in inside:
            cases = {c for c, _ in p.options}
            if cases == {"nom", "acc"} and not infos[p.noun].case_hint:
                p.options = {s for s in p.options if s[0] == "acc"}

    in_phrase: set[int] = set()
    for p in phrases:
        members = [x for x in [p.det, *p.adjectives, p.noun] if x is not None]
        in_phrase.update(members)
        cases = {c for c, _ in p.options}
        gns = {g for _, g in p.options}
        case = next(iter(cases)) if len(cases) == 1 else None
        gn = next(iter(gns)) if len(gns) == 1 else None
        for x in members:
            target = tokens[x]["parts"][1] if "parts" in tokens[x] else tokens[x]
            if case:
                target["case"] = case
            if gn:
                target["gn"] = gn
        if case or gn:
            decl = "str" if p.det is None else ("wk" if infos[p.det].det == "der" else "mix")
            for a in p.adjectives:
                tokens[a]["decl"] = decl
        if case in CASE_TOPIC and p.det is not None:
            grammar = tokens[p.det].setdefault("grammar", [])
            if CASE_TOPIC[case] not in grammar:
                grammar.append(CASE_TOPIC[case])
    for i in words:
        if infos[i].det and infos[i].pos in ("art", "det", "pron") and i not in in_phrase and not _before_noun(infos, i):
            tokens[i]["pos"] = "PRON"


def _before_noun(infos: list[Info], i: int) -> bool:
    """Whether a determiner stands before a noun or name, whose form may not say its case (den Schnee)."""
    k = i + 1
    if k < len(infos) and infos[k].headword in AFTER_EIN:
        return True
    while k < len(infos) and (infos[k].pos in ("adj", "adv", "num") or infos[k].headword in QUANTITY_WORDS):
        k += 1
    return k < len(infos) and (infos[k].pos in ("n", "propn") or infos[k].unresolved)


def _single_cases(tokens: list[dict], infos: list[Info]) -> None:
    """Nouns, adjectives and pronouns outside a phrase whose form has only one case and number."""
    for tok, info in zip(tokens, infos):
        if tok.get("case") or info.pos not in ("n", "adj", "pron"):
            continue
        slots = {tuple(t.split(".")[-2:]) for t in info.tags if t.split(".")[-2:][0] in CASES}
        cases = {s[0] for s in slots}
        if len(cases) == 1:
            tok["case"] = next(iter(cases))
            gns = {s[1] for s in slots if len(s) > 1}  # wen is only "acc"
            if len(gns) == 1:
                tok["gn"] = next(iter(gns))


def _tag(tok: dict, topic: str) -> None:
    grammar = tok.setdefault("grammar", [])
    if topic not in grammar:
        grammar.append(topic)


def _is_comparison(tok: dict, info: Info) -> bool:
    """Whether an adjective is a comparative or superlative. kleiner is also the strong positive
    (ein kleiner Hund): with its ending resolved, only a comp. or sup. tag for that ending counts."""
    degrees = [t for t in info.tags if t.split(".")[0] in ("comp", "sup")]
    if not degrees:
        return False
    if tok.get("decl") and tok.get("case") and tok.get("gn"):
        resolved = f"{tok['decl']}.{tok['case']}.{tok['gn']}"
        return any(t in (f"comp.{resolved}", f"sup.{resolved}") for t in degrees)
    return True


def _topic_tags(tokens: list[dict], infos: list[Info], clauses: list[Clause]) -> None:
    """Grammar points a token shows by itself: nicht, comparatives, adjective endings, time
    prepositions (um acht Uhr, am Montag), and a main clause's verb second after something
    other than its subject (Morgen fahre ich)."""
    for i, (tok, info) in enumerate(zip(tokens, infos)):
        low = tok["t"].lower()
        if low == "nicht":
            _tag(tok, NEGATION_TOPIC)
        if info.pos in ("adj", "adv") and _is_comparison(tok, info):
            _tag(tok, COMPARISON_TOPIC)
        if tok.get("decl"):
            _tag(tok, ADJECTIVE_TOPIC)
        if low in TIME_PREPOSITIONS and infos[i].pos in ("prep", "contr"):
            ahead = [t for t in tokens[i + 1:i + 4] if t.get("pos") != "PUNCT"]
            if any(t["t"] in TIME_WORDS or t.get("pos") == "NUM" for t in ahead[:3]):
                _tag(tok, TIME_TOPIC)
    for n, clause in enumerate(clauses):
        # A leading und or aber stands outside the clause (aber heute gehe ich). doch right before the
        # verb is an adverb in the first place (Doch kommt er nicht).
        w0, lead = clause.words[0], tokens[clause.words[0]]["t"].lower()
        adverb = lead == "doch" and len(clause.words) > 1 and is_finite(tokens[clause.words[1]].get("form", ""))
        words = clause.words[1:] if lead in CCONJ and infos[w0].pos == "conj" and not adverb else clause.words
        if clause.subordinate or len(words) < 2:
            continue
        verb = next((i for i in words if is_finite(tokens[i].get("form", ""))), None)
        if verb is None or tokens[verb]["form"].startswith("imp."):
            continue  # Dann kauf ihr Blumen: an imperative has no subject to invert
        at = words.index(verb)
        # Wenn ich Zeit habe, gehe ich: the subordinate clause takes the first place. A relative clause
        # inside the subject doesn't (Die Frau, die ich kenne, besucht sie).
        after_subordinate = at == 0 and n > 0 and all(c.subordinate for c in clauses[:n])
        if not after_subordinate and (at == 0 or len(words) < 3):
            continue
        after = words[at + 1] if at + 1 < len(words) else None
        first = tokens[words[0]]
        if words[0] != verb and (first["t"].lower() in SUBJECT_PERSONS or first.get("case") == "nom"):
            continue  # Er freut sich, Ich besuche sie: the subject comes first
        if after is not None and tokens[after]["t"] == "Sie" and tokens[verb]["form"] == "ind.pres.3p" \
                and next((t["t"] for t in reversed(tokens) if t["t"] not in CLOSING_QUOTES), "") == "!":
            continue  # Dann kaufen Sie Brot! is a Sie imperative; without the ! it reads either way
        if after is not None and infos[after].pos == "pron" and tokens[after].get("case") in (None, "nom") \
                and tokens[after]["t"].lower() in SUBJECT_PERSONS:
            _tag(tokens[verb], WORD_ORDER_TOPIC)


# --- units ---------------------------------------------------------------------------------

def _unit_surface(tokens: list[dict], idx: list[int]) -> str:
    idx = sorted(idx)
    out = tokens[idx[0]]["t"]
    for a, b in zip(idx, idx[1:]):
        out += (" " if b == a + 1 else " … ") + tokens[b]["t"]
    return out


def _separable_units(lex: packs.Lexicon, tokens: list[dict], infos: list[Info],
                     clauses: list[Clause]) -> list[dict]:
    """A main clause's finite verb and the particle at its end (rufe … an) as one unit of the joined verb."""
    units = []
    for clause in clauses:
        if clause.subordinate or len(clause.words) < 2:
            continue
        last = clause.words[-1]
        particle = tokens[last]["t"].lower()
        if particle not in PARTICLES:
            continue
        # The finite verb first; then words the dictionary only knows joined to the particle (anrufe).
        tries = [i for i in clause.words[:-1] if infos[i].pos == "v" and is_finite(tokens[i].get("form", ""))]
        tries += [i for i in clause.words[:-1] if infos[i].unresolved and i not in tries]
        verb, finite = None, []
        for i in tries:
            rows = lex.conn.execute(
                "SELECT f.lemma_id, f.tag FROM form f JOIN lemma l ON l.id = f.lemma_id "
                "WHERE f.form = ? AND l.pos = 'v' AND l.retired = 0", (particle + tokens[i]["t"].lower(),)).fetchall()
            finite = [(lid, tag) for lid, tag in rows if is_finite(tag)]
            if finite:
                verb = i
                break
        if verb is None:
            continue
        persons = _subject_persons(tokens, infos, clause, verb)
        pool = [r for r in finite if person(r[1]) in persons] if persons else finite
        if not persons and clause.words.index(verb) == 0 and _may_command(tokens, clause) and \
                any(t.startswith("imp.") for _, t in finite):
            pool = [r for r in finite if r[1].startswith("imp.")]
        own = tokens[verb].get("form")
        lemma_id, tag = min(pool or finite, key=lambda r: (r[1] != own, _rank(r[1])))
        sid = lex.first_sense(lemma_id)
        tokens[verb].update({"pos": "VERB", "lemmaID": lemma_id, "form": tag})
        tokens[verb].pop("senseID", None)
        if sid:
            tokens[verb]["senseID"] = sid
        infos[verb] = Info(pos="v", lemma=lemma_id, headword=lemma_id.split(":")[1], tags=[tag])
        tokens[last]["pos"] = "ADP"
        for key in ("lemmaID", "senseID", "grammar", "case", "gn"):
            tokens[last].pop(key, None)
        infos[last] = Info(pos="particle")
        unit = {"tokens": [verb, last], "surface": _unit_surface(tokens, [verb, last]), "lemmaID": lemma_id,
                "form": tag, "grammar": [SEPARABLE_TOPIC]}
        if sid:
            unit["senseID"] = sid
        units.append(unit)
    return units


def _participle(lex: packs.Lexicon, surface: str) -> tuple[str, str] | None:
    """(lemma, headword) of the verb whose past participle this is."""
    row = lex.conn.execute(
        "SELECT f.lemma_id, l.headword FROM form f JOIN lemma l ON l.id = f.lemma_id "
        "WHERE f.form = ? AND f.tag = 'part.pass' AND l.pos = 'v' AND l.retired = 0 ORDER BY length(f.lemma_id)",
        (surface.lower(),)).fetchone()
    return (row[0], row[1]) if row else None


def _compound_units(lex: packs.Lexicon, tokens: list[dict], infos: list[Info], clauses: list[Clause],
                    taken: set[int]) -> list[dict]:
    """haben or sein with a past participle (Perfekt, Plusquamperfekt, Konjunktiv II), werden or würde
    with an infinitive (Futur I, würde-Form). Main clauses put the participle after the auxiliary,
    subordinate clauses before it."""
    units = []
    for clause in clauses:
        used = set(taken)
        for a in clause.words:
            aux = infos[a].headword
            form = tokens[a].get("form", "")
            if infos[a].pos != "v" or aux not in AUXILIARIES or not is_finite(form) or a in used:
                continue
            key = ".".join(form.split(".")[:2])
            p = person(form)
            if p is None or (aux == "werden" and key not in FUTURE) or (aux != "werden" and (aux, key) not in COMPOUND):
                continue
            after = [i for i in clause.words if i > a and i not in used]
            before = [i for i in reversed(clause.words) if i < a and i not in used]
            partner = None
            for i in (before + after if clause.subordinate else after + before):
                if aux == "werden":
                    if tokens[i].get("form") == "inf.pres" and infos[i].pos == "v":
                        partner = (i, infos[i].lemma, f"{FUTURE[key]}.{p}")
                        break
                    continue
                found = _participle(lex, tokens[i]["t"])
                if not found:
                    continue
                lemma_id, _ = found
                verb_aux = lex.auxiliary(lemma_id)
                if (aux == "sein" and verb_aux == "haben") or (aux == "haben" and verb_aux == "sein"):
                    break  # ist geschlossen: a state, not a compound tense
                tag = f"{COMPOUND[(aux, key)]}.{p}"
                if verb_aux == "both":
                    tag += "+s" if aux == "sein" else "+h"
                partner = (i, lemma_id, tag)
                break
            if partner is None:
                continue
            i, lemma_id, tag = partner
            if aux != "werden":
                tokens[i].update({"pos": "VERB", "lemmaID": lemma_id, "form": "part.pass"})
                tokens[i].pop("senseID", None)
                for key_ in ("case", "gn", "decl"):
                    tokens[i].pop(key_, None)
                infos[i] = Info(pos="v", lemma=lemma_id, tags=["part.pass"])
            tokens[a]["pos"] = "AUX"
            unit = {"tokens": sorted([a, i]), "surface": _unit_surface(tokens, [a, i]), "form": tag}
            if lemma_id:
                unit["lemmaID"] = lemma_id
                sid = lex.first_sense(lemma_id)
                if sid:
                    unit["senseID"] = sid
                    tokens[i]["senseID"] = sid
            topic = TOPIC.get(".".join(tag.split("+")[0].split(".")[:2]))
            if topic:
                unit["grammar"] = [topic]
            used |= {a, i}
            units.append(unit)
    return units
