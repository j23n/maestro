@.apple-ci/claude/j23n.md
@.apple-ci/claude/apps.md

# Italian learning app

Native SwiftUI app (iPhone, iPad, Mac) for learning Italian, and next German (HANDOFF.md 5.3), through graded reading and listening, with an offline dictionary, verb tables, grammar reference and a spaced-repetition "Remember" deck. Full spec: `HANDOFF.md`. Read it before making product or data-model decisions.

## Non-negotiables

- **Offline first.** Every feature but Talk works in airplane mode. No runtime network calls except CloudKit sync, Background Assets pack downloads and Talk's use of Apple's cloud model (HANDOFF.md 3.12).
- **No backend.** No accounts, analytics servers or APIs of our own.
- **Text first.** The reader shows clean text. No highlighting layers, colour coding or inline glosses. Help appears only when the learner taps or selects.
- **Practice comes from the text.** No standalone conjugation drills or grammar quizzes. After a text, optional practice (HANDOFF.md 3.9) asks about the text and drills its words, grammar point, verbs and conversation in the text's own sentences, with no scores. Its questions are answered with the text at hand and never come back later (HANDOFF.md 3.7). Remember's review (HANDOFF.md 3.4) brings back the flashcards the learner chose to keep and the drills they needed help with in practice, and nothing else.

## Stack

- Swift 6, strict concurrency. SwiftUI multiplatform with a native macOS target (not Catalyst). Minimum OS: iOS, iPadOS and macOS 26 (the exact version is `deploymentTarget` in `project.yml`). It must not exceed the SDK of the hosted runners' default Xcode, which CI and TestFlight build with.
- Content: bundled read-only SQLite via GRDB, FTS5. Built offline by a script in `tools/`; never modified on device.
- Learner data: SwiftData + CloudKit private database. Preferences in `NSUbiquitousKeyValueStore`.
- Scheduling: FSRS-6 behind a `Scheduler` protocol. The schedule is computed from review logs into a local-only store (`ScheduleState`, `cloudKitDatabase: .none`) and never syncs.
- Speech: `AVSpeechSynthesizer` (it-IT, de-DE). Translation: Apple Translation framework (test on device; it does not run in the Simulator).

## Build, CI and TestFlight

- `make` is the interface, as in every j23n app (`.apple-ci/claude/apps.md`, j23n/apple-ci's README): `make bootstrap`, `make test` (every package in `Packages/` and the pipeline's pytest tests in `tools/`), `make build`, `make test-app`, `make ci-linux`, `make ci-macos`.
- **The app's content isn't in git.** A build in Xcode brings `App/Resources/Content` up to date with the full dictionaries and copies it into the app (`tools/xcode_content.sh`), so a pull needs nothing else. `make content` builds the same folder for tests and development, from a small sample when the dictionaries aren't downloaded, and the `make` builds bundle what it made.
- **New texts and packs:** when the owner asks for a pack or a text on a topic, or for changes after reviewing one, follow the `new-pack` skill (`.claude/skills/new-pack/SKILL.md`). It ends in a proof page (`make proof PACK=inverno`) and a pull request, not a release.
- **Releasing texts** (HANDOFF.md 6.3): a text ships once a release in its collection's `pack.yaml` adds it. `make release PACK=inverno` writes the release and saves the texts' sentence IDs; run it after editing a released text too, and commit what it changes. `make update-dictionary LANGUAGE=it` moves to the newest dictionary dump. Agents release texts only when the owner asks.
- **CI** (`.github/workflows/ci.yml`): Linux runs `make ci-linux` on every push. GitHub never builds the app by itself: a change that needs the Mac's build is built and tested on the owner's Mac with `make ci-macos` before it merges. This replaces apps.md's "When CI runs", so neither agents nor Claude's review add the `ci:mac` label. The owner can still start the Mac's job on GitHub by hand (Actions › CI › Run workflow, or the `ci:mac` label).
- **TestFlight** (`.github/workflows/testflight.yml`): the owner pushes a `v*` tag on `main`; the tag's version becomes `MARKETING_VERSION` and the build number is the commit count. Agents never push such a tag or run `make archive` or `make testflight`.

## In-app feedback

The app doesn't use FeedbackKit, so apps.md's "In-app feedback (FeedbackKit)" rules, its revision pin included, don't apply here. Add it only when the owner asks. Its reports go to GitHub over the network, so adding it also needs an exception to "Offline first" above, for Debug builds.

## SwiftData + CloudKit rules (break these and sync breaks)

- No `@Attribute(.unique)`. Deduplicate in the merge pass.
- Every property optional or with a default; every relationship optional.
- Never rename, delete or change the type of a property once the schema is deployed to Production. Add new properties instead.
- `ReviewLog` is append-only and authoritative; the FSRS schedule is a local cache rebuilt from logs, never a synced field.
- Cards reference content by stable string IDs (`lemmaID`, `senseID`, `grammarID`), never by copying entries.
- Merge pass: dedupe cards on `itemKey` after resolving IDs through `id_redirect`; keep the oldest, never edit logs, never merge or delete a card whose IDs the local content DB doesn't know.

## Content IDs and form tags (HANDOFF.md 6.5)

- Lemma and sense IDs come only from the ID registry in `content/<lang>/ids/`, written by the pipeline, and so do sentence IDs once a text is released. Never edit or invent them by hand. Grammar topic slugs are the file names in `content/<lang>/grammar/`; the grammar base (`content/<lang>/grammar/base.yaml`) lists every syllabus point and the topic that covers it.
- German IDs all start with `de:` (lemmas, senses, grammar topics and base points, texts); the pipeline adds the prefix, so file names don't carry it. Italian lemma and sense IDs start with `it:`; other Italian IDs have no prefix, and an ID without one is Italian.
- Verb forms use only the form tags in HANDOFF.md 6.5 (`cond.pass.1p`); labels are rendered from tags, never stored.
- Pack text is NFC; token and sentence ranges are UTF-16 `[start, length]`. `PackModels.swift` defines the pack format.

## Code layout (suggested)

- `Packages/LexiconKit`: lookup cascade, forms, entries
- `Packages/GrammarKit`: verb tables, grammar topics
- `Packages/SRSKit`: FSRS, log replay
- `Packages/PackKit`: pack sources, the library's rules, what's new
- `Packages/SpeechKit`: TTS, sentence and word highlighting
- `Packages/SyncStore`: SwiftData models, merge pass
- `Packages/MaestroKit/Sources/PracticeKit`: Practise's parts, a text's steps, drill grading, stepped feedback, role-play, seeded shuffles, what to revisit
- `Packages/MaestroKit/Sources/TalkKit`: a conversation's turns, the check of its words, tips
- `App/`: SwiftUI screens per platform
- `tools/`: content database, pack and landing page build scripts
- `site/`: the landing page on GitHub Pages (`site/README.md`); `make site` builds it and `pages.yml` deploys it from `main`
- `content/<lang>/` (`it`, `de`): pack sources in `texts/` (Markdown + front matter, and a `pack.yaml` per collection), `talk/` topics to talk about after a text, `grammar/` topics and base, `functions.yaml` communicative functions with their phrases, `curriculum/` level plans, `frequency/` word list, `facts/` lists of facts with their sources, `ids/` registry
- `content/schema/`, `content/fixtures/`: shared by every language

## Conventions

- UI copy in English; target-language strings marked with their language (`it-IT`, `de-DE`) for VoiceOver, through `Text(target:)` and `AttributedString(target:)`.
- Touch targets ≥ 44 pt on iOS. Every icon-only button has an accessibility label.
- Colors and type come from `design/tokens.json`, through `Theme` and `Font.reading`, `.display` and `.ui`. Use New York for text in the language the learner reads, Young Serif for titles and Figtree for the rest of the interface.
- Text needs a contrast of at least 4.5 to 1 and a control's edge 3 to 1, in light and dark. Never tell something by color alone.
- Write tests for the lookup cascade, conjugation generation, FSRS replay, the sync merge pass, drill generation, session building and drill grading.
