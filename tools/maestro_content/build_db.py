"""Build the bundled content database from kaikki (and optionally Morph-it!), for one language."""

from __future__ import annotations

import datetime as _dt
import os
import sqlite3
from collections import defaultdict
from dataclasses import dataclass
from typing import Iterable

from . import drills, drills_de, functions, grammar, kaikki, morphit
from .normalize import fold
from .registry import Registry, base_lemma_id, headword_key, sense_fingerprint

SCHEMA_VERSION = "1"


@dataclass
class BuildStats:
    lemmas: int = 0
    senses: int = 0
    forms: int = 0
    retired_senses: int = 0
    unlinked_form_of: int = 0
    ungendered_form_of: int = 0
    untagged_form_of: int = 0
    morphit_forms: int = 0


# Glosses that name a grammatical role rather than a meaning. Wiktionary lists some first (essere:
# "copula"), and the app shows a lemma's first sense as its gloss, so these go last.
LABEL_GLOSSES = {
    "copula", "copulative", "auxiliary", "auxiliary verb", "linking verb", "modal verb",
}


def is_label_gloss(gloss: str) -> bool:
    return fold(gloss).strip(" .;:()") in LABEL_GLOSSES


def display_order(senses: list[kaikki.Sense]) -> list[tuple[int, kaikki.Sense]]:
    """(ord, sense) in display order: Wiktionary's order, with label-only glosses moved last."""
    ranked = sorted(range(len(senses)), key=lambda i: (is_label_gloss(senses[i].gloss), i))
    return [(ord_, senses[i]) for ord_, i in enumerate(ranked)]


def create(path: str, schema_path: str) -> sqlite3.Connection:
    if os.path.exists(path):
        os.remove(path)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    conn = sqlite3.connect(path)
    with open(schema_path, encoding="utf-8") as fh:
        conn.executescript(fh.read())
    return conn


def build(
    conn: sqlite3.Connection,
    entries: list[kaikki.Entry],
    form_of: list[kaikki.FormOf],
    registry: Registry,
    morph: Iterable[morphit.MorphForm] = (),
    redirects: dict[str, str] | None = None,
    meta: dict[str, str] | None = None,
) -> BuildStats:
    stats = BuildStats()
    cur = conn.cursor()
    lang = registry.language

    def hw_key(headword: str, pos: str) -> str:
        return headword_key(headword, pos, lang)

    by_key: dict[tuple[str, str], list[str]] = defaultdict(list)  # (headword_key, pos) -> lemma ids
    by_headword: dict[str, list[str]] = defaultdict(list)
    forms_seen: set[tuple[str, str, str]] = set()
    genders: dict[str, str | None] = {}

    def add_form(form: str, lemma_id: str, tag: str, source: str) -> None:
        key = (form, lemma_id, tag)
        if key in forms_seen:
            return
        forms_seen.add(key)
        cur.execute("INSERT INTO form (form, form_fold, lemma_id, tag, source) VALUES (?,?,?,?,?)",
                    (form, fold(form), lemma_id, tag, source))
        stats.forms += 1

    # Homographs get their IDs together, so each keeps its own whatever order the dump lists them in.
    families: dict[str, list[kaikki.Entry]] = defaultdict(list)
    for e in entries:
        families[base_lemma_id(e.headword, e.pos, lang)].append(e)
    lemma_ids: dict[int, str] = {}
    for family in families.values():
        ids = registry.lemma_ids(family[0].headword, family[0].pos, [[s.gloss for s in e.senses] for e in family])
        lemma_ids.update((id(e), lemma_id) for e, lemma_id in zip(family, ids))

    for e in entries:
        lemma_id = lemma_ids[id(e)]
        by_key[(hw_key(e.headword, e.pos), e.pos)].append(lemma_id)
        by_headword[hw_key(e.headword, "x")].append(lemma_id)
        genders[lemma_id] = e.gender
        cur.execute(
            "INSERT INTO lemma (id, headword, headword_fold, pos, gender, plural, ipa, auxiliary) VALUES (?,?,?,?,?,?,?,?)",
            (lemma_id, e.headword, fold(e.headword), e.pos, e.gender, e.plural, e.ipa, e.auxiliary),
        )
        stats.lemmas += 1
        glosses = []
        for ord_, s in display_order(e.senses):
            sid = registry.sense_id(lemma_id, sense_fingerprint(s.senseid, s.wikidata, lemma_id, s.gloss), s.gloss)
            cur.execute("INSERT OR IGNORE INTO sense (id, lemma_id, ord, gloss, tags) VALUES (?,?,?,?,?)",
                        (sid, lemma_id, ord_, s.gloss, " ".join(s.tags)))
            stats.senses += 1
            glosses.append(s.gloss)
            for it, en in s.examples:
                cur.execute("INSERT INTO example (sense_id, it, en) VALUES (?,?,?)", (sid, it, en))
        cur.execute("INSERT INTO lemma_fts (lemma_id, headword, glosses) VALUES (?,?,?)",
                    (lemma_id, e.headword, " ; ".join(glosses)))
        add_form(e.headword, lemma_id, "inf.pres" if e.pos == "v" else "", "kaikki")
        for form, tag in e.forms:
            add_form(form, lemma_id, tag, "kaikki")

    # Senses the registry knows but this dump lacks stay in the DB, retired (HANDOFF.md 6.5).
    known_lemmas = {lid for ids in by_key.values() for lid in ids}
    for sid, gloss in registry.retired_senses():
        lemma_id = sid.split("#", 1)[0]
        if lemma_id in known_lemmas:
            cur.execute("INSERT OR IGNORE INTO sense (id, lemma_id, ord, gloss, retired) VALUES (?,?,?,?,1)",
                        (sid, lemma_id, 999, gloss))
            stats.retired_senses += 1

    def resolve(lemma: str, pos: str) -> str | None:
        ids = by_key.get((hw_key(lemma, pos), pos))
        if ids:
            return ids[0]
        ids = by_headword.get(hw_key(lemma, "x"))
        return ids[0] if ids else None

    def through_form(fo: kaikki.FormOf) -> tuple[str, str] | None:
        """(lemma ID, tag) of an Italian form of a form: andati is listed under andato, itself a form of
        andare. An agreeing participle is still a participle, so it takes the tag of the one it agrees with."""
        row = cur.execute("SELECT f.lemma_id, f.tag FROM form f JOIN lemma l ON l.id = f.lemma_id "
                          "WHERE f.form = ? AND l.pos = ? ORDER BY length(f.lemma_id), f.lemma_id, f.tag DESC",
                          (fo.lemma, fo.pos)).fetchone()
        return (row[0], fo.tag or row[1]) if row else None

    chained: list[kaikki.FormOf] = []
    for fo in form_of:
        # A participle's form belongs to the verb, even where the participle is an adjective too (rimasto).
        lemma_id = None if lang == "it" and fo.pos == "v" and not by_key.get((hw_key(fo.lemma, "v"), "v")) \
            else resolve(fo.lemma, fo.pos)
        if lemma_id is None and lang == "it":
            chained.append(fo)
            continue
        if lemma_id is None:
            stats.unlinked_form_of += 1
            continue
        tag = fo.tag
        if tag == kaikki.UNTAGGED:
            stats.untagged_form_of += 1
            continue  # its tags name no form, and an empty tag would read as the headword
        if tag.endswith(".s"):  # a German noun's singular form-of entry: the case tag takes the lemma's gender
            gender = (genders.get(lemma_id) or "")[:1]
            if not gender:
                stats.ungendered_form_of += 1
                continue  # without the gender there is no tag, and an empty one would read as the headword
            tag = tag[:-1] + gender + "s"
        if not tag and cur.execute("SELECT 1 FROM form WHERE form = ? AND lemma_id = ?",
                                      (fo.form, lemma_id)).fetchone():
            continue  # the lemma's own forms table already analyses it, with a tag
        add_form(fo.form, lemma_id, tag, "kaikki")

    for fo in chained:  # once every direct form is in
        found = through_form(fo)
        lemma_id, tag = found or (resolve(fo.lemma, fo.pos), fo.tag)
        if lemma_id is None:
            stats.unlinked_form_of += 1
            continue
        if not tag and cur.execute("SELECT 1 FROM form WHERE form = ? AND lemma_id = ?",
                                   (fo.form, lemma_id)).fetchone():
            continue
        add_form(fo.form, lemma_id, tag, "kaikki")

    for mf in morph:
        lemma_id = resolve(mf.lemma, mf.pos)
        if lemma_id is None:
            continue
        before = stats.forms
        add_form(mf.form, lemma_id, mf.tag, "morphit")
        stats.morphit_forms += stats.forms - before

    for old, new in (redirects or {}).items():
        cur.execute("INSERT OR REPLACE INTO id_redirect (old_id, new_id) VALUES (?,?)", (old, new))

    info = {
        "schema_version": SCHEMA_VERSION,
        "content_version": _dt.date.today().strftime("%Y.%m.%d"),
        "lemmas": str(stats.lemmas),
        "senses": str(stats.senses),
        "forms": str(stats.forms),
    }
    info.update(meta or {})
    for key, value in info.items():
        cur.execute("INSERT OR REPLACE INTO meta (key, value) VALUES (?,?)", (key, value))
    conn.commit()
    return stats


def add_grammar(conn: sqlite3.Connection, topics: list[grammar.Topic]) -> None:
    """The grammar pages, each with the verb forms it teaches: the drills' FORM_TOPIC, the other way round."""
    forms: dict[str, list[str]] = defaultdict(list)
    for form, topic_id in [*drills.FORM_TOPIC.items(), *drills_de.FORM_TOPIC.items()]:
        forms[topic_id].append(form)
    conn.executemany(
        "INSERT INTO grammar_topic (id, title, level, summary, body, ord, forms, prerequisites) VALUES (?,?,?,?,?,?,?,?)",
        [(t.id, t.title, t.level, t.summary, t.body, t.order, " ".join(forms[t.id]), " ".join(t.prerequisites))
         for t in topics],
    )
    conn.commit()


def add_functions(conn: sqlite3.Connection, inventory: dict[str, functions.Function]) -> None:
    """The communicative functions and their phrases, by situation, then in the inventory's order."""
    ordered = sorted(inventory.values(), key=lambda f: functions.SITUATIONS.index(f.situation))
    for n, f in enumerate(ordered):
        conn.execute("INSERT INTO phrase_function (id, level, name, label, situation, ord) VALUES (?,?,?,?,?,?)",
                     (f.id, f.level, f.name, f.label, f.situation, n))
        conn.executemany("INSERT INTO phrase (function_id, ord, text, english) VALUES (?,?,?,?)",
                         [(f.id, i, text, english) for i, (text, english) in enumerate(zip(f.phrases, f.english))])
    conn.commit()


def load_redirects(path: str) -> dict[str, str]:
    result: dict[str, str] = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                if line.strip() and not line.startswith("#"):
                    old, new = line.rstrip("\n").split("\t")[:2]
                    result[old] = new
    return result


def finish(conn: sqlite3.Connection) -> None:
    conn.execute("INSERT INTO lemma_fts(lemma_fts) VALUES ('optimize')")
    conn.commit()
    conn.execute("VACUUM")
    conn.close()
