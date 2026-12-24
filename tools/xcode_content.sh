#!/bin/sh
# The app's Content build phase (project.yml): brings the content in App/Resources/Content up to date,
# then copies it into the app. Every build in Xcode runs it, so a pull reaches the app. It builds the full
# dictionaries, as TestFlight does: the first build takes a few minutes and downloads about 140 MB, and one
# with nothing to update takes a moment.
#
# When an update fails, such as offline, the app keeps the content it had and Xcode shows a warning. Without
# any content the build fails, and an archive always does. `make`'s own builds pass CONTENT_FROM_MAKE=YES:
# `make content` ran just before them, perhaps with the small sample dictionary, and its content is bundled
# as it is.
set -eu

root="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
content="$root/App/Resources/Content"
bundled="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/Content"

if [ "${CONTENT_FROM_MAKE:-NO}" != YES ]; then
  # An archive holds only released texts, as `make archive`'s does, so it can't fall back on the content
  # of an earlier build, which may have others.
  released=0 keep=1
  [ "${ACTION:-build}" != install ] || { released=1; keep=0; }
  # A clean environment: Xcode exports its build settings, and an iPhone build's SDK breaks some tools.
  if ! env -i HOME="$HOME" PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" LANG=en_US.UTF-8 \
    ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} \
    ${HTTPS_PROXY:+HTTPS_PROXY="$HTTPS_PROXY"} ${https_proxy:+https_proxy="$https_proxy"} \
    ${SSL_CERT_FILE:+SSL_CERT_FILE="$SSL_CERT_FILE"} \
    make --no-print-directory -C "$root" content CONTENT=full KEEP_EXISTING="$keep" RELEASED="$released"; then
    echo "error: Couldn't build the app's content; the log above says why. The first build also needs a connection, to download the dictionaries."
    exit 1
  fi
fi

for db in "$content"/*/content.sqlite; do
  [ -f "$db" ] || { echo "error: There is no content in App/Resources/Content to copy into the app."; exit 1; }
done
mkdir -p "$bundled"
rsync -a --delete --exclude /README.md "$content/" "$bundled/"
