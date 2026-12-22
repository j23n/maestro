from maestro_content.registry import Registry, base_lemma_id, sense_fingerprint


def saved(reg: Registry, directory) -> Registry:
    reg.save(str(directory))
    return Registry.load(str(directory))


def mint(reg: Registry, headword: str, pos: str, *entries: list[str]) -> list[str]:
    """The entries' lemma IDs, with their senses registered as a build does."""
    ids = reg.lemma_ids(headword, pos, list(entries))
    for lemma_id, glosses in zip(ids, entries):
        for g in glosses:
            reg.sense_id(lemma_id, sense_fingerprint(None, None, lemma_id, g), g)
    return ids


def test_lemma_ids_and_homographs():
    assert Registry().lemma_ids("pesca", "n", [["peach"], ["fishing"]]) == ["it:pesca:n", "it:pesca:n:2"]
    assert base_lemma_id("Bologna", "propn") == "it:Bologna:propn"
    assert base_lemma_id("essere d'accordo", "phr") == "it:essere_d'accordo:phr"


def test_homograph_numbers_survive_reordering(tmp_path):
    reg = Registry()
    mint(reg, "pesca", "n", ["peach"], ["fishing"])
    # the new dump lists fishing first; it keeps its number
    assert mint(saved(reg, tmp_path), "pesca", "n", ["fishing"], ["peach"]) == ["it:pesca:n:2", "it:pesca:n"]


def test_homographs_with_the_same_first_gloss_keep_their_ids(tmp_path):
    reg = Registry()
    mint(reg, "anglo", "n", ["Angle", "Englishman"], ["Angle"], ["Angle", "English language"])
    assert mint(saved(reg, tmp_path), "anglo", "n", ["Angle", "English language"], ["Angle"], ["Angle", "Englishman"]) \
        == ["it:anglo:n:3", "it:anglo:n:2", "it:anglo:n"]


def test_a_reworded_entry_keeps_its_id(tmp_path):
    reg = Registry()
    mint(reg, "casa", "n", ["house"])
    mint(reg, "pesca", "n", ["peach", "peach tree"], ["fishing", "catch"])
    again = saved(reg, tmp_path)
    assert mint(again, "casa", "n", ["house, home"]) == ["it:casa:n"]
    # recognized by the gloss it still shares, not by its place
    assert mint(again, "pesca", "n", ["the act of fishing", "catch"], ["peach (fruit)", "peach tree"]) \
        == ["it:pesca:n:2", "it:pesca:n"]


def test_a_new_homograph_never_takes_a_used_number(tmp_path):
    reg = Registry()
    mint(reg, "pesca", "n", ["peach"], ["fishing"])
    again = saved(reg, tmp_path)
    assert mint(again, "pesca", "n", ["peach"], ["raffle"]) == ["it:pesca:n", "it:pesca:n:3"]


def test_unsaved_ids_are_the_ones_the_files_lack(tmp_path):
    reg = Registry()
    mint(reg, "casa", "n", ['a "house"\tor home'])
    assert len(reg.unsaved()) == 2
    again = saved(reg, tmp_path)
    mint(again, "casa", "n", ['a "house"\tor home'])
    assert again.unsaved() == []
    before = (tmp_path / "senses.tsv").read_bytes()
    again.save(str(tmp_path))
    assert (tmp_path / "senses.tsv").read_bytes() == before
    mint(again, "cane", "n", ["dog"])
    assert again.unsaved()[0] == "it:cane:n"


def test_fingerprints_from_the_source_survive_saving(tmp_path):
    reg = Registry()
    sid = reg.sense_id("it:andare:v", "senseid:x1", "to go")
    assert saved(reg, tmp_path).sense_id("it:andare:v", "senseid:x1", "to go, to walk") == sid


def test_sense_codes_are_deterministic_and_prefer_source_ids():
    fp = sense_fingerprint(None, None, "it:andare:v", "to go")
    a = Registry().sense_id("it:andare:v", fp, "to go")
    b = Registry().sense_id("it:andare:v", fp, "to go")
    assert a == b and a.startswith("it:andare:v#") and len(a.split("#")[1]) == 4
    assert sense_fingerprint("x1", "Q1", "it:a:v", "g") == "senseid:x1"
    assert sense_fingerprint(None, "Q1", "it:a:v", "g") == "wikidata:Q1"


def test_retired_senses_are_reported(tmp_path):
    reg = Registry()
    old = reg.sense_id("it:andare:v", "gloss:old", "to walk")
    reg.save(str(tmp_path))
    again = Registry.load(str(tmp_path))
    again.sense_id("it:andare:v", "gloss:new", "to go")
    assert (old, "to walk") in again.retired_senses()
