"""Sentence IDs that survive edits (HANDOFF.md 6.5).

A text's sentences are numbered s1, s2, ... until its first release. `make release` then saves the numbers in
content/<lang>/ids/sentences.tsv, and later builds match the source against them: a sentence keeps its ID when
it moves or is reworded, a new one gets the next free number, and a removed one's number is never used again.
Cards, drill results and the questions' @s5 all point at these IDs.
"""

from __future__ import annotations

import csv
import os
from dataclasses import dataclass
from difflib import SequenceMatcher

FILE = "sentences.tsv"
REWORDED = 0.6  # how alike two sentences must be to count as one, reworded


@dataclass
class Saved:
    id: str
    text: str
    removed: bool = False


def load(directory: str | None) -> dict[str, list[Saved]]:
    """Text ID -> its saved sentences; empty when nothing was released."""
    out: dict[str, list[Saved]] = {}
    path = os.path.join(directory or "", FILE)
    if not directory or not os.path.exists(path):
        return out
    with open(path, encoding="utf-8", newline="") as fh:
        next(fh, None)  # the header
        for text_id, sid, state, text in csv.reader(fh, delimiter="\t"):
            out.setdefault(text_id, []).append(Saved(sid, text, state == "removed"))
    return out


def save(directory: str, saved: dict[str, list[Saved]]) -> None:
    os.makedirs(directory, exist_ok=True)
    with open(os.path.join(directory, FILE), "w", encoding="utf-8", newline="") as fh:
        fh.write("# text\tsentence\tstate\twords  (written by make release; never edit by hand)\n")
        writer = csv.writer(fh, delimiter="\t", lineterminator="\n")
        for text_id in sorted(saved):
            writer.writerows([text_id, s.id, "removed" if s.removed else "", s.text] for s in saved[text_id])


def assign(saved: list[Saved], texts: list[str]) -> list[str]:
    """The ID of each sentence of a text, given the ones its last release saved."""
    free = list(saved)
    ids: dict[int, str] = {}
    place = {s.id: n for n, s in enumerate(saved)}

    def take(i: int, sentence: Saved) -> None:
        ids[i] = sentence.id
        free.remove(sentence)

    # Runs of unchanged sentences first, so that a line the text repeats ("Sì.") keeps its own ID.
    live = [s for s in saved if not s.removed]
    for start, i, size in SequenceMatcher(None, [s.text for s in live], texts, autojunk=False).get_matching_blocks():
        for k in range(size):
            take(i + k, live[start + k])
    for i, text in enumerate(texts):
        same = [s for s in free if s.text == text] if i not in ids else []
        if same:
            take(i, min(same, key=lambda s: (s.removed, abs(place[s.id] - i))))
    alike = sorted((-ratio, abs(place[s.id] - i), i, place[s.id])
                   for i, text in enumerate(texts) if i not in ids for s in free if not s.removed
                   if (ratio := SequenceMatcher(None, s.text, text, autojunk=False).ratio()) >= REWORDED)
    taken: set[int] = set()
    for _, _, i, n in alike:
        if i not in ids and n not in taken:
            ids[i] = saved[n].id
            taken.add(n)
    last = max((int(s.id[1:]) for s in saved), default=0)
    for i in range(len(texts)):
        if i not in ids:
            last += 1
            ids[i] = f"s{last}"
    return [ids[i] for i in range(len(texts))]


def update(saved: list[Saved], texts: list[str]) -> list[Saved]:
    """What to save for a text's new release: its sentences in order, then every removed one."""
    now = [Saved(sid, text) for sid, text in zip(assign(saved, texts), texts)]
    kept = {s.id for s in now}
    return now + [Saved(s.id, s.text, True) for s in saved if s.id not in kept]
