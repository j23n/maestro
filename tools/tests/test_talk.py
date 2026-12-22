"""What to talk about after a text (talk.py), and how it reaches the text's pack."""

import json
import os
import shutil

import pytest

from maestro_content import build_db, kaikki, packs, talk
from maestro_content.registry import Registry

HERE = os.path.dirname(__file__)
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SAMPLE = os.path.join(HERE, "fixtures", "kaikki-sample.jsonl")

POINTS = "".join(f"    - Hai mangiato con {name}?\n" for name in ("me", "te", "lui", "lei", "noi", "voi"))
TOPIC = f"""- id: food
  title: Food
  partner: La nonna f
  character: You are the grandmother: you cook.
  opening: E tu, che cosa hai mangiato?
  points:
{POINTS}"""

TEXT = """# Viaggio
level: A2
collection: viaggi
order: 1

Bruno ha mangiato. || Bruno ate.
"""


def write(tmp_path, body, name="viaggi-01"):
    folder = tmp_path / "it" / "talk"
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f"{name}.yaml"
    path.write_text(body, encoding="utf-8")
    return str(path)


def test_reads_a_topic(tmp_path):
    path = write(tmp_path, f"# A comment\nstatus: draft\ntopics:\n{TOPIC}")
    t = talk.load(path, "de")
    assert (t.text_id, t.status) == ("de:viaggi-01", "draft")
    entry = t.pack_entry(1500)
    assert entry["coreRank"] == 1500
    food = entry["topics"][0]
    assert (food["id"], food["partner"], food["gender"]) == ("de:viaggi-01.food", "La nonna", "f")
    assert food["character"] == "You are the grandmother: you cook."
    assert food["points"][0] == "Hai mangiato con me?" and len(food["points"]) == 6


@pytest.mark.parametrize("old, new, message", [
    ("status: draft\n", "", "needs a status"),
    ("status: draft", "status: done", "expected status"),
    ("  title: Food\n", "", "missing title"),
    ("  title: Food\n", "  titel: Food\n", "unexpected 'titel'"),
    ("La nonna f", "Nonna", "partner must look like"),
    ("id: food", "id: Food 1", "an ID has only"),
    ("    - Hai mangiato con voi?\n", "", "has 5 points"),
    ("con voi?", "con noi?", "the same point twice"),
    ("con voi?", "con voi.", "asks nothing"),
    ("hai mangiato?\n", "hai mangiato.\n", "asks nothing"),
    (TOPIC, TOPIC + TOPIC, "two topics"),
])
def test_refuses_a_topic_the_app_cannot_use(tmp_path, old, new, message):
    body = f"status: draft\ntopics:\n{TOPIC}"
    assert old in body
    with pytest.raises(talk.TalkError, match=message):
        talk.load(write(tmp_path, body.replace(old, new, 1)))


@pytest.mark.parametrize("language", ["it", "de"])
def test_the_content_loads(language):
    content = os.path.join(ROOT, "content", language)
    texts = {os.path.splitext(f)[0] for _, _, files in os.walk(os.path.join(content, "texts")) for f in files}
    talks = talk.load_all(os.path.join(content, "talk"), language)
    assert talks and {t.split(":")[-1] for t in talks} <= texts


class World:
    def __init__(self, tmp_path):
        self.root = tmp_path
        self.conn = build_db.create(str(tmp_path / "content.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
        entries, form_of = kaikki.read(kaikki.open_jsonl(SAMPLE))
        build_db.build(self.conn, entries, form_of, Registry())
        folder = tmp_path / "it" / "texts" / "viaggi"
        folder.mkdir(parents=True)
        (folder / "viaggi-01.md").write_text(TEXT, encoding="utf-8")
        (folder / "pack.yaml").write_text(
            "title: Viaggi\nreleases:\n  - version: 1\n    date: 2027-01-15\n    adds: [viaggi-01]\n", encoding="utf-8")
        shutil.copytree(os.path.join(ROOT, "content", "it", "curriculum"), tmp_path / "it" / "curriculum")

    def build(self, **kw):
        warnings, errors = packs.build_all(self.conn, str(self.root / "it" / "texts"), str(self.root / "packs"), **kw)
        path = self.root / "packs" / "viaggi" / "texts" / "viaggi-01.json"
        return json.loads(path.read_text(encoding="utf-8")), warnings, errors


@pytest.fixture()
def world(tmp_path):
    return World(tmp_path)


def test_a_pack_has_what_to_talk_about(world):
    assert "talk" not in world.build()[0]
    write(world.root, f"status: draft\ntopics:\n{TOPIC}")
    text, _, errors = world.build()
    assert not errors
    assert text["talk"]["coreRank"] == 1500 and text["talk"]["topics"][0]["id"] == "viaggi-01.food"


def test_warns_about_words_the_dictionary_lacks_except_the_text_s_own(world):
    body = f"status: draft\ntopics:\n{TOPIC}".replace("con me?", "con Bruno?").replace("con te?", "con xyzzy?")
    write(world.root, body)
    warnings = [w for w in world.build()[1] if "talk about" in w]
    assert any("'xyzzy'" in w for w in warnings) and not any("'Bruno'" in w for w in warnings)


def test_topics_need_a_text(world):
    write(world.root, f"status: draft\ntopics:\n{TOPIC}", name="viaggi-02")
    assert "viaggi-02: has topics to talk about, but no text" in world.build()[2]


def test_the_app_store_takes_only_reviewed_topics(world):
    write(world.root, f"status: draft\ntopics:\n{TOPIC}")
    assert any("what to talk about" in e for e in world.build(reviewed_only=True)[2])
    write(world.root, f"status: reviewed\ntopics:\n{TOPIC}")
    assert not any("what to talk about" in e for e in world.build(reviewed_only=True)[2])
