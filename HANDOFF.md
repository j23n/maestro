# Italian Learning App: Project Handoff

As of 2026-11-02. This file is the single source of truth for the project. Paste it into a new project as context.

Related artifacts (private until shared):
- Plan doc: https://claude.ai/artifact/1XmB2MpMvtVEvxBNW7UhzP
- Remember and Look up mocks, 2026-12-23 (Look up is option C): https://claude.ai/artifact/FMFERFR2wRocuHp7Bsboxv. They win over the structure mocks for these two tabs.
- Structure mocks, agreed 2026-12-22 (Today, Texts, a text's page, Remember, Look up): https://claude.ai/artifact/9FET45YQeXWEfEZZRFJoow. Section 2.1 describes them.
- First mocks (iPhone, iPad, Mac): https://claude.ai/artifact/BGAkN5oybVfToot5mK8efQ. The structure mocks win where the two disagree.
- Spec fixes proposal, approved 2026-10-31 (content IDs, form tags, learner model, pack format, minimum OS): https://claude.ai/artifact/6W2dzw9WVXqJAZuJY2buaE. Its decisions are folded into sections 3.4, 5, 5.1, 5.2, 6.2, 6.3, 6.5 and 9 below.

Where this file and the plan doc disagree, this file wins. The plan doc still describes grammar highlight layers, conjugation drills and a "vocab trainer"; all three were replaced by the decisions below. Practice drills came back in a different shape on 2026-11-02: only after a text, built from its own sentences, and grew into sessions on 2026-11-05 (section 3.9).

---

## 1. The product in one paragraph

A native app for iPhone, iPad and Mac that teaches Italian through reading and listening. Learners read graded texts (100 texts, A1 to B2) as plain text. When they tap a word or phrase they get help: meaning in context, the dictionary form, a grammatical analysis, and why that form is used. Anything from that help (a word, a verb form, a grammar point) can be kept in **Remember**, a flashcard deck reviewed with spaced repetition, always shown in the sentence it came from. A full offline dictionary, verb tables and grammar reference sit behind it. Listening uses on-device text-to-speech. Everything works offline; progress syncs over iCloud; there is no server.

German comes next, in the same app, as a second target language (section 5.3). Everything below describes Italian unless it says otherwise; German follows the same rules with its own content.

## 2. Decisions so far

| Area | Decision |
| --- | --- |
| Platforms | iPhone, iPad, Mac. One SwiftUI codebase with a native macOS target (not Mac Catalyst). |
| Offline | Every feature but Talk (3.12) works in airplane mode. The network is used only for iCloud sync, optional text-pack downloads and Talk. |
| Backend | None. The learner's Apple ID is the identity; CloudKit private database is the only cloud. |
| Reading | Text first. The reader shows clean text with no highlighting, colour coding or grammar layers. Help appears only on tap: in a sheet (iPhone) or on a card beside the word (iPad and Mac). The card lies over the page, so the text never moves. |
| Grammar | Reference (lookup, verb tables, grammar pages), plus optional practice after each text: its questions, new words, grammar point, verbs and, for dialogues, what its people say, all in the text's own sentences, with stepped hints and no scores (3.9). Remember brings back the drills that needed help (3.4). No standalone drills or quizzes. The grammar base lists every A0 to B2 point and the page that covers it. |
| Remember | Replaces the "vocab trainer". Three kinds of item: Word, Verb form, Grammar point. Reviewed as flashcards (FSRS scheduling), front shows the original sentence with the item highlighted. What needed help in practice is listed and reviewed with them (decided 2026-12-23; 3.4). |
| Library | 100 texts across A1 to B2, shown once each, by collection, with a level filter. Today suggests the next one by "good fit" (share of words the learner already knows). |
| Navigation | Tabs: Today, Texts, Remember, and a separate Look up search tab (decided 2026-12-22; section 2.1). The app opens on Today. Settings has its own place in the sidebar on the iPad and the Mac, and a button on Today on the iPhone (decided 2026-12-23). |
| Listening | On-device TTS (`AVSpeechSynthesizer`). Player with "Show text" and "Listen first" modes, sentence-by-sentence navigation, repeat, speed. |
| Questions | Each text has comprehension questions, answered with the text at hand; a wrong answer shows the sentence that answers it. A text is a tool to learn the language, so what happens in it never has to be remembered, and the questions never come back later (decided 2026-12-28). |
| Languages | Italian, then German (decided 2026-11-02). One app; the learner picks a language at onboarding and can switch in Settings. One language is active at a time, and every tab shows only that language (section 5.3). |
| iPhone help sheet | The sentence translation was removed (user feedback). The iPad and Mac card still shows it: open question. |

### 2.1 App structure

Decided 2026-12-22, from the structure mocks. All of it is in the app. Talk (3.12) is there for the first five texts.

| Before | Now |
| --- | --- |
| No start page | **Today** (3.10): the next lesson, then what is worth reviewing |
| Read and Listen, each with its own lists of the same texts | **Texts** (3.5): every text once, by collection |
| Remember | **Remember** (3.4): what is due, with the answers hidden until the review, and what needed help in practice |
| Dictionary and Reference, each with its own search | **Look up** (3.2, 3.3): one search, with the reference pages under it and what the latest texts use |
| A session plan with a length and a switch per stage | **A text's page** (3.11): Read, Listen, Practise, Talk |

- Everything the learner can do with a text starts on that text's page. No tab repeats a list of texts for one activity.
- Today only points at things that live in another tab, so nothing depends on it.
- On the iPad and the Mac, a sidebar lists Today, Texts, Remember, Look up and Settings, then the collections. The iPad starts with it in landscape, and with tabs at the top in portrait, where the sidebar would lie over the page. Look up's search field is at the top of its own column (3.3).

## 3. Functional spec

### 3.1 Reader and tap-for-help

- Text is plain, serif, comfortable size (19 pt iPhone, 21 pt Mac, 22 pt iPad in the mocks). Only the current selection is highlighted.
- Tap a word, or select a phrase, to open help: in a sheet on the iPhone, on a card beside the word on the iPad and the Mac. The card never moves the text. It scrolls with it, moves when another word is tapped, and closes with a tap beside it, its close button or Escape. Help contains:
  - The tapped words, a play button, and the meaning in this context ("we would go").
  - Lemma and analysis: `andare · condizionale passato · noi`.
  - Splits for contractions and clitics: `dal = da + il`, `dammelo = da' + me + lo`.
  - A short "why this form" note when there is a grammar point (e.g. "future in the past: condizionale passato after a past verb, where English says *would*").
  - **Remember** rows, one per item that can be kept: Word (`andare`, to go), Verb form (`saremmo andati`, cond. passato, noi), Grammar (`Future in the past`). Each toggles Remember / Added.
  - Links: open the verb page, open the dictionary entry.
- Read aloud and text-size controls in the reader toolbar. The questions are the first part of Practise (3.9). The end of the text has one button, "Practise this text"; reaching the end is what marks the text read, whether or not the learner taps it.

### 3.2 Dictionary

The dictionary is reached through Look up's search (3.3), a tap in a text, or a link from another page.

Lookup cascade, stopping at the first hit:
1. Normalise input (lowercase, trim, split elisions: `dall'Italia` → `dall'` + `Italia`). An articulated preposition is its preposition and its article (`nella` → `in` + `la`), before anything else spelled like it (`agli`, also the plural of *aglio*), unless its part of speech in a sentence says otherwise (3.12).
2. Exact headword.
3. Inflected form → lemma (`andavamo` → `andare`, imperfetto, noi). Show the parse. Names are capitalized, so this step and the one before also try the capitalized spelling (`roma` finds *Roma*), and list a name after the other readings.
4. Clitic split for verb + pronoun forms (`dammelo`).
5. `NLTagger` lemma as a last resort.
6. Fuzzy: FTS5 prefix, then accent-insensitive ("did you mean *perché*").
7. Several words: offer sentence translation.

German follows the same cascade, with these changes:
- Nouns are capitalized too, so `haus` finds *Haus*.
- There is no elision split. A two-word query that isn't a phrase is tried as a separable verb before step 7 (`rufe an` → *anrufen*).
- Step 4 is replaced by two steps: umlauts typed as two letters (`haeuser` → *Häuser*), then a compound split on the longest known tail (`Haustür` = *Haus* + *Tür*). Both run before the `NLTagger` lemma. A name missing from the dictionary can read as a compound (*Darmstadt* = *Darm* + *Stadt*); that is accepted.
- A form spelled alike in several cases shows once per gender and number, as the nominative where there is one.
- Step 6's accent-insensitive match also reads ß as ss (`strasse` suggests *Straße*).

Ambiguous forms list every reading (`canti` → cantare indicativo presente tu; cantare congiuntivo presente io/tu/lui; canto, noun plural). Each reading has a Remember button.

Entry page: headword with article, IPA, gender, plural, numbered senses with examples, common phrases, "In your texts" occurrences, related words, source credit ("Entry from Wiktionary, CC BY-SA").

English → Italian search runs over English glosses; weaker, so curate the most frequent words by hand.

### 3.3 Look up: words, verbs, grammar and useful phrases

- **Home.** The Look up tab opens with the search field and, in this order: Browse, which links to the full lists of Verbs, Grammar and Useful phrases, then From your texts, then Lately (the last words looked up). Browse comes first so that it is always in the same place. On the iPad and the Mac the page is a column beside the page it opens.
- **From your texts.** Decided 2026-12-23. The texts opened last, three on the iPad and the Mac, the latest first, each with "reading now", "read on Monday" or, for another one left unfinished, "begun last week" (`PracticeKit.RecentTexts`). Reading, listening, practising or talking counts as opening a text. A text leads to a page of what it uses: its grammar topics (the one it introduces first, then the more advanced), its verbs (those in a form of that topic first, then the other tenses, then the present) and its useful phrases, each with the text's own sentence, leading to the reference page. Until the learner picks something, the page beside the column is that of the latest text. The iPhone shows the latest text only, with one topic, one verb and one phrase, and "All from this text". A learner who hasn't opened a text sees neither.
- **Search** covers everything in one field: dictionary words and forms (3.2), any verb form (`andavamo` finds *andare*, imperfetto, noi), a grammar topic, what to say in either language (*order*, *caffè*), and the titles of texts. Close spellings are offered only when nothing else matches.
- **The answer comes first.** A result opens with what the learner typed, its meaning, its analysis and a Remember button, then links to the entry, the verb and the grammar topic, then the sentences of the learner's own texts that use it.

- **What needed help.** A page that Remember lists from practice (3.4) opens with the sentence that led there, its translation, its text and "Got it"; a function's shows the line it answers too.
- **Useful phrases.** One page for each communicative function (`functions.yaml`), listed by situation: ways to say it in the language and English, each with a play button, how the learner's texts say it (each with a Remember button for a Phrase card, 3.4), and what people say next in the texts' conversations.
- **Examples.** Every full-sentence example has its English below it. Its words, and the words and forms a page writes in italics, open tap-for-help (3.1). That holds in tables too. A table too wide for the page wraps its text up to three columns; a wider one scrolls sideways, and its edge fades while more lies beyond it. A sentence from a text uses the pack's analysis, and a page's own example or phrase the same analysis, which the content build makes from the sentence and its English (`tools/maestro_content/reference.py`, table `reference_sentence`). A word outside an example uses the dictionary's most frequent reading and lists the others.
- Verb page: lemma, meaning, badges (irregular, auxiliary, conjugation group), participle and gerund, a banner for the form the learner came from, mood tabs, tense blocks with irregular forms in bold orange, the looked-up form highlighted. Each tense links to the grammar topic that says when to use it.
- Mac shows the full table at once (indicativo presente, imperfetto, passato remoto, futuro; congiuntivo presente, imperfetto; condizionale; imperativo).
- Compound tenses are generated from auxiliary + past participle, with agreement for *essere* verbs (`andato/a/i/e`). Store the auxiliary per verb (some take both).
- Reflexive and pronominal verbs (`lavarsi`, `andarsene`) are modelled explicitly.
- Grammar pages: when it is used, how it is formed (table), common irregulars, examples from the learner's own texts, those read first, and a Remember button. A tense's examples are found by its form tags, since packs tag only what a tap should explain (`grammar_topic.forms`).

### 3.4 Remember and review

- Item kinds: **Word**, **Verb form**, **Grammar**, **Phrase** (decided 2026-12-29: a sentence from a text that does a communicative function, kept to practice the grammar it uses).
- Each item has a key that identifies it across devices (section 6.5): Word `word|lemmaID|senseID`, Verb form `verbForm|lemmaID|formTag` (no sense: a form is the same whatever the meaning), Grammar `grammar|grammarID`, Phrase `phrase|functionID|sentenceID`.
- Every item keeps its source text and sentence, plus a snapshot of the sentence so the card renders on devices without that pack. Items added from the dictionary or a verb page snapshot an example sentence from the entry, or show the headword alone. The card front is that sentence with the item highlighted (several ranges, so split units like *non l'**ho** mai **visto*** work), plus a prompt:
  - Word: "What does it mean?"
  - Verb form: "Which verb, tense and person?"
  - Grammar: "What is this construction, and how would you say it in English?"
  - Phrase: "How would you say this?"
- Back: the answer, a one-line explanation, and for verb forms the full row (`sarei, saresti, sarebbe, saremmo…`). A Word card for a noun also shows its gender and article (`treno — il treno (masculine)`). A Phrase card shows the function's name, its English and the ways to say it.
- **Auto-add.** Decided 2026-12-29. A word the learner taps for help in the reader or looks up in the dictionary is kept as a Word card automatically, when it has no card yet. A word the learner deleted stays deleted: auto-add never restores it. Verb forms, grammar points and phrases are still kept manually.
- **Phrases from weak grammar.** Decided 2026-12-29. A sentence in a text the learner has read that does a communicative function (`@fn`) and uses a grammar topic the learner hasn't mastered yet (the learner model's `weakTopics`, section 5.1) can be kept as a Phrase card from the function's page in Look up. The card quizzes the whole sentence: the learner sees it and says how to say it, then checks against the function's phrases.
- Grading: Again / Hard / Good / Easy with the next interval shown. Mac keys: Space shows answer, 1 to 4 grade.
- Scheduling: FSRS-6 via a Swift package behind a `Scheduler` protocol. Candidates: `open-spaced-repetition/swift-fsrs` (MIT, now FSRS-6), `bitbemol/swift-fsrs` (FSRS v6, unofficial, pre-1.0). The schedule is computed from the synced review logs and kept on each device (section 5.2).
- Deleting a card hides it (soft delete). Adding the same item again restores it with its review history.
- **From practice.** Decided 2026-12-23. What practice (3.9) showed the learner still needs, worked out from the drill outcomes (`PracticeKit.RevisitList`): a grammar topic, a tense of a verb, or a communicative function, each once, with its latest miss. A row is what the drill asked, without the answer (the sentence with its gap, or the line to answer), then the page that explains it, which it opens, and what happened ("needed a hint on Tuesday"). When the page's name is the answer, the row has the drill's question instead. An item leaves the list when the learner taps "Got it" on its page, when the same drill is then right on the first try, or when another drill of the page is right on the first try at least four hours later. Opening the page isn't enough. Words aren't listed: they are for cards. These items are not cards and have no FSRS schedule.
- **One review.** The cards due, then the drill of each item from practice, from the day after the miss. A drill opens the grammar rules like in Practise (3.9). Right on the first try, the item leaves the list; otherwise it comes back the next day. There is no daily limit on these drills. The due count, here, on the tab and on Today, covers both.
- **Remember tab, before the review:** how much is due (cards and items from practice), about how long it takes, the Review button, From practice, and how many cards the learner has of each kind. No answer shows before the review.
- **After the review:** "Done for today", what comes back next and when, and what was just reviewed: each card with its answer and its next date, each item from practice with its whole sentence and "got it" or "tomorrow".
- **The learner's cards** are listed by kind. Tapping a card shows its meaning. Cards due today stay hidden in the list until they are reviewed, and the page says how many.
- Settings: new items per day, daily reminder time.

### 3.5 Texts

Decided 2026-12-28, from the mocks for finding new texts (https://claude.ai/artifact/4oy7CTQG3zEPUTiCFp9z9q, version A): the page first shows what is on and what is new, and lists of texts say what each text is about.

- **A text in a list** shows its title, its first sentence, its level and about how long it takes, with one face of the people who speak in it, or its collection's picture when nobody does (section 7). A read text has a check.
- **Search and filters** are at the top. The search finds titles, first sentences, topics, collections and features, without case or accents. The filters are the level, New, In season, News, Conversations and Not read yet; a text has to fit all that are picked. With a search or a filter besides the level, the texts that fit take the place of the rest of the page, unread ones first, with a button for those at other levels.
- **The level** starts at the learner's, and a pick lasts until the app closes or the level or language changes. A collection has the same filter; one with no text at that level shows all of its texts.
- **On now.** One card for each moment of the year and story from the news whose texts' windows hold today's date (6.3): its title, English line, last day ("From the news" for a story instead), number of texts and levels. It counts texts at every level. PackKit's `onNow` puts the one that ends soonest first. The card opens its texts. The iPhone's cards scroll sideways; a wide page shows the first four, with a button for all.
- **New for you.** The first four new texts at the level (6.3), with a button for all. Without new ones it's Not read yet, and leaves out texts whose time isn't now.
- **Topics** with two texts or more at the level, the most common first. A topic is one more filter.
- **Collections**, with how many texts each has at the level. A collection is in season while the `window` of any of its texts holds today's date. Collections in season come first, the one whose window ends soonest before the others, and their unread texts in season come first in it. In the sidebar, a collection with a new text has New beside it.
- Tapping a text opens its page (3.11). Look up's search finds text titles too (3.3).
- "Known %" = share of running words in the text that the learner knows, where a word they're unsure of counts in part (5.1). Reading research suggests 95 to 98% known words for comfortable reading; Today uses it to pick the next lesson (3.10), a text's page shows it, and it guides authoring.
- Settings has What's new, with every release.

### 3.6 Listen

- Listen is a step on each text's page (3.11), not a tab. It opens with the text hidden and shows who is speaking and which sentence it is; "Show this one" reveals the current sentence. A banner offers the voice guide when only the standard voice is installed.
- Player: the text can be shown or hidden; current sentence and word highlighted; scrubber with sentence count; previous / play-pause / next sentence; speed (0.6× to 1×); repeat each sentence; voice.
- Speech uses the active language's voices: it-IT for Italian, de-DE for German. Enhanced and Premium voices must be installed by the learner in iOS Settings (Accessibility › Read & Speak › Voices); the app detects voice quality for the active language and shows a guide with the steps, which names that language and some of its voices, opens the right pane of System Settings on the Mac, and says when a better voice has arrived. There was no API to trigger the download through iOS 26; check whether iOS 27 added one (open task).
- Voices: the narrator reads in the best installed voice. Each dialogue speaker gets a voice of their gender (the text's `speakers:` line, section 6.3), a different one per speaker while enough are installed; speakers who must share a voice get a slightly different pitch. A speaker without a gender, or whose gender has no voice installed, gets the least used voice. The casting (`VoiceCasting` in PackKit) takes the voices installed for the text's language, without the robotic Eloquence voices (Eddy, Flo, Grandma…) and novelty or personal voices.
- Optional: render a text to buffers with `write(_:toBufferCallback:)` for a scrubbable timeline; background audio with Now Playing info.

### 3.7 Comprehension questions

Multiple choice and yes/no/not stated per text, in Italian with an English toggle. One question shows at a time. "Look at the text" opens the text over the question at any time, with help for its words (decided 2026-12-28). After a pick, the sentence that answers it shows; a wrong pick is marked and the learner picks again. The first pick is the one that's kept. The questions are part of working through a text and never come back for review.

### 3.8 Onboarding and settings

- First launch: checklist (dictionary built in; starter texts included; sentence translation download; enhanced voice guide; iCloud sync on) and a level pick (A1 to B2).
- Settings: iCloud sync and last sync; offline status (translation downloaded, voice quality, downloaded texts); level, text size, sentence translation in help; Remember new items per day and reminder; acknowledgements (Wiktionary, Morph-it!, Tatoeba); version.

### 3.9 Practise

Decided 2026-11-02 as a grammar practice set; widened to sessions on 2026-11-05, from the session mocks (section 4). Since 2026-12-22 it is one step of a text's page (3.11) and has no plan, length setting or stage switches of its own. The reader stays clean; the drills come after it, on their own screens. Every drill uses the text's own sentences.

- **Where.** Practise opens from a text's page, from the button at the end of the text, and from Remember's review (3.4). A text opened from elsewhere (a dictionary example, a grammar page) opens the reader, whose last button leads to Practise too.
- **Flow.** The parts run in order and start at the first one neither finished nor skipped. The part's name is the heading, a bar at the top shows all the parts, Skip moves to the next part, and closing keeps what was done. Practise is done once every part was finished or skipped; a skipped part gets no check and isn't counted in "3 of 5 parts done". With every part skipped, nothing was practised, and the text's page offers the first part again. A part the text has nothing for is left out; a text that introduces a grammar point always has a Grammar part, which explains the point even when there are no drills for it. A text finished before it had that part shows it as still to do. The first time through uses each part's `core` drills, or its first two; "Practise again" is offered from then on. It runs every part with every drill.
- **Parts,** in this order: Questions (the comprehension questions, section 3.7), Words (up to six new words: their sense in context, matching to English, recall from an English cue, dictation), Grammar (the point the text introduces, then up to two earlier points marked Review), Verbs (find the verbs of a tense, fill a tense's row, switch the person, recall the infinitive), Say it (dialogue texts: pick or type what to say for a communicative function, then a role-play). Drills from earlier texts come back in Remember's review (3.4). Each part opens with a short intro. The Grammar part's is a step of its own, the rule: the introduced point's summary, up to three of the text's sentences that carry it, then the rest of its grammar page (when it's used, how it's formed, what to watch out for), with words that open help. When the drills are on another point, the rule shown is still the introduced one, and the others are listed under it.
- **Grammar comes first.** No drill on the introduced point comes before its intro. Such a drill in the Words part moves to Verbs, and when Grammar is skipped, the next part that drills the point opens with the point's summary and a way to its rule instead.
- **Looking up a rule.** A book in the header, on every page of Practise and beside a drill in Remember's review, opens the drill's grammar page in a sheet over the drill, with the list of every topic behind it. A drill in the Grammar part also has its topic's name above it, which opens the same page. Where the topic would give the answer away ("Which form is it?"), or there is none, the book opens the list. The drill stays as it was, and looking up isn't counted as a hint.
- **Text size.** Sizes grow from the reader's (`PracticeFonts`): a drill's sentence is 1.15 times the reader's text, answers 1.05, English 0.9 and 0.8. They follow the text-size setting and the system's.
- **Formats.** `choice` (2 to 4 options, keys 1 to 4 on a keyboard; English options for meanings), `gap` (typed, with accent keys à è é ì ò ù above Check, so the keyboard never covers them), `listen` (hear a word and type it, with a slower replay), `match` (2 to 4 pairs), `build` (word tiles in order, one distractor at most), `find` (tap every token of a kind in a few lines), `row` (type the missing cells of a tense's row), `say` (an open answer to an English cue), `roleplay` (the learner takes one speaker's turns, picking a reply chip or typing one, with the turns' goals ticked off). Options appear in a seeded shuffle (FNV-1a 64 + SplitMix64 over text, drill and round) of an order the build makes independent of the answer. Word tiles and match pairs are given in answer order, so they never appear in that order.
- **Grammar recipes.** Compound tenses: pick avere or essere; type the participle; pick the agreement ending after essere; match verbs to participles. Simple tenses: pick or type the form, with the infinitive, tense and person as the cue. Articles and articulated prepositions: pick from the same family (il lo la l', al allo alla all'…). Hand-marked units with a topic (si impersonale, pronouns, future in the past): type the unit, with its gloss as the cue. One word-order drill per set, from a sentence with no part set off by punctuation that could stand elsewhere (German keeps its commas, since clause order is what it drills). Its prompt names the first word, since another part could often go first. A verb answer may be any of today's forms (devo, debbo), not an archaic or dialectal one. A set needs at least three grammar drills, or the text has none and its Grammar part only explains the rule.
- **Open answers.** Sentences tagged `@fn <function>` feed Say it; `@accept <pattern>` adds accepted answers, with `(optional)` words and `{a|b}` choices, nestable. Functions come from `content/<lang>/functions.yaml`: for Italian the Profilo della lingua italiana's functions, A1 to B1. Their IDs are frozen once shipped. Each also has the situation it is listed under and its phrases in English, for Reference (3.3). A role-play's wrong chips come from the opposite kind of turn (a price for a greeting), never from formulas that fit any turn.
- **Feedback.** Stepped: a first miss shows the drill's hint for that answer (a near miss such as *prenduto* gets "prendere has an irregular participle"), or a generic one ("Check the ending.", "There's one more."), and allows one more try; a second miss shows the answer and the rule. "Show a hint" before answering, when the drill has one, and "Show answer" at any time. A role-play's second miss shows the text's line and the conversation goes on. An answer that differs only in accents is accepted with "Watch the accent". Open answers show other ways to say it. No scores, lives or streaks.
- **Wrap-up,** "Practice done". Each part with a check, or "skipped", and the help it took ("one hint", "2 answers shown"). Then "Keep for later?": a Grammar card for a point that needed help, a Word card for a new word, a Verb form card for a verb form, each kept in the sentence it came from. "Practise again, every drill" starts over.
- **German.** German texts use their own grammar recipes (`tools/maestro_content/drills_de.py`): haben or sein, the participle, the verb form, the article in the case its phrase needs, *im* or *ins*, and a separable verb's particle. Answers typed with *ae*, *oe*, *ue* or *ss* for *ä*, *ö*, *ü* or *ß* (*haeuser*) count, like a missing accent; an answer that just drops an umlaut doesn't, since it is often another form (*hatte* for *hätte*).
- **Data.** Drills are generated when packs are built (`tools/maestro_content/drills.py` and `strands.py`), from the tokens' form tags, units and agreement, the frequency list and the function tags, and stored in the text's JSON (section 6.3). Each drill has a stable `key`, a hash of its text, recipe and content, so Review finds it again after a rebuild; drill IDs (`d<n>`) are regenerated on every build, so nothing may depend on them. Each drill's outcome is stored in `DrillLog` (section 5.1) for what Remember lists from practice (3.4).
- **Not yet.** Phrase cards from Say it (needs the Phrase kind, 3.4, and its CloudKit record), reading numbers and prices aloud, speaking (speech recognition), practice outcomes becoming Remember cards automatically, drills on texts the learner hasn't opened. German recipes for negation, word order (Verbstellung), reflexive verbs, comparison, adjective endings and time prepositions, and for the würde-Form as a unit: a German text that introduces one of these gets a set on another topic it uses, or none. Futur I has no grammar topic yet, so no text introduces it and its units get no drills.

### 3.10 Today

The app opens here. The page has three parts, and a fourth where there is room.

- **Next lesson.** One card on its collection's color: the text's first sentence, title, level and about how long it takes, with Start. When it is new, in season or from the news, the card says so. The card opens the text's page (3.11). It picks the first of these that exists, so it is never empty:
  1. A text begun but not finished, the last one opened first; the button says Continue.
  2. An unread text at the learner's level that is a good fit (90 to 97% known words), one in season first.
  3. The unread text at that level with the most known words. A new learner starts here, because few words count as known yet. Ties go by the order of Texts (3.5): the collections' order, then the text's place in its collection.
  4. The same two picks one level up, then further up, then down.
     Texts out of season wait until no other unread text is left at any level. At each level, a text waits for the others there while the grammar it introduces builds on a topic the learner still has to learn: one at their level or above that they haven't mastered (5.1). A grammar page's `prerequisites:` line names the topics it builds on.
  5. With every text read, the one whose latest `read` in `StepLog` is oldest (or `finishedAt`, without one), with "Read again".
- **Or read this**, after the lesson and beside it on a wide page: three other texts, each with the reason it's there and its first sentence, and a link to Texts. Decided 2026-12-28 (3.5). PackKit's `todayPicks` takes unopened texts at most one level above the learner's:
  1. First up to two texts with at least three words the learner is forgetting (5.1), those with the most of them first: "Practices words you're forgetting".
  2. Then one for each reason: from the news, in season (with its last day), new, and then any other text, which has its collection's name or "A conversation" instead of a reason. After that it starts over.
  3. Among texts with the same reason, one from a collection that isn't on the page yet, then the nearest level, then a new one, then the one whose window closes first.
  - A text with a window is put forward only inside it, even when it is new, so a pack can ship long before its time.
- **New in Texts**, on a wide page only: the next three of the same texts, as cards. It's called More to read when one of them isn't new.
- **Review.** One row for each kind that has something due, in this order. A kind with nothing due is left out, and so is the whole part when nothing is due. When nothing is due and no text has been read yet, one line stands in its place: "What you read comes back here to review."

| Row | What it holds | When it shows |
| --- | --- | --- |
| Remember | The cards due, of all three kinds, then the drills that needed help (3.4) | A card or an item from practice is due |
| Conversation | Talk about one text read earlier (3.11) | A read text hasn't been talked about, on a device that has Talk |

- On the iPhone, Settings opens from a button beside the title. On the iPad and the Mac it is in the sidebar.
- No streaks, scores or goals.

### 3.11 A text's page

Tapping a text anywhere in the app's lists opens its page: the title, collection, level, word count and known %, the faces of the people who speak in it, then four steps. Each can be done in any order, any number of times, and none is required.

| Step | What it opens | Its line says |
| --- | --- | --- |
| Read | The reader (3.1) | How long it takes, then when it was last read |
| Listen | The player with the text hidden (3.6) | How long it takes, then when it was last heard |
| Practise | The drills (3.9) | The text's grammar point, and how many parts are done |
| Talk | A conversation about the text | How long it takes, then when it last happened |

- A finished step has a check. Listen is finished once the text was played to its end with at least half of its sentences heard. The button at the bottom names the next thing to do: "Start reading", then the next part of Practise, then Talk. Listen stays optional and never holds the button. When everything is done, it offers Talk again, or Practise again without Talk.
- Once there is something to come back to, the page also shows the learner's last conversation and the cards kept from this text. It never lists the new words up front: three words out of context don't help anyone choose.
- **Talk** has a section of its own (3.12). On a device that can't run it, which includes every device on iOS 26, its step and Today's Conversation row are absent. On a device that can run it but is offline, both stay, say that Talk needs a connection, and point to the role-play in Practise. The scripted role-play stays in Practise, on every device.
- On the iPad and the Mac, the reader, Listen and Talk's topics have a switch between the steps, which puts the other step in the open one's place, so Back leads to where the first one was opened from: the text's page, or a dictionary entry whose example led to the reader.
- What was done is kept in `StepLog` (section 5.1).

### 3.12 Talk

Decided 2026-12-22 (the proposal and its test: https://claude.ai/artifact/V3rJUZLLvbQMkir8TUxcTr). **Built so far:** typed conversations about the first five texts, opened from the text's page. **Not yet:** Apple's entitlement, without which the cloud model doesn't answer; speaking; the last conversation on the text's page; and Today's Conversation row (3.10).

After a text, the learner talks about it with a partner played by an AI, by typing or by voice, for about six answers. There is no score.

- **Model.** Only Apple's cloud model (`PrivateCloudComputeLanguageModel`), so Talk needs a connection and iOS or macOS 27. On 60 test answers it corrected every mistake; the model on the device changed what learners said and wrote wrong German. The app needs Apple's entitlement for it, and only a build with Xcode 27 has it: one with an older Xcode has no Talk. The launch argument `-uiTalk` (Debug builds) runs Talk on a scripted stand-in.
- **Topics** are written and reviewed with the text: a partner with a life of their own to talk from (somebody in the text, or a friend who missed it), their first line, and at least six questions, the points. Without them the model only praises and drifts into vague questions. They are in `content/<lang>/talk/<text>.yaml` (section 6.3), and a text without that file has no Talk.
- **Turns.** For each answer the model fills in what the learner means (in English), whether the learner needs help, which point it brings up, and its reply. The app offers only the points left, and allows one question of the model's own between two points. A button in the bar opens the text over the conversation, so that telling its story takes no remembering (3.7). Asking back costs no answer; the button "Help me answer" does it for the learner. A learner who seems to be in distress gets a kind answer in English, from the model or, when it writes nothing, a fixed one, and the conversation ends. When the model can't answer (no connection, Apple's limit, a refusal), the learner's line stays, to try again or change.
- **Every word is in the dictionary.** The app looks up each word of a reply itself, with the lookup a tap uses; the model never names entries. A reply with a word the dictionary lacks, or with more than one word above the level's core vocabulary (`coreRank`) that neither the text nor the learner used, is asked for once more without those words. If the second one still has an unknown word, a line written for the topic takes its place. The only exception is a name the learner gave (*Kevin*), which the partner may say back.
- **Which entry a tap opens.** Most words fit several entries (*gioco* is a noun and a form of *giocare*). The part of speech in the sentence, from NaturalLanguage's tagger, decides first, then what a small word usually is (*di*, *la*), then how frequent the entry is; the others stay listed. How well the tagger does this isn't measured yet.
- **Tips.** The model corrects the learner's line in one request and judges the correction in a second one. A tip shows only if both agree and it changes more than capitals, punctuation and accents. At the end, the learner can keep the words that the tips changed in Remember.

## 4. Screen inventory (mocks)

The Remember and Look up mocks (https://claude.ai/artifact/FMFERFR2wRocuHp7Bsboxv) are the latest for those two tabs. The structure mocks (https://claude.ai/artifact/9FET45YQeXWEfEZZRFJoow) replace the Library, Remember, Lookup, Listen and session plan mocks below. They cover Today (light and dark), Texts, a text's page, the reader, Listen, a Practise drill, Remember, a card in review (and a comprehension question, since dropped from review), Look up, and the Mac's reader.

| Screen | Platform | Mock file |
| --- | --- | --- |
| Library, 100 texts | iPhone | Library.dc.html |
| Reader with tap-for-help sheet | iPhone | Main.dc.html |
| Comprehension questions | iPhone | Questions.dc.html |
| Remember list | iPhone | Remember.dc.html |
| Flashcard review (word / verb form / grammar variants) | iPhone | Review.dc.html |
| Form lookup results | iPhone | Lookup.dc.html |
| Dictionary entry | iPhone | Entry.dc.html |
| Reference (home, search, lists, grammar, phrase and verb pages, word help) | iPhone, Mac | Reference mock: https://claude.ai/artifact/2qnWx7uVvoRnizqu9d6LGk |
| Verb page | iPhone | Verb.dc.html |
| Grammar reference page | iPhone | Grammar.dc.html |
| Listen | iPhone | ListenHome.dc.html |
| Player | iPhone | Player.dc.html |
| First launch setup | iPhone | Onboarding.dc.html |
| Settings | iPhone | Settings.dc.html |
| Reader with popover help | iPad | iPadReader.dc.html |
| Practice after a text (intro, drills, summary) | iPhone | Text drills mock: https://claude.ai/artifact/6KZ1DhjeUgSCZCMzLpnihQ |
| Session after a text (plan, stages, role-play, wrap-up) | iPhone | Session mock: https://claude.ai/artifact/6kALag6nSurdFnWaBizgXA; a full text, Bologna: https://claude.ai/artifact/K2kYHeto19doGsChioPvGu |
| Library | Mac | MacLibrary.dc.html |
| Reader with inspector | Mac | Mac.dc.html |
| Dictionary and full verb table | Mac | MacDictionary.dc.html |
| Review | Mac | MacRemember.dc.html |

Not mocked yet: dark mode beyond Today, the new structure on the iPad, the Mac's Today, Texts, Listen and Settings, widgets, text-size sheet, grammar topic index, acknowledgements.

## 5. Architecture

| Layer | Choice |
| --- | --- |
| UI | SwiftUI multiplatform, native macOS target, `TabView` with a search tab on iPhone, a sidebar on iPad and Mac (2.1) |
| Language | Swift 6 with strict concurrency |
| Minimum OS | iOS / iPadOS / macOS 26.0 (decided 2026-10-31; exact value in `project.yml`). Builds with the hosted runners' default Xcode 26.6, so CI and TestFlight need no Xcode 27. Intel Macs on macOS 26 stay supported. Pack downloads are enabled at runtime only on 26.7 and later, which avoids the 26.4–26.6 Background Assets download failures |
| Content store | Read-only SQLite bundled with the app, read through a thin wrapper over the SQLite C API in LexiconKit (no third-party dependency, builds and tests on Linux), FTS5 index |
| Learner store | SwiftData + CloudKit private database for cards, review logs, progress and lookups; the FSRS schedule cache in a separate local-only SwiftData store |
| Scheduler | FSRS-6 package behind a protocol |
| Speech | `AVSpeechSynthesizer`, it-IT and de-DE voices |
| Translation | Apple Translation framework, on device after a one-time download; does not run in the Simulator |
| Lemmatizer fallback | NaturalLanguage `NLTagger` (`.lemma`, `.lexicalClass` support Italian) |
| Text delivery | Starter texts bundled; the rest as Apple-hosted Background Assets (iOS/macOS 26+) |
| Optional AI | Foundation Models framework, only on Apple Intelligence devices, never required |

Suggested Swift packages: `LexiconKit` (lookup cascade, forms, entries), `GrammarKit` (verb tables, grammar topics), `SRSKit` (FSRS, log replay), `PackKit` (pack loading, downloads, `PackStore`), `SpeechKit` (TTS, highlighting), `TranslateKit`, `SyncStore` (SwiftData models, merge pass), plus the app target.

### 5.1 Learner data model (SwiftData)

Only facts sync: what the learner kept and every review they did. The FSRS schedule is derived from the logs and lives in a separate local-only store on each device, so a review never writes to a synced record and two devices never conflict over schedule fields.

```swift
// Synced: SwiftData + CloudKit private database
@Model final class Card {
    var id: UUID = UUID()
    var itemKey: String = ""            // per kind, section 6.5
    var kind: String = "word"           // word | verbForm | grammar | phrase
    var lemmaID: String = ""            // key into the bundled content DB (section 6.5)
    var senseID: String = ""
    var formTag: String = ""            // section 6.5, e.g. "cond.pass.1p"
    var grammarID: String = ""          // e.g. "future-in-the-past"
    var phraseFunctionID: String = ""   // for phrase cards: the communicative function (section 3.3)
    var surface: String = ""            // as it appeared: "saremmo andati"
    var sourceTextID: String = ""       // empty when added from the dictionary or a verb page
    var sourceSentenceID: String = ""
    // Snapshot, so the card renders on a device without that pack
    var sentenceText: String = ""       // NFC
    var sentenceTranslation: String = ""
    var highlightRanges: String = ""    // "14:6,27:3": UTF-16 start:length, allows split units
    var createdAt: Date = Date.now
    var deletedAt: Date? = nil          // soft delete
    var restoredAt: Date? = nil         // active when deletedAt is nil or restoredAt > deletedAt
}

@Model final class ReviewLog {
    var id: UUID = UUID()
    var itemKey: String = ""            // links the log to an item, not to a card
    var cardID: UUID = UUID()           // informational only
    var reviewedAt: Date = Date.now
    var tzOffsetMinutes: Int = 0        // day boundaries in replay
    var rating: Int = 0                 // 1 Again, 2 Hard, 3 Good, 4 Easy
    var durationMs: Int = 0
    var deviceID: String = ""           // random UUID per install, kept in local UserDefaults
}

@Model final class TextProgress {
    var id: UUID = UUID()
    var textID: String = ""
    var position: Double = 0            // where reading stopped (0...1)
    var maxFractionRead: Double = 0
    var finishedAt: Date? = nil
    var answersJSON: String = ""        // {"q1": {"choice": 1, "at": "2026-10-31T15:00:00Z"}}
    var updatedAt: Date = Date.now      // when the position was last set
    var createdAt: Date = Date.now      // the merge pass keeps the oldest record
}

@Model final class LookupEntry {
    var id: UUID = UUID()
    var query: String = ""
    var lemmaID: String = ""
    var lookedUpAt: Date = Date.now
}

// Local only: its own ModelConfiguration with cloudKitDatabase: .none
@Model final class ScheduleState {
    var itemKey: String = ""
    var state: Int = 0                  // 0 new, 1 learning, 2 review, 3 relearning
    var step: Int = 0                   // learning-step index (FSRS-6)
    var stability: Double = 0
    var difficulty: Double = 0
    var reps: Int = 0
    var lapses: Int = 0
    var scheduledDays: Int = 0
    var lastReviewedAt: Date? = nil
    var lastTZOffsetMinutes: Int = 0    // day boundary of the last review
    var due: Date = Date.now
    var parametersVersion: Int = 0      // FSRS parameters it was replayed with
    var logCount: Int = 0               // logs replayed; a different count after sync means rebuild
}
```

`ScheduleState` mirrors SRSKit's `Schedule` (FSRS-6, written in-house rather than taken from a package so replay stays deterministic and Linux-testable).

The outcomes of Practise's drills (section 3.9) go in the local store too, for now:

```swift
@Model final class DrillLog {           // append-only
    var id: UUID = UUID()
    var textID: String = ""
    var drillKey: String = ""           // the drill's stable key, never its d<n> ID
    var strand: String = ""             // words, grammar, verbs, say
    var outcome: String = ""            // firstTry, afterHint, shown
    var at: Date = Date.now
    var tzOffsetMinutes: Int = 0
    var deviceID: String = ""
    var language: String = "it"
}
```

`DrillLog` follows the synced models' rules, so it can move to the synced store once its record type is deployed to CloudKit's Production schema. Until then each device has its own items from practice (3.4). "Got it" is stored beside it, one record per page:

```swift
@Model final class RevisitDismissal {
    var pageKey: String = ""            // grammar|imperfetto, verb|it:andare:v|ind.pres, function|order
    var at: Date = Date.now             // misses before it no longer list the page
}
```

What the learner did with a text (section 3.11) is a log in the local store too, under the same rules and with the same path to the synced one:

```swift
@Model final class StepLog {            // append-only
    var id: UUID = UUID()
    var textID: String = ""
    var step: String = ""               // read, listen, questions, words, grammar, verbs, say, talk
    var skipped: Bool = false           // a part of Practise passed over with Skip
    var at: Date = Date.now             // when it was finished or skipped
    var tzOffsetMinutes: Int = 0
    var deviceID: String = ""
    var language: String = "it"
}
```

That a text was read, and its answers, still sync through `TextProgress`, so a text read on another device has its check here. The synced answers also decide whether Practise's Questions part is done; its `StepLog` entries only say whether it was skipped. How often a text was read, and its other steps, are per device for now.

Preferences (level, text size, new items per day, reminder) and the FSRS parameters go in `NSUbiquitousKeyValueStore`. The new structure no longer reads `sessionShort` and `sessionOff`; their keys stay reserved.

**Known words** are derived, not stored. A lemma counts as known if it is among the most frequent ones a reader at the learner's level knows (the level plans' `knownRank`), if it is an article, preposition, pronoun or conjunction, or if its strength is 0.5 or more. Below that it counts in part, in proportion. Strength (PracticeKit's `WordStrength`, 0 to 1) is the higher of two things: how likely the learner is to recall its Word or Verb form card now, and what reading left behind. A card still being learned, or learned again after a lapse, doesn't count: Remember is already bringing it back. Reading gives 0.3 for each finished text with the lemma, halving every 30 days, and 0.15 more for each text after the first, up to 0.8 in all. Looking the lemma up adds a little for a few days, and its last five drills add or take away up to 0.5 and 0.3. The learner is forgetting a lemma when reading, drills or a card once made it known and its strength is now below 0.5. Known % uses the bundled catalog (section 6.3), so it works for texts not yet downloaded. If placement lands in v1, it adds a small `LemmaMark` model.

**Mastered grammar** is derived the same way (PracticeKit's `GrammarMastery`): how many of a topic's last ten drills were right on the first try, divided by one more than there were, so that one lucky answer doesn't count for much, and halving every 180 days, or its Grammar card's recall times 0.8, whichever is higher. A topic is mastered from 0.6 on, which two drills right on the first try reach.

### 5.2 Sync rules

- What syncs: cards, review logs, text progress, lookup history (capped), preferences, FSRS parameters. What doesn't: the schedule cache (`ScheduleState`, rebuilt per device), drill outcomes, finished steps and "Got it" (`DrillLog`, `StepLog`, `RevisitDismissal`), content DB (ships with the app), downloaded packs (re-downloaded per device), translation models and voices (system assets).
- SwiftData + CloudKit constraints: no `@Attribute(.unique)`; every property optional or defaulted; relationships optional; never rename, delete or retype a property after the schema is in Production (add new ones instead); lightweight migrations only; deploy the schema to Production in the CloudKit Dashboard before each release that changes it; private database only.
- `ReviewLog` is append-only and the source of truth. It is never edited, not even by the merge pass. After remote changes, replay an item's logs in time order into `ScheduleState`.
- Replay must give the same result on every device. The FSRS parameters (weights, desired retention, maximum interval, learning steps, short-term mode) are one versioned blob in `NSUbiquitousKeyValueStore`; changing them rebuilds every `ScheduleState`. Replay uses no fuzz, or fuzz seeded from the log's UUID. The day rolls over at 4:00 local time, using each log's `tzOffsetMinutes`.
- Merge pass after each sync:
  - Cards: duplicates are cards with the same `itemKey` after resolving IDs through `id_redirect` (section 6.5). Keep the oldest `createdAt`, ties going to the smaller UUID, and delete the rest. Logs need no moving because they point at the item. If any duplicate is active, the survivor is active.
  - A card whose IDs the local content DB doesn't know is never merged or deleted; it renders from its snapshot.
  - TextProgress: duplicates for one `textID` merge into the oldest record. `position` comes from the newest `updatedAt`, `maxFractionRead` takes the highest, `finishedAt` the earliest, and each answer the newer `at`.
  - LookupEntry: one global cap of 200, trimmed oldest first on any device.
- Keep sync behind a repository protocol so it can move to GRDB + `CKSyncEngine` if SwiftData limits bite.
- Test on real devices: same card reviewed offline on two devices; same item added offline on two devices; a card deleted on one device while the other reviews it offline; fresh install; signed out of iCloud.

### 5.3 Target languages

Decided 2026-11-02: German is added to the same app, not as a second app. The plan: https://claude.ai/artifact/NGCtsY5wjnmSVAWUdYjYhu.

- **One active language.** The learner picks Italian or German at onboarding; Settings switches. Today, Texts, Remember, Look up and Practise show only the active language. Level, new items per day, the Remember deck and due count, next lesson, lookup history and the voice are per language. The daily reminder is one reminder and counts what is due in every language. The language choice appears only when the app bundles content for more than one language.
- **Language codes.** `it` and `de` (`LanguageCore.Language`). They prefix lemma IDs today (`it:andare:v`) and every German ID (section 6.5).
- **Content per language.** Sources live in `content/<lang>/` (`texts/`, `grammar/`, `curriculum/`, `frequency/`, `ids/`); `content/schema/` and `content/fixtures/` are shared. The app bundles `Content/<lang>/content.sqlite` and `Content/<lang>/packs/`; a language is available when its database is in the bundle. Each database records its language in `meta.language`, each pack manifest in `language`.
- **Shared code.** The packages never decide a language on their own: the app passes the active `Language` in, and Italian rules (form tags, elision and clitic lookup, the conjugator, drill recipes) sit behind it until German's arrive.
- **Learner data.** `Card`, `TextProgress` and `LookupEntry` carry `language` (default `it`, so every existing record is Italian). `ReviewLog` needs none: its item key's IDs carry the language. Preferences keep `level` and `newItemsPerDay` as Italian's and add `level.de` and `newItemsPerDay.de`, so older builds keep reading the keys they know. The active language stays on the device (`UserDefaults`), because another device may not bundle the same languages. The FSRS parameters are shared.
- **Order of releases.** The language-aware build ships at least one release before any German content: an older build would show synced German cards in its deck.
- **Terms.** Form and grammar names use the target language's own terms: *condizionale passato* for Italian, *Präteritum*, *Dativ*, *Konjunktiv II* for German.

### 5.4 Landing page

A static page on GitHub Pages, from `site/` (`site/README.md`). Its headline switches the whole page between Italian and German. A visitor taps the words of a few sentences from released texts and sees their help, as in the reader. The page lists the released texts by collection, links to TestFlight's public link and has a waitlist form that posts to Keila. It loads nothing from other hosts and sets no cookies.

## 6. Content

### 6.1 Sources and licences

| Data | Source | Licence | Use |
| --- | --- | --- | --- |
| Italian→English entries, IPA, gender, plurals, verb tables | kaikki.org Italian dictionary (Wiktionary via wiktextract; rebuilt regularly) | CC BY-SA | Dictionary, verb tables, reverse index |
| Inflected form → lemma | Morph-it! (~505k forms, ~35k lemmas; newspaper corpus, gaps in everyday words) | CC BY-SA 2.0 or LGPL | Form analysis, clitics, cross-checks |
| Example sentences with translations | Tatoeba ita–eng pairs (weekly exports) | CC BY 2.0 FR (some CC0); audio per contributor, often unusable | Examples |
| Reading texts | Drafted with Claude from briefs, or written or commissioned; public-domain classics for upper levels. Never adapted from published articles: news-based texts start from our own list of facts | Yours / public domain | Library |
| Word frequency ranking | FrequencyWords, OpenSubtitles 2018, top 20,000 forms (`content/it/frequency/`) | CC BY-SA 4.0 | `lemma.freq_rank`, level core vocabulary, "Known %" |

The database built from Wiktionary and Morph-it! must be offered under CC BY-SA; app code is unaffected. Get a legal review. Credit sources in Acknowledgements.

### 6.2 Build pipeline (offline, never on device)

1. Download pinned dumps: kaikki/wiktextract Italian and German data, Morph-it!, Tatoeba ita–eng pairs; never build from "latest". `tools/content-sources.txt` pins each kaikki dump by its SHA-256 and a full build refuses any other. kaikki.org only serves its newest, so the Content sources workflow keeps our copies, each in a release of its own in this repository. `make update-dictionary LANGUAGE=…` moves to the newest dump.
2. Normalise into SQLite: `lemma`, `sense`, `form`, `conjugation`, `sentence`, `grammar_topic`, `phrase_function`, `phrase`, `reference_sentence`, `id_redirect`, plus FTS5 on headwords and glosses. All text NFC.
3. Match against the ID registry (section 6.5): reuse existing IDs, mint new ones, retire or redirect vanished ones, write the review list.
4. Map source morphology tags (Morph-it!, kaikki) to our form tags through one tested mapping table (section 6.5).
5. Validate: every Morph-it! verb form resolves to a lemma; common verbs match Wiktionary; every source tag maps; no ID used by a pack or listed as in use vanishes.
6. Stamp a content version (including the dump dates); bundle read-only.

### 6.3 Text packs

- A pack is a versioned folder: `manifest.json` plus one JSON file per text. There is one long-lived pack per collection, and it grows with every release. See `content/fixtures/manifest.json` and `content/fixtures/racconti-brevi-03.json`. PackKit's `PackModels.swift` defines the format; the fixtures are test cases for it.
- Text is stored verbatim in typed **blocks** (`prose`, `dialogue`, `message`, `list`, `sign`, `verse`). Dialogue blocks carry a `speaker` and, when the source's `speakers:` line gives it, the speaker's `gender` (`m` or `f`), which picks the voice that reads the line (section 3.6). The build warns about a speaker without a gender. Each block holds its sentences; each sentence holds its tokens.
- **Ranges.** Sentences carry `r: [start, length]` into their block's `text`, and tokens carry `r` into their sentence's `text`. Sentences also repeat their `text` for readability; the build checks it equals the slice. Ranges count UTF-16 code units (what TextKit, `NSRange` and `AVSpeechSynthesizer` use) over NFC text. The build computes UTF-16 lengths explicitly (Python's `len()` counts code points) and checks that every range slices out exactly the token's `t`. The app converts to `AttributedString` indices through one helper.
- Every token is pre-linked at build time to `lemmaID` and `senseID` (section 6.5) and carries its analysis: `pos` (Universal Dependencies UPOS), `form` (section 6.5 form tag), `agree` (participle agreement, `ms` `fs` `mp` `fp`), `gn` (gender and number of nouns and adjectives), and any `grammar` topic tags. German tokens add `case` and, on adjectives, `decl` (section 6.5), worked out from the whole noun phrase and its preposition. This powers tap-for-help without guessing; it is not shown as highlighting.
- **Which entry and sense.** The linker picks a word's entry among homographs by how common each is, by its place in the sentence and by the sentence's English translation, and its sense by the translation (*Platz* in "I don't know if I'll get a place" is "place, seat", not "square"). Where the linker is wrong, the source says so: `weg{weg:adv}` names the headword and part of speech, `Kurs{=class}` names the sense by words from its gloss, also among homographs (`Band{=modern music}`), and `@gloss` writes the meaning when no sense fits. A hint that matches nothing is a build warning.
- Contractions and clitic clusters are UD multiword tokens: the surface token (`dai`, `dammelo`) has no `pos` and lists `parts`, each with its own UPOS and lemma.
- Free text on a token is limited to `gloss` (meaning in this context) and `note` (a remark for the learner).
- **Units** (`units[]`) cover multi-token forms and phrases: `tokens` are 0-based token indices and need not be adjacent (*non l'**ho** mai **visto***). A token belongs to at most one unit; tapping any token in a unit opens the unit's help.
- Each sentence has an English translation. Each text has questions with `optionsEN` for the English toggle and `answerSentences` (one or more sentence IDs).
- Each text has `drills` (section 3.9), written by the build: `id` (`d<n>`), `key` (stable across builds), `strand` (`words`, `grammar`, `verbs`, `say`), `core` (used the first time through), `kind` (`choice`, `gap`, `listen`, `match`, `build`, `find`, `row`, `say`, `roleplay`; the app skips kinds it doesn't know), `recipe`, `topic`, `sentence`, `prompt`, and per kind `before`/`after`/`r` (the gap and its UTF-16 range in the sentence), `focus` (the word to look at when there's no gap), `cue`, `options`, `optionLang`, `answers`, `accept` (open-answer patterns), `also` (other ways to say it), `near` (wrong answers keyed by their folded form, each with a hint), `hint`, `rule`, `pairs`, `tiles`, `distractors`, `translation`, `recycled`, `lemma`, `function`, `label`, `speak`, `sentences` and `targets` (a find drill's lines and tokens), `cells` and `tense` (a row), and `speaker`, `other`, `goals` and `turns` (a role-play). Texts also list their `newWords`, `verbs` and `functions` for the part intros. The build fails when a gap doesn't rebuild its sentence, an answer is missing from the options, a build drill's answer doesn't use exactly its tiles, two drills share a key, or a sentence's `@fn` names an unknown function.
- A text with topics to talk about (section 3.12) has `talk`: `coreRank` (its level's core vocabulary) and `topics`, each with `id`, `title`, `partner`, `gender`, `character`, `opening` and `points`. Topics are written in `content/<lang>/talk/<text>.yaml` rather than in the text, so that adding them to a released text needs no new release. The build fails when a topic has fewer than six points or more than 26, a line asks nothing, or the text is missing, and warns about words the dictionary lacks. Topics carry `status: draft | reviewed` like texts, and a build with `APPSTORE=1` fails while a released text's topics are a draft.
- Manifest: `id` (the collection, `de:alltag` in German, so IDs are unique across languages), `formatVersion` (the manifest's schema, now 2), `version` (the newest release), `releases` (version, date, note), the pack's `kind` and `features` when it has them, and per text its lemmas with their counts, `window`, `since` (the version that added it), `status` and `format` (the text file format it needs, now 1). Today's next lesson and Known % read the lemma counts from the manifests, so a pack needs nothing from the database but its entries.
- **Releases.** `content/<lang>/texts/<collection>/pack.yaml` names the pack and lists its releases, newest first: `version`, `date`, `note`, and the texts it `adds`, `changes` and `drops`. A text ships only once a release adds it; TestFlight archives leave the others out, and fail when a released text was edited or deleted without a new release; other builds warn, and show unreleased texts labeled Unreleased. `make release PACK=inverno` writes the next entry (its texts limited with `TEXTS=`, its note given with `NOTE=`), and refuses a text with a word the dictionary doesn't know unless `ALLOW_UNLINKED=1`. Being released and being reviewed are separate: a draft can go to TestFlight, and a build with `APPSTORE=1` fails while a released text is a draft.
- **Sources.** The app reads packs through `PackLibrary` from a list of `PackSource`s: the bundle today, downloads later. The highest version of a pack wins, wherever it is. A text this app can't read (a newer `format`, or a grammar topic it has no page for) comes from the newest older copy it can read, and without one Texts lists it under "Needs a newer app". A text the highest version dropped is gone; Remember cards keep their snapshot. The dictionary, grammar pages and functions always ship with the app.
- **New texts.** Texts and Today show the ones released after the pack versions the learner started with (kept per device; for someone who used the app before it kept them, the first releases of 2026) as New, until they're opened or their release is 60 days old. What's new, in Settings, lists every release.
- **News packs.** `attualita` (Italian) and `nachrichten` (German) hold stories about real events. Each event has four texts, one per level from A1 to B2, that tell the same story and share one feature. Their `order`s follow each other from A1 to B2, and the next event continues after them. They differ from `cronache`, whose people and places are invented so that its stories stay true for months. An event's texts are written from one list of facts with their sources and the day they were checked, in `content/<lang>/facts/`, named after the event's first text; the build doesn't read it. An easier text may use invented people who ask about the news, but what they say about it comes from the list. The list says what would make the texts out of date. A text says what each side of a dispute argues without taking one, says what is only planned, and ends with its date. When the facts change, edit the list and the texts, then release them again, or drop them. A news text has a one-time window that ends before the next expected decision.
- Pack builds fail when an ID doesn't resolve, a range doesn't match, text isn't NFC, or units overlap.
- Authoring: brief → draft → check → native-speaker review → pack. A brief is the front matter of a new text file (`make brief`, aimed at the gaps in the coverage report); `make draft` has Claude write the text and sends checker findings back for up to three rounds; `make check-texts` checks known words, new words, grammar above the level and the brief's targets against the level plans in `content/it/curriculum/`. Texts carry `status: brief | draft | reviewed`: briefs stay out of packs, and drafts are marked in the manifest and labelled Draft in the library until a native speaker has reviewed them. That LLM runs only on the author's machine; the only model the app itself uses is Talk's (3.12). Sentence IDs (`s<n>`) are assigned once and never renumbered when a text is edited after release.
- **From a prompt.** Asked for a pack in a sentence, such as "new pack about Easter in Italy", Claude follows the skill in `.claude/skills/new-pack/`: research into a list of facts with sources per text (`content/<lang>/facts/<text-id>.md`), a plan, the texts, the checks, then proofreading by agents that haven't seen the texts. The owner gets a proof page and a pull request; the texts stay unreleased until the owner asks for the release.
- **Proof.** `make proof PACK=natale` writes a pack's proof into `.build/proof/`, from the built pack, so it shows what the app will: a page with each text beside its English, word help on tap, questions, checker findings and facts, a reader's view without answers, and lists of every word and drill.
- Feature windows: a text's `window:` (`12-01..01-06`, or days from Easter such as `easter-60..easter-47`) puts it in season, so its collection comes first in Texts and Today prefers it (3.5, 3.10). A window with years, `2027-03-01..2027-04-15`, happens once and is for the news: after it the text stays in its collection and is no longer put forward. Season collections (`inverno`, then `primavera`, `estate`, `autunno`) gain texts each year; a holiday can have a collection of its own beside them (`natale`, `pasqua`, `weihnachten`, `karneval`, `ostern`); a monthly `cronache` drop covers news-inspired stories that stay true for months.
- Features: `features:` in `pack.yaml` names what Texts shows under On now (3.5), a moment of the year (*Carnevale*) or one news story: its `title`, an English `line` and its `texts`, each text in one feature at most. The dates are the texts' windows, never the feature's. Texts in no feature go by the pack's title. `kind: news`, under the pack's title, marks a pack of real events. Changing either needs no new release.
- Delivery: starter texts bundled; others as Apple-hosted asset packs (up to 200 packs, 200 GB per app; reviewed separately from builds). Packs stay on disk until `remove(assetPackWithID:)`. Use only the current `AssetPackManager` API; several methods were deprecated in 26.4 and 27.0. 26.4–26.6 had download failures, so downloads are offered only on 26.7 and later (`#available`); earlier 26.x devices read the bundled texts. Bundle enough to never block the first session; add retry and "not downloaded" states. Don't use On-Demand Resources (deprecated in iOS 27).

### 6.4 Curriculum gaps to close

1. **Scope and sequence.** Define per level the grammar points and core vocabulary; tag each text with what it uses and introduces; order texts to add one or two points at a time and recycle earlier ones. Reference: *Profilo della lingua italiana* (Spinelli & Parizzi), CEFR levels A1 to B2. Started: level plans in `content/it/curriculum/` (core vocabulary as frequency bands, length, persons, registers, block types); the grammar sequence is each topic's `level` and `order` in `content/it/grammar/`; `make coverage` reports per level what the texts cover.
2. **Vocabulary targets.** Write each text for ~95 to 98% known words at its level; make new words recur in later texts. The checker enforces the known-word share; the coverage report tracks how often new words come back. At today's text lengths a level's texts can't carry its whole core list; the dictionary and Remember cover the rest.
3. **Speaking and writing.** Currently out of scope by default. Options that fit: shadowing (optionally with on-device speech recognition), short writing prompts per text with optional on-device model feedback.
4. **A1 on-ramp.** Tiny first texts, fuller help, pronunciation basics (double consonants, c/g/sc before e/i, gli/gn, stress), survival phrases, numbers, time.
5. **Text variety and register.** Dialogues (two voices), messages, emails, signs, menus, articles; *tu* vs *Lei*. Narrative alone over-weights the passato remoto.
6. **Placement and progress.** Short placement (calibrated passages, mark unknown words); per-level progress (texts read, core words known, grammar points met).

Smaller: cultural notes. The full A0 to B2 grammar list is `content/it/grammar/base.yaml`: 351 points from the *Profilo*, 37 of them mapped to the 20 topic pages so far; the unmapped ones are the pages still to write. German's is `content/de/grammar/base.yaml`: 209 points with *Profile deutsch* as the reference, 96 of them mapped to its first 20 pages. The German texts are in `content/de/texts/`: `erste-schritte` (A1) and `alltag` (A2), one text for each of those pages, `weihnachten`, `winter`, `karneval`, `ostern` and `nachrichten` (A1 to B2), all `draft` until a native speaker reviews them.

### 6.5 Content IDs and form tags

Cards live in CloudKit indefinitely and packs reference content by ID, so IDs must survive every rebuild of the dictionary. Wiktionary reorders, splits and merges senses between kaikki dumps, so IDs are never positions in the source.

**ID formats**

| Kind | Format | Example | Minted by |
| --- | --- | --- | --- |
| Lemma | `it:<headword>:<pos>`, plus `:<n>` for the 2nd and later homograph with the same part of speech | `it:pesca:n` (peach), `it:pesca:n:2` (fishing) | Registry, when the entry is first seen |
| Sense | `<lemmaID>#<code>`, code = 4 base32 characters from a hash of the sense's fingerprint (5+ on collision) | `it:andare:v#k3fq` | Registry, when the sense is first seen |
| Grammar topic | Hand-picked kebab-case slug | `future-in-the-past` | Us, in `content/it/grammar/` |
| Text | `<collection>-<nn>` | `racconti-brevi-03` | Authoring tool |
| Sentence | `s<n>`, unique within its text | `s2` | Pack build; saved at the text's first release |

Headwords are NFC, lowercase except proper nouns; spaces in multiword lemmas become `_`. Homograph numbers are ours, assigned when an entry is first seen, never taken from Wiktionary's etymology order. Sense codes are meaningless on purpose: readable codes invite renaming, and renaming breaks synced cards.

**Languages.** Lemma and sense IDs start with their language (`it:`, `de:`). Italian grammar slugs, grammar base IDs and text IDs have no prefix; every German ID has one (`de:dativ`, `de:alltag-01`), so an ID without a prefix is Italian. An ID whose prefix this build doesn't know (`fr:` from a later build) belongs to no language here: its cards stay hidden and the merge pass leaves them alone. The pipeline adds the prefix; German file names don't carry it (`content/de/grammar/dativ.md`). German headwords keep their capitals (`de:Haus:n`, `de:essen:v`, `de:Essen:n`), because German spells nouns with one.

**Registry.** `content/<lang>/ids/` is committed for both languages. `lemmas.tsv` holds every lemma ID with its first gloss, and `senses.tsv` every sense ID with its gloss and, when it isn't the gloss, the fingerprint it was minted from: wiktextract's `senseid`, else its Wikidata QID, else lemma ID + normalised gloss. On a rebuild a sense with the same fingerprint keeps its ID. A homograph keeps its number by its first gloss, then by the glosses it shares; a new one gets the next number, never a used one. Etymology numbers are never used (they are positions and changed type in 2026). New sense codes are hash-derived, so builds are reproducible. A full build fails on an ID the registry doesn't hold; `make save-ids` or `make update-dictionary` adds it, and the diff is reviewed. IDs are edited only by the pipeline, never by hand.

**Sentence IDs.** They number a text's sentences in order until its first release. `make release` saves them with their words in `content/<lang>/ids/sentences.tsv`. After that a sentence keeps its ID when it moves or is reworded, a new sentence gets the next free number, and a removed one's number is never used again. So an edit doesn't lose the cards and drill history of the sentences it leaves alone.

| Change in the source | What the registry does |
| --- | --- |
| Sense removed | ID retired but kept in the DB with its last gloss: hidden from search, still renders on cards, never redirected to a lemma |
| Two senses merged | Losing ID redirects to the surviving sense (sense to sense only) via `id_redirect` |
| One sense split in two | Old ID stays on the closer child; the other child gets a new ID |
| Homographs reordered | Nothing; homograph numbers are ours |

The app resolves every stored ID through `id_redirect` before use and never rewrites cards for it. Grammar slugs and sentence IDs are frozen once shipped, with the same redirect rule.

**Form tags.** One tag per verb form, used by cards (`formTag`), packs (`form`), the content DB and verb tables: `mood.tense.person` for finite forms, `mood.tense` for the rest.

| Part | Codes |
| --- | --- |
| Mood | `ind` indicativo, `sub` congiuntivo, `cond` condizionale, `imp` imperativo, `inf` infinito, `ger` gerundio, `part` participio |
| Simple tense | `pres` presente, `impf` imperfetto, `prem` passato remoto, `fut` futuro |
| Compound tense, indicativo | `pp` passato prossimo, `tpp` trapassato prossimo, `tpr` trapassato remoto, `futa` futuro anteriore |
| Compound tense, other moods | `pass` passato (sub, cond, inf, ger), `tpp` trapassato (sub) |
| Imperativo | `pres` affirmative, `neg` negative (only `imp.neg.2s`, *non andare*, differs in form) |
| Person | `1s` `2s` `3s` `1p` `2p` `3p` (Lei = `3s`, Loro = `3p`) |
| Auxiliary suffix | `+e` / `+a` on compound tags, for verbs that take both (`ind.pp.3s+e` *è corso*, `ind.pp.3s+a` *ha corso*), and where the text uses another than the dictionary gives, as every reflexive verb does (`ind.pp.1s+e` *mi sono svegliata*). The verb's table shows the one the tag names |

Examples: `ind.impf.1p` (andavamo), `ind.prem.1s` (compii), `cond.pass.1p` (saremmo andati), `sub.tpp.1s` (fossi andato), `imp.pres.2s` (va'), `imp.neg.2s` (non andare), `part.pres` (cantante), `part.pass` (andato).

Not in the tag: participle agreement (`agree`), so *saremmo andati* and *saremmo andate* are one card; reflexive and pronominal verbs, which are their own lemmas (`lavarsi`, `andarsene`); clitics, which are token parts; the passive, which is a grammar topic in v1. The app turns tags into labels ("condizionale passato · noi") from one lookup table; packs and cards never store label text.

Source tags differ: Morph-it! writes passato remoto as `ind+past`, which maps to `ind.prem`. The pipeline's mapping table has tests, and the build fails on an unmapped tag.

**German form tags.** Same syntax, German codes. A tag is read in the language of its lemma, so `verbForm|de:gehen:v|ind.prat.1s` needs no language field.

| Part | Codes |
| --- | --- |
| Mood | `ind` Indikativ, `k1` Konjunktiv I, `k2` Konjunktiv II, `imp` Imperativ, `inf` Infinitiv, `part` Partizip |
| Simple tense | `pres` Präsens, `prat` Präteritum |
| Compound tense | `perf` Perfekt, `pqp` Plusquamperfekt, `fut1` Futur I, `fut2` Futur II, `wuerde` (k2 only: *würde gehen*) |
| Infinitive | `inf.pres` (*gehen*), `inf.zu` (*anzurufen*), `inf.perf` (*gegangen sein*) |
| Participle | `part.pres` (*gehend*), `part.pass` (*gegangen*) |
| Person | `1s` `2s` `3s` `1p` `2p` `3p` (Sie = `3p`) |
| Auxiliary suffix | `+h` / `+s` on compound tags, only for verbs that take both (`ind.perf.3s+s` *ist gefahren*, `ind.perf.3s+h` *hat gefahren*) |

Examples: `ind.prat.1s` (ging), `k2.prat.1s` (ginge), `k2.wuerde.1s` (würde gehen), `k1.pres.3s` (gehe), `imp.pres.2s` (geh), `part.pass` (gegangen). German tokens keep `gn`, which gains `ns` and `pl` (German plurals have no gender), and add `case` (`nom` `acc` `dat` `gen`); adjectives add `decl` (`str` `wk` `mix`). In the content DB, German nouns, adjectives, articles and pronouns carry a case tag instead of Italian's gender-number: `[comp.|sup.][decl.]case[.gn]`, such as `gen.ns` (*Hauses*), `dat.pl` (*Häusern*), `str.nom.ms` (*guter*), `comp.str.nom.ms` (*besserer*) and `acc` (*mich*); `comp` and `sup` alone are the bare comparative and superlative (*besser*). German verbs record `haben`, `sein` or `both` as their auxiliary, and nouns `m`, `f`, `n` (or two letters, such as `mn`) as their gender. Separable verbs are units (*rufe … an*), contractions are multiword tokens (*zum* = *zu* + *dem*).

**Item keys** (dedupe and log linking): Word `word|lemmaID|senseID`, Verb form `verbForm|lemmaID|formTag`, Grammar `grammar|grammarID`, Phrase `phrase|functionID|sentenceID`.

## 7. Design (from the mocks)

Decided 2026-12-22: the look is **Peach and ricotta** (https://claude.ai/artifact/CAqjt6vRKxJgGrL5X8k168, page "Peach and ricotta"): warm and pastel, dark brown ink on a cream page, with people's faces. It is still text first. The older mocks show where things go, not how they look.

- **Type.** New York for everything in the language the learner reads, 19/21/22 pt with a line height of about 1.7. Young Serif for titles: 34 pt for a page's, 21 pt for a part's. Figtree for the rest of the interface. The two fonts ship with the app, under the SIL Open Font License.
- **Colors.** `design/tokens.json` has them all. Key ones: ink `#4A3135`, secondary text `#6A5050`, page `#FFFBF4`, card `#FCEFE1`, button `#F9C9AB`, highlight `#FBDCC6`, outline `#8A6A66`.
- **Contrast.** Text has at least 4.5 to 1 against what it's on, in light and dark, and a control's edge 3 to 1. Cards may blend into the page. Nothing is told by color alone: a picked control also has an ink edge, a selected word is underlined, a right answer has a check and a wrong one a line or a cross.
- **Controls.** The main button, and whatever is picked, is peach with an ink edge. Other controls are the page's color with an outline. One main button per screen.
- **Faces** are only for people. Ten drawn faces stand for the people who speak in texts. PackKit's `FaceCasting` picks one from the speaker's name and gender. Someone who comes back in several texts keeps their face, and two people in one text share one only when the text has more women or more men than there are faces for. They show on Today's lesson, beside texts in lists, on a text's page, beside names in the reader, large while someone speaks in Listen, and in Practise.
- **Collections** have a picture each, an object that says what the collection is about, on a pastel of its own: Natale a tree, Inverno mountains in the snow, Weihnachten an Advent wreath, Primi passi and Erste Schritte a shoe, Vita quotidiana a moka pot, Alltag a bicycle, Racconti brevi an open book, Cronache and the news packs a newspaper. Pasqua has a chocolate egg, Ostern a nest of painted eggs and Karneval a jester's cap. Two moments that are part of another collection have a picture for their card under On now in Texts: Carnevale a mask and Buoni propositi a list with ticks. A new collection needs one, in the asset catalog's `Collections` and `Sidebar` and in `CollectionArt`.
- **The maestro**, the mustache of the app's icon, explains and asks: beside help's explanation, a hint or an answer, and on Remember. He never shows on a text.
- **Shape.** Cards have a radius of 22 to 28, buttons and chips are capsules.
- **Less on a screen.** No rows of chips that repeat what a list says, and a label on anything the learner could ask "what is this?" about. Levels are plain text.
- Touch targets ≥ 44 pt on iPhone/iPad. Dynamic Type, VoiceOver labels on every icon button, Italian text marked `it-IT` so VoiceOver pronounces it.
- Dark mode: a warm near-black page, `#1E1716`, with light ink. The peach, the faces and the pictures stay as they are, with dark ink on them.

## 8. Roadmap

| Phase | Scope | Gate |
| --- | --- | --- |
| 1 Foundations | Content DB pipeline, app shell on 3 platforms, SwiftData model, lookup cascade | Any word form looks up offline on all 3 devices |
| 2 Core loop | Dictionary + entry, Look up, verb pages, grammar pages, Remember (3 kinds), review, FSRS, iCloud sync | Remember on iPhone, review on Mac, no duplicates |
| 3 Read + listen | Pack format + authoring tool, library, reader with tap-for-help, questions, Listen + player, starter texts | TestFlight with native-reviewed texts |
| New structure | Today, Texts, a text's page, Remember and Look up as in 2.1 | Every feature of the old tabs is reachable in the new ones, on all 3 platforms |
| 4 Launch v1.0 | Apple-hosted packs, onboarding, settings, widgets and App Intents, accessibility | Passes App Review; CloudKit schema in Production |
| 5 After launch | Imported texts, AI-drafted questions, recorded audio, EN→IT curation, curriculum additions | Ongoing |

## 9. Open questions

- [x] Speaking and writing: in scope? **Yes, as Talk** (decided 2026-12-22; section 3.12)
- [x] Phrase as a fourth Remember kind? **Yes** (decided 2026-12-29; section 3.4). Phrase cards quiz sentences from texts that do a communicative function and use grammar the learner hasn't mastered yet.
- [ ] Sentence translation on the iPad and Mac help card: keep or remove (removed on iPhone)?
- [x] Minimum OS 26 or 27? **26.0** (decided 2026-10-31, replacing an earlier choice of 27; see section 5).
- [ ] Business model: paid, subscription, or free with paid packs?
- [ ] Learners' base language: English only for v1?
- [x] German in the same app or a second app? **The same app, with a language switch** (decided 2026-11-02; section 5.3).
- [ ] Who reviews the German texts? App name and listing once German ships ("Maestro" reads Italian)?
- [ ] Who reviews the texts (a teacher of Italian as a second language is the plan; Claude drafts them); level split (mocks use 20/28/30/22)?
- [x] Which word-frequency list, and its licence? **FrequencyWords (OpenSubtitles 2018), CC BY-SA 4.0** (decided 2026-10-31).
- [ ] Placement test in v1?
- [ ] Legal sign-off on CC BY-SA obligations.

## 10. Risks

| Risk | Mitigation |
| --- | --- |
| Writing 100 good graded texts is the biggest effort | Build the authoring tool early; start with a polished subset |
| Share-alike licences on the dictionary DB | Acknowledgements; publish the DB or build script under CC BY-SA; legal review |
| Uneven Wiktionary coverage, weak EN→IT | Hand-curate frequent words; "Report a problem" on entries |
| SwiftData schema is add-only once live | Finalise the model before the first Production deploy; keep derived state (the FSRS schedule) out of the synced schema |
| Content IDs drift between dictionary rebuilds | ID registry, pinned dumps, redirects, build fails on vanished IDs (section 6.5) |
| Asset-pack download reliability and API churn | Bundle starters; retry states; one `PackStore` wrapper |
| TTS quality depends on voices the learner installs | Onboarding guide; recorded audio later |

## 11. Sources

- kaikki.org Italian dictionary: https://kaikki.org/dictionary/Italian/index.html
- Morph-it! README and licence: https://app.unpkg.com/italian-verbs-dict@3.4.0/files/dist/readme-morph-it.txt
- Tatoeba downloads: https://tatoeba.org/en/downloads
- NLTagger language support: https://gist.github.com/mattt/36357b7ffe9370d6fc573088aed0d1f5
- Translation framework on device: https://blakecrosley.com/blog/apple-translation-framework-on-device
- TranslationSession init(installedSource:target:): https://developer.apple.com/documentation/translation/translationsession/init(installedsource:target:)
- Apple-hosted asset packs: https://developer.apple.com/help/app-store-connect/manage-asset-packs/overview-of-apple-hosted-asset-packs
- On-Demand Resources deprecation and Background Assets: https://blakecrosley.com/blog/on-demand-resources-deprecated-background-assets
- Asset-pack download failures (forum): https://developer.apple.com/forums/thread/845723
- CloudKit model rules for SwiftData: https://fatbobman.com/en/snippet/rules-for-adapting-data-models-to-cloudkit/
- swift-fsrs: https://github.com/open-spaced-repetition/swift-fsrs
- wiktextract (sense ids, Wikidata links): https://github.com/tatuylonen/wiktextract
- iOS 27 release (14 September 2026, iPhone 11 and newer): https://macrumors.com/2026/09/09/apple-announces-ios-27-release-date/
