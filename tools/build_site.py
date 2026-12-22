#!/usr/bin/env python3
"""Builds the landing page from site/ (make site).

    python3 tools/build_site.py

Copies site/'s files into .build/site and fills the {{…}} fields of index.html: the released texts' titles, counts and
levels (content/<lang>/texts/*/pack.yaml), the sentences a visitor can tap (site/passages.json) and the
links (site/links.json). Without a waitlist link the page has no waitlist. The build stops when a sentence
to tap isn't in a released text.
"""

from __future__ import annotations

import glob
import json
import os
import re
import shutil
import sys
from html import escape

from maestro_content import packs, releases
from maestro_content.grammar import id_prefix

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SITE = os.path.join(ROOT, "site")
OUT = os.path.join(ROOT, ".build", "site")
ICON = os.path.join(ROOT, "App", "Resources", "Assets.xcassets", "AppIcon.appiconset", "icon-ios-1024.png")
LANGUAGES = ("it", "de")
FIRST_LEVEL = "A2"  # the text the page opens with
ASSETS = ("style.css", "script.js", "fonts")


class SiteError(ValueError):
    pass


def released_texts(language: str) -> dict[str, packs.SourceText]:
    """Every text the app ships in a language, by ID: collections by name, each in its reading order."""
    out: dict[str, packs.SourceText] = {}
    for folder in sorted(glob.glob(os.path.join(ROOT, "content", language, "texts", "*", ""))):
        shipped = releases.load(folder, language).released()
        sources = [packs.parse_source(p, language) for p in sorted(glob.glob(os.path.join(folder, "*.md")))]
        out.update((s.id, s) for s in sorted(sources, key=lambda s: s.order) if s.id in shipped)
    return out


def levels(texts: dict[str, packs.SourceText]) -> list[str]:
    return sorted({t.level for t in texts.values()})


def level_range(names: list[str]) -> str:
    """at A1, at A1 and A2, or from A1 to B2."""
    if len(names) < 3:
        return "at " + " and ".join(names)
    return f"from {names[0]} to {names[-1]}"


def titles(texts: dict[str, packs.SourceText], language: str) -> str:
    parts = []
    for level in levels(texts):
        items = "".join(f"<li>{escape(t.title)}</li>" for t in texts.values() if t.level == level)
        parts.append(f'<div><h3>{level}</h3><ul lang="{language}">{items}</ul></div>')
    few = " few" if len(parts) < 3 else ""
    return f'<div class="titles{few}">{"".join(parts)}</div>'


def _word(entry: dict[str, str], pressed: bool) -> str:
    data = {key: entry[key] for key in ("meaning", "form", "note", "card") if key in entry}
    if "card" in entry:
        # The form starts with the dictionary form, as the app's word cards show it: "il fiore, noun, …".
        data["front"] = re.split(r", | = ", entry["form"])[0]
    attributes = "".join(f' data-{key}="{escape(value)}"' for key, value in data.items())
    word = escape(entry["word"])
    return f'<button type="button" aria-pressed="{str(pressed).lower()}"{attributes}>{word}</button>{entry.get("after", "")}'


def passage(source: dict, text: packs.SourceText, language: str) -> str:
    """A text's sentences to tap. They must be the text's own, word for word."""
    whole = " ".join(text.sentence_texts())
    words = [w for p in source["paragraphs"] for w in p]
    if source["opens"] not in [w["word"] for w in words]:
        raise SiteError(f"passages.json: {text.id} opens with {source['opens']!r}, which isn't one of its words")
    paragraphs, opened = [], False
    for entries in source["paragraphs"]:
        line = " ".join(w["word"] + w.get("after", "") for w in entries)
        if line not in whole:
            raise SiteError(f"passages.json: {line!r} isn't in {text.id}")
        buttons = []
        for w in entries:
            pressed = not opened and w["word"] == source["opens"]
            opened = opened or pressed
            buttons.append(_word(w, pressed))
        paragraphs.append(f"<p>{' '.join(buttons)}</p>")
    first = text.level == FIRST_LEVEL
    hidden = "" if first else " hidden"
    return (f'<article class="passage target" id="{language}-{text.level}" lang="{language}" data-for="{language}"'
            f' data-color="{source["color"]}"{" data-first" if first else ""}{hidden}>'
            f"<h2>{escape(text.title)}</h2>{''.join(paragraphs)}</article>")


def level_button(text: packs.SourceText, language: str) -> str:
    pressed = str(text.level == FIRST_LEVEL).lower()
    return f'<button type="button" aria-pressed="{pressed}" data-passage="{language}-{text.level}">{text.level}</button>'


def fields(passages: dict[str, list[dict]], links: dict[str, str]) -> dict[str, str]:
    out = {key: escape(value) for key, value in links.items()}
    for language in LANGUAGES:
        texts = released_texts(language)
        chosen = []
        for source in passages[language]:
            text = texts.get(id_prefix(language) + source["text"])
            if text is None:
                raise SiteError(f"passages.json: {source['text']} isn't a released text")
            chosen.append((source, text))
        shown = [t.level for _, t in chosen]
        if FIRST_LEVEL not in shown:
            raise SiteError(f"passages.json: {language} needs an {FIRST_LEVEL} text, which the page opens with")
        if len(set(shown)) < len(shown):
            raise SiteError(f"passages.json: {language} has two texts at one level, but a level has one button")
        out.update({
            f"{language}.count": str(len(texts)),
            f"{language}.levels": level_range(levels(texts)),
            f"{language}.titles": titles(texts, language),
            f"{language}.buttons": "".join(level_button(t, language) for _, t in chosen),
            f"{language}.passages": "\n".join(passage(s, t, language) for s, t in chosen),
        })
    return out


def render(template: str, passages: dict[str, list[dict]], links: dict[str, str]) -> str:
    if not links["waitlist"]:
        template = re.sub(r"[ \t]*<!-- waitlist -->.*?<!-- /waitlist -->\n", "", template, flags=re.S)
    values = fields(passages, links)

    def value(m: re.Match) -> str:
        if m.group(1) not in values:
            raise SiteError(f"index.html: unknown field {m.group(1)!r}")
        return values[m.group(1)]

    return re.sub(r"\{\{([\w.]+)\}\}", value, template)


def _read(name: str) -> str:
    with open(os.path.join(SITE, name), encoding="utf-8") as fh:
        return fh.read()


def build(out: str) -> None:
    page = render(_read("index.html"), json.loads(_read("passages.json")), json.loads(_read("links.json")))
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    for name in ASSETS:
        source, target = os.path.join(SITE, name), os.path.join(out, name)
        (shutil.copytree if os.path.isdir(source) else shutil.copyfile)(source, target)
    shutil.copyfile(ICON, os.path.join(out, "icon.png"))
    with open(os.path.join(out, "index.html"), "w", encoding="utf-8") as fh:
        fh.write(page)


def main() -> int:
    try:
        build(OUT)
    except (SiteError, packs.PackError, releases.ReleaseError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(f"Landing page in {OUT}/index.html")
    return 0


if __name__ == "__main__":
    sys.exit(main())
