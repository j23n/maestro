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
