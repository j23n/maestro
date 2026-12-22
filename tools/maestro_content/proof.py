"""A pack's proof: what a reviewer reads before its texts are released.

    make proof PACK=natale [LANGUAGE=de] [TEXTS=natale-01,natale-02]

Reads the built pack, so it shows what the app will: every linked word's meaning and every drill. It writes
these files into .build/proof/, named after the language and the pack:

    it-natale.html        the page for the reviewer: texts beside their English, word help on tap, questions,
                          checker findings, facts with their sources, and every word and drill in a list
    it-natale-reader.md   only what a learner sees, with the questions but not their answers, for a proofreader
                          who hasn't seen the text
    it-natale-words.tsv   every distinct linked word of each text, its meaning and its form, to check the links
    it-natale-drills.tsv  every drill, as the learner sees it, with its answer

The page's template is proof.html. Everything in it is escaped, since facts and texts are only data to it.
"""

from __future__ import annotations

import json
import os
import re
import sqlite3
from html import escape

from . import curriculum, drills, drills_de

TEMPLATE = os.path.join(os.path.dirname(__file__), "proof.html")
YES_NO = {"yes": "Yes", "no": "No", "notStated": "Not stated"}


class ProofError(ValueError):
    pass


def load_texts(packs_dir: str, pack: str, only: list[str]) -> tuple[dict, list[tuple[dict, dict]]]:
    """The pack's manifest, and each text's manifest entry with its built file, in reading order."""
    folder = os.path.join(packs_dir, pack)
    path = os.path.join(folder, "manifest.json")
    if not os.path.exists(path):
        raise ProofError(f"no built pack {pack!r} in {packs_dir}; run make content CONTENT=full")
    with open(path, encoding="utf-8") as fh:
        manifest = json.load(fh)
    entries = sorted(manifest["texts"], key=lambda t: t["order"])
    if only:
        entries = [t for t in entries if t["id"].split(":")[-1] in only]
        if missing := set(only) - {t["id"].split(":")[-1] for t in entries}:
            raise ProofError(f"{pack} has no built text {', '.join(sorted(missing))}")
    out = []
    for entry in entries:
        with open(os.path.join(folder, entry["file"]), encoding="utf-8") as fh:
            out.append((entry, json.load(fh)))
    return manifest, out


# --- words ----------------------------------------------------------------------------------

class Meanings:
    """What the app shows for a token: its gloss in this text, else its sense's, else the entry's first."""

    def __init__(self, conn: sqlite3.Connection, language: str):
        self.conn, self.language = conn, language
        self.table = drills_de if language == "de" else drills

    def gloss(self, item: dict) -> str:
        if item.get("gloss"):
            return item["gloss"]
        row = None
        if item.get("senseID"):
            row = self.conn.execute("SELECT gloss FROM sense WHERE id = ?", (item["senseID"],)).fetchone()
        elif item.get("lemmaID"):
            row = self.conn.execute("SELECT gloss FROM sense WHERE lemma_id = ? AND retired = 0 ORDER BY ord LIMIT 1",
                                    (item["lemmaID"],)).fetchone()
        return row[0] if row else ""

    def form(self, tag: str) -> str:
        """ind.pres.3s -> presente, lui, lei. A tag without a label stays as it is."""
        key, person = curriculum.form_key(tag), curriculum.form_person(tag)
        if key not in self.table.TENSE_LABEL:
            return tag
        return ", ".join(x for x in (self.table.TENSE_LABEL[key], self.table.PERSON_LABEL.get(person or "")) if x)

    def of(self, item: dict, surface: str) -> dict:
        """One word or unit: surface, headword, part of speech, form, meaning, note and grammar topics."""
        lemma = item.get("lemmaID", "")
        fields = lemma.split(":")
        details = [self.form(item["form"])] if item.get("form") else []
        details += [item[k] for k in ("gn", "case", "agree") if item.get(k)]
        return {"surface": surface, "headword": fields[1].replace("_", " ") if lemma else "",
                "pos": fields[2] if lemma else "", "form": ", ".join(details), "gloss": self.gloss(item),
                "note": item.get("note", ""), "grammar": ", ".join(item.get("grammar", []))}


def sentence_words(sentence: dict, meanings: Meanings) -> dict[int, list[dict]]:
    """What a tap on each token opens: its unit first when it is in one, then its own entry.
    A contraction shows its preposition's meaning, as in the app's HelpContent."""
    out: dict[int, list[dict]] = {}
    units = {i: u for u in sentence.get("units", []) for i in u["tokens"]}
    for i, tok in enumerate(sentence["tokens"]):
        if tok.get("pos") == "PUNCT" or tok.get("pos") == "NUM" and not tok.get("lemmaID"):  # 42, not sette
            continue
        found = [meanings.of(units[i], units[i]["surface"])] if i in units else []
        if found and not tok.get("lemmaID") and not tok.get("parts"):
            out[i] = found  # a separable verb's particle has no entry of its own
            continue
        if tok.get("parts"):  # zum shows zu, with the article's case
            parts = tok["parts"]
            shown = {**parts[0], **{k: v for k, v in parts[-1].items() if k in ("case", "gn")},
                     **{k: tok[k] for k in ("gloss", "note", "grammar") if tok.get(k)}}
            found.append(meanings.of(shown, tok["t"]) | {"headword": " + ".join(p["t"].lower() for p in parts)})
        else:
            found.append(meanings.of(tok, tok["t"]))
        out[i] = found
    return out


# --- drills ---------------------------------------------------------------------------------

def describe_drill(drill: dict, sentences: dict[str, dict]) -> tuple[str, str]:
    """(what the learner sees, the answer) of a drill, each on one line."""
    kind = drill["kind"]
    shown = drill["prompt"]
    if "before" in drill:
        shown += f" {drill['before']}____{drill['after']}"
    elif drill.get("translation"):
        shown += f" {drill['translation']}"
    elif drill.get("focus") and drill.get("sentence") in sentences and kind != "row":
        shown += f" {sentences[drill['sentence']]['text']}"
    if drill.get("cue"):
        shown += f" ({drill['cue']})"
    if drill.get("options"):
        shown += " [" + " / ".join(drill["options"]) + "]"
    if drill.get("tiles"):
        shown += " [" + " / ".join(drill["tiles"] + drill.get("distractors", [])) + "]"
    if kind == "match":
        answer = "; ".join(" = ".join(p) for p in drill["pairs"])
    elif kind == "row":
        answer = ", ".join("/".join(c["forms"]) for c in drill["cells"])
    elif kind == "find":
        answer = ", ".join(sentences[t["s"]]["tokens"][t["t"]]["t"] for t in drill["targets"])
    elif kind == "roleplay":
        shown += "".join(" [" + " / ".join(turn["chips"]) + "]" for turn in drill["turns"] if turn.get("chips"))
        answer = " ".join(a for turn in drill["turns"] for a in turn.get("answers", []))
    else:
        answer = " or ".join(drill.get("answers", []))
    return shown, answer


# --- the files ------------------------------------------------------------------------------

def reader_view(texts: list[tuple[dict, dict]]) -> str:
    """The texts and their questions as a learner gets them: no English, no answers."""
    out = []
    for entry, text in texts:
        out += [f"# {entry['id']}: {text['title']} ({text['level']})", ""]
        for block in text["blocks"]:
            line = " ".join(f"[{s['id']}] {s['text']}" for s in block["sentences"])
            out.append(f"{block['speaker']}: {line}" if block.get("speaker") else line)
        out += ["", "Questions:", ""]
        for q in text["questions"]:
            options = q["options"] if q["type"] == "choice" else ["yes", "no", "not stated"]
            out.append(f"{q['id']}. {q['prompt']} " + " ".join(f"({chr(97 + i)}) {o}" for i, o in enumerate(options)))
        out.append("")
    return "\n".join(out)


def words_table(texts: list[tuple[dict, dict]], meanings: Meanings) -> str:
    rows = ["text\tsentence\tsurface\theadword\tpos\tform\tmeaning"]
    for entry, text in texts:
        rows += ["\t".join((entry["id"], sid, w["surface"], w["headword"], w["pos"], w["form"], w["gloss"] or "MISSING"))
                 for sid, w in distinct_words(text, meanings)]
    return "\n".join(rows) + "\n"


def drills_table(texts: list[tuple[dict, dict]]) -> str:
    rows = ["text\tsentence\tpart\tthe learner sees\tanswer"]
    for entry, text in texts:
        sentences = sentences_by_id(text)
        rows += ["\t".join((entry["id"], d["sentence"], d["strand"], *describe_drill(d, sentences))) for d in text.get("drills", [])]
    return "\n".join(rows) + "\n"


def sentences_by_id(text: dict) -> dict[str, dict]:
    return {s["id"]: s for b in text["blocks"] for s in b["sentences"]}


def distinct_words(text: dict, meanings: Meanings) -> list[tuple[str, dict]]:
    """Each different word help in the text once, with the first sentence it comes from."""
    seen: dict[tuple, tuple[str, dict]] = {}
    for block in text["blocks"]:
        for s in block["sentences"]:
            for words in sentence_words(s, meanings).values():
                for w in words:
                    key = (w["surface"].lower(), w["headword"], w["pos"], w["form"], w["gloss"])
                    seen.setdefault(key, (s["id"], w))
    return list(seen.values())


def _sentence(sentence: dict, meanings: Meanings, language: str) -> str:
    words = sentence_words(sentence, meanings)
    encoded = sentence["text"].encode("utf-16-le")  # token ranges count UTF-16 code units (HANDOFF.md 6.3)
    out, pos = [], 0
    for i, tok in enumerate(sentence["tokens"]):
        start, length = tok["r"]
        out.append(escape(encoded[pos * 2:start * 2].decode("utf-16-le")))
        surface = escape(encoded[start * 2:(start + length) * 2].decode("utf-16-le"))
        if i in words:
            missing = any(not w["gloss"] for w in words[i])
            out.append(f'<span class="w{" missing" if missing else ""}" '
                       f'data-w="{escape(json.dumps(words[i], ensure_ascii=False))}">{surface}</span>')
        else:
            out.append(surface)
        pos = start + length
    out.append(escape(encoded[pos * 2:].decode("utf-16-le")))
    return f'<p lang="{language}">{"".join(out)}</p>'


def _question(q: dict, language: str) -> str:
    if q["type"] == "choice":
        options = [(o, en, i == q["answer"]) for i, (o, en) in enumerate(zip(q["options"], q["optionsEN"]))]
    else:
        options = [(label, "", key == q["answer"]) for key, label in YES_NO.items()]
    items = "".join(f'<li{" class=key" if right else ""}><span lang="{language}">{escape(o)}</span>'
                    + (f' <span class="en">{escape(en)}</span>' if en else "") + ("<b>Answer</b>" if right else "") + "</li>"
                    for o, en, right in options)
    return (f'<div class="q"><p><span lang="{language}">{escape(q["prompt"])}</span> <span class="en">{escape(q["promptEN"])}'
            f'</span> <small>{escape(", ".join(q["answerSentences"]))}</small></p><ul>{items}</ul></div>')


def _facts(markdown: str) -> str:
    """A facts file (content/<lang>/facts/<text-id>.md) as HTML: paragraphs, bullets, numbered sources and links."""
    out, open_list = [], ""
    for line in markdown.splitlines():
        if line.startswith("# "):
            continue
        m = re.match(r"(-|\d+\.)\s+(.*)", line)
        kind = "" if not m else "ul" if m.group(1) == "-" else "ol"
        if kind != open_list:
            out += [f"</{open_list}>"] * bool(open_list) + [f"<{kind}>"] * bool(kind)
            open_list = kind
        body = re.sub(r"https?://[^\s<]+", lambda u: f'<a href="{u.group(0)}">{u.group(0)}</a>',
                      escape(m.group(2) if m else line))
        if m:
            out.append(f"<li>{body}</li>")
        elif body.strip():
            out.append(f"<p>{body}</p>")
    return "".join(out + [f"</{open_list}>"] * bool(open_list))


def _table(head: tuple[str, ...], rows: list[tuple[str, ...]], language: str) -> str:
    """A table whose first column is in the target language."""
    body = "".join("<tr>" + "".join(f'<td{f" lang={language}" if i == 0 else ""}>{escape(c)}</td>' for i, c in enumerate(r))
                   + "</tr>" for r in rows)
    return ('<div class="scroll"><table><thead><tr>' + "".join(f"<th>{h}</th>" for h in head)
            + f"</tr></thead><tbody>{body}</tbody></table></div>")


def text_section(entry: dict, text: dict, findings: list[curriculum.Finding], facts: str, topics: dict,
                 meanings: Meanings) -> str:
    language, short = meanings.language, entry["id"].split(":")[-1]
    rows = []
    for block in text["blocks"]:
        for n, s in enumerate(block["sentences"]):
            speaker = f'<b class="who">{escape(block["speaker"])}</b>' if block.get("speaker") and n == 0 else ""
            rows.append(f'<div class="s{" first" if n == 0 else ""}"><small>{s["id"]}</small><div>{speaker}'
                        f'{_sentence(s, meanings, language)}</div><p class="en">{escape(s["translation"])}</p></div>')
    teaches = ", ".join(topics[t].title if t in topics else t for t in entry["grammar"]["introduces"])
    meta = [f'{entry["words"]} words', f"teaches {teaches}" if teaches else "", entry.get("status") or "reviewed",
            f'in season {entry["window"]}' if entry.get("window") else ""]
    errors = [f for f in findings if f.error]
    checks = "".join(f'<li{" class=error" if f.error else ""}><b>{escape(f.check)}</b> {escape(f.message)}</li>'
                     for f in errors + [f for f in findings if not f.error])
    words = [(w["surface"], w["headword"], " ".join(x for x in (w["pos"], w["form"]) if x), w["gloss"] or "missing", sid)
             for sid, w in distinct_words(text, meanings)]
    new = "".join(f'<li><b lang="{language}">{escape(w["word"])}</b> {escape(w["gloss"])}</li>' for w in text.get("newWords", []))
    sentences = sentences_by_id(text)
    drill_rows = [(*describe_drill(d, sentences), d["strand"]) for d in text.get("drills", [])]
    return "".join([
        f'<section id="{short}"><header><span class="level {text["level"]}">{text["level"]}</span>'
        f'<h2 lang="{language}">{escape(text["title"])}</h2><p>{escape(" · ".join(m for m in meta if m))} · {short}</p></header>',
        f'<div class="text">{"".join(rows)}</div>',
        '<h3>Questions</h3><div class="qs">' + "".join(_question(q, language) for q in text["questions"]) + "</div>",
        f'<h3>Words it practices</h3><ul class="new">{new}</ul>' if new else "",
        f"<h3>Checks</h3><ul class=checks>{checks}</ul>" if checks else "<h3>Checks</h3><p>The checker found nothing.</p>",
        f"<details><summary>Facts and sources</summary><div>{_facts(facts)}</div></details>" if facts else "",
        f"<details><summary>Every word ({len(words)})</summary>"
        + _table(("Word", "Entry", "Form", "Meaning", "In"), words, language) + "</details>",
        f"<details><summary>Every drill ({len(drill_rows)})</summary>"
        + _table(("The learner sees", "Answer", "Part"), drill_rows, language) + "</details></section>"])


def page(manifest: dict, texts: list[tuple[dict, dict]], findings: dict[str, list[curriculum.Finding]],
         facts: dict[str, str], topics: dict, meanings: Meanings) -> str:
    nav = "".join(f'<li><a href="#{e["id"].split(":")[-1]}"><span class="level {t["level"]}">{t["level"]}</span>'
                  f'<span lang="{meanings.language}">{escape(t["title"])}</span>'
                  + (f'<small>{n} to look at</small>' if (n := sum(f.error for f in findings[e["id"]])) else "<small>checks pass</small>")
                  + "</a></li>" for e, t in texts)
    drafts = sum(e.get("status") == "draft" for e, _ in texts)
    names = {"it": "Italian", "de": "German"}
    summary = f'{names[meanings.language]}, {len(texts)} text{"s" if len(texts) != 1 else ""}'
    if drafts:
        summary += (". " + ("All are drafts" if drafts == len(texts) and drafts > 1 else "It is a draft" if len(texts) == 1
                            else f"{drafts} are drafts") + " that no native speaker has reviewed")
    with open(TEMPLATE, encoding="utf-8") as fh:
        out = fh.read()
    body = "".join(text_section(e, t, findings[e["id"]], facts.get(e["id"], ""), topics, meanings) for e, t in texts)
    # One pass, so a placeholder's name inside a text is never replaced.
    fields = {"TITLE": escape(manifest["title"]), "SUMMARY": escape(summary) + ".", "NAV": nav, "TEXTS": body}
    return re.sub(r"\{\{(TITLE|SUMMARY|NAV|TEXTS)\}\}", lambda m: fields[m.group(1)], out)


def load_facts(facts_dir: str) -> dict[str, str]:
    """The lists of facts by text name. A list belongs to the text its file is named after and to every text
    its "Texts: a-01 (A1), a-02 (A2)." line names, so the texts of one story share a list."""
    lists: dict[str, str] = {}
    shared: dict[str, str] = {}
    for file in sorted(os.listdir(facts_dir)) if os.path.isdir(facts_dir) else []:
        name, ext = os.path.splitext(file)
        if ext != ".md":
            continue
        with open(os.path.join(facts_dir, file), encoding="utf-8") as fh:
            lists[name] = fh.read()
        for line in re.findall(r"^Texts:(.*)$", lists[name], re.M):
            shared |= {text: lists[name] for text in re.findall(r"[a-z0-9-]+-\d+", line)}
    return shared | lists


def run(conn: sqlite3.Connection, lib: curriculum.Library, packs_dir: str, facts_dir: str, pack: str, out_dir: str,
        only: list[str] | None = None) -> list[str]:
    """Writes the pack's proof and returns their paths, the page first."""
    manifest, texts = load_texts(packs_dir, pack, only or [])
    by_id = {t.id: t for t in lib.texts}
    if gone := [e["id"] for e, _ in texts if e["id"] not in by_id]:
        raise ProofError(f"{', '.join(gone)} was built from a source that is gone; run make content CONTENT=full")
    findings = {e["id"]: curriculum.check_text(lib, by_id[e["id"]]) for e, _ in texts}
    lists = load_facts(facts_dir)
    facts = {e["id"]: lists[name] for e, _ in texts if (name := e["id"].split(":")[-1]) in lists}
    meanings = Meanings(conn, lib.language)
    os.makedirs(out_dir, exist_ok=True)
    base = os.path.join(out_dir, f"{lib.language}-{pack}")
    files = {f"{base}.html": page(manifest, texts, findings, facts, lib.topics, meanings),
             f"{base}-reader.md": reader_view(texts), f"{base}-words.tsv": words_table(texts, meanings),
             f"{base}-drills.tsv": drills_table(texts)}
    for path, content in files.items():
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(content)
    return list(files)
