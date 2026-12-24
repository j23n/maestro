"""tools/xcode_content.sh, the app's Content build phase, with a stand-in for make."""

import os
import shutil
import subprocess

import pytest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

pytestmark = pytest.mark.skipif(not shutil.which("rsync"), reason="the script needs rsync, which macOS has")

# Writes `new` as each language's content, or fails while the file `fail` exists. Notes its arguments,
# and whether Xcode's SDKROOT reached it.
MAKE = """#!/bin/sh
echo "$@ sdk=${SDKROOT:-none}" >> "{root}/calls"
[ ! -e "{root}/fail" ] || exit 2
for lang in it de; do
  mkdir -p "{root}/App/Resources/Content/$lang/packs"
  echo "new $lang" > "{root}/App/Resources/Content/$lang/content.sqlite"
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


def write(root, language, text):
    folder = root / "App/Resources/Content" / language
    folder.mkdir(exist_ok=True)
    (folder / "content.sqlite").write_text(text)


def run(root, **settings):
    env = {**os.environ, "SRCROOT": str(root), "SDKROOT": "iphoneos", "ACTION": "build",
           "TARGET_BUILD_DIR": str(root / "products"), "UNLOCALIZED_RESOURCES_FOLDER_PATH": "Maestro.app",
           "PATH": f"{root}/bin:{os.environ['PATH']}", **settings}
    return subprocess.run([str(root / "tools/xcode_content.sh")], env=env, capture_output=True, text=True)


def bundled(root):
    folder = root / "products/Maestro.app/Content"
    return {p.name: (p / "content.sqlite").read_text().strip() for p in folder.iterdir()}


def test_updates_the_content_with_the_full_dictionaries_and_copies_it(checkout):
    write(checkout, "it", "old")
    result = run(checkout)
    assert result.returncode == 0, result.stdout + result.stderr
    assert bundled(checkout) == {"it": "new it", "de": "new de"}
    assert (checkout / "products/Maestro.app/Content/it/packs").is_dir()
    calls = (checkout / "calls").read_text()
    assert "content CONTENT=full KEEP_EXISTING=1 RELEASED=0" in calls and "sdk=none" in calls


def test_an_update_replaces_what_an_earlier_build_copied(checkout):
    write(checkout, "it", "old")
    write(checkout, "fr", "gone")
    assert run(checkout, CONTENT_FROM_MAKE="YES").returncode == 0
    assert bundled(checkout) == {"it": "old", "fr": "gone"}
    shutil.rmtree(checkout / "App/Resources/Content/fr")
    assert run(checkout).returncode == 0
    assert bundled(checkout) == {"it": "new it", "de": "new de"}


def test_makes_own_builds_bundle_what_make_content_made(checkout):
    write(checkout, "de", "sample")
    assert run(checkout, CONTENT_FROM_MAKE="YES").returncode == 0
    assert bundled(checkout) == {"de": "sample"}
    assert not (checkout / "calls").exists()


def test_an_archive_has_only_released_texts_and_never_older_content(checkout):
    write(checkout, "it", "unreleased")
    assert run(checkout, ACTION="install").returncode == 0
    assert "KEEP_EXISTING=0 RELEASED=1" in (checkout / "calls").read_text()
    (checkout / "fail").touch()
    assert run(checkout, ACTION="install").returncode == 1


def test_the_build_fails_without_content(checkout):
    (checkout / "fail").touch()
    result = run(checkout)
    assert result.returncode == 1
    assert "error: " in result.stdout
    result = run(checkout, CONTENT_FROM_MAKE="YES")
    assert result.returncode == 1
    assert "error: " in result.stdout
