"""tools/build_content.py: when it builds, what it keeps when a build fails, and the dumps it trusts."""

import os
import urllib.error

import pytest

import build_content


@pytest.fixture
def root(tmp_path, monkeypatch):
    """A repository whose pipeline writes `text` into the database, or fails with an error."""
    (tmp_path / "content/it").mkdir(parents=True)
    (tmp_path / "content/it/text.md").write_text("one")
    cache = tmp_path / ".build/content-sources"
    cache.mkdir(parents=True)
    dump = cache / "kaikki-italian.jsonl"
    dump.write_text("x" * 1_000_001)
    monkeypatch.setattr(build_content, "ROOT", str(tmp_path))
    digest = build_content.sha256(str(dump))
    monkeypatch.setattr(build_content, "pin", lambda lang: digest)

    tmp_path.joinpath("tools/maestro_content").mkdir(parents=True)
    (tmp_path / "tools/maestro_content/__init__.py").touch()
    (tmp_path / "tools/maestro_content/__main__.py").write_text(
        "import os, sys\n"
        "out = sys.argv[sys.argv.index('--out') + 1]\n"
        "text = open('../content/it/text.md').read()\n"
        "open(os.path.join(out, 'content.sqlite'), 'w').write(text + (' sample' if '--sentences' in sys.argv else ''))\n"
        "open('../runs', 'a').write('x')\n"
        "if text == 'broken': print('error: text.md is broken'); sys.exit(1)\n")
    return tmp_path


def build(monkeypatch, root, *flags):
    monkeypatch.setattr("sys.argv", ["build_content.py", "--out", str(root / "App/Content"),
                                     "--cache", str(root / ".build/content-sources"), *flags])
    return build_content.main()


def content(root):
    return (root / "App/Content/it/content.sqlite").read_text()


def runs(root):
    return len((root / "runs").read_text())


def offline(*args):
    raise urllib.error.URLError("offline")


def test_builds_only_when_the_sources_changed(root, monkeypatch):
    assert build(monkeypatch, root, "--mode", "full") == 0
    assert build(monkeypatch, root, "--mode", "full") == 0
    assert (content(root), runs(root)) == ("one", 1)
    (root / "content/it/text.md").write_text("two")
    assert build(monkeypatch, root, "--mode", "full") == 0
    assert (content(root), runs(root)) == ("two", 2)


def test_the_check_for_changes_never_reads_the_dump(root, monkeypatch):
    build(monkeypatch, root, "--mode", "full")
    monkeypatch.setattr(build_content, "sha256", lambda path: pytest.fail(f"read {path}"))
    assert build(monkeypatch, root, "--mode", "full") == 0
    # A new text still needs a build, but not another look at the same dump.
    (root / "content/it/text.md").write_text("two")
    assert build(monkeypatch, root, "--mode", "full") == 0
    assert content(root) == "two"


def test_a_full_build_replaces_a_sample_and_auto_keeps_the_full_one(root, monkeypatch):
    monkeypatch.setitem(build_content.SAMPLES, "it", str(root / "content/it/text.md"))
    assert build(monkeypatch, root, "--mode", "sample") == 0
    assert content(root) == "one sample"
    assert build(monkeypatch, root, "--mode", "full", "--keep-existing") == 0
    assert content(root) == "one"
    assert build(monkeypatch, root, "--mode", "auto") == 0
    assert (content(root), runs(root)) == ("one", 2)


def test_a_failed_update_keeps_the_old_content(root, monkeypatch, capfd):
    build(monkeypatch, root, "--mode", "full")
    (root / "content/it/text.md").write_text("broken")
    assert build(monkeypatch, root, "--mode", "full", "--keep-existing") == 0
    assert content(root) == "one"
    output = "".join(capfd.readouterr())
    assert "warning: Couldn't update the app's content (it)" in output
    # Xcode fails a build whose log has an `error:` line.
    assert "problem: text.md is broken" in output and "error:" not in output

    assert build(monkeypatch, root, "--mode", "full") == 1
    assert content(root) == "one"
    (root / "content/it/text.md").write_text("fixed")
    assert build(monkeypatch, root, "--mode", "full", "--keep-existing") == 0
    assert content(root) == "fixed"


def test_a_failed_first_build_fails(root, monkeypatch, capfd):
    (root / "content/it/text.md").write_text("broken")
    assert build(monkeypatch, root, "--mode", "full", "--keep-existing") == 1
    assert not (root / "App/Content/it").exists()
    assert "error: text.md is broken" in capfd.readouterr().out


def test_a_new_dump_that_cant_be_downloaded_keeps_the_old_dump_and_content(root, monkeypatch, capfd):
    build(monkeypatch, root, "--mode", "full")
    monkeypatch.setattr(build_content, "pin", lambda lang: "0" * 64)
    monkeypatch.setattr(build_content, "download", offline)
    monkeypatch.setattr(build_content, "filter_language", offline)
    assert build(monkeypatch, root, "--mode", "full", "--keep-existing") == 0
    assert content(root) == "one"
    assert (root / ".build/content-sources/kaikki-italian.jsonl").exists()
    output = "".join(capfd.readouterr())
    assert "warning: Couldn't update" in output and "error:" not in output
    assert "{copy}" not in output
    with pytest.raises(SystemExit, match="could not download"):
        build(monkeypatch, root, "--mode", "full")


def test_a_new_pin_replaces_the_dump(root, monkeypatch):
    build(monkeypatch, root, "--mode", "full")

    def download(url, dest):
        with open(dest, "w") as fh:
            fh.write("y" * 1_000_001)

    download("", str(root / "new"))
    digest = build_content.sha256(str(root / "new"))
    monkeypatch.setattr(build_content, "sha256", lambda path: digest)
    monkeypatch.setattr(build_content, "pin", lambda lang: digest)
    monkeypatch.setattr(build_content, "download", download)
    assert build(monkeypatch, root, "--mode", "full") == 0
    assert runs(root) == 2
    assert sorted(os.listdir(root / ".build/content-sources")) == ["kaikki-italian.jsonl.gz", "kaikki-italian.jsonl.gz.sha256"]
