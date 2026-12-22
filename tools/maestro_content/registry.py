"""The ID registry (HANDOFF.md 6.5).

Lemma and sense IDs are minted once and never reused. content/<lang>/ids/lemmas.tsv and senses.tsv hold
every ID with the gloss it is recognized by, so a rebuild from a newer dump keeps old IDs. IDs start with
the language (it:andare:v, de:Haus:n); German headwords keep their capitals.
Sense codes are hash-derived, so the same dump always yields the same IDs.
"""

from __future__ import annotations

import base64
import csv
import hashlib
import os
from dataclasses import dataclass, field

from .normalize import fold, nfc


# Languages whose headwords keep their capitals: German spells every noun with one (Haus, Essen).
KEEPS_CASE = {"de"}


def headword_key(headword: str, pos: str, language: str = "it") -> str:
    hw = nfc(headword.strip())
    if pos != "propn" and language not in KEEPS_CASE:
        hw = hw.lower()
    return hw.replace(" ", "_")


def base_lemma_id(headword: str, pos: str, language: str = "it") -> str:
    return f"{language}:{headword_key(headword, pos, language)}:{pos}"


def sense_fingerprint(senseid: str | None, wikidata: str | None, lemma_id: str, gloss: str) -> str:
    if senseid:
        return f"senseid:{senseid}"
    if wikidata:
        return f"wikidata:{wikidata}"
    return f"gloss:{lemma_id}|{fold(gloss).strip()}"


def _code(fingerprint: str, length: int) -> str:
    digest = hashlib.sha256(fingerprint.encode("utf-8")).digest()
    return base64.b32encode(digest).decode("ascii").lower()[:length]


def _numbered(base: str, n: int) -> str:
    return base if n == 1 else f"{base}:{n}"


def _rows(directory: str | None, name: str, width: int) -> list[list[str]]:
    """A registry file's rows; none when it doesn't exist."""
    path = os.path.join(directory or "", name)
    if not directory or not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", newline="") as fh:
        next(fh, None)  # the header
        return [row for row in csv.reader(fh, delimiter="\t") if len(row) >= width]


@dataclass
class Registry:
    language: str = "it"
    lemmas: dict[str, str] = field(default_factory=dict)  # ID -> its first gloss, folded
    senses: dict[str, tuple[str, str]] = field(default_factory=dict)  # ID -> (fingerprint, last gloss)
    used_senses: set[str] = field(default_factory=set)
    saved: set[str] = field(default_factory=set)  # the IDs the committed files hold
    _glosses: dict[str, set[str]] = field(default_factory=dict)  # lemma ID -> its senses' glosses, folded

    # --- persistence ---
    @classmethod
    def load(cls, directory: str | None, language: str = "it") -> "Registry":
        reg = cls(language=language)
        for row in _rows(directory, "lemmas.tsv", 2):
            reg.lemmas[row[0]] = row[1]
        for row in _rows(directory, "senses.tsv", 2):
            lemma_id = row[0].split("#", 1)[0]
            fingerprint = row[2] if len(row) > 2 else sense_fingerprint(None, None, lemma_id, row[1])
            reg.senses[row[0]] = (fingerprint, row[1])
            reg._glosses.setdefault(lemma_id, set()).add(fold(row[1]).strip())
        reg.saved = set(reg.lemmas) | set(reg.senses)
        return reg

    def save(self, directory: str) -> None:
        """Writes lemmas.tsv (ID, first gloss) and senses.tsv (ID, gloss, and the fingerprint when it
        isn't the gloss)."""
        os.makedirs(directory, exist_ok=True)
        senses = []
        for sid, (fingerprint, gloss) in self.senses.items():
            derived = sense_fingerprint(None, None, sid.split("#", 1)[0], gloss)
            senses.append([sid, gloss] if fingerprint == derived else [sid, gloss, fingerprint])
        for name, header, rows in (("lemmas.tsv", "id\tfirst gloss", [[k, v] for k, v in self.lemmas.items()]),
                                   ("senses.tsv", "id\tgloss\tfingerprint, when it isn't the gloss", senses)):
            with open(os.path.join(directory, name), "w", encoding="utf-8", newline="") as fh:
                fh.write(f"# {header}  (written by tools/maestro_content; never edit by hand)\n")
                csv.writer(fh, delimiter="\t", lineterminator="\n").writerows(sorted(rows))

    def unsaved(self) -> list[str]:
        """IDs this build minted that the committed files don't hold yet."""
        return sorted((set(self.lemmas) | set(self.senses)) - self.saved)

    # --- minting ---
    def lemma_ids(self, headword: str, pos: str, entries: list[list[str]]) -> list[str]:
        """The IDs of a dump's entries for one headword and part of speech, each given as its glosses.

        An entry keeps the ID of the registered homograph with its first gloss, else of any it shares a
        gloss with. When several fit, the one whose glosses are most alike wins. A word that has one entry and one registered ID keeps it even when every gloss
        was reworded. Anything else is a new homograph and gets the next number, never a used one."""
        base = base_lemma_id(headword, pos, self.language)
        folded = [[fold(g).strip() for g in glosses] for glosses in entries]
        free = []
        while (cid := _numbered(base, len(free) + 1)) in self.lemmas:
            free.append(cid)
        known = len(free)
        result: dict[int, str] = {}

        def take(i: int, cid: str) -> None:
            result[i] = cid
            free.remove(cid)

        def alike(i: int, cid: str) -> tuple[int, int]:
            """Sorts the best match first: most shared glosses, then fewest others."""
            ours, theirs = set(folded[i]), self._glosses.get(cid, set())
            return -len(ours & theirs), len(ours ^ theirs)

        pairs = sorted((self.lemmas[c] != g[0], *alike(i, c), i, n, c)
                       for i, g in enumerate(folded) for n, c in enumerate(free))
        for other_first, shared, _, i, _, cid in pairs:
            if (shared < 0 or not other_first) and i not in result and cid in free:
                take(i, cid)
        if known == 1 and len(entries) == 1 and free:
            take(0, free[0])
        for i in range(len(entries)):
            if i not in result:
                known += 1
                result[i] = _numbered(base, known)
        for i, cid in result.items():
            self.lemmas[cid] = folded[i][0]
        return [result[i] for i in range(len(entries))]

    def sense_id(self, lemma_id: str, fingerprint: str, gloss: str) -> str:
        for length in range(4, 13):
            sid = f"{lemma_id}#{_code(fingerprint, length)}"
            known = self.senses.get(sid)
            if known is None or known[0] == fingerprint:
                self.senses[sid] = (fingerprint, gloss)
                self.used_senses.add(sid)
                return sid
        raise ValueError(f"sense code collision for {lemma_id}")

    def retired_senses(self) -> list[tuple[str, str]]:
        """Senses minted earlier that the current dump no longer has: (id, last gloss)."""
        return [(sid, v[1]) for sid, v in self.senses.items() if sid not in self.used_senses]
