"""Text packs: parse authored sources, tokenise, link tokens to the content DB, validate, write.

Source format (content/it/texts/<collection>/<nn>-<slug>.md):

    # Il treno per Bologna
    level: B1
    collection: racconti-brevi
    order: 3
    topics: family, travel
    speakers: Madre f

    Quando eravamo ragazzi, andavamo ogni estate dai nonni. || When we were kids, ...
    L'anno in cui compii sedici anni, però, mio padre decise ... || The year I turned ...
    @unit saremmo andati | grammar=future-in-the-past | gloss=we would go | note=Future in the past: ...
    @gloss compii = turned (an age)

    > Madre: «Hai portato i panini?» || "Did you bring the sandwiches?"

    ?? Dove andavano ogni estate? || Where did they go every summer? @s1
    - Al mare || To the seaside
    * Dai nonni || To their grandparents'
    ?? La madre era d'accordo? || Did the mother agree? @s4 = no

German sources live in content/de/texts/ and are linked by packs_de.py; their text IDs and grammar
slugs get the de: prefix (HANDOFF.md 6.5), so a source never writes it.

One line is one sentence, written as Italian || English. Consecutive lines form a prose block and a
blank line ends it. A line starting with "> Speaker:" is its own dialogue block. "speakers:" gives each
speaker's gender, m or f, so that text to speech reads the line in a matching voice. A word can carry a
hint for the linker: la{pron}, estate{estate:n}; in German also a case, Frau{acc} or Haus{dat.ns}.
After an =, a hint picks the word's sense by words from its gloss, alone or after a lemma hint:
Kurs{=class}, Platz{Platz:n=seat}. Hints are removed from the text.

`@fn` names what a sentence does, from the language's functions.yaml (functions.py), and `@accept` adds
more ways to say it for the Say it strand's open answers, as a pattern with `(optional)` words and
`{a|b}` choices, such as `@accept {Volentieri|Con piacere}!`. The sentence itself always counts, and
the build checks that every pattern parses (patterns.py).
"""

from __future__ import annotations

import datetime as _dt
import json
import os
import re
import sqlite3
from collections import Counter
from dataclasses import dataclass, field

from . import drills as drillgen
from . import grammar
from . import patterns, releases, sentence_ids
from .normalize import apostrophes, nfc, utf16_len, utf16_slice

# --- linguistic tables --------------------------------------------------------------------

# Articulated prepositions: surface -> (preposition, article, gender-number of the article)
_ART = {"il": "ms", "lo": "ms", "l'": "s", "la": "fs", "i": "mp", "gli": "mp", "le": "fp"}
_PREP_STEMS = {"a": "a", "da": "da", "di": "de", "in": "ne", "su": "su"}
CONTRACTIONS: dict[str, tuple[str, str, str]] = {}
for _prep, _stem in _PREP_STEMS.items():
    for _art, _gn in _ART.items():
        if _art == "il":
            _surface = {"a": "al", "da": "dal", "di": "del", "in": "nel", "su": "sul"}[_prep]
        elif _art == "i":
            _surface = {"a": "ai", "da": "dai", "di": "dei", "in": "nei", "su": "sui"}[_prep]
        elif _art == "l'":
            _surface = {"a": "all'", "da": "dall'", "di": "dell'", "in": "nell'", "su": "sull'"}[_prep]
        else:
            _surface = {"a": "a", "da": "da", "di": "de", "in": "ne", "su": "su"}[_prep] + ("" if _art == "gli" else "l") + _art
        CONTRACTIONS[_surface] = (_prep, _art, _gn)
CONTRACTIONS["col"] = ("con", "il", "ms")
CONTRACTIONS["coi"] = ("con", "i", "mp")

# Function words the dictionary can't disambiguate reliably: surface -> (lemma headword, pos, extra)
FUNCTION: dict[str, tuple[str, str, dict]] = {
    "il": ("il", "art", {"gn": "ms"}), "lo": ("il", "art", {"gn": "ms"}), "la": ("il", "art", {"gn": "fs"}),
    "l'": ("il", "art", {}), "i": ("il", "art", {"gn": "mp"}), "gli": ("il", "art", {"gn": "mp"}),
    "le": ("il", "art", {"gn": "fp"}), "un": ("uno", "art", {"gn": "ms"}), "uno": ("uno", "art", {"gn": "ms"}),
    "una": ("uno", "art", {"gn": "fs"}), "un'": ("uno", "art", {"gn": "fs"}),
    "di": ("di", "prep", {}), "d'": ("di", "prep", {}), "a": ("a", "prep", {}), "ad": ("a", "prep", {}),
    "da": ("da", "prep", {}), "in": ("in", "prep", {}), "con": ("con", "prep", {}), "su": ("su", "prep", {}),
    "per": ("per", "prep", {}), "tra": ("tra", "prep", {}), "fra": ("fra", "prep", {}),
    "e": ("e", "conj", {}), "ed": ("e", "conj", {}), "o": ("o", "conj", {}), "ma": ("ma", "conj", {}),
    "che": ("che", "conj", {}), "se": ("se", "conj", {}), "perché": ("perché", "conj", {}),
    "quando": ("quando", "conj", {}), "come": ("come", "adv", {}), "mentre": ("mentre", "conj", {}),
    "non": ("non", "adv", {}), "io": ("io", "pron", {}), "tu": ("tu", "pron", {}), "lui": ("lui", "pron", {}),
    "lei": ("lei", "pron", {}), "noi": ("noi", "pron", {}), "voi": ("voi", "pron", {}),
    "loro": ("loro", "pron", {}), "chi": ("chi", "pron", {}), "mi": ("mi", "pron", {}), "ti": ("tu", "pron", {}), "te": ("te", "pron", {}), "si": ("si", "pron", {}),
    "ci": ("ci", "pron", {}), "c'": ("ci", "pron", {}), "vi": ("vi", "pron", {}), "ne": ("ne", "pron", {}),
    "po'": ("poco", "adv", {}), "è": ("essere", "v", {"form": "ind.pres.3s"}),
}

CCONJ = {"e", "ed", "o", "ma", "né", "oppure", "però"}
UPOS = {"v": "VERB", "n": "NOUN", "adj": "ADJ", "adv": "ADV", "prep": "ADP", "art": "DET", "det": "DET",
        "pron": "PRON", "num": "NUM", "intj": "INTJ", "propn": "PROPN", "phr": "X", "contr": "ADP"}
AUXILIARIES = {"essere", "avere"}
COMPARATIVES = {"più", "meno", "meglio", "peggio", "maggiore", "minore"}  # molto before them is much, not very
INTERVENING = {"già", "mai", "ancora", "sempre", "appena", "più", "anche", "proprio", "ben", "bene", "davvero",
               "poi", "subito", "spesso", "quasi", "tutto", "tutti"}
COMPOUND = {"ind.pres": "ind.pp", "ind.impf": "ind.tpp", "ind.prem": "ind.tpr", "ind.fut": "ind.futa",
            "sub.pres": "sub.pass", "sub.impf": "sub.tpp", "cond.pres": "cond.pass"}
COMPOUND_TOPIC = {"ind.pp": "passato-prossimo", "ind.tpp": "trapassato-prossimo", "cond.pass": "condizionale-passato",
                  "ind.futa": "futuro-anteriore", "sub.pass": "congiuntivo-passato"}

_TOKEN_RE = re.compile(
    r"(?P<el>[^\W\d_]+')(?![^\W\d_])|(?P<el2>[^\W\d_]+')(?=[^\W\d_])|(?P<w>[^\W\d_]+(?:-[^\W\d_]+)*)"
    r"|(?P<n>\d+(?:[.,:]\d+)*)|(?P<p>[^\s\w])"
)
_HINT_RE = re.compile(r"\{([^{}]*)\}")


class PackError(ValueError):
    pass


NO_MATCH = "no dictionary match for"  # the linker warning that a word has no entry


# --- source parsing ----------------------------------------------------------------------

@dataclass
class SourceSentence:
    text: str
    translation: str
    hints: dict[int, str] = field(default_factory=dict)  # char offset of the hinted word -> hint
    units: list[dict] = field(default_factory=list)
    glosses: dict[str, str] = field(default_factory=dict)
    functions: list[str] = field(default_factory=list)  # @fn: what the sentence does (functions.yaml)
    accept: list[str] = field(default_factory=list)     # @accept: other ways to say it, as patterns
    senses: dict[int, str] = field(default_factory=dict)  # char offset of the word -> words from its sense's gloss

    def __post_init__(self) -> None:
        # Kurs{=class}, Platz{Platz:n=seat}: what follows = picks the sense; what comes before is the lemma hint.
        for offset, hint in list(self.hints.items()):
            if "=" not in hint:
                continue
            lemma_hint, sense = (x.strip() for x in hint.split("=", 1))
            self.senses[offset] = sense
            if lemma_hint:
                self.hints[offset] = lemma_hint
            else:
                del self.hints[offset]


@dataclass
class SourceBlock:
    type: str
    speaker: str | None
    sentences: list[SourceSentence] = field(default_factory=list)


@dataclass
class SourceText:
    id: str
    title: str
    level: str
    collection: str
    order: int
    topics: list[str]
    blocks: list[SourceBlock]
    questions: list[dict]
    introduces: list[str] = field(default_factory=list)
    meta: dict[str, str] = field(default_factory=dict)
    speakers: dict[str, str] = field(default_factory=dict)  # dialogue speaker -> gender, "m" or "f"
    language: str = "it"

    @property
    def file_name(self) -> str:
        """The text's file in its pack: its ID without the language prefix (de:alltag-01 -> alltag-01.json)."""
        return f"texts/{self.id.split(':')[-1]}.json"

    @property
    def status(self) -> str:
        """brief (no text yet), draft (not reviewed by a native speaker) or reviewed."""
        return self.meta.get("status", "reviewed")

    def sentence_texts(self) -> list[str]:
        return [s.text for b in self.blocks for s in b.sentences]


def _strip_hints(text: str) -> tuple[str, dict[int, str]]:
    hints: dict[int, str] = {}
    out = []
    pos = 0
    for m in _HINT_RE.finditer(text):
        out.append(text[pos:m.start()])
        offset = sum(len(x) for x in out)
        hints[offset] = m.group(1)  # offset = end of the hinted word in the clean text
        pos = m.end()
    out.append(text[pos:])
    return "".join(out), hints


GENDERS = ("m", "f")


def parse_speakers(value: str, where: str) -> dict[str, str]:
    """'Marta f, Barista m' -> {"Marta": "f", "Barista": "m"}."""
    speakers: dict[str, str] = {}
    for item in (x.strip() for x in value.split(",")):
        if not item:
            continue
        name, _, gender = item.rpartition(" ")
        if not name.strip() or gender not in GENDERS:
            raise PackError(f"{where}: speakers must look like 'Marta f, Barista m', got {item!r}")
        if name.strip() in speakers:
            raise PackError(f"{where}: speakers names {name.strip()!r} twice")
        speakers[name.strip()] = gender
    return speakers


def language_of(path: str) -> str:
    """The language a source is in, from its folder (content/<lang>/texts/…); Italian otherwise."""
    parts = os.path.abspath(path).split(os.sep)
    for i in range(len(parts) - 2):
        if parts[i] == "content" and parts[i + 2] == "texts" and parts[i + 1] in ("it", "de"):
            return parts[i + 1]
    return "it"


def parse_source(path: str, language: str | None = None) -> SourceText:
    language = language or language_of(path)
    prefix = grammar.id_prefix(language)
    text_id = prefix + os.path.splitext(os.path.basename(path))[0]
    with open(path, encoding="utf-8") as fh:
        lines = [nfc(apostrophes(l.rstrip("\n"))) for l in fh]
    if not lines or not lines[0].startswith("# "):
        raise PackError(f"{path}: first line must be '# Title'")
    title = lines[0][2:].strip()
    meta: dict[str, str] = {}
    i = 1
    while i < len(lines) and lines[i].strip():
        key, _, value = lines[i].partition(":")
        meta[key.strip()] = value.strip()
        i += 1
    for key in ("level", "collection", "order"):
        if key not in meta:
            raise PackError(f"{path}: missing '{key}:'")

    blocks: list[SourceBlock] = []
    questions: list[dict] = []
    current: SourceBlock | None = None
    last_sentence: SourceSentence | None = None
    question: dict | None = None

    def sentence_from(raw: str, where: str) -> SourceSentence:
        if "||" not in raw:
            raise PackError(f"{where}: sentence without '|| translation': {raw!r}")
        it, en = (x.strip() for x in raw.split("||", 1))
        clean, hints = _strip_hints(it)
        return SourceSentence(text=clean, translation=en, hints=hints)

    for n, line in enumerate(lines[i:], start=i + 1):
        where = f"{path}:{n}"
        stripped = line.strip()
        if not stripped:
            current = None
            continue
        if stripped.startswith("??"):
            current = None
            body = stripped[2:].strip()
            m = re.match(r"(.+?)\|\|(.+?)@(\S+)(?:\s*=\s*(\S+))?\s*$", body)
            if not m:
                raise PackError(f"{where}: question must be '?? prompt || English @sN [= yes|no|notStated]'")
            prompt, prompt_en, refs, value = (x.strip() if x else x for x in m.groups())
            question = {"id": f"q{len(questions) + 1}", "prompt": prompt, "promptEN": prompt_en,
                        "answerSentences": refs.split(",")}
            if value:
                if value not in ("yes", "no", "notStated"):
                    raise PackError(f"{where}: answer must be yes, no or notStated")
                question.update({"type": "yesNoNotStated", "answer": value})
            else:
                question.update({"type": "choice", "options": [], "optionsEN": [], "answer": None})
            questions.append(question)
            continue
        if stripped[:2] in ("- ", "* ") and question is not None and question["type"] == "choice":
            it, _, en = stripped[2:].partition("||")
            if stripped.startswith("* "):
                question["answer"] = len(question["options"])
            question["options"].append(it.strip())
            question["optionsEN"].append(en.strip())
            continue
        question = None
        if stripped.startswith("@"):
            if last_sentence is None:
                raise PackError(f"{where}: annotation before any sentence")
            kind, _, rest = stripped[1:].partition(" ")
            if kind == "unit":
                fields = [f.strip() for f in rest.split("|")]
                unit = {"surface": fields[0]}
                for f in fields[1:]:
                    key, _, value = f.partition("=")
                    unit[key.strip()] = value.strip()
                if "grammar" in unit:
                    unit["grammar"] = [prefix + g.strip() for g in unit["grammar"].split(",") if g.strip()]
                last_sentence.units.append(unit)
            elif kind == "gloss":
                word, _, gloss = rest.partition("=")
                last_sentence.glosses[word.strip()] = gloss.strip()
            elif kind == "fn":
                last_sentence.functions += [prefix + f.strip() for f in rest.split(",") if f.strip()]
            elif kind == "accept":
                if not rest.strip():
                    raise PackError(f"{where}: @accept needs a pattern")
                try:
                    patterns.expand(rest.strip())
                except patterns.PatternError as e:
                    raise PackError(f"{where}: @accept {rest.strip()!r}: {e}") from None
                last_sentence.accept.append(rest.strip())
            else:
                raise PackError(f"{where}: unknown annotation @{kind}")
            continue
        if stripped.startswith(">"):
            speaker, _, rest = stripped[1:].partition(":")
            block = SourceBlock(type="dialogue", speaker=speaker.strip())
            last_sentence = sentence_from(rest.strip(), where)
            block.sentences.append(last_sentence)
            blocks.append(block)
            current = None
            continue
        if current is None:
            current = SourceBlock(type=meta.get("type", "prose"), speaker=None)
            blocks.append(current)
        last_sentence = sentence_from(stripped, where)
        current.sentences.append(last_sentence)

    for q in questions:
        if q["type"] == "choice" and (q["answer"] is None or len(q["options"]) < 2):
            raise PackError(f"{path}: question {q['id']} needs options and one marked with '*'")
    return SourceText(
        id=text_id, title=title, level=meta["level"], collection=meta["collection"], order=int(meta["order"]),
        topics=[t.strip() for t in meta.get("topics", "").split(",") if t.strip()], blocks=blocks,
        questions=questions, introduces=[prefix + t.strip() for t in meta.get("introduces", "").split(",") if t.strip()],
        meta=meta, language=language, speakers=parse_speakers(meta.get("speakers", ""), path),
    )


# --- linking ----------------------------------------------------------------------------

class Lexicon:
    """Read access to the content DB for the linker."""

    def __init__(self, conn: sqlite3.Connection):
        self.conn = conn
        self._sense: dict[str, str | None] = {}
        self._senses: dict[str, list[tuple[str, str, str]]] = {}

    def lemma(self, headword: str, pos: str) -> str | None:
        row = self.conn.execute(
            "SELECT id FROM lemma WHERE headword = ? AND pos = ? AND retired = 0 ORDER BY length(id) LIMIT 1",
            (headword, pos)).fetchone()
        return row[0] if row else None

    def senses(self, lemma_id: str) -> list[tuple[str, str, str]]:
        """(sense ID, gloss, tags) of a lemma's senses, in order."""
        if lemma_id not in self._senses:
            self._senses[lemma_id] = self.conn.execute(
                "SELECT id, gloss, tags FROM sense WHERE lemma_id = ? AND retired = 0 ORDER BY ord", (lemma_id,)).fetchall()
        return self._senses[lemma_id]

    def first_sense(self, lemma_id: str) -> str | None:
        if lemma_id not in self._sense:
            row = self.conn.execute(
                "SELECT id FROM sense WHERE lemma_id = ? AND retired = 0 ORDER BY ord LIMIT 1", (lemma_id,)).fetchone()
            self._sense[lemma_id] = row[0] if row else None
        return self._sense[lemma_id]

    def auxiliary(self, lemma_id: str) -> str | None:
        row = self.conn.execute("SELECT auxiliary FROM lemma WHERE id = ?", (lemma_id,)).fetchone()
        return row[0] if row else None

    def candidates(self, form: str) -> list[tuple[str, str, str, str]]:
        """(lemma_id, tag, pos, headword) for a surface form, exact case first, then lowercase."""
        rows = self.conn.execute(
            "SELECT f.lemma_id, f.tag, l.pos, l.headword FROM form f JOIN lemma l ON l.id = f.lemma_id "
            "WHERE f.form = ? AND l.retired = 0", (form,)).fetchall()
        if not rows and form != form.lower():
            rows = self.conn.execute(
                "SELECT f.lemma_id, f.tag, l.pos, l.headword FROM form f JOIN lemma l ON l.id = f.lemma_id "
                "WHERE f.form = ? AND l.retired = 0", (form.lower(),)).fetchall()
        return rows

    def exists(self, lemma_id: str) -> bool:
        return self.conn.execute("SELECT 1 FROM lemma WHERE id = ?", (lemma_id,)).fetchone() is not None


_POS_ORDER = {"v": 0, "n": 1, "adj": 2, "adv": 3, "pron": 4, "prep": 5, "conj": 6, "det": 7, "art": 8,
              "num": 9, "intj": 10, "propn": 11, "phr": 12, "contr": 13}


def tokenize(text: str) -> list[tuple[str, int, int, str]]:
    """(token, start, end, kind) in code points; kind is el (elided), w, n or p."""
    out = []
    for m in _TOKEN_RE.finditer(text):
        kind = m.lastgroup or "p"
        if kind == "el2":
            kind = "el"
        out.append((m.group(0), m.start(), m.end(), kind))
    return out


def _lemma_for_hint(lex: Lexicon, hint: str, surface: str) -> tuple[str | None, str | None]:
    if ":" in hint:
        headword, pos = hint.split(":", 1)
        return lex.lemma(headword, pos), pos
    for lemma_id, tag, pos, _ in lex.candidates(surface):
        if pos == hint:
            return lemma_id, pos
    return None, hint


def _matches(lex: Lexicon, lemma_id: str, words: str) -> list[tuple[bool, bool, int, str]]:
    """The senses of a lemma whose gloss has these words, each with its place in the order they're picked."""
    pattern = re.compile(r"(?<!\w)" + re.escape(words.lower()))
    return sorted((not gloss.lower().startswith(words.lower()), "colloquial" in tags.split(), n, sid)
                  for n, (sid, gloss, tags) in enumerate(lex.senses(lemma_id)) if pattern.search(gloss.lower()))


def is_es_gibt(tokens: list[dict], i: int) -> bool:
    """Whether a form of geben is es gibt, there is: es next to it, and no one before it who gives (er gibt es mir)."""
    if tokens[i].get("lemmaID") != "de:geben:v" or not tokens[i].get("form", "").endswith(".3s"):
        return False
    before = tokens[i - 1] if i else {"t": ""}
    if before["t"].lower() == "es":
        return True
    giver = before.get("case") == "nom" or i == 1 and before.get("pos") == "PROPN"
    given_to = i + 2 < len(tokens) and tokens[i + 2].get("case") == "dat"  # Oma gibt es ihm
    return i + 1 < len(tokens) and tokens[i + 1]["t"].lower() == "es" and not giver and not given_to


def sense_matching(lex: Lexicon, lemma_id: str, words: str) -> str | None:
    """The sense of a lemma whose gloss has these words, ignoring case: Kurs{=class} picks "course
    (learning program), class". A gloss that starts with them goes before one that has them later, and
    any sense before a colloquial one."""
    found = _matches(lex, lemma_id, words)
    return found[0][3] if found else None


def homographs(lex: Lexicon, lemma_id: str) -> list[str]:
    """A lemma and the others with its headword and part of speech (die Band, das Band), itself first."""
    rows = lex.conn.execute("SELECT b.id FROM lemma a JOIN lemma b ON b.headword = a.headword AND b.pos = a.pos "
                            "WHERE a.id = ? AND b.retired = 0 ORDER BY length(b.id), b.id", (lemma_id,)).fetchall()
    return [lemma_id] + [r[0] for r in rows if r[0] != lemma_id]


def hinted_sense(lex: Lexicon, lemma_id: str, words: str) -> tuple[str, str] | None:
    """(lemma ID, sense ID) of the sense a hint names, on the lemma or one of its homographs."""
    found = [(m[:2], n, other, m[3]) for n, other in enumerate(homographs(lex, lemma_id))
             for m in _matches(lex, other, words)[:1]]
    return min(found)[2:] if found else None


def apply_sense_hints(lex: Lexicon, sentence: SourceSentence, tokens: list[dict], units: list[dict],
                      warnings: list[str]) -> None:
    """Sets the sense a hint picks (Kurs{=class}) on its token, and on the unit the token belongs to. The
    sense can be a homograph's (Band{=modern music}), which then becomes the lemma."""
    for offset, words in sentence.senses.items():
        end = utf16_len(sentence.text[:offset])
        idx = next((i for i, t in enumerate(tokens) if t["r"][0] + t["r"][1] == end), None)
        if idx is None:
            warnings.append(f"sense hint {words!r} is not on a word")
            continue
        unit = next((u for u in units if idx in u["tokens"] and u.get("lemmaID")), None)
        linked = (unit or {}).get("lemmaID") or tokens[idx].get("lemmaID")
        found = hinted_sense(lex, linked, words) if linked else None
        if found is None:
            glosses = "; ".join(g for _, g, _ in lex.senses(linked)) if linked else "no lemma"
            warnings.append(f"sense hint {words!r} on {tokens[idx]['t']!r} matches no sense of {linked} ({glosses})")
            continue
        lemma_id, sid = found
        if unit is not None:
            unit.update({"lemmaID": lemma_id, "senseID": sid})
            for i in unit["tokens"]:
                if tokens[i].get("lemmaID") == linked:
                    tokens[i].update({"lemmaID": lemma_id, "senseID": sid})
        else:
            tokens[idx].update({"lemmaID": lemma_id, "senseID": sid})


def link_sentence(lex: Lexicon, sentence: SourceSentence) -> tuple[list[dict], list[dict], list[str]]:
    """Tokens, units and warnings for one Italian sentence. packs_it.py picks each word's entry, form and sense."""
    from . import packs_it

    raw = tokenize(sentence.text)
    tokens: list[dict] = []
    meta: list[dict] = []  # per token: lemma pos and tag for the unit pass
    warnings: list[str] = []
    ctx = packs_it.Context(lex, raw, sentence.translation)
    for idx, (surface, start, end, kind) in enumerate(raw):
        tok: dict = {"t": surface, "r": [utf16_len(sentence.text[:start]), utf16_len(surface)]}
        info = {"pos": None, "tag": "", "lemma": None}
        lower = surface.lower()
        hint = sentence.hints.get(end)
        sentence_start = idx == 0 or raw[idx - 1][0] in (".", "!", "?", "«", "\"", "—", ":")
        if kind == "p":
            tok["pos"] = "PUNCT"
            tokens.append(tok)
            meta.append(info)
            continue
        if kind == "n":
            tok["pos"] = "NUM"
            tokens.append(tok)
            meta.append({"pos": "num", "tag": "", "lemma": None})
            continue
        if hint:
            lemma_id, pos = _lemma_for_hint(lex, hint, surface)
            if lemma_id:
                tok.update({"pos": UPOS.get(pos or "", "X"), "lemmaID": lemma_id})
                sid = packs_it.sense(ctx, lemma_id)
                if sid:
                    tok["senseID"] = sid
                info = {"pos": pos, "tag": "", "lemma": lemma_id, "headword": hint.split(":")[0] if ":" in hint else None}
                rows = [c for c in lex.candidates(surface) if c[0] == lemma_id and c[1]]
                if rows:
                    info["tag"] = packs_it.form_tag(ctx, rows, lemma_id, idx, meta, rows[0][1]) if pos == "v" else rows[0][1]
                    _apply_tag(tok, info["tag"], pos)
            else:
                warnings.append(f"hint {hint!r} on {surface!r} did not resolve")
        elif lower in CONTRACTIONS and packs_it.is_contraction(ctx, idx):
            prep, art, gn = CONTRACTIONS[lower]
            parts = []
            p_id, a_id = lex.lemma(prep, "prep"), lex.lemma("il", "art")
            parts.append({"t": prep if lower[0] == surface[0] else prep.capitalize(), "pos": "ADP",
                          **({"lemmaID": p_id} if p_id else {})})
            art_part = {"t": art, "pos": "DET", **({"lemmaID": a_id} if a_id else {})}
            if len(gn) == 2:
                art_part["gn"] = gn
            parts.append(art_part)
            tok["parts"] = parts
            tok["grammar"] = ["preposition-contractions"]
            info = {"pos": "contr", "tag": "", "lemma": None}
        elif pronoun := packs_it.clitic(ctx, idx, meta):
            tok.update({"pos": "PRON", "lemmaID": pronoun})
            sid = packs_it.pronoun_sense(ctx, idx, meta, pronoun)
            if sid:
                tok["senseID"] = sid
            info = {"pos": "pron", "tag": "", "lemma": pronoun, "headword": pronoun.split(":")[1]}
        elif (word := packs_it.function_word(ctx, idx, meta)) or lower in FUNCTION:
            headword, pos, extra = FUNCTION.get(lower, (lower, "", {}))
            headword, pos = word or (headword, pos)
            lemma_id = lex.lemma(headword, pos)
            upos = UPOS.get(pos, "X")
            if pos == "conj":
                upos = "CCONJ" if lower in CCONJ else "SCONJ"
            if pos == "v" and headword in AUXILIARIES:
                upos = "AUX"
            tok["pos"] = upos
            if lemma_id:
                tok["lemmaID"] = lemma_id
                if pos not in ("art", "prep"):
                    sid = packs_it.sense(ctx, lemma_id)
                    if (headword, pos) == ("molto", "adv"):  # function_word finds it only before an adjective or adverb
                        following = ctx.raw[idx + 1][0].lower() if ctx.raw[idx + 1:] else ""  # molto più grande
                        sid = sense_matching(lex, lemma_id, "in expressions of comparison" if following in COMPARATIVES else
                                             "with adjectives or adverbs") or sid
                    if sid:
                        tok["senseID"] = sid
                about_it = lower == "ci" and "it" in ctx.forms and "us" not in ctx.forms  # ci credo: I believe it
                if pos == "pron" and lower in packs_it.PRONOUN_GLOSS and not about_it:
                    tok["gloss"] = packs_it.PRONOUN_GLOSS[lower]
            if "gn" in extra:
                tok["gn"] = extra["gn"]
            if "form" in extra:
                tok["form"] = extra["form"]
            info = {"pos": pos, "tag": extra.get("form", ""), "lemma": lemma_id, "headword": headword}
        else:
            rows = lex.candidates(surface)
            if kind == "el":  # quest'anno, dov'è
                for ending in "oae":
                    rows = rows or lex.candidates(surface[:-1] + ending)
            if surface != lower and (sentence_start or any(r[2] == "propn" for r in rows)) and surface not in ctx.names:
                rows = rows + [r for r in lex.candidates(lower) if r not in rows]  # Cosa is also cosa here
            choice = packs_it.choose(ctx, rows, idx, meta, sentence_start)
            if choice is None:
                if surface not in sentence.glosses:  # a word with a gloss has its help
                    warnings.append(f"{NO_MATCH} {surface!r}")
                tok["pos"] = "PROPN" if surface[:1].isupper() and not sentence_start else "X"
            else:
                lemma_id, tag, pos, headword = choice
                if pos == "v":
                    tag = packs_it.form_tag(ctx, rows, lemma_id, idx, meta, tag)
                    lemma_id, headword, tag = packs_it.without_clitic(lex, lemma_id, headword, tag)
                elif not tag:  # the headword's own row has no gender and number
                    tag = next((r[1] for r in rows if r[0] == lemma_id and r[1]), "")
                    if pos == "n" and tag.endswith("p") and lower == headword.lower() and _has_plural(lex, lemma_id, lower):
                        tag = ""  # signore is a man, though the dictionary lists it as signora's plural too
                upos = UPOS.get(pos, "X")
                if pos == "v" and headword in AUXILIARIES:
                    upos = "AUX"
                if pos == "conj":
                    upos = "CCONJ" if lower in CCONJ else "SCONJ"
                tok.update({"pos": upos, "lemmaID": lemma_id})
                sid = packs_it.sense(ctx, lemma_id)
                if sid:
                    tok["senseID"] = sid
                _apply_tag(tok, tag, pos)
                info = {"pos": pos, "tag": tag, "lemma": lemma_id, "headword": headword}
        plain = packs_it.PLAIN_GLOSS.get((info.get("headword"), info["pos"]))
        if plain:
            tok["gloss"] = plain
        if missing := packs_it.MISSING_SENSE.get((info.get("headword"), info["pos"])):
            if missing[0] & ctx.forms:
                tok["gloss"] = missing[1]
        if "parts" in tok:  # a tap on della shows its preposition's meaning
            if plain := packs_it.PLAIN_GLOSS.get((tok["parts"][0]["t"].lower(), "prep")):
                tok["gloss"] = plain
        gloss = sentence.glosses.get(surface)
        if gloss:
            tok["gloss"] = gloss
        tokens.append(tok)
        meta.append(info)

    units = _compound_units(lex, tokens, meta)
    units = _apply_manual_units(lex, sentence, tokens, units, warnings)
    apply_sense_hints(lex, sentence, tokens, units, warnings)
    return tokens, units, warnings


def _has_plural(lex: Lexicon, lemma_id: str, word: str) -> bool:
    """Whether a noun has a plural spelled differently from this word."""
    row = lex.conn.execute("SELECT plural FROM lemma WHERE id = ?", (lemma_id,)).fetchone()
    return bool(row and row[0] and row[0].lower() != word)


def _apply_tag(tok: dict, tag: str, pos: str | None) -> None:
    if not tag:
        return
    if pos == "v":
        tok["form"] = tag
    elif len(tag) == 2:
        tok["gn"] = tag


def _compound_units(lex: Lexicon, tokens: list[dict], meta: list[dict]) -> list[dict]:
    units: list[dict] = []
    for i, info in enumerate(meta):
        headword = info.get("headword")
        if info["pos"] != "v" or headword not in AUXILIARIES:
            continue
        prefix = ".".join(info["tag"].split(".")[:2]) if info["tag"] else ""
        if prefix not in COMPOUND:
            continue
        j = i + 1
        while j < len(tokens) and j <= i + 3 and tokens[j]["t"].lower() in INTERVENING:
            j += 1
        if j >= len(tokens) or meta[j]["pos"] != "v" or meta[j]["tag"] != "part.pass":
            continue
        person = info["tag"].split(".")[2] if info["tag"].count(".") == 2 else None
        if not person:
            continue
        participle_lemma = meta[j]["lemma"]
        # Every reflexive verb takes essere, whatever its plain verb takes: mi sono svegliata, si è rotto.
        reflexive = drillgen.is_reflexive(tokens, i, person)
        if headword == "essere" and not reflexive and participle_lemma and lex.auxiliary(participle_lemma) == "avere":
            continue  # passive, not a compound tense
        tag = f"{COMPOUND[prefix]}.{person}"
        # The app builds a verb's table with the dictionary's auxiliary, or avere. The tag names another.
        aux_of_verb = lex.auxiliary(participle_lemma) if participle_lemma else None
        if aux_of_verb == "both" or headword != (aux_of_verb or "avere"):
            tag += "+e" if headword == "essere" else "+a"
        surface = f"{tokens[i]['t']} {tokens[j]['t']}" if j == i + 1 else f"{tokens[i]['t']} … {tokens[j]['t']}"
        unit = {"tokens": [i, j], "surface": surface, "form": tag}
        if participle_lemma:
            unit["lemmaID"] = participle_lemma
            if tokens[j].get("senseID"):
                unit["senseID"] = tokens[j]["senseID"]
        if headword == "essere":
            ending = tokens[j]["t"][-1:].lower()
            agree = {"o": "ms", "a": "fs", "i": "mp", "e": "fp"}.get(ending)
            if agree:
                unit["agree"] = agree
        topic = COMPOUND_TOPIC.get(COMPOUND[prefix])
        if topic:
            unit["grammar"] = [topic]
        units.append(unit)
    return units


def _find_tokens(tokens: list[dict], surface: str) -> list[int] | None:
    """Indices of the tokens a unit names; '…' allows a gap."""
    # Tokenized like the sentence, so "l'avevo" is the two tokens "l'" and "avevo".
    pieces = [[t for t, _, _, _ in tokenize(p.strip())] for p in surface.split("…")]
    words = [t["t"] for t in tokens]
    for start in range(len(words)):
        idx: list[int] = []
        pos = start
        ok = True
        for n, piece in enumerate(pieces):
            if n > 0:
                while pos < len(words) and words[pos:pos + len(piece)] != piece:
                    pos += 1
            if words[pos:pos + len(piece)] != piece:
                ok = False
                break
            idx.extend(range(pos, pos + len(piece)))
            pos += len(piece)
        if ok:
            return idx
    return None


def _apply_manual_units(lex: Lexicon, sentence: SourceSentence, tokens: list[dict], units: list[dict],
                        warnings: list[str]) -> list[dict]:
    for manual in sentence.units:
        idx = _find_tokens(tokens, manual["surface"])
        if idx is None:
            warnings.append(f"@unit {manual['surface']!r} not found in sentence")
            continue
        target = next((u for u in units if set(u["tokens"]) == set(idx)), None)
        if target is None:
            units = [u for u in units if not set(u["tokens"]) & set(idx)]
            target = {"tokens": idx, "surface": manual["surface"]}
            verb = next((tokens[i] for i in reversed(idx) if tokens[i].get("pos") in ("VERB", "AUX")), None)
            if verb and verb.get("lemmaID"):
                target["lemmaID"] = verb["lemmaID"]
                if verb.get("senseID"):
                    target["senseID"] = verb["senseID"]
            units.append(target)
        if "lemma" in manual:
            headword, _, pos = manual["lemma"].partition(":")
            lemma_id = lex.lemma(headword, pos or "v")
            if lemma_id:
                target["lemmaID"] = lemma_id
                sid = lex.first_sense(lemma_id)
                if sid:
                    target["senseID"] = sid
            else:
                warnings.append(f"@unit lemma {manual['lemma']!r} not found")
        for key in ("form", "gloss", "note", "agree"):
            if key in manual:
                target[key] = manual[key]
        if "grammar" in manual:
            target["grammar"] = manual["grammar"]
    return sorted(units, key=lambda u: u["tokens"][0])


# --- building ----------------------------------------------------------------------------

def linker(language: str):
    """The function that analyzes a sentence of a language: tokens, units and warnings."""
    if language == "de":
        from . import packs_de
        return packs_de.link_sentence
    return link_sentence


def build_text(lex: Lexicon, src: SourceText,
               saved: list[sentence_ids.Saved] | None = None) -> tuple[dict, list[str]]:
    """A text as its pack holds it, and the linker's warnings. `saved` are the sentence IDs of its last
    release (sentence_ids.py); without them the sentences are numbered in order."""
    link = linker(src.language)
    warnings: list[str] = []
    blocks = []
    unvoiced: list[str] = []
    ids = iter(sentence_ids.assign(saved or [], src.sentence_texts()))
    for block in src.blocks:
        texts = [s.text for s in block.sentences]
        block_text = " ".join(texts)
        sentences = []
        offset = 0
        for s in block.sentences:
            sid = next(ids)
            tokens, units, w = link(lex, s)
            warnings.extend(f"{src.id} {sid}: {x}" for x in w)
            entry = {"id": sid, "r": [offset, utf16_len(s.text)], "text": s.text,
                     "translation": s.translation, "tokens": tokens}
            if units:
                entry["units"] = units
            if s.functions:
                entry["fn"] = s.functions
            if s.accept:
                entry["accept"] = s.accept  # read by the drill builder, then removed
            sentences.append(entry)
            offset += utf16_len(s.text) + 1
        b = {"type": block.type, "text": block_text, "sentences": sentences}
        if block.speaker:
            b["speaker"] = block.speaker
            if block.speaker in src.speakers:
                b["gender"] = src.speakers[block.speaker]
            elif block.speaker not in unvoiced:
                unvoiced.append(block.speaker)
        blocks.append(b)
    for speaker in unvoiced:
        warnings.append(f"{src.id}: speaker {speaker!r} has no gender in 'speakers:', so text to speech "
                        "can't match the voice")
    for speaker in src.speakers:
        if not any(b.speaker == speaker for b in src.blocks):
            warnings.append(f"{src.id}: 'speakers:' names {speaker!r}, who has no dialogue line")
    text = {"id": src.id, "title": src.title, "level": src.level, "collection": src.collection,
            "blocks": blocks, "questions": src.questions}
    return text, warnings


def unlinked_lines(lex: Lexicon, src: SourceText, lines: list[str]) -> list[str]:
    """The linker's warnings about words without an entry in lines that go with a text (talk.py). Words the
    text has too, such as its people's names, are left out: the text's own warnings cover them."""
    from . import packs_de
    link = packs_de.link_sentence if src.language == "de" else link_sentence
    covered = {f"{NO_MATCH} {t[0]!r}" for s in src.sentence_texts() for t in tokenize(s)}
    warnings = (w for line in lines for w in link(lex, SourceSentence(text=line, translation=""))[2] if NO_MATCH in w)
    return [w for w in dict.fromkeys(warnings) if w not in covered]


def text_lemmas(text: dict) -> Counter:
    counts: Counter = Counter()
    for block in text["blocks"]:
        for s in block["sentences"]:
            covered = set()
            for u in s.get("units", []):
                if u.get("lemmaID"):
                    counts[u["lemmaID"]] += 1
                    # The unit stands for the tokens linked to its own lemma (gegessen, rufe … an) and
                    # those with none; every other word still counts, wherever it stands (the auxiliary
                    # in "weil ich gegessen habe", si in "si è addormentata").
                    covered.update(i for i in u["tokens"]
                                   if s["tokens"][i].get("lemmaID") in (None, u["lemmaID"]))
            for i, tok in enumerate(s["tokens"]):
                if i in covered:
                    continue
                if tok.get("lemmaID"):
                    counts[tok["lemmaID"]] += 1
                for p in tok.get("parts", []):
                    if p.get("lemmaID"):
                        counts[p["lemmaID"]] += 1
    return counts


def word_count(text: dict) -> int:
    return sum(1 for b in text["blocks"] for s in b["sentences"] for t in s["tokens"] if t.get("pos") != "PUNCT")


def validate_text(text: dict, lex: Lexicon | None = None) -> list[str]:
    """Errors that must fail the build (HANDOFF.md 6.3)."""
    errors = []
    sentence_ids = set()
    for b in text["blocks"]:
        if nfc(b["text"]) != b["text"]:
            errors.append(f"{text['id']}: block text is not NFC")
        if b["type"] == "dialogue" and not b.get("speaker"):
            errors.append(f"{text['id']}: dialogue block without speaker")
        if b.get("gender") not in (None, *GENDERS):
            errors.append(f"{text['id']}: block gender {b['gender']!r} must be m or f")
        for s in b["sentences"]:
            sentence_ids.add(s["id"])
            if utf16_slice(b["text"], *s["r"]) != s["text"]:
                errors.append(f"{text['id']} {s['id']}: sentence range does not match its text")
            if s["text"] != s["text"].strip():
                errors.append(f"{text['id']} {s['id']}: leading or trailing whitespace")
            for tok in s["tokens"]:
                if utf16_slice(s["text"], *tok["r"]) != tok["t"]:
                    errors.append(f"{text['id']} {s['id']}: range of {tok['t']!r} does not match")
                if lex is not None and tok.get("lemmaID") and not lex.exists(tok["lemmaID"]):
                    errors.append(f"{text['id']} {s['id']}: unknown lemma {tok['lemmaID']}")
            used: set[int] = set()
            for u in s.get("units", []):
                if used & set(u["tokens"]):
                    errors.append(f"{text['id']} {s['id']}: overlapping units")
                used |= set(u["tokens"])
                if max(u["tokens"]) >= len(s["tokens"]):
                    errors.append(f"{text['id']} {s['id']}: unit token index out of range")
    for q in text.get("questions", []):
        for ref in q["answerSentences"]:
            if ref not in sentence_ids:
                errors.append(f"{text['id']} {q['id']}: answer sentence {ref} not in text")
    return errors


STATUSES = ("brief", "draft", "reviewed")
_DAY = r"(?:(\d\d)-(\d\d)|easter[+-]\d{1,3})"
WINDOW_RE = re.compile(rf"{_DAY}\.\.{_DAY}")
DATED_WINDOW_RE = re.compile(r"(\d{4}-\d\d-\d\d)\.\.(\d{4}-\d\d-\d\d)")
WINDOW_FORMS = "12-01..01-06, easter-60..easter-47 or, for one time only, 2027-03-01..2027-04-15"
_MONTH_DAYS = (31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)  # 02-29 is allowed


def window_valid(window: str) -> bool:
    """Whether a feature window has one of WINDOW_FORMS, with real days and, with years, in order."""
    if m := DATED_WINDOW_RE.fullmatch(window):
        try:
            return _dt.date.fromisoformat(m.group(1)) <= _dt.date.fromisoformat(m.group(2))
        except ValueError:
            return False
    m = WINDOW_RE.fullmatch(window)
    if not m:
        return False
    for month, day in (m.group(1, 2), m.group(3, 4)):
        if month is not None and not (1 <= int(month) <= 12 and 1 <= int(day) <= _MONTH_DAYS[int(month) - 1]):
            return False
    return True


def opening(text: dict) -> str:
    """The text's first sentence, which its cover shows."""
    return text["blocks"][0]["sentences"][0]["text"]


def speakers(text: dict) -> list[dict]:
    """The dialogue's speakers in order of first line, whose faces its cover shows."""
    found: dict[str, dict] = {}
    for block in text["blocks"]:
        if block["type"] == "dialogue" and block.get("speaker"):
            speaker = {"name": block["speaker"]}
            if "gender" in block:
                speaker["gender"] = block["gender"]
            found.setdefault(block["speaker"], speaker)
    return list(found.values())


FORMAT_VERSION = 2  # the manifest's
TEXT_FORMAT = 1     # a text file's; raise it for a text that needs something older apps can't show


def build_all(conn: sqlite3.Connection, source_dir: str, out_dir: str, topics: list | None = None,
              language: str = "it", known_ranks: dict[str, int] | None = None, inventory: dict | None = None,
              ids_dir: str | None = None, released_only: bool = False,
              reviewed_only: bool = False) -> tuple[list[str], list[str]]:
    """Build every pack under source_dir into out_dir/<collection>/. Returns (warnings, errors).

    Topics to talk about (talk.py) come from the talk folder next to source_dir.

    `language` is the packs' target language (HANDOFF.md 5.3), written into each manifest.

    With grammar topics, each text also gets its session's drills (drills.py, HANDOFF.md 3.9). The new
    words follow each level's `knownRank` (`known_ranks`, by default from the curriculum folder next to
    source_dir) and Say it follows the functions (`inventory`, by default functions.yaml next to it).

    Each collection's pack.yaml says which texts are released (releases.py). The others are built too,
    marked unreleased, unless `released_only`. That also makes it an error when a released text changed or
    went missing since its last release: its new sentences would ship with IDs nobody saved. Otherwise
    it's a warning, so that `make release` can record the change. `reviewed_only` makes a released draft an error, for the
    App Store. Sentence IDs come from `ids_dir`, by default the ids folder next to source_dir."""
    from . import curriculum, functions, talk

    content_dir = os.path.dirname(os.path.abspath(source_dir))
    plans = curriculum.load_plans(os.path.join(content_dir, "curriculum"))
    if known_ranks is None:
        known_ranks = {lvl: p.known_rank for lvl, p in plans.items()}
    if inventory is None:
        inventory = functions.load(os.path.join(content_dir, "functions.yaml"), language)
    if ids_dir is None:
        ids_dir = os.path.join(content_dir, "ids")
    saved_ids = sentence_ids.load(ids_dir)
    hashes = releases.load_hashes(ids_dir)
    release_lists: dict[str, releases.Pack] = {}
    sources: set[tuple[str, str]] = set()  # collection and ID of every text, briefs and unreleased ones too
    lex = Lexicon(conn)
    topic_info = {t.id: drillgen.TopicInfo(t.id, t.title, t.level, t.order, t.summary) for t in topics or []}
    warnings: list[str] = []
    errors: list[str] = []
    for name in sorted(os.listdir(source_dir)):
        try:
            release_lists[name] = releases.load(os.path.join(source_dir, name), language)
        except releases.ReleaseError as e:
            errors.append(str(e))
    try:
        talks = talk.load_all(os.path.join(content_dir, "talk"), language)
    except talk.TalkError as e:
        errors.append(str(e))
        talks = {}
    unused_talks = set(talks)
    stale = errors if released_only else warnings
    missing = {t: name for name, pack in release_lists.items() for t in pack.released()}
    collections: dict[str, list[tuple[SourceText, dict]]] = {}
    for root, _, files in os.walk(source_dir):
        for f in sorted(files):
            if not f.endswith(".md"):
                continue
            src = parse_source(os.path.join(root, f), language)
            sources.add((src.collection, src.id))
            if src.status not in STATUSES:
                errors.append(f"{src.id}: status {src.status!r} must be one of {', '.join(STATUSES)}")
            if src.meta.get("window") and not window_valid(src.meta["window"]):
                errors.append(f"{src.id}: window {src.meta['window']!r} must look like "
                              f"{WINDOW_FORMS}, with real days")
            if src.status == "brief":
                continue  # a brief has no text yet
            unused_talks.discard(src.id)
            is_released = missing.pop(src.id, None) == src.collection
            if released_only and not is_released:
                continue
            if is_released and reviewed_only and src.status != "reviewed":
                errors.append(f"{src.id}: is released, but no native speaker has reviewed it")
            if is_released and hashes.get(src.id) != releases.source_hash(os.path.join(root, f)):
                stale.append(f"{src.id}: changed since its last release (make release PACK={src.collection})")
            text, w = build_text(lex, src, saved_ids.get(src.id))
            warnings.extend(w)
            errors.extend(validate_text(text, lex))
            unknown = [t for t in src.introduces if topic_info and t not in topic_info]
            if unknown:
                errors.append(f"{src.id}: introduces unknown grammar topic {', '.join(unknown)}")
            unknown_fns = sorted({f for b in src.blocks for x in b.sentences for f in x.functions} - set(inventory))
            if unknown_fns:
                errors.append(f"{src.id}: @fn names unknown function {', '.join(unknown_fns)}")
            if topic_info:
                text["drills"] = drillgen.generate(text, src.introduces, topic_info, conn,
                                                   known_rank=known_ranks.get(src.level), inventory=inventory)
                errors.extend(drillgen.validate(text, text["drills"]))
            if src.id in talks:
                own = talks[src.id]
                if is_released and reviewed_only and own.status != "reviewed":
                    errors.append(f"{src.id}: no native speaker has reviewed what to talk about")
                if src.level in plans:
                    text["talk"] = own.pack_entry(plans[src.level].core_rank)
                else:
                    errors.append(f"{src.id}: has topics to talk about, but level {src.level} has no plan")
                warnings.extend(f"{src.id}: in what to talk about, {w}"
                                for w in unlinked_lines(lex, src, [line for t in own.topics for line in t.lines()]))
            collections.setdefault(src.collection, []).append((src, text))

    stale.extend(f"{name}: releases {text_id}, which has no text (make release PACK={name} drops it)"
                 for text_id, name in missing.items())

    errors.extend(f"{text_id}: has topics to talk about, but no text" for text_id in sorted(unused_talks))
    errors.extend(f"{name}: the feature {f.title!r} names {text_id}, which isn't a text of the collection"
                  for name, pack in release_lists.items() for f in pack.features
                  for text_id in f.texts if (name, text_id) not in sources)

    prefix = grammar.id_prefix(language)
    for collection, items in sorted(collections.items()):
        pack = release_lists.get(collection) or releases.Pack(collection, collection)
        released = pack.released()
        items.sort(key=lambda x: x[0].order)
        pack_dir = os.path.join(out_dir, collection)
        os.makedirs(os.path.join(pack_dir, "texts"), exist_ok=True)
        levels = sorted({src.level for src, _ in items})
        manifest = {"id": prefix + collection, "title": pack.title,
                    "level": levels[0] if len(levels) == 1 else "-".join([levels[0], levels[-1]]),
                    "formatVersion": FORMAT_VERSION, "version": pack.version, "language": language,
                    "translationLanguage": "en",
                    "releases": [{"version": r.version, "date": r.date, "note": r.note} for r in reversed(pack.releases)],
                    "texts": []}
        if pack.kind:
            manifest["kind"] = pack.kind
        built = {text["id"] for _, text in items}
        features = [{"title": f.title, "line": f.line, "texts": [t for t in f.texts if t in built]}
                    for f in pack.features]
        if features := [f for f in features if f["texts"]]:
            manifest["features"] = features
        for src, text in items:
            path = src.file_name
            with open(os.path.join(pack_dir, path), "w", encoding="utf-8") as fh:
                json.dump(text, fh, ensure_ascii=False, indent=1)
            counts = text_lemmas(text)
            uses = sorted({g for b in text["blocks"] for s in b["sentences"]
                           for x in s["tokens"] + s.get("units", []) for g in x.get("grammar", [])})
            manifest["texts"].append({
                "id": text["id"], "order": src.order, "title": text["title"], "level": text["level"], "file": path,
                "opening": opening(text),
                "format": TEXT_FORMAT, "words": word_count(text), "topics": src.topics,
                "grammar": {"introduces": src.introduces, "uses": uses},
                "lemmas": dict(sorted(counts.items())),
            })
            entry = manifest["texts"][-1]
            if people := speakers(text):
                entry["speakers"] = people
            if src.meta.get("window"):
                entry["window"] = src.meta["window"]
            if src.status == "draft":
                entry["status"] = "draft"
            if text["id"] in released:
                entry["since"] = released[text["id"]]  # without it, the text is unreleased
        with open(os.path.join(pack_dir, "manifest.json"), "w", encoding="utf-8") as fh:
            json.dump(manifest, fh, ensure_ascii=False, indent=1)
    return warnings, errors
