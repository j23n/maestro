"""The reference pages' own sentences, analyzed like a text's (HANDOFF.md 3.3).

A grammar page writes an example as `*Era tardi e pioveva.* (It was late and it was raining.)`, in prose, a list
or a table, and functions.yaml lists phrases with their English. The linker that reads the texts reads these
too, so that a tap shows the word's meaning in its sentence: gli in "Gli piace camminare." is "to him", not
"the". GrammarExamples.swift splits a page into the same examples (both are tested with reference-examples.json); one
that isn't found here gets the dictionary's most frequent reading.
"""

from __future__ import annotations

import json
import re
import sqlite3
from collections.abc import Iterable

from . import functions, grammar, packs
from .normalize import utf16_len

# A full sentence in italics, which may hold a bold word, and its English, which may hold a parenthesis.
EXAMPLE = re.compile(r"(?<!\*)\*(?!\*)((?:[^*|]|\*\*[^*|]+\*\*)*[.!?])\*(?!\*) *\(((?:[^()]|\([^()]*\))*)\)")


def examples(body: str) -> list[tuple[str, str]]:
    """(sentence without Markdown, English) of a grammar page's examples."""
    return [(m[1].replace("**", ""), m[2]) for line in body.splitlines() for m in EXAMPLE.finditer(line)]


def add_sentences(conn: sqlite3.Connection, topics: Iterable[grammar.Topic], inventory: dict[str, functions.Function],
                  language: str) -> tuple[int, list[str]]:
    """Fills reference_sentence. Returns how many sentences it has, and warnings. It needs the dictionary and its ranks."""
    found = [(topic.id, *pair) for topic in topics for pair in examples(topic.body)]
    found += [(f.id, *pair) for f in inventory.values() for pair in zip(f.phrases, f.english)]
    lex = packs.Lexicon(conn)
    link = packs.linker(language)
    sentences: dict[str, str] = {}
    translations: dict[str, str] = {}
    warnings: list[str] = []
    for page, text, english in found:
        if text in sentences:
            if translations[text] != english:
                warnings.append(f"{page}: {text!r} is {english!r} here, but {translations[text]!r} elsewhere")
            continue
        translations[text] = english
        tokens, units, unmatched = link(lex, packs.SourceSentence(text, english))
        warnings += [f"{page}: {w}" for w in unmatched]
        sentence = {"id": "", "r": [0, utf16_len(text)], "text": text, "translation": english, "tokens": tokens}
        if units:
            sentence["units"] = units
        sentences[text] = json.dumps(sentence, ensure_ascii=False, separators=(",", ":"))
    conn.executemany("INSERT INTO reference_sentence (text, sentence) VALUES (?,?)", sentences.items())
    conn.commit()
    return len(sentences), warnings
