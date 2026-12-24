#!/usr/bin/env python3
"""Builds what the app bundles: each language's content.sqlite and starter packs (make content).

    python3 tools/build_content.py --mode full|auto|sample --out App/Resources/Content

Each language goes into its own folder, <out>/<lang>/content.sqlite and <out>/<lang>/packs/ (HANDOFF.md
5.3), and --language picks it (Italian by default). The app bundles every language folder it finds;
`make content` runs this once for each language the app ships.

full    downloads the language's kaikki.org dump (tools/content-sources.txt) unless it's cached in
        .build/content-sources, and fails if it can't or if the dump isn't the one the file pins.
        TestFlight archives use this.
auto    uses the cached dump when there is one, else the language's small sample in tools/tests/fixtures,
        so a quick build never waits for a 700 MB download.
sample  always the sample.

--released builds only the texts a pack.yaml releases, and --reviewed also refuses released drafts (for the
App Store). --save-ids writes new dictionary IDs to content/<lang>/ids, which a full build otherwise fails
for. --refresh does that with kaikki.org's newest dump and pins it. --export DIR only writes our copies of the
pinned dumps, for their releases (.github/workflows/content-sources.yml).

Skips the build when its inputs haven't changed since the last one (.build/content-<lang>.stamp). A new build
is made in .build/content-staging and replaces the old content once it's done, so one that fails or is stopped
leaves the old content as it was. With --keep-existing that failure is a warning as long as there is old
content, which Xcode's builds use (tools/xcode_content.sh).
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
FIXTURES = os.path.join(ROOT, "tools", "tests", "fixtures")
# The languages this script can build, each from content/<lang>/, with the sample dictionary each falls
# back to, the name its dump is cached under, and the kaikki.org source names it downloads from.
SAMPLES = {"it": os.path.join(FIXTURES, "kaikki-sample.jsonl"), "de": os.path.join(FIXTURES, "kaikki-sample-de.jsonl")}
CACHE_NAMES = {"it": "kaikki-italian", "de": "kaikki-german"}
SOURCE_NAMES = {"it": "kaikki", "de": "kaikki-de"}
LANGUAGES = tuple(SAMPLES)
SOURCES = os.path.join(ROOT, "tools", "content-sources.txt")


def sources() -> list[tuple[str, str]]:
    out = []
    with open(SOURCES, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line and not line.startswith("#"):
                name, url = line.split(None, 1)
                out.append((name, url.strip()))
    return out


def pin(lang: str) -> str:
    """The SHA-256 of the language's dump, uncompressed."""
    return dict(sources())[f"sha256-{lang}"]


def copy_name(lang: str) -> str:
    """The name of our own copy of the pinned dump: its release's tag, and its file without the extension."""
    return f"{CACHE_NAMES[lang]}-{pin(lang)[:12]}"


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with (gzip.open if path.endswith(".gz") else open)(path, "rb") as fh:
        while block := fh.read(1 << 20):
            h.update(block)
    return h.hexdigest()


def dump_state(path: str) -> str:
    """What changes when the dump file does, without reading it."""
    stat = os.stat(path)
    return f"{stat.st_size} {stat.st_mtime_ns}"


def is_pinned(dump: str, lang: str, check: bool = True) -> bool:
    """Whether a dump is the one content-sources.txt pins. Hashing one takes seconds, so the answer is noted
    beside the dump until the file changes. Without `check` only the note counts."""
    note = dump + ".sha256"
    if os.path.exists(note):
        with open(note, encoding="utf-8") as fh:
            digest, _, state = fh.read().partition(" ")
        if state == dump_state(dump):
            return digest == pin(lang)
    if not check:
        return False
    digest = sha256(dump)
    with open(note, "w", encoding="utf-8") as fh:
        fh.write(f"{digest} {dump_state(dump)}")
    return digest == pin(lang)


def set_pin(lang: str, digest: str) -> None:
    with open(SOURCES, encoding="utf-8") as fh:
        text = fh.read()
    with open(SOURCES, "w", encoding="utf-8") as fh:
        fh.write(text.replace(f"sha256-{lang} {pin(lang)}", f"sha256-{lang} {digest}"))


def download(url: str, dest: str) -> None:
    print(f"downloading {url}", flush=True)
    tmp = dest + ".part"
    with urllib.request.urlopen(url, timeout=120) as resp, open(tmp, "wb") as fh:
        shutil.copyfileobj(resp, fh, length=1 << 20)
    os.replace(tmp, dest)


def filter_language(url: str, dest: str, lang: str) -> None:
    """Streams the all-languages wiktextract dump and keeps the language's entries."""
    print(f"streaming {url} ({lang} entries only)", flush=True)
    tmp = dest + ".part"
    kept = 0
    with urllib.request.urlopen(url, timeout=120) as resp, gzip.open(resp, "rt", encoding="utf-8") as src, \
            gzip.open(tmp, "wt", encoding="utf-8") as out:
        for line in src:
            if f'"lang_code": "{lang}"' not in line and f'"lang_code":"{lang}"' not in line:
                continue
            try:
                if json.loads(line).get("lang_code") != lang:
                    continue
            except ValueError:
                continue
            out.write(line)
            kept += 1
    print(f"kept {kept} {lang} entries", flush=True)
    os.replace(tmp, dest)


def cached_dump(cache: str, lang: str) -> str | None:
    for name in (f"{CACHE_NAMES[lang]}.jsonl", f"{CACHE_NAMES[lang]}.jsonl.gz"):
        path = os.path.join(cache, name)
        if os.path.exists(path) and os.path.getsize(path) > 1_000_000:
            return path
    return None


def fetch(cache: str, lang: str, refresh: bool = False) -> str:
    """The language's dump: the one content-sources.txt pins, or with `refresh` kaikki.org's newest."""
    os.makedirs(cache, exist_ok=True)
    found = cached_dump(cache, lang)
    if found and not refresh:
        if is_pinned(found, lang):
            return found
        print(f"{found} isn't the pinned dump; downloading it again", flush=True)
    errors = []
    for name, url in sources():
        ours = "{copy}" in url
        if name not in (SOURCE_NAMES[lang], "kaikki-all") or (ours and refresh):
            continue
        url = url.replace("{copy}", copy_name(lang))
        file = f"{CACHE_NAMES[lang]}.jsonl" + ("" if name != "kaikki-all" and not ours else ".gz")
        # The old dump goes only once the new one is here and checked.
        new, dest = os.path.join(cache, f"new-{file}"), os.path.join(cache, file)
        try:
            if name == "kaikki-all":
                filter_language(url, new, lang)
            else:
                download(url, new)
            digest = sha256(new)
            if refresh:
                set_pin(lang, digest)
            elif digest != pin(lang):
                os.remove(new)
                raise ValueError("isn't the pinned dump; kaikki.org has a newer one (make update-dictionary uses it)")
            for old in (found, f"{found}.sha256") if found else ():
                if os.path.exists(old):
                    os.remove(old)
            os.replace(new, dest)
            with open(dest + ".sha256", "w", encoding="utf-8") as fh:
                fh.write(f"{digest} {dump_state(dest)}")
            return dest
        except Exception as exc:  # noqa: BLE001 - report and try the next source
            errors.append(f"{url}: {exc}")
            print(f"warning: {url}: {exc}", file=sys.stderr)
    raise SystemExit("could not download the dictionary dump:\n  " + "\n  ".join(errors))


def export(cache: str, out: str) -> None:
    """Writes our copy of each pinned dump into a folder."""
    os.makedirs(out, exist_ok=True)
    for lang in LANGUAGES:
        dump = fetch(cache, lang)
        with (gzip.open if dump.endswith(".gz") else open)(dump, "rb") as src, \
                gzip.GzipFile(os.path.join(out, copy_name(lang) + ".jsonl.gz"), "wb", mtime=0) as dest:
            shutil.copyfileobj(src, dest, length=1 << 20)


def inputs_hash(dictionary: str, language: str, flags: list[str]) -> str:
    """What a build is made from. `dictionary` names the dump: its hash when it's the pinned one."""
    h = hashlib.sha256()
    h.update(" ".join([dictionary, *flags]).encode())
    for folder in (f"content/{language}", "content/schema", "tools/maestro_content"):
        base = os.path.join(ROOT, folder)
        for dirpath, _, files in sorted(os.walk(base)):
            for f in sorted(files):
                if f.endswith(".pyc"):
                    continue
                path = os.path.join(dirpath, f)
                h.update(os.path.relpath(path, ROOT).encode())
                with open(path, "rb") as fh:
                    h.update(fh.read())
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["full", "auto", "sample"], default="auto")
    ap.add_argument("--out", default=os.path.join(ROOT, "App", "Resources", "Content"))
    ap.add_argument("--cache", default=os.path.join(ROOT, ".build", "content-sources"))
    ap.add_argument("--language", choices=LANGUAGES, default="it")
    ap.add_argument("--released", action="store_true")
    ap.add_argument("--reviewed", action="store_true")
    ap.add_argument("--save-ids", action="store_true")
    ap.add_argument("--refresh", action="store_true")
    ap.add_argument("--export", metavar="DIR")
    ap.add_argument("--keep-existing", action="store_true")
    args = ap.parse_args()
    if args.export:
        export(args.cache, args.export)
        return 0
    try:
        return build(args)
    except SystemExit as exc:
        # The dictionary couldn't be downloaded.
        if not args.keep_existing:
            raise
        print(exc, file=sys.stderr)
        return kept(args, 1)


def can_keep(args: argparse.Namespace) -> bool:
    return args.keep_existing and os.path.exists(os.path.join(args.out, args.language, "content.sqlite"))


def run(cmd: list[str], keeps: bool) -> int:
    """Runs the pipeline. A line with `error:` fails the build in Xcode, so it's reworded when a failure is
    only a warning."""
    tools = os.path.join(ROOT, "tools")
    if not keeps:
        return subprocess.run(cmd, cwd=tools).returncode
    with subprocess.Popen(cmd, cwd=tools, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8") as process:
        for line in process.stdout:
            print(re.sub(r"\berror:", "problem:", line), end="", flush=True)
    return process.returncode


def kept(args: argparse.Namespace, status: int) -> int:
    """What a failed build returns: success with a warning when there is old content to keep."""
    if not can_keep(args):
        return status
    print(f"warning: Couldn't update the app's content ({args.language}), so the app keeps what it had. "
          "The log says why. The next build tries again.", flush=True)
    return 0


def build(args: argparse.Namespace) -> int:
    lang = args.language
    bundle = os.path.abspath(args.out)
    out = os.path.join(bundle, lang)
    stamp = os.path.join(ROOT, ".build", f"content-{lang}.stamp")
    released = [f"--{f}" for f in ("released", "reviewed") if getattr(args, f)]
    saves_ids = args.save_ids or args.refresh

    def is_current(digest: str) -> bool:
        if saves_ids or not os.path.exists(os.path.join(out, "content.sqlite")) or not os.path.exists(stamp):
            return False
        with open(stamp, encoding="utf-8") as fh:
            return fh.read().strip() == digest

    # A full build of the pinned dump, which needs no look at the dump itself.
    full_digest = inputs_hash(pin(lang), lang, [*released, "--require-ids"])
    sample = SAMPLES[lang]
    dump = sample
    if args.mode == "auto" and not saves_ids:
        dump = cached_dump(args.cache, lang) or sample
    is_full = args.mode == "full" or saves_ids
    if (is_full or (dump != sample and is_pinned(dump, lang, check=False))) and is_current(full_digest):
        print(f"content is up to date ({os.path.relpath(out, ROOT)})")
        return 0
    if is_full:
        dump = fetch(args.cache, lang, args.refresh)

    flags = list(released)
    if dump == sample:
        print("warning: building the app's content from the small sample dictionary "
              "(make content CONTENT=full for the real one)", file=sys.stderr)
        # The sample's few entries would clash with the real registry, so it mints its own IDs.
        flags += ["--ids", os.path.join(ROOT, ".build", "no-ids"), "--sentences", os.path.join(ROOT, "content", lang, "ids")]
        digest = inputs_hash(sha256(sample), lang, flags)
    elif saves_ids:
        flags.append("--save-ids")
        digest = inputs_hash(pin(lang), lang, flags)
    elif args.mode == "full":
        flags.append("--require-ids")
        digest = full_digest
    else:
        name = pin(lang) if is_pinned(dump, lang, check=False) else f"{dump} {dump_state(dump)}"
        digest = inputs_hash(name, lang, flags)
    if is_current(digest):
        print(f"content is up to date ({os.path.relpath(out, ROOT)})")
        return 0

    staging = os.path.join(ROOT, ".build", "content-staging", lang)
    shutil.rmtree(staging, ignore_errors=True)
    os.makedirs(staging)
    cmd = [sys.executable, "-m", "maestro_content", "build", "--language", lang, "--kaikki", dump, "--out", staging, *flags]
    if dump != sample:
        mtime = os.path.getmtime(dump)
        import datetime as _dt
        cmd += ["--dump-date", _dt.date.fromtimestamp(mtime).isoformat()]
    print(" ".join(cmd), flush=True)
    if status := run(cmd, keeps=can_keep(args)):
        return kept(args, status)

    # The stamp goes first and comes back last: content without one is built again.
    if os.path.exists(stamp):
        os.remove(stamp)
    # Content built before languages had folders sat at the top of the bundle; it would be bundled too.
    for path in (os.path.join(bundle, "content.sqlite"), os.path.join(bundle, "packs"), out):
        if os.path.isdir(path):
            shutil.rmtree(path)
        elif os.path.exists(path):
            os.remove(path)
    os.makedirs(bundle, exist_ok=True)
    shutil.move(staging, out)
    print(f"moved it to {os.path.relpath(out, ROOT)}")
    with open(stamp, "w", encoding="utf-8") as fh:
        fh.write(digest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
