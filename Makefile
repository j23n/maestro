# Maestro: every command a contributor, an agent and CI run. The targets follow the build contract
# the j23n apps share (j23n/apple-ci); .apple-ci/apple.mk is a copy of its rules
# (`make update-apple-ci` refreshes it). On Linux, put /opt/swift/usr/bin on the PATH first.

SHELL := /bin/bash
PYTHON ?= python3

PROJECT_SPEC := project.yml
XCODEPROJ := Maestro.xcodeproj
SCHEME := Maestro
PLATFORMS := ios mac
# Every local package under Packages/, so a new one is tested without a change here.
SWIFT_PACKAGES := $(patsubst %/Package.swift,%,$(wildcard Packages/*/Package.swift))

# The app bundles the content database and the starter packs, built by `make content` (tools/). A build
# started in Xcode updates them itself, always with the real dictionary (tools/xcode_content.sh); the
# builds below bundle what `make content` made. Archives for TestFlight build the real dictionary from the
# kaikki.org dump; other builds use a dump already in .build/content-sources, or a small sample so they
# never wait for the download.
# CONTENT=full|auto|sample overrides. Archives also hold only released texts (content/<lang>/texts/*/pack.yaml),
# as does any build with RELEASED=1; other builds add the unreleased ones, marked so. APPSTORE=1 refuses
# to build while a released text is still a draft.
ifneq ($(filter archive archive-% testflight testflight-%,$(MAKECMDGOALS)),)
CONTENT ?= full
RELEASED ?= 1
endif
ifneq ($(filter release proof,$(MAKECMDGOALS)),)
CONTENT ?= full
endif
CONTENT ?= auto
CONTENT_FLAGS = $(if $(filter 1,$(RELEASED) $(APPSTORE)),--released) $(if $(filter 1,$(APPSTORE)),--reviewed) \
	$(if $(filter 1,$(KEEP_EXISTING)),--keep-existing)
APP_PREREQUISITES := content
# The screenshot walk-through is slow and only for `make screenshots`; the reader's UI tests run.
TEST_APP_FLAGS := -skip-testing:MaestroUITests/ScreenshotTests

include .apple-ci/apple.mk

# Tells the app's Content build phase (project.yml) that the content is already made. Only these pass it:
# the export for TestFlight isn't a build.
build-ios build-mac test-app-ios test-app-mac screenshots: XCODEBUILD_FLAGS += CONTENT_FROM_MAKE=YES
archive-%: XCODEBUILD_FLAGS += CONTENT_FROM_MAKE=YES

.PHONY: help bootstrap test test-tools content coverage check-texts brief draft proof release save-ids update-dictionary screenshots site ci-linux ci-macos clean

help:
	@echo "make bootstrap    XcodeGen and the Xcode project"
	@echo "make signing TEAM=…   your team, in Signing.xcconfig (git ignores it)"
	@echo "make test         the packages' tests and the content pipeline's (macOS and Linux)"
	@echo "make build        the app for the iOS Simulator and the Mac, unsigned"
	@echo "make test-app     the app's tests in the iOS Simulator"
	@echo "make content      the dictionary database and starter packs the app bundles (CONTENT=full for the real dictionary)"
	@echo "make coverage     what the texts cover per level, into .build/coverage.md"
	@echo "make check-texts [TEXTS=…]   check texts against their level plan and brief"
	@echo "make brief LEVEL=A2 COLLECTION=… [TITLE=…] [WINDOW=…]   a new brief aimed at the level's gaps"
	@echo "make draft TEXT=…  draft a brief's text with Claude, then check it"
	@echo "make proof PACK=inverno [LANGUAGE=de] [TEXTS=…]   the pack's review page and word list, into .build/proof"
	@echo "make release PACK=inverno [LANGUAGE=de] [TEXTS=…] [NOTE=…]   the pack's next release: its new and changed texts"
	@echo "make save-ids | update-dictionary LANGUAGE=de   save new dictionary IDs, from the pinned or the newest dump"
	@echo "make screenshots  the main screens on an iPhone and an iPad simulator, into .build/Screenshots"
	@echo "make site         the landing page (site/), into .build/site"
	@echo "make ci-linux | ci-macos   what CI runs"

bootstrap: tools project

test: swift-test test-tools

# The content pipeline's tests (tools/). Pytest exits 5 when it finds no tests, which isn't a failure.
test-tools:
	@[ ! -d tools ] || { echo "$(PYTHON) -m pytest tools"; $(PYTHON) -m pytest tools || [ $$? -eq 5 ]; }

# The target language of the content targets below (HANDOFF.md 5.3): it or de, from the command line
# (make content LANGUAGE=de). The shell's LANGUAGE is gettext's locale list, so it never counts.
# Without one, `make content` builds every language the app ships and the other targets use Italian.
CONTENT_LANGUAGES := it de
ifeq ($(origin LANGUAGE),command line)
CONTENT_LANGUAGES := $(LANGUAGE)
else
LANGUAGE := it
endif

# The dictionary databases and the starter packs, into App/Resources/Content/<lang> (git ignores them).
# The app bundles every language folder there, so builds and TestFlight archives ship each language in
# CONTENT_LANGUAGES. LANGUAGE=de builds only German.
# KEEP_EXISTING=1 keeps the content that is there, with a warning, when it can't be updated.
content:
	@[ -n "$(CONTENT_LANGUAGES)" ] || { echo "usage: make content [LANGUAGE=it|de]"; exit 2; }
	@for lang in $(CONTENT_LANGUAGES); do \
	  echo "$(PYTHON) tools/build_content.py --mode $(CONTENT) --language $$lang $(CONTENT_FLAGS)"; \
	  $(PYTHON) tools/build_content.py --mode $(CONTENT) --language $$lang $(CONTENT_FLAGS) || exit 1; \
	done

# The dictionary IDs in content/<lang>/ids (HANDOFF.md 6.5). A full build fails when it needs an ID they lack,
# which a change to the dictionary's parsing can cause: run save-ids and commit the result.
# update-dictionary does the same with kaikki.org's newest dump, and pins it in tools/content-sources.txt.
save-ids:
	$(PYTHON) tools/build_content.py --save-ids --language $(LANGUAGE)

update-dictionary:
	$(PYTHON) tools/build_content.py --refresh --language $(LANGUAGE)

# Texts: level plans in content/<lang>/curriculum, the checker, the coverage report and briefs
# (tools/maestro_content/curriculum.py). They read the content database, so build it with
# CONTENT=full first for real numbers; the sample dictionary links few words.
CONTENT_TOOL := PYTHONPATH=tools $(PYTHON) -m maestro_content

# These read one language, so their content prerequisite builds only that one.
coverage check-texts brief draft proof release: CONTENT_LANGUAGES = $(LANGUAGE)

coverage: content
	$(CONTENT_TOOL) coverage --language $(LANGUAGE)

check-texts: content
	$(CONTENT_TOOL) check --language $(LANGUAGE) $(TEXTS)

brief: content
	@[ -n "$(LEVEL)" ] && [ -n "$(COLLECTION)" ] || { echo "usage: make brief LEVEL=A2 COLLECTION=vita-quotidiana [TITLE=…] [WINDOW=12-01..01-06]"; exit 2; }
	$(CONTENT_TOOL) brief --language $(LANGUAGE) --level $(LEVEL) --collection $(COLLECTION) $(if $(TITLE),--title "$(TITLE)") $(if $(WINDOW),--window $(WINDOW))

draft: content
	@[ -n "$(TEXT)" ] || { echo "usage: make draft TEXT=content/it/texts/<collection>/<id>.md"; exit 2; }
	$(CONTENT_TOOL) draft --language $(LANGUAGE) $(TEXT)

# What a reviewer reads before a release (tools/maestro_content/proof.py): the pack's texts with their word help,
# questions, checks, facts, words and drills. TEXTS limits it to some, separated by commas.
proof: content
	@[ -n "$(PACK)" ] || { echo "usage: make proof PACK=inverno [LANGUAGE=de] [TEXTS=inverno-09,inverno-10]"; exit 2; }
	$(CONTENT_TOOL) proof --language $(LANGUAGE) --pack $(PACK) $(if $(TEXTS),--texts-only "$(TEXTS)")

# A pack's next release (tools/maestro_content/releases.py): adds its unreleased texts, lists the changed
# ones, and saves their sentence IDs. TEXTS limits it to some, separated by commas. ALLOW_UNLINKED=1 lets
# through words the dictionary doesn't know.
release: content
	@[ -n "$(PACK)" ] || { echo "usage: make release PACK=inverno [LANGUAGE=de] [TEXTS=inverno-09,inverno-10] [NOTE=…]"; exit 2; }
	$(CONTENT_TOOL) release --language $(LANGUAGE) --pack $(PACK) $(if $(TEXTS),--texts-only "$(TEXTS)") $(if $(NOTE),--note "$(NOTE)") $(if $(filter 1,$(ALLOW_UNLINKED)),--allow-unlinked)

# The main screens on an iPhone and an iPad simulator, as PNGs in .build/Screenshots, for checking
# the UI against the mocks. The reader's and Reference's UI tests run there too, so they also run on an iPad.
# The iPad runs in landscape, and the simulator saves its screenshots
# unrotated, so they're turned upright. The iPad is the first iPad Pro 13-inch the runner has, else any iPad.
SCREENSHOTS := $(CURDIR)/.build/Screenshots
IPAD_SIMULATOR ?= $(shell xcrun simctl list devices available 2>/dev/null | sed -nE 's/^ +(iPad.*) \([0-9A-F-]{36}\) .*/\1/p' | awk '/iPad Pro 13/ {print; found=1; exit} NR==1 {first=$$0} END {if (!found && first) print first}')

screenshots: project $(APP_PREREQUISITES)
	@rm -rf '$(SCREENSHOTS)' '$(TEST_RESULTS)'/screenshots-*.xcresult
	@mkdir -p '$(SCREENSHOTS)'
	@status=0; \
	for dest in 'iphone|$(IOS_SIMULATOR)' 'ipad|$(IPAD_SIMULATOR)'; do \
	  key=$${dest%%|*}; sim=$${dest#*|}; \
	  [ -n "$$sim" ] || { echo "No $$key simulator"; status=1; continue; }; \
	  echo "Screenshots on $$sim"; \
	  $(XCODE) -destination "platform=iOS Simulator,name=$$sim,OS=latest" \
	    -resultBundlePath '$(TEST_RESULTS)'/screenshots-$$key.xcresult -only-testing:MaestroUITests/ScreenshotTests -only-testing:MaestroUITests/ReaderTests \
	    -only-testing:MaestroUITests/ReferenceTests \
	    test $(UNSIGNED) || { status=1; $(call show-test-failures,$(TEST_RESULTS)/screenshots-'$$key'.xcresult); }; \
	  $(PYTHON) tools/export_screenshots.py '$(TEST_RESULTS)'/screenshots-$$key.xcresult '$(SCREENSHOTS)' || status=1; \
	done; \
	for f in '$(SCREENSHOTS)'/iPad-*.png; do [ ! -f "$$f" ] || sips -r 270 "$$f" >/dev/null; done; \
	ls '$(SCREENSHOTS)'; exit $$status

# The landing page, as .github/workflows/pages.yml deploys it (site/README.md).
site:
	@$(PYTHON) tools/build_site.py

ci-linux: test

# Linux runs the pipeline's tests on every push, so the Mac runs the packages' tests (their
# Apple-only code included), then builds and tests the app.
ci-macos: swift-test build test-app

clean:
	rm -rf $(XCODEPROJ) .build Packages/*/.build App/Resources/Content/content.sqlite App/Resources/Content/packs \
	  $(filter-out App/Resources/Content/README.md,$(wildcard App/Resources/Content/*))
