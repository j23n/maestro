"""The grammar pages (content/<lang>/grammar/*.md)."""

import os
import re

import pytest

from maestro_content import grammar

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
# An example is in italics: *Domani parto.* Bold inside it (…, weil ich arbeiten **muss**.) doesn't end it.
EXAMPLE = re.compile(r"(?<!\*)\*(?!\*)((?:[^*]|\*\*[^*]+\*\*)+)\*(?!\*)")


def topics(language: str) -> list[grammar.Topic]:
    return grammar.load_all(os.path.join(ROOT, "content", language, "grammar"), language)


@pytest.mark.parametrize("language", ["it", "de"])
def test_every_full_sentence_example_has_its_english(language):
    missing = []
    for topic in topics(language):
        for line in topic.body.splitlines():
            if line.startswith("|"):
                continue
            for m in EXAMPLE.finditer(line):
                if m[1].strip()[-1] in ".!?" and not line[m.end():].startswith(" ("):
                    missing.append(f"{topic.id}: {m[1]}")
    assert missing == []


@pytest.mark.parametrize("language", ["it", "de"])
def test_a_sentence_in_a_table_is_an_example_too(language):
    # In italics with its English, so that the app shows both and its words open help.
    plain = []
    for topic in topics(language):
        for line in topic.body.splitlines():
            for cell in line.strip("|").split("|") if line.startswith("|") else []:
                cell = cell.strip()
                if len(cell.split()) > 2 and cell[-1] in ".?":
                    plain.append(f"{topic.id}: {cell}")
    assert plain == []


@pytest.mark.parametrize("language", ["it", "de"])
def test_prerequisites_are_topics_that_come_earlier(language):
    # So they never form a circle.
    order = {t.id: t.order for t in topics(language)}
    wrong = [f"{t.id}: {p}" for t in topics(language) for p in t.prerequisites if order.get(p, t.order) >= t.order]
    assert wrong == []


def test_german_prerequisites_can_be_practiced():
    # Only drills and Grammar cards show that a topic is known, so one without drills would hold texts back.
    undrilled = {f"de:{t}" for t in ("negation", "verbstellung", "reflexive-verben", "komparation", "adjektivdeklination",
                                     "praepositionen-zeit")}  # HANDOFF.md 3.9, "Not yet"
    assert not undrilled & {p for t in topics("de") for p in t.prerequisites}
