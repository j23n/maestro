"""Pack releases (HANDOFF.md 6.3): which texts of a collection ship, and since when.

content/<lang>/texts/<collection>/pack.yaml names the pack and lists its releases, newest first:

    title: Inverno
    releases:
      - version: 2
        date: 2027-01-15
        note: Two carnival stories
        adds: [inverno-09, inverno-10]
        changes: [inverno-03]
        drops: [inverno-02]
      - version: 1
        ...

A text ships when a release adds it and no later one drops it. `make release PACK=inverno` writes the next
entry: it adds the collection's unreleased texts, lists the released ones whose source changed, and saves both
the sentence IDs (sentence_ids.py) and each source's hash (content/<lang>/ids/texts.tsv). IDs are written
without the language's prefix, like file names. The file is read without a YAML library, like the grammar base.
"""

from __future__ import annotations

import datetime as _dt
import hashlib
import os
import re
from dataclasses import dataclass, field

from . import sentence_ids
from .grammar import id_prefix

FILE = "pack.yaml"
HASHES = "texts.tsv"
LISTS = ("adds", "changes", "drops")


class ReleaseError(ValueError):
    pass


@dataclass
class Release:
    version: int
    date: str
    note: str = ""
    adds: list[str] = field(default_factory=list)
    changes: list[str] = field(default_factory=list)
    drops: list[str] = field(default_factory=list)


@dataclass
class Pack:
    collection: str
    title: str
    releases: list[Release] = field(default_factory=list)  # oldest first

    @property
    def version(self) -> int:
        """The newest release's version; 0 before the first."""
        return self.releases[-1].version if self.releases else 0

    def released(self) -> dict[str, int]:
        """Text ID -> the version that added it, for every text that ships."""
        out: dict[str, int] = {}
        for r in self.releases:
            for text_id in r.adds:
                out[text_id] = r.version
            for text_id in r.drops:
                out.pop(text_id, None)
        return out


def load(collection_dir: str, language: str = "it") -> Pack:
    """A collection's pack.yaml. Without one the pack has no releases and is named after its folder."""
    collection = os.path.basename(os.path.normpath(collection_dir))
    pack = Pack(collection, collection.replace("-", " ").capitalize())
    path = os.path.join(collection_dir, FILE)
    if not os.path.exists(path):
        return pack
    prefix = id_prefix(language)
    entries: list[dict[str, str]] = []
    with open(path, encoding="utf-8") as fh:
        for n, raw in enumerate(fh, start=1):
            line = raw.rstrip()
            if not line or line.lstrip().startswith("#") or line == "releases:":
                continue
            m = re.fullmatch(r"(  - |    )?(\w+):\s*(.*)", line)
            if not m or (m.group(1) == "    " and not entries):
                raise ReleaseError(f"{path}:{n}: expected 'key: value'")
            indent, key, value = m.groups()
            if indent is None:
                if key != "title" or not value:
                    raise ReleaseError(f"{path}:{n}: expected a title or releases")
                pack.title = value
                continue
            if indent == "  - ":
                entries.append({})
            if key not in ("version", "date", "note", *LISTS) or key in entries[-1]:
                raise ReleaseError(f"{path}:{n}: unexpected {key!r}")
            entries[-1][key] = value
    for e in reversed(entries):
        pack.releases.append(_release(e, path, prefix))
    _check(pack, path)
    return pack


def _release(entry: dict[str, str], path: str, prefix: str) -> Release:
    where = f"{path}: release {entry.get('version', '?')}"
    if not entry.get("version", "").isdigit():
        raise ReleaseError(f"{where}: version must be a whole number")
    try:
        _dt.date.fromisoformat(entry.get("date", ""))
    except ValueError:
        raise ReleaseError(f"{where}: date must look like 2027-01-15") from None
    lists = {}
    for key in LISTS:
        value = entry.get(key, "[]")
        if not (value.startswith("[") and value.endswith("]")):
            raise ReleaseError(f"{where}: {key} must look like [inverno-09, inverno-10]")
        lists[key] = [prefix + t.strip() for t in value[1:-1].split(",") if t.strip()]
    return Release(int(entry["version"]), entry["date"], entry.get("note", ""), **lists)


def _check(pack: Pack, path: str) -> None:
    out: set[str] = set()
    last = 0
    for r in pack.releases:
        where = f"{path}: release {r.version}"
        if r.version <= last:
            raise ReleaseError(f"{where}: versions must go up, with the newest release first")
        last = r.version
        for text_id in r.adds:
            if text_id in out:
                raise ReleaseError(f"{where}: adds {text_id}, which is already released")
            out.add(text_id)
        for text_id in r.changes + r.drops:
            if text_id not in out:
                raise ReleaseError(f"{where}: names {text_id}, which isn't released")
        out -= set(r.drops)


# --- hashes of released sources -------------------------------------------------------------

def source_hash(path: str) -> str:
    with open(path, encoding="utf-8") as fh:
        return hashlib.sha256(fh.read().encode()).hexdigest()[:16]


def load_hashes(ids_dir: str | None) -> dict[str, str]:
    """Text ID -> the hash of its source at its last release."""
    path = os.path.join(ids_dir or "", HASHES)
    if not ids_dir or not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as fh:
        return dict(line.rstrip("\n").split("\t") for line in fh if line.strip() and not line.startswith("#"))


def save_hashes(ids_dir: str, hashes: dict[str, str]) -> None:
    os.makedirs(ids_dir, exist_ok=True)
    with open(os.path.join(ids_dir, HASHES), "w", encoding="utf-8") as fh:
        fh.write("# text\thash of its source at its last release  (written by make release; never edit by hand)\n")
        fh.writelines(f"{k}\t{v}\n" for k, v in sorted(hashes.items()))


# --- make release ---------------------------------------------------------------------------

def render(pack: Pack, language: str) -> str:
    prefix = id_prefix(language)
    lines = [f"title: {pack.title}", "releases:"]
    for r in reversed(pack.releases):
        lines += [f"  - version: {r.version}", f"    date: {r.date}", f"    note: {r.note}"]
        for key in LISTS:
            ids = [t.removeprefix(prefix) for t in getattr(r, key)]
            if ids:
                lines.append(f"    {key}: [{', '.join(ids)}]")
    return "\n".join(lines) + "\n"


def run(conn, texts_dir: str, ids_dir: str, collection: str, language: str = "it", texts: list[str] | None = None,
        note: str = "", date: str = "", allow_unlinked: bool = False) -> Release | None:
    """Writes a pack's next release and saves its texts' sentence IDs. Returns None when nothing changed.

    `texts` limits it to those IDs. Raises ReleaseError when a text doesn't validate or, unless
    `allow_unlinked`, has a word the dictionary doesn't know."""
    from . import packs

    folder = os.path.join(texts_dir, collection)
    if not os.path.isdir(folder):
        raise ReleaseError(f"{folder} is not a collection")
    pack = load(folder, language)
    released = pack.released()
    hashes = load_hashes(ids_dir)
    saved = sentence_ids.load(ids_dir)
    sources = {}
    for f in sorted(os.listdir(folder)):
        if f.endswith(".md"):
            src = packs.parse_source(os.path.join(folder, f), language)
            if src.status != "brief":
                sources[src.id] = (os.path.join(folder, f), src)
    prefix = id_prefix(language)
    wanted = {t if t.startswith(prefix) else prefix + t for t in texts or []}
    if unknown := wanted - set(sources) - set(released):
        raise ReleaseError(f"no text {', '.join(sorted(unknown))} in {collection}")

    def picked(ids) -> list[str]:
        return [t for t in ids if not wanted or t in wanted]

    order = sorted(sources, key=lambda t: sources[t][1].order)
    adds = picked(t for t in order if t not in released)
    changes = picked(t for t in order if t in released and hashes.get(t) != source_hash(sources[t][0]))
    drops = picked(sorted(t for t in released if t not in sources))
    if not adds and not changes and not drops:
        return None

    lex = packs.Lexicon(conn)
    problems = []
    for text_id in adds + changes:
        src = sources[text_id][1]
        text, warnings = packs.build_text(lex, src, saved.get(text_id))
        problems += packs.validate_text(text, lex)
        if not allow_unlinked:
            problems += [w for w in warnings if packs.NO_MATCH in w]
        saved[text_id] = sentence_ids.update(saved.get(text_id, []), src.sentence_texts())
        hashes[text_id] = source_hash(sources[text_id][0])
    if problems:
        raise ReleaseError("not released:\n  " + "\n  ".join(problems))
    for text_id in drops:
        hashes.pop(text_id, None)

    if not note:
        titles = [sources[t][1].title for t in adds]
        note = "New: " + ", ".join(titles) if titles else "Corrections"
    release = Release(pack.version + 1, date or _dt.date.today().isoformat(), " ".join(note.split()), adds, changes, drops)
    pack.releases.append(release)
    with open(os.path.join(folder, FILE), "w", encoding="utf-8") as fh:
        fh.write(render(pack, language))
    sentence_ids.save(ids_dir, saved)
    save_hashes(ids_dir, hashes)
    return release
