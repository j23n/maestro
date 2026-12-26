# maestro

An app for iPhone, iPad and Mac for learning Italian and German by reading and listening.

## Building the app

After a fresh clone and after every pull:

```sh
git pull
xcodegen
open Maestro.xcodeproj
```

Then build in Xcode. The first build downloads the dictionaries (about 140 MB) and takes a few minutes longer. A build after a pull that changed the texts takes a minute or two longer, and works offline unless the dictionaries changed too.

A Mac needs Xcode, XcodeGen (`brew install xcodegen`) and, to run the app on a device, `export J23N_TEAM=<your team ID>` in the shell's profile.

## License

Copyright (c) 2026 j23n.

The code is under the Mozilla Public License 2.0:

> This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0. If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.

The MPL doesn't cover what's listed here.

**All rights reserved.** You may not reuse these without permission:

- The learning content: the texts, talk topics, grammar pages, phrases, level plans and lists of facts in `content/*/texts`, `talk`, `grammar`, `functions.yaml`, `curriculum` and `facts`, and the sentences in `content/*/ids/sentences.tsv` and `site/passages.json`. Public-domain works aren't included; their front matter says so.
- The artwork: the app icon, logo, faces and collection pictures in `App/Resources/AppIcon.icon`, `App/Resources/Assets.xcassets`, `site/faces`, `site/collections`, `site/logo.svg` and `site/logo.png`.
- The name Maestro, as the app's name.

**Under their own licenses:**

- Dictionary data from [Wiktionary](https://en.wiktionary.org) through [kaikki.org](https://kaikki.org), CC BY-SA 4.0: `content/*/ids/lemmas.tsv` and `senses.tsv`, the samples in `tools/tests/fixtures`, the dumps in this repository's releases, and the dictionary tables in the database the build makes from them (`content.sqlite`). That file's grammar and phrase tables (`grammar_topic`, `phrase_function`, `phrase` and `reference_sentence`) hold learning content and stay reserved.
- Word frequencies from [FrequencyWords](https://github.com/hermitdave/FrequencyWords), CC BY-SA 4.0: `content/*/frequency`.
- Fonts, SIL Open Font License 1.1: `App/Resources/Fonts` and `site/fonts`, each with its license beside it.

Test fixtures that copy any of this keep its terms, table by table in a database: `content/fixtures` and `Packages/MaestroKit/Tests/*/Fixtures`.
