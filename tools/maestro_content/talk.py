"""Talk's topics: what the learner can talk about with a partner after a text (HANDOFF.md 3.12).

A text's topics are in content/<lang>/talk/<text>.yaml, next to the texts rather than in them, so that
writing topics for a released text doesn't change its source (releases.py). The file is read without a
YAML library, like the grammar base:

    status: draft
    topics:
    - id: games
      title: Games at home
      partner: Giulia f
      character: You are Giulia from the text. …
      opening: Ciao, sono Giulia! E tu, a che cosa giochi a Natale?
      points:
        - Ti arrabbi quando perdi?

    status     draft until a native speaker has reviewed the topics, then reviewed
    id         short and stable; the pack has it after the text's ID (natale-04.games)
    title      what the learner picks, in English
    partner    who they talk to, with the gender that picks the voice, m or f
    character  who that is and what they know, in English, for the model only
    opening    the partner's first line, which asks something
    points     the questions the partner brings up, at least one for each of the learner's answers
"""

from __future__ import annotations

import os
import re
from dataclasses import dataclass, field

from .grammar import id_prefix
from .normalize import apostrophes, nfc

STATUSES = ("draft", "reviewed")
KEYS = ("id", "title", "partner", "character", "opening")
# TalkKit's TalkConversation: six answers, and the model names a point by its letter.
MIN_POINTS, MAX_POINTS = 6, 26


class TalkError(ValueError):
    pass


@dataclass
class Topic:
    id: str
    title: str
    partner: str
    gender: str
    character: str
    opening: str
    points: list[str]

    def lines(self) -> list[str]:
        """What the partner may say as it is written."""
        return [self.opening, *self.points]


@dataclass
class Talk:
    text_id: str
    status: str
    topics: list[Topic] = field(default_factory=list)

    def pack_entry(self, core_rank: int) -> dict:
        """The text's `talk` in its pack. `core_rank` is the text's level's core vocabulary (curriculum.py),
        which the app checks the model's replies against."""
        return {"coreRank": core_rank,
                "topics": [{"id": f"{self.text_id}.{t.id}", "title": t.title, "partner": t.partner, "gender": t.gender,
                            "character": t.character, "opening": t.opening, "points": t.points} for t in self.topics]}


def load_all(directory: str, language: str = "it") -> dict[str, Talk]:
    """Text ID -> its topics, for every file in a language's talk folder."""
    talks = (load(os.path.join(directory, f), language)
             for f in sorted(os.listdir(directory)) if f.endswith(".yaml")) if os.path.isdir(directory) else ()
    return {t.text_id: t for t in talks}


def load(path: str, language: str = "it") -> Talk:
    talk = Talk(id_prefix(language) + os.path.splitext(os.path.basename(path))[0], "")
    entries: list[dict] = []
    in_points = False
    with open(path, encoding="utf-8") as fh:
        for n, raw in enumerate(fh, start=1):
            line = nfc(apostrophes(raw.rstrip()))
            if not line or line.startswith("#") or line == "topics:":
                continue
            if in_points and (m := re.fullmatch(r"    - (.+)", line)):
                entries[-1]["points"].append(m.group(1))
                continue
            m = re.fullmatch(r"(- |  )?(\w+):\s*(.*)", line)
            if not m or (m.group(1) == "  " and not entries):
                raise TalkError(f"{path}:{n}: expected 'key: value' or, under points, '    - question'")
            indent, key, value = m.groups()
            if indent is None:
                if key != "status" or value not in STATUSES:
                    raise TalkError(f"{path}:{n}: expected status: {' or '.join(STATUSES)}")
                talk.status = value
                continue
            if indent == "- ":
                entries.append({})
            in_points = key == "points" and not value
            if key in entries[-1] or not (in_points or (key in KEYS and value)):
                raise TalkError(f"{path}:{n}: unexpected {key!r}")
            entries[-1][key] = [] if in_points else value
    if not talk.status or not entries:
        raise TalkError(f"{path}: needs a status and topics")
    for e in entries:
        topic = _topic(e, f"{path}: topic {e.get('id', '?')}")
        if any(t.id == topic.id for t in talk.topics):
            raise TalkError(f"{path}: two topics are called {topic.id}")
        talk.topics.append(topic)
    return talk


def _topic(entry: dict, where: str) -> Topic:
    if missing := [k for k in (*KEYS, "points") if k not in entry]:
        raise TalkError(f"{where}: is missing {', '.join(missing)}")
    if not re.fullmatch(r"[a-z]+(-[a-z]+)*", entry["id"]):
        raise TalkError(f"{where}: an ID has only lowercase letters and hyphens")
    name, _, gender = entry["partner"].rpartition(" ")
    if not name or gender not in ("m", "f"):
        raise TalkError(f"{where}: partner must look like 'Giulia f'")
    points = entry["points"]
    if not MIN_POINTS <= len(points) <= MAX_POINTS:
        raise TalkError(f"{where}: has {len(points)} points, not {MIN_POINTS} to {MAX_POINTS}")
    if len(set(points)) < len(points):
        raise TalkError(f"{where}: has the same point twice")
    # The learner answers each of these lines, so each has to ask something.
    if silent := [line for line in (entry["opening"], *points) if "?" not in line]:
        raise TalkError(f"{where}: asks nothing in {silent[0]!r}")
    return Topic(entry["id"], entry["title"], name, gender, entry["character"], entry["opening"], points)
