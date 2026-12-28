"""Which entry, form and sense an Italian word has in its sentence (HANDOFF.md 6.3).

packs.link_sentence calls `choose` for every word that isn't in its table of function words, and
`clitic` for the ones that are both articles and pronouns (la prendo, la sciarpa). A reading is one
(lemma, form tag) of a surface form. What decides between readings:

- the word's place: a noun after an article, a verb after a pronoun or non, a participle after avere;
- the sentence's English translation: camera is "room", not a form of camerare, "to chamber a bullet";
- how common each lemma is.

`form_tag` then picks one of the lemma's forms that are spelled alike. A form is the imperative only
where the translation is one ("Listen to the number"), and the subjunctive after a verb or an adjective
that takes it (voglio che, è importante che). `sense` picks the sense whose gloss shares the most with the
translation, as in German. A source can name what this can't work out with a hint: buoni{buono:adj=good}.
"""

from __future__ import annotations

import math
import re

from . import packs
from .packs_de import _USAGE_NOTE, _best_sense, _gloss_words, _marginal, _overlap, _variants, english_forms, english_words

Row = tuple[str, str, str, str]  # lemma ID, form tag, part of speech, headword

CLITICS = {"mi", "ti", "si", "ci", "vi", "ne", "li", "lo", "la", "le", "gli", "l'", "c'", "m'", "t'", "s'", "v'"}
SUBJECTS = {"io": "1s", "tu": "2s", "lui": "3s", "lei": "3s", "noi": "1p", "voi": "2p", "loro": "3p"}
# What a pronoun means here. Wiktionary's own first sense describes a use (mi: "Used as ethical dative").
PRONOUN_GLOSS = {"mi": "me, to me; myself", "ti": "you, to you; yourself", "vi": "you, to you; yourselves",
                 "ci": "us, to us; ourselves, each other", "se": "oneself, himself, herself, itself, themselves"}
# Likewise for the commonest prepositions and essere: di's first sense "indicates possession", in di notte too.
PLAIN_GLOSS = {("a", "prep"): "to; at, in", ("di", "prep"): "of; from", ("da", "prep"): "from; by; at or to someone's place",
               ("essere", "v"): "to be", ("ecco", "adv"): "here is, here are",
               ("cugino", "n"): "cousin"}  # mia cugina isn't "a male cousin"
# Meanings the dictionary lacks: (headword, part of speech) -> the words of a translation that call for one, and the gloss.
MISSING_SENSE = {("dolce", "n"): ({"sweet", "sweets", "candy"}, "sweet, candy"), ("festa", "n"): ({"party"}, "party")}
_NAME = re.compile(r"\b(surname|given name)\b")
PERSON_ORDER = {"3s": 0, "3p": 1, "1s": 2, "1p": 3, "2s": 4, "2p": 5}
NOMINAL = {"art", "contr", "det", "num"}
# Verbs and adjectives whose che-clause takes the subjunctive.
SUBJUNCTIVE_VERBS = {"volere", "pensare", "credere", "sperare", "bisognare", "sembrare", "parere", "temere", "preferire"}
# Invariable words that Wiktionary also lists as adjectives: adverbs, except right before a noun (meno libri).
ADVERBS = {"quasi", "meno", "così", "insieme", "abbastanza", "meglio", "spesso", "proprio"}
# The prepositions a che after them never joins a clause to: a che ora, di che colore.
BEFORE_QUESTION = {"a", "di", "da", "in", "con", "su", "per"}
# Verbs an adjective follows: le fragole sembrano dolci.
LINKING_VERBS = {"essere", "sembrare", "parere", "diventare", "restare", "rimanere", "stare"}
# Pronouns that stand before another one: me lo dai, se ne vanno.
INDIRECT = {"me", "te", "ce", "ve", "se"}
INTENSIFIERS = {"più", "meno", "molto", "così", "troppo", "abbastanza"}
AUXILIARIES = {"essere": "essere", "esserci": "essere", "avere": "avere", "averci": "avere"}
# Verbs with so many uses that a gloss sharing a word with the translation says little: their first sense.
GENERAL_VERBS = {"essere", "esserci", "avere", "averci", "fare"}
_LEADING = {"please", "so", "then", "now", "and", "but", "or", "just"}

_THEN = re.compile(r"\b(at that time|back then|back in the day|in those (days|times)|at the time(?=[,.;!?]|$))\b")  # allora, the adverb


class Context:
    """One sentence: its words, their readings so far and its translation."""

    def __init__(self, lex: packs.Lexicon, raw: list[tuple[str, int, int, str]], translation: str):
        self.lex = lex
        self.raw = raw
        self.translation = translation.lower()
        self.words = english_words(translation)
        self.forms = english_forms(translation)
        self.names = set(re.findall(r"[^\W\d_]+", translation))
        self.commands, self.lets, self.negated = _commands(translation)
        self.question = any(t == "?" for t, *_ in raw)
        self._pos: dict[int, set[str]] = {}

    def possible(self, idx: int) -> set[str]:
        """The parts of speech the word at an index can have."""
        if idx not in self._pos:
            if not 0 <= idx < len(self.raw) or self.raw[idx][3] == "p":
                self._pos[idx] = set()
            elif self.raw[idx][3] == "n":
                self._pos[idx] = {"num"}
            else:
                lower = self.raw[idx][0].lower()
                if lower in packs.CONTRACTIONS:
                    found = {"contr"}
                elif lower in packs.FUNCTION:
                    found = {packs.FUNCTION[lower][1]}
                else:
                    found = {r[2] for r in self.lex.candidates(self.raw[idx][0])}
                self._pos[idx] = found
        return self._pos[idx]


def _commands(translation: str) -> tuple[set[str], bool, bool]:
    """The verbs that open a clause of the translation in their base form (Listen, take, don't go), and
    whether it has a "let's" and a "don't" command."""
    verbs: set[str] = set()
    lets = negated = False
    text = translation.lower().replace("’", "'")
    for clause in re.split(r"[^a-z' ]+|\band\b|\bbut\b|\bthen\b|\bso\b", text):
        words = clause.split()
        while words and words[0] in _LEADING:
            words = words[1:]
        if words[:1] == ["let's"]:
            lets = True
        elif words[:1] == ["don't"] and words[1:2] != ["you"]:
            negated = True
            verbs.update(words[1:2])
        elif words and words[0] != "do":
            verbs.add(words[0])
    return verbs, lets, negated


def _before(raw: list[tuple[str, int, int, str]], meta: list[dict], idx: int) -> dict:
    """The analysis of the word an auxiliary-and-participle pair would start with: the one before idx,
    past adverbs such as già and sempre."""
    j = idx - 1
    while j >= 0 and raw[j][0].lower() in packs.INTERVENING:
        j -= 1
    return meta[j] if j >= 0 else {}


def choose(ctx: Context, rows: list[Row], idx: int, meta: list[dict], sentence_start: bool) -> Row | None:
    """The reading of the word at an index, given those of the words before it."""
    if not rows:
        return None
    lex, raw = ctx.lex, ctx.raw
    surface = raw[idx][0]
    lower = surface.lower()
    prev = meta[idx - 1].get("pos") if idx else None
    prev_word = raw[idx - 1][0].lower() if idx else ""
    after = ctx.possible(idx + 1)
    aux = AUXILIARIES.get(_before(raw, meta, idx).get("headword") or "")
    noun_next = bool(after & {"n", "propn"}) and not after & {"contr", "prep", "art"}
    alone = (idx == 0 or raw[idx - 1][3] == "p") and (idx + 1 == len(raw) or raw[idx + 1][3] == "p")
    ranks = _ranks(lex, {r[0] for r in rows})

    # stato is the participle of both essere and stare.
    if lower in ("stato", "stata", "stati", "state") and aux and not ctx.forms & {"stayed", "remained"}:
        essere = lex.lemma("essere", "v")
        if essere:
            return (essere, "part.pass", "v", "essere")

    next_word = raw[idx + 1][0].lower() if idx + 1 < len(raw) else ""

    def only(test) -> list[Row]:
        return [r for r in rows if test(r)] or rows

    if lower == "fa":  # "ago" only in tre anni fa
        rows = only(lambda r: r[2] == ("adv" if "ago" in ctx.forms and prev == "n" else "v"))
    elif lower == "cosa" and "what" in ctx.forms:
        rows = only(lambda r: r[2] == "pron")
    elif lower == "costa" and prev_word == "quanto":
        rows = only(lambda r: r[2] == "v")
    elif lower == "sono":  # never suonare's or suono's old spelling
        rows = only(lambda r: r[3] == "essere")
    elif lower == "ero":  # nor the slang noun, heroin
        rows = only(lambda r: r[3] == "essere")
    elif lower == "no":  # nor Noh, the Japanese drama
        rows = only(lambda r: r[2] == "adv")
    elif lower == "anno":  # nor avere's old anno, for hanno
        rows = only(lambda r: r[2] == "n")
    elif lower == "essere" and prev not in NOMINAL:
        rows = only(lambda r: r[2] == "v")
    elif lower == "più":  # the adverb is only non … più
        rows = only(lambda r: r[2] == ("adv" if ctx.forms & {"anymore", "longer"} else "adj"))
    elif lower == "allora":  # "at that time" only in da allora and where the translation says so
        then = prev_word == "da" or _THEN.search(ctx.translation)
        rows = only(lambda r: r[2] == ("adv" if then else "conj"))
    elif lower == "babbo":  # nor the adjective "silly" before Natale
        rows = only(lambda r: r[2] == "n")
    elif lower == "certo" and aux != "essere" and (alone or idx + 1 < len(raw) and raw[idx + 1][3] == "p" or next_word == "che"):
        rows = only(lambda r: r[2] == "adv")
    elif lower == "solo" and ctx.forms & {"only", "just"} and prev_word not in ("un", "uno"):
        rows = only(lambda r: r[2] == "adv")
    elif lower == "quasi":
        rows = only(lambda r: r[2] == "adv")
    elif lower in ("miei", "tuoi", "suoi") and after & {"n", "adj"}:
        rows = only(lambda r: r[2] == "det")
    elif lower == "dopo":
        rows = only(lambda r: r[2] in ("adv", "prep"))
    elif lower == "sei":  # the number after an article (il sei) or where the translation says it, a 6 only before a noun
        number = prev in NOMINAL or re.search(r"\b(six|sixth|6th)\b", ctx.translation) or \
            noun_next and re.search(r"\b6\b", ctx.translation)
        rows = only(lambda r: r[2] == ("num" if number else "v"))
    elif lower == "tardi":  # nor tardo's plural
        rows = only(lambda r: r[2] == "adv")
    elif lower in ("grande", "grandi") and not alone:  # nor the adverb "really"; più grande isn't an adult
        rows = only(lambda r: r[2] == "adj" or r[2] == "n" and prev_word not in INTENSIFIERS)
    elif lower in ("dolce", "dolci") and prev in ("v", "art", "num") and not noun_next and \
            (meta[idx - 1].get("headword") not in LINKING_VERBS or
             re.search(r"\bthere(?:'s| (?:is|are|was|were))\b", ctx.translation)):
        rows = only(lambda r: r[2] == "n")  # porta dolci ai bambini, ci sono dolci
    elif lower == "vicino" and packs.CONTRACTIONS.get(next_word, (next_word,))[0] in ("a", "ad"):
        rows = only(lambda r: r[2] == "adv")

    reflexive = any(raw[i][0].lower() in ("mi", "ti", "si", "ci", "vi") for i in range(max(0, idx - 3), idx))

    def score(row: Row) -> tuple:
        lemma_id, tag, pos, headword = row
        s = -0.6 * math.log10(ranks.get(lemma_id) or 30000)
        s += 3 * min(1.0, _best_sense(lex, lemma_id, ctx.words)[1])
        if all(set(tags.split()) & {"archaic", "obsolete", "dialectal", "regional", "rare", "literary"}
               for _, _, tags in lex.senses(lemma_id) or [("", "", "rare")]):
            s -= 3
        s += 0.3 * (headword.lower() == lower) - 0.4 * (lemma_id.count(":") > 2)
        if pos == "n":
            s += 0.3 + (2 if prev in NOMINAL else 1 if prev in ("prep", "adj") else 0)
            s -= 1.5 if lower in ADVERBS else 0
            s -= 1.5 if prev_word in CLITICS and prev == "pron" or prev_word == "non" else 0
        elif pos == "adj":
            if lower in ADVERBS and not noun_next:
                s -= 3
            elif prev == "n" or prev_word in INTENSIFIERS or prev == "adv" and prev_word != "non" or aux == "essere" and prev != "art":
                s += 2
            elif noun_next:
                s += 3 if prev in NOMINAL else 1.5
            elif prev in NOMINAL:
                s -= 0.5
            elif prev is None:
                s += 0.5
            s -= 1 if after & {"art"} else 0  # chiuse gli occhi: the verb
        elif pos == "v":
            if tag == "part.pass":
                s += 5 if aux == "avere" else 3 if aux == "essere" and (
                    reflexive or lex.auxiliary(lemma_id) != "avere") else -1.5
            elif tag in ("inf.pres", "imp.neg.2s"):
                s += 2 if prev in ("prep", "v") or prev_word == "non" else 0
            elif prev_word in ("quanto", "come", "dove", "quando"):
                s += 1.5
            elif prev in NOMINAL:
                s -= 3
            elif prev == "prep":
                s -= 2
            elif prev == "pron" or prev_word == "non":
                s += 2.5
            elif prev in ("n", "propn"):
                s += 0.2 + (2 if after & {"art", "contr"} else 0)
        elif pos in ("det", "art"):
            s += 2 if after & {"n", "adj", "propn", "art", "num"} else -2
        elif pos == "prep":
            s += 3 if after & {"n", "propn", "pron", "art", "num", "det", "contr", "adj"} else -2
        elif pos == "intj":
            s += 1.5 if alone else -2.5
        elif pos == "num":
            s += 3
        elif pos == "adv":
            s += 2 if prev_word in INTENSIFIERS else 0.5 if prev not in NOMINAL else -1
        elif pos == "propn":
            s += 4 if surface[:1].isupper() and not sentence_start else -1 if surface[:1].isupper() else -5
            s += 3 if surface in ctx.names and not sentence_start else 0  # la Befana, "the Befana"
            if surface not in ctx.names and all(_NAME.search(g) for _, g, _ in lex.senses(lemma_id)):
                s -= 6  # a translation keeps people's names, so Pasqua as "Easter" isn't the surname
        return (-s, packs._POS_ORDER.get(pos, 20), len(lemma_id), lemma_id, tag)

    chosen = min(rows, key=score)
    if chosen[2] == "pron" and after & {"n", "adj"}:
        # Wiktionary lists mia only under the pronoun mio, "mine"; before a noun it is "my".
        determiner = lex.lemma(chosen[3], "det")
        if determiner:
            return (determiner, chosen[1], "det", chosen[3])
    return chosen


_WITH_CLITIC = re.compile(r"^compound of (?:the infinitive (?P<infinitive>\w+)|[\w'’]+, the (?P<form>gerund|"
                          r"(?:first|second)-person (?:singular|plural) imperative form) of (?P<verb>\w+),) with ")
_CLITIC_FORMS = {"gerund": "ger.pres", "second-person singular imperative form": "imp.pres.2s",
                 "first-person plural imperative form": "imp.pres.1p", "second-person plural imperative form": "imp.pres.2p"}


def without_clitic(lex: packs.Lexicon, lemma_id: str, headword: str, tag: str) -> tuple[str, str, str]:
    """The verb of a form with a pronoun at its end, which the dictionary lists as a word of its own, and
    that form: aiutarla is aiutare, "to help", and not "compound of the infinitive aiutare with la", and
    guardala is guardare's imperative."""
    senses = lex.senses(lemma_id)
    m = _WITH_CLITIC.match(senses[0][1]) if senses else None
    infinitive = (m["infinitive"] or m["verb"]) if m else ""
    verb = lex.lemma(infinitive, "v") if m else None
    if not m or not verb:
        return lemma_id, headword, tag
    return verb, infinitive, _CLITIC_FORMS.get(m["form"], tag)


def _ranks(lex: packs.Lexicon, lemma_ids: set[str]) -> dict[str, int]:
    marks = ",".join("?" * len(lemma_ids))
    return dict(lex.conn.execute(f"SELECT id, freq_rank FROM lemma WHERE id IN ({marks}) AND freq_rank IS NOT NULL",
                                 sorted(lemma_ids)))


def clitic(ctx: Context, idx: int, meta: list[dict]) -> str | None:
    """The pronoun's lemma ID when la, lo, le, gli or l' stands before a verb and not a noun."""
    lower = ctx.raw[idx][0].lower()
    if lower not in ("la", "lo", "le", "gli", "l'") or idx + 1 >= len(ctx.raw) or ctx.raw[idx + 1][3] in ("p", "n"):
        return None
    rows = ctx.lex.candidates(ctx.raw[idx + 1][0])
    chosen = choose(ctx, rows, idx + 1, meta[:idx] + [{}], False)
    if chosen is None or chosen[2] != "v" or not _finite({r[1] for r in rows if r[0] == chosen[0]}):
        return None
    nouns = {r[0] for r in rows if r[2] == "n"}
    if nouns:  # gli alberghi: the article, unless the verb is the likelier word (lo stai guardando)
        ranks = _ranks(ctx.lex, nouns | {chosen[0]})
        meaning = {n: _best_sense(ctx.lex, n, ctx.words)[1] for n in nouns | {chosen[0]}}
        noun = max(nouns, key=lambda n: (meaning[n], -ranks.get(n, 30000)))
        if meaning[noun] > meaning[chosen[0]] or meaning[noun] == meaning[chosen[0]] and \
                ranks.get(noun, 30000) < 5 * ranks.get(chosen[0], 30000):
            return None
    if lower == "le" and ctx.forms & {"her", "you", "she"} and "them" not in ctx.forms and ctx.lex.exists("it:le:pron:2"):
        return "it:le:pron:2"  # to her, to you
    return ctx.lex.lemma("lo" if lower == "l'" else lower, "pron")


def pronoun_sense(ctx: Context, idx: int, meta: list[dict], lemma_id: str) -> str | None:
    """The sense of a pronoun `clitic` found. lo is "him" only where the translation has him, or them for one
    person, and never after an indirect pronoun: me lo presti is "lend it to me". In se lo vedi, se is "if"."""
    if lemma_id == "it:lo:pron" and ctx.raw[idx][0].lower() in ("lo", "l'"):
        indirect = idx > 0 and ctx.raw[idx - 1][0].lower() in INDIRECT and meta[idx - 1].get("pos") == "pron"
        if indirect or not ctx.forms & {"him", "them"}:
            return packs.sense_matching(ctx.lex, lemma_id, "it") or sense(ctx, lemma_id)
    return sense(ctx, lemma_id)


def is_contraction(ctx: Context, idx: int) -> bool:
    """Whether a word spelled like an articulated preposition is one: not dai after a pronoun or non (me lo
    dai) or on its own (Dai!), where it is dare."""
    if ctx.raw[idx][0].lower() != "dai":
        return True
    before = ctx.raw[idx - 1][0].lower() if idx else ""
    ends = idx + 1 == len(ctx.raw) or ctx.raw[idx + 1][3] == "p"
    return not ends and before not in CLITICS | INDIRECT | {"non", "tu", "glielo", "gliela", "gliene"}


def _finite(tags: set[str]) -> bool:
    return any(t.split(".")[0] in ("ind", "sub", "cond", "imp") and t != "imp.neg.2s" for t in tags)


def form_tag(ctx: Context, rows: list[Row], lemma_id: str, idx: int, meta: list[dict], fallback: str) -> str:
    """Which of a verb's forms that are spelled alike this is."""
    tags = {r[1] for r in rows if r[0] == lemma_id and r[1]}
    if len(tags) < 2:
        return fallback or next(iter(tags), "")
    if fallback == "part.pass":
        return fallback
    if "sub.impf.2s" in tags:
        tags.discard("ind.prem.2s")  # avessi: the dictionary also gives it as avesti's spelling
    raw = ctx.raw
    glosses = {w for _, g, _ in ctx.lex.senses(lemma_id) for w in _gloss_words(g)}
    command = bool(glosses & {v for c in ctx.commands for v in (c, *(_variants(c) if len(c) > 4 else ()))
                              if c in glosses})
    if "inf.pres" in tags:
        before = idx - 1
        while before > 0 and raw[before][0].lower() in CLITICS:  # non ti preoccupare
            before -= 1
        after_non = before >= 0 and raw[before][0].lower() == "non"
        return "imp.neg.2s" if after_non and command and ctx.negated and "imp.neg.2s" in tags else "inf.pres"
    start = idx
    while start > 0 and raw[start - 1][3] != "p":
        start -= 1
    clause = [raw[i][0].lower() for i in range(start, idx)]
    end = next((r[0] for r in raw[idx:] if r[0] in (".", "!", "?")), "")
    if start == idx and end == "!" and "ind.pres.2s" in tags and not ctx.forms & {"you", "ll", "re"}:
        command = True  # Prendi un caffè! is a command whatever verb the translation has ("Have a coffee!")
    subject = next((SUBJECTS[w] for w in reversed(clause) if w in SUBJECTS), None)
    wants_subjunctive = _wants_subjunctive(raw, meta, idx)

    def order(tag: str) -> tuple:
        mood, _, rest = tag.partition(".")
        person = rest.rpartition(".")[2]
        if mood == "imp":
            if person == "3s" and "imp.pres.2s" in tags:
                return (3, 0, 9, tag)  # Lei's own imperative (senta) isn't spelled like tu's
            m = -1 if (ctx.lets if person == "1p" else command and person in ("2s", "2p", "3s")) else 3
        elif mood == "sub":
            m = 0 if wants_subjunctive else 1.5
        else:
            m = 1
        if subject:
            p = -1 if person == subject else PERSON_ORDER.get(person, 9)
        elif {"ind.pres.1s", "ind.pres.3p"} <= tags:  # sono
            p = -1 if (person == "1s") == ("i" in ctx.forms and "there" not in ctx.forms) else 0
        else:
            p = PERSON_ORDER.get(person, 9)
        return (m, 0 if rest.startswith("pres") else 1, p, tag)

    return min(tags, key=order)


def _wants_subjunctive(raw: list[tuple[str, int, int, str]], meta: list[dict], idx: int) -> bool:
    for i in range(idx - 1, 0, -1):
        if raw[i][3] == "p":
            return False
        if raw[i][0].lower() == "che":
            before = meta[i - 1]
            return before.get("headword") in SUBJUNCTIVE_VERBS or (
                before.get("pos") in ("adj", "adv") and any(m.get("headword") == "essere" for m in meta[max(0, i - 3):i - 1]))
    return False


def sense(ctx: Context, lemma_id: str) -> str | None:
    """The sense of a lemma that the translation says, else its first. At least half the words of a gloss,
    or of one of its synonyms, must be in the translation, so that "at my place" doesn't make casa a "place
    of religious gathering". A function word's gloss is also compared with the translation's function words
    (how, there, before)."""
    senses = ctx.lex.senses(lemma_id)
    if not senses or lemma_id.split(":")[1] in GENERAL_VERBS or lemma_id == "it:non:adv":
        return ctx.lex.first_sense(lemma_id)
    if lemma_id == "it:dovere:v" and "owe" not in ctx.words:
        return packs.sense_matching(ctx.lex, lemma_id, "to have to") or ctx.lex.first_sense(lemma_id)
    if lemma_id == "it:buono:adj" and "good" not in ctx.words:  # Buone feste isn't "righteous, moral"
        return packs.sense_matching(ctx.lex, lemma_id, "good, nice") or ctx.lex.first_sense(lemma_id)
    usable = [x for x in senses if not _marginal(x[2]) and not _USAGE_NOTE.search(x[1])] or senses

    def share(gloss: str) -> float:
        parts = [p for p in re.split(r"[,;/]", re.sub(r"\([^()]*\)|\[[^\]]*\]", " ", gloss)) if _gloss_words(p)]
        return max((_overlap(p, ctx.words) / len(set(_gloss_words(p))) for p in parts), default=0.0)

    best = max(usable, key=lambda x: share(x[1]))  # the first of equals
    if share(best[1]) >= 0.5:
        return best[0]
    if lemma_id.split(":")[2] not in ("v", "n", "adj", "propn"):
        for sid, gloss, _ in usable:
            words = set(re.findall(r"[a-z]+", re.sub(r"\([^)]*\)", " ", gloss.lower())))
            if words & (ctx.forms - {"the", "a", "of", "to"}):
                return sid
    return usable[0][0]


def function_word(ctx: Context, idx: int, meta: list[dict]) -> tuple[str, str] | None:
    """(headword, part of speech) of che, perché, molto and others where the sentence shows they aren't what the
    table of function words says."""
    lower = ctx.raw[idx][0].lower()
    following = ctx.raw[idx + 1][0].lower() if idx + 1 < len(ctx.raw) else ""
    if lower == "che" and idx and (meta[idx - 1].get("pos") == "n" or (
            ctx.raw[idx - 1][0] == "," and idx > 1 and meta[idx - 2].get("pos") == "n")):
        return ("che", "pron")  # a relative clause: canzoni che conoscevano
    if lower == "che" and ctx.question and (idx == 0 or ctx.raw[idx - 1][3] == "p"):
        return ("che", "pron")
    if lower == "che" and idx and ctx.raw[idx - 1][0].lower() in BEFORE_QUESTION:
        return ("che", "pron")  # a che ora
    if lower == "se" and following in CLITICS and not ctx.forms & {"if", "whether"}:
        return ("si", "pron")  # se ne sono andati
    if lower == "perché" and ctx.question and "why" in ctx.forms:
        return ("perché", "adv")
    if lower in ("ci", "c'") and (ctx.forms & {"there", "here"} or _is_there(ctx, idx)):
        return ("ci", "adv")
    if lower in ("tutto", "tutta", "tutti", "tutte") and ctx.possible(idx + 1) & {"art"}:
        return ("tutto", "det")
    if lower in ("uno", "una") and "one" in ctx.forms and not ctx.possible(idx + 1) & {"n", "propn"} - (
            {"n"} if ctx.raw[idx + 1:] and ctx.raw[idx + 1][0].lower() in ("solo", "sola") else set()):
        return ("uno", "num")  # uno degli studenti, uno per ogni mese
    if lower in ("molto", "troppo") and ctx.possible(idx + 1) & {"adj", "adv"} and (
            not ctx.possible(idx + 1) & {"n"} or (  # dolce and grande are nouns too
                "very" in ctx.forms if lower == "molto" else "too" in ctx.forms and not ctx.forms & {"much", "many"})):
        return (lower, "adv")  # molto dolce, troppo grande
    if lower == "fino" and (ctx.possible(idx + 1) & {"contr"} or following in ("a", "ad", "da", "in")):
        return ("fino", "prep")
    if lower == "più" and "non" in {t.lower() for t, *_ in ctx.raw[:idx]} and "anymore" in ctx.translation:
        return ("più", "adv")
    if lower == "loro" and "their" in ctx.forms and ctx.possible(idx + 1) & {"n", "adj"}:
        return ("loro", "det")
    return None


def _is_there(ctx: Context, idx: int) -> bool:
    """c'è, ci sono, c'erano: a third person of essere right after ci."""
    following = ctx.raw[idx + 1][0] if idx + 1 < len(ctx.raw) else ""
    return following.lower() == "è" or any(r[3] == "essere" and r[1].endswith((".3s", ".3p"))
                                           for r in ctx.lex.candidates(following))
