import copy
import json
import re

import pytest

import build_site
from build_site import SiteError
from maestro_content.grammar import id_prefix

LINKS = {"address": "https://example.org/", "testflight": "https://example.org/beta", "waitlist": "",
         "source": "https://example.org/source"}


@pytest.fixture(scope="module")
def template():
    return build_site._read("index.html")


@pytest.fixture(scope="module")
def passages():
    return json.loads(build_site._read("passages.json"))


@pytest.fixture(scope="module")
def page(template, passages):
    return build_site.render(template, passages, LINKS)


def test_page_lists_every_released_text(page):
    assert "{{" not in page
    for language, name in (("it", "Italian"), ("de", "German")):
        texts = build_site.released_texts(language)
        assert f"{len(texts)} {name} texts so far" in page
        listed = "".join(re.findall(rf'<ul lang="{language}">(.*?)</ul>', page))
        assert listed.count("<li>") == len(texts)


def test_level_range():
    assert build_site.level_range(["A1"]) == "at A1"
    assert build_site.level_range(["A1", "A2"]) == "at A1 and A2"
    assert build_site.level_range(["A1", "A2", "B1", "B2"]) == "from A1 to B2"


def _plain(html):
    """A sentence of the page as text, with the exercise's answer in its gap."""
    return re.sub(r"<[^>]+>", "", re.sub(r'<span class="gap" data-answer="(\w+)".*?</span>', r"\1", html))


def test_examples_come_from_released_texts(template):
    """The exercise and the flashcard quote a text, so an edit to it has to reach the page."""
    quotes = re.findall(r'<p class="sentence target" lang="(\w+)">(.*?)</p>', template)
    assert len(quotes) == 4
    for language, html in quotes:
        sentence = _plain(html)
        whole = " ".join(s for t in build_site.released_texts(language).values() for s in t.sentence_texts())
        assert sentence[1:] in whole, sentence


def test_listen_example_counts_its_text(template):
    examples = re.findall(r'data-text="([\w-]+)">\s*<img [^>]+>\s*<p class="speaker" lang="(\w+)">(\w+)</p>\s*'
                          r'<p class="caption">is speaking. Sentence (\d+) of (\d+).</p>', template)
    assert len(examples) == 2
    for text_id, language, speaker, number, count in examples:
        text = build_site.released_texts(language)[id_prefix(language) + text_id]
        speakers = [b.speaker for b in text.blocks for _ in b.sentences]
        assert (speakers[int(number) - 1], len(speakers)) == (speaker, int(count))


def test_drill_names_the_speaker_of_its_sentence(template):
    drills = re.findall(r'<p class="says" lang="(\w+)"><img [^>]+>(\w+)</p>\s*<p class="sentence target" lang="\w+">(.*?)</p>', template)
    assert len(drills) == 2
    for language, speaker, html in drills:
        sentence = _plain(html)
        said_by = {b.speaker for t in build_site.released_texts(language).values() for b in t.blocks
                   for s in b.sentences if sentence in s.text}
        assert said_by == {speaker}, sentence


def test_each_drill_has_its_answer_among_the_options(template):
    drills = re.findall(r'<div class="drill".*?class="hint"', template, flags=re.S)
    assert len(drills) == 2
    for drill in drills:
        answer = re.search(r'data-answer="(\w+)"', drill).group(1)
        assert answer in re.findall(r">(\w+)</button>", drill)


def test_a_sentence_that_is_not_in_its_text_stops_the_build(template, passages):
    changed = copy.deepcopy(passages)
    changed["it"][0]["paragraphs"][0][0]["word"] = "Ti"
    with pytest.raises(SiteError, match="isn't in primi-passi-02"):
        build_site.render(template, changed, LINKS)


def test_an_unreleased_text_stops_the_build(template, passages):
    changed = copy.deepcopy(passages)
    changed["de"][0]["text"] = "erste-schritte-99"
    with pytest.raises(SiteError, match="isn't a released text"):
        build_site.render(template, changed, LINKS)


def test_two_texts_at_one_level_stop_the_build(template, passages):
    changed = copy.deepcopy(passages)
    changed["it"].append(changed["it"][2])
    with pytest.raises(SiteError, match="two texts at one level"):
        build_site.render(template, changed, LINKS)


def test_waitlist_shows_only_with_a_form_to_post_to(template, passages, page):
    assert "waitlist" not in page
    form = "https://keila.example.org/forms/nfrm_1"
    with_form = build_site.render(template, passages, LINKS | {"waitlist": form})
    assert f'<form action="{form}" method="post">' in with_form
    assert 'name="contact[email]"' in with_form


def test_build_writes_every_file_the_page_loads(tmp_path):
    out = tmp_path / "site"
    build_site.build(str(out))
    page = (out / "index.html").read_text(encoding="utf-8")
    style = (out / "style.css").read_text(encoding="utf-8")
    loaded = re.findall(r'<link rel="(?:icon|stylesheet|apple-touch-icon)" href="([^"]+)"|\bsrc="([^"]+)"', page)
    loaded = [href or src for href, src in loaded]
    loaded += re.findall(r'url\("([^"]+)"\)', style)
    assert len(loaded) >= 11
    for name in loaded:  # nothing from another host, so visitors' addresses go nowhere else
        assert (out / name).is_file(), name
