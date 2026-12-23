`make content` writes each language's content database and starter text packs here, one folder per
language: `it/content.sqlite` and `it/packs/`, `de/content.sqlite` and `de/packs/` (HANDOFF.md 5.3).
Git ignores everything in this folder except this file. When there is no content here, building the app in
Xcode builds it first, with the full dictionaries (`tools/xcode_content.sh`). It never updates content
that is already here: run `make content` after pulling new texts.
