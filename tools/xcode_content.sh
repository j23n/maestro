#!/bin/sh
# Builds the app's content when a checkout has none, so an app built in Xcode is never empty
# (project.yml runs this before the app's resources are copied). It builds the full dictionaries, as
# TestFlight does: the first build takes a few minutes and downloads about 140 MB.
#
# Content that is already there stays as it is, whether it's the sample or one language only: run
# `make content` to update it. The new content is built in .build and moved into place once every
# language is done, so a build that fails or is stopped leaves no half-built content behind.
set -eu

root="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
content="$root/App/Resources/Content"
staging="$root/.build/xcode-content"

for db in "$content"/*/content.sqlite; do
  [ ! -f "$db" ] || exit 0
done

echo "No content in App/Resources/Content yet: building it (make content CONTENT=full)"
# A clean environment: Xcode exports its build settings, and an iPhone build's SDK breaks some tools.
if ! env -i HOME="$HOME" PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" LANG=en_US.UTF-8 \
  ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} ${HTTPS_PROXY:+HTTPS_PROXY="$HTTPS_PROXY"} \
  make -C "$root" content CONTENT=full CONTENT_OUT="$staging"; then
  echo "error: Couldn't build the app's content; the log above says why. It needs a connection the first time. Offline, run make content for a small sample dictionary, then build again."
  exit 1
fi

for built in "$staging"/*/; do
  lang=$(basename "$built")
  rm -rf "${content:?}/$lang"
  mv "$staging/$lang" "$content/$lang"
done
rm -rf "$staging"
