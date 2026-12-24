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
