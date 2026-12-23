"""tools/xcode_content.sh, which builds the app's content when Xcode finds none, with a stand-in for make."""

import os
import shutil
import subprocess

import pytest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

# Writes each language's content into CONTENT_OUT, and fails after Italian while the file `fail` exists.
# Notes its arguments, and whether Xcode's SDKROOT reached it.
MAKE = """#!/bin/sh
echo "$@ sdk=${SDKROOT:-none}" >> "{root}/calls"
for arg in "$@"; do case "$arg" in CONTENT_OUT=*) out="${arg#CONTENT_OUT=}";; esac; done
for lang in it de; do
  mkdir -p "$out/$lang/packs"
  echo "$lang" > "$out/$lang/content.sqlite"
  [ ! -e "{root}/fail" ] || exit 2
done
"""


@pytest.fixture
def checkout(tmp_path):
    root = tmp_path / "a checkout"
    (root / "App/Resources/Content").mkdir(parents=True)
    (root / "App/Resources/Content/README.md").write_text("read me")
    (root / "tools").mkdir()
    shutil.copy(os.path.join(ROOT, "tools", "xcode_content.sh"), root / "tools")
    (root / "bin").mkdir()
    make = root / "bin/make"
    make.write_text(MAKE.replace("{root}", str(root)))
    make.chmod(0o755)
    return root


def run(root):
    env = {**os.environ, "SRCROOT": str(root), "SDKROOT": "iphoneos", "PATH": f"{root}/bin:{os.environ['PATH']}"}
    return subprocess.run([str(root / "tools/xcode_content.sh")], env=env, capture_output=True, text=True)


def bundled(root):
    return sorted(p.name for p in (root / "App/Resources/Content").iterdir())


def test_builds_the_full_content_when_there_is_none(checkout):
    result = run(checkout)
    assert result.returncode == 0, result.stderr
    assert bundled(checkout) == ["README.md", "de", "it"]
    assert (checkout / "App/Resources/Content/it/content.sqlite").read_text() == "it\n"
    assert (checkout / "App/Resources/Content/it/packs").is_dir()
    assert not (checkout / ".build/xcode-content").exists()
    calls = (checkout / "calls").read_text()
    assert "content CONTENT=full" in calls and "sdk=none" in calls


def test_leaves_existing_content_alone(checkout):
    (checkout / "App/Resources/Content/de").mkdir()
    (checkout / "App/Resources/Content/de/content.sqlite").write_text("mine")
    assert run(checkout).returncode == 0
    assert bundled(checkout) == ["README.md", "de"]
    assert (checkout / "App/Resources/Content/de/content.sqlite").read_text() == "mine"
    assert not (checkout / "calls").exists()


def test_a_failed_build_leaves_no_partial_content_and_the_next_one_retries(checkout):
    (checkout / "fail").touch()
    result = run(checkout)
    assert result.returncode == 1
    assert "error: " in result.stdout
    assert bundled(checkout) == ["README.md"]

    (checkout / "fail").unlink()
    assert run(checkout).returncode == 0
    assert bundled(checkout) == ["README.md", "de", "it"]
