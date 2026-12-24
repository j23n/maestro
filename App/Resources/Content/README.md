Each language's content database and starter text packs, one folder per language: `it/content.sqlite` and
`it/packs/`, `de/content.sqlite` and `de/packs/` (HANDOFF.md 5.3). Git ignores everything in this folder
except this file.

Every build in Xcode brings them up to date, with the full dictionaries, and copies them into the app
(`tools/xcode_content.sh`). `make content` builds them for tests and development.
