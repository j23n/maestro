import json
import os
import sqlite3

import pytest

from maestro_content import build_db, kaikki, packs, releases, sentence_ids
from maestro_content.registry import Registry
from maestro_content.sentence_ids import Saved

HERE = os.path.dirname(__file__)
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SAMPLE = os.path.join(HERE, "fixtures", "kaikki-sample.jsonl")

TEXT = """# {title}
level: A1
collection: viaggi
order: {order}
status: {status}

Siamo andati a Bologna. || We went to Bologna.
Mio padre ha mangiato. || My father ate.

?? Chi ha mangiato? || Who ate? @s2
- Mia madre || My mother
* Mio padre || My father
"""


@pytest.fixture()
def world(tmp_path):
    """A database and a content folder with the collection viaggi: two texts, nothing released."""
    conn = build_db.create(str(tmp_path / "content.sqlite"), os.path.join(ROOT, "content", "schema", "content.sql"))
    entries, form_of = kaikki.read(kaikki.open_jsonl(SAMPLE))
    build_db.build(conn, entries, form_of, Registry())
    folder = tmp_path / "it" / "texts" / "viaggi"
    folder.mkdir(parents=True)
    for n, status in ((1, "reviewed"), (2, "draft")):
        (folder / f"viaggi-0{n}.md").write_text(TEXT.format(title=f"Viaggio {n}", order=n, status=status), encoding="utf-8")
    return World(conn, tmp_path, folder)


class World:
    def __init__(self, conn: sqlite3.Connection, root, folder):
        self.conn, self.root, self.folder = conn, root, folder
        self.texts, self.ids = str(root / "it" / "texts"), str(root / "it" / "ids")

    def release(self, **kw):
        kw = {"date": "2027-01-15", "allow_unlinked": True, **kw}
        return releases.run(self.conn, self.texts, self.ids, "viaggi", **kw)

    def build(self, **kw):
        out = self.root / "packs"
        warnings, errors = packs.build_all(self.conn, self.texts, str(out), **kw)
        path = out / "viaggi" / "manifest.json"
        return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None, warnings, errors

    def text(self, text_id: str) -> dict:
        return json.loads((self.root / "packs" / "viaggi" / "texts" / f"{text_id}.json").read_text(encoding="utf-8"))

    def edit(self, name: str, old: str, new: str) -> None:
        path = self.folder / name
        source = path.read_text(encoding="utf-8")
        assert old in source
        path.write_text(source.replace(old, new), encoding="utf-8")


def test_only_released_texts_ship(world):
    assert world.build(released_only=True)[0] is None
    world.release(texts=["viaggi-01"], note="The first trip")
    manifest, _, errors = world.build(released_only=True)
    assert errors == []
    assert [t["id"] for t in manifest["texts"]] == ["viaggi-01"] and manifest["version"] == 1
    assert manifest["releases"] == [{"version": 1, "date": "2027-01-15", "note": "The first trip"}]
    everything = world.build()[0]
    assert [t.get("since") for t in everything["texts"]] == [1, None]


def test_the_next_release_finds_new_changed_and_dropped_texts(world):
    world.release(texts=["viaggi-01"])
    assert world.release(texts=["viaggi-01"]) is None
    world.edit("viaggi-01.md", "My father ate.", "My father has eaten.")
    assert any("viaggi-01: changed since its last release" in w for w in world.build()[1])
    assert any("viaggi-01: changed since its last release" in e for e in world.build(released_only=True)[2]), \
        "its new sentence IDs aren't saved, so it can't ship"
    second = world.release()
    assert (second.version, second.adds, second.changes, second.note) == (2, ["viaggi-02"], ["viaggi-01"], "1 new text")
    os.remove(world.folder / "viaggi-02.md")
    _, warnings, errors = world.build()
    assert errors == [] and any("releases viaggi-02, which has no text" in w for w in warnings)
    assert any("releases viaggi-02, which has no text" in e for e in world.build(released_only=True)[2])
    assert world.release().drops == ["viaggi-02"]
    manifest, warnings, errors = world.build(released_only=True)
    assert errors == [] and not any("changed since" in w for w in warnings)
    assert [(t["id"], t["since"]) for t in manifest["texts"]] == [("viaggi-01", 1)] and manifest["version"] == 3


def test_the_app_store_refuses_released_drafts(world):
    world.release(texts=["viaggi-01"])
    assert world.build(released_only=True, reviewed_only=True)[2] == []
    world.release()
    assert world.build(released_only=True)[2] == []
    assert world.build(released_only=True, reviewed_only=True)[2] == [
        "viaggi-02: is released, but no native speaker has reviewed it"]


def test_a_text_with_unknown_words_is_not_released(world):
    world.edit("viaggi-01.md", "Mio padre ha mangiato.", "Mio padre ha zufolgato.")
    with pytest.raises(releases.ReleaseError, match="zufolgato"):
        world.release(allow_unlinked=False)
    assert not os.path.exists(world.folder / releases.FILE) and not os.path.exists(world.ids)


def test_an_edited_text_keeps_its_sentence_ids(world):
    world.release()
    world.edit("viaggi-01.md", "Siamo andati", "\u00c8 domenica. || It is Sunday.\nSiamo andati")
    world.build()
    text = world.text("viaggi-01")
    assert {s["id"]: s["text"] for b in text["blocks"] for s in b["sentences"]} == {
        "s3": "\u00c8 domenica.", "s1": "Siamo andati a Bologna.", "s2": "Mio padre ha mangiato."}
    assert text["questions"][0]["answerSentences"] == ["s2"]


def test_sentences_keep_their_id_when_moved_or_reworded():
    saved = [Saved("s1", "Marta va al mercato."), Saved("s2", "Compra due mele rosse."), Saved("s3", "Poi torna a casa.")]
    assert sentence_ids.assign([], ["a", "b"]) == ["s1", "s2"]
    assert sentence_ids.assign(saved, ["Poi torna a casa.", "Marta va al mercato.", "Compra tre mele rosse."]) \
        == ["s3", "s1", "s2"]


def test_a_repeated_sentence_keeps_its_own_id():
    saved = [Saved("s1", "S\u00ec."), Saved("s2", "Ciao Marta."), Saved("s3", "S\u00ec.")]
    assert sentence_ids.assign(saved, ["Ciao Marta.", "S\u00ec."]) == ["s2", "s3"]
    assert sentence_ids.assign(saved, ["S\u00ec.", "S\u00ec.", "Ciao Marta.", "S\u00ec."]).count("s4") == 1


def test_a_broken_pack_file_is_one_error(world):
    (world.folder / releases.FILE).write_text("releases:\n  - version: one\n", encoding="utf-8")
    errors = world.build()[2]
    assert len(errors) == 1 and "whole number" in errors[0]


def test_a_removed_sentences_number_is_never_used_again(tmp_path):
    saved = sentence_ids.update([Saved("s1", "Marta va al mercato."), Saved("s2", "Piove.")], ["Marta va al mercato."])
    assert saved[1] == Saved("s2", "Piove.", removed=True)
    sentence_ids.save(str(tmp_path), {"t": saved})
    saved = sentence_ids.load(str(tmp_path))["t"]
    assert sentence_ids.assign(saved, ["Marta va al mercato.", "Il sole splende forte."]) == ["s1", "s3"]
    assert sentence_ids.assign(saved, ["Marta va al mercato.", "Piove."]) == ["s1", "s2"], "unless it comes back"


@pytest.mark.parametrize("body, message", [
    ("  - version: 1\n    date: soon\n", "date must look like"),
    ("  - version: one\n    date: 2027-01-15\n", "whole number"),
    ("  - version: 1\n    date: 2027-01-15\n    adds: a-01\n", "must look like"),
    ("  - version: 1\n    date: 2027-01-15\n    drops: [a-01]\n", "isn't released"),
    ("  - version: 1\n    date: 2027-01-15\n    colour: red\n", "unexpected 'colour'"),
    ("  - version: 1\n    date: 2027-01-15\n  - version: 2\n    date: 2027-02-15\n", "versions must go up"),
    ("  - version: 2\n    date: 2027-01-15\n    adds: [a-01]\n  - version: 1\n    date: 2027-01-01\n    adds: [a-01]\n",
     "already released"),
])
def test_pack_files_are_checked(tmp_path, body, message):
    (tmp_path / releases.FILE).write_text("title: A\nreleases:\n" + body, encoding="utf-8")
    with pytest.raises(releases.ReleaseError, match=message):
        releases.load(str(tmp_path))


def test_pack_files_leave_the_language_prefix_out(tmp_path):
    pack = releases.Pack("alltag", "Alltag", [releases.Release(1, "2026-11-02", "Los: geht's", ["de:alltag-01"])],
                         "news", [releases.Feature("Der Umzug", "Moving: what it takes", ["de:alltag-01"])])
    text = releases.render(pack, "de")
    assert "adds: [alltag-01]" in text and "texts: [alltag-01]" in text
    folder = tmp_path / "alltag"
    folder.mkdir()
    (folder / releases.FILE).write_text(text, encoding="utf-8")
    assert releases.load(str(folder), "de") == pack


@pytest.mark.parametrize("body, message", [
    ("kind: gossip\n", "expected a title, kind: news"),
    ("features:\n  - title: B\n    texts: [a-01]\n", "feature B: needs line"),
    ("features:\n  - title: B\n    line: b\n    texts: []\n", "feature B: needs texts"),
    ("features:\n  - title: B\n    line: b\n    texts: a-01\n", "texts must look like"),
    ("features:\n  - title: B\n    date: 2027-01-15\n", "unexpected 'date'"),
    ("features:\n  - title: B\n    line: b\n    texts: [a-01]\n  - title: C\n    line: c\n    texts: [a-01]\n",
     "feature C: a-01 is already in a feature"),
])
def test_features_are_checked(tmp_path, body, message):
    (tmp_path / releases.FILE).write_text("title: A\n" + body, encoding="utf-8")
    with pytest.raises(releases.ReleaseError, match=message):
        releases.load(str(tmp_path))


def test_a_dropped_text_leaves_its_feature(world):
    world.release()
    path = world.folder / releases.FILE
    path.write_text(path.read_text(encoding="utf-8") + (
        "features:\n  - title: A\n    line: a\n    texts: [viaggi-01]\n"
        "  - title: B\n    line: b\n    texts: [viaggi-02]\n"), encoding="utf-8")
    os.remove(world.folder / "viaggi-02.md")
    assert world.release().drops == ["viaggi-02"]
    manifest, _, errors = world.build(released_only=True)
    assert errors == [] and [f["title"] for f in manifest["features"]] == ["A"]


def test_features_ship_with_their_released_texts(world):
    world.release(texts=["viaggi-01"])
    path = world.folder / releases.FILE
    path.write_text(path.read_text(encoding="utf-8").replace("releases:", "kind: news\nreleases:") + (
        "features:\n  - title: A Bologna\n    line: A family trip\n    texts: [viaggi-01, viaggi-02]\n"
        "  - title: Dopo\n    line: Later\n    texts: [viaggi-03]\n"), encoding="utf-8")
    _, _, errors = world.build()
    assert errors == ["viaggi: the feature 'Dopo' names viaggi-03, which isn't a text of the collection"]
    other = world.folder.parent / "altro"
    other.mkdir()
    (other / "viaggi-03.md").write_text(TEXT.format(title="Altro", order=3, status="draft").replace(
        "collection: viaggi", "collection: altro"), encoding="utf-8")
    assert world.build()[2] == errors, "a text of another collection doesn't count"
    manifest = world.build(released_only=True)[0]
    assert manifest["kind"] == "news"
    assert manifest["features"] == [{"title": "A Bologna", "line": "A family trip", "texts": ["viaggi-01"]}]
    before = releases.load(str(world.folder))
    world.release()
    after = releases.load(str(world.folder))
    assert (after.version, after.kind, after.features) == (2, before.kind, before.features), "a release keeps them"


@pytest.mark.parametrize("language", ["it", "de"])
def test_the_repositorys_releases_match_its_texts(language):
    texts, ids = (os.path.join(ROOT, "content", language, d) for d in ("texts", "ids"))
    saved, hashes = sentence_ids.load(ids), releases.load_hashes(ids)
    for collection in os.listdir(texts):
        pack = releases.load(os.path.join(texts, collection), language)
        for text_id in pack.released():
            name = text_id.removeprefix("de:")
            src = packs.parse_source(os.path.join(texts, collection, f"{name}.md"), language)
            assert src.collection == collection and text_id in hashes
            known = {s.id for s in saved[text_id]}
            refs = {ref for q in src.questions for ref in q["answerSentences"]}
            assert refs <= known | set(sentence_ids.assign(saved[text_id], src.sentence_texts()))
        texts_here = {f.removesuffix(".md") for f in os.listdir(os.path.join(texts, collection))}
        assert {t.removeprefix("de:") for f in pack.features for t in f.texts} <= texts_here


def test_the_pinned_dumps_have_one_copy_each():
    import build_content

    for lang in build_content.LANGUAGES:
        assert len(build_content.pin(lang)) == 64
        assert build_content.pin(lang)[:12] in build_content.copy_name(lang)
        ours = [url for name, url in build_content.sources() if name == build_content.SOURCE_NAMES[lang] and "{copy}" in url]
        name = build_content.copy_name(lang)
        assert [u.replace("{copy}", name).split("/download/")[1] for u in ours] == [f"{name}/{name}.jsonl.gz"]


def test_exported_copies_are_named_as_the_downloads_expect(tmp_path, monkeypatch):
    import build_content

    monkeypatch.setattr(build_content, "fetch", lambda cache, lang: build_content.SAMPLES[lang])
    build_content.export("", str(tmp_path))
    assert sorted(os.listdir(tmp_path)) == sorted(f"{build_content.copy_name(lang)}.jsonl.gz" for lang in build_content.LANGUAGES)


def test_a_dump_that_isnt_the_pinned_one_is_refused(tmp_path, monkeypatch):
    import build_content

    monkeypatch.setattr(build_content, "download", lambda url, dest: open(dest, "w").close())
    monkeypatch.setattr(build_content, "filter_language", lambda url, dest, lang: open(dest, "w").close())
    with pytest.raises(SystemExit, match="isn't the pinned dump"):
        build_content.fetch(str(tmp_path), "it")
    assert os.listdir(tmp_path) == []
