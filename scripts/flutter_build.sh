#!/bin/bash
# `flutter build "$@"`, tried a second time if package:sqlite3's download went bad.
#
#   ./scripts/flutter_build.sh appbundle --release $(./scripts/build_flags.sh)
#
# sqlite3's build hook downloads a prebuilt library from its GitHub release on every
# clean build and checks it against a sha256 pinned in the package. Now and then the
# download arrives corrupt and the build stops with "Hash of downloaded file … expected …".
# The release files are immutable, so the same build passes when run again: it failed
# on main's Android build (c71493d) and on PR #82's iOS build, and both passed on a re-run.
#
# Only that failure is retried, once, after deleting the bad download. Anything else
# fails the build as it always did.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

flutter build "$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
[ "$status" -eq 0 ] && exit 0

if ! grep -q "Hash of downloaded file" "$log"; then
  exit "$status"
fi

echo "::warning::sqlite3's library download was corrupt; deleting it and building once more."
rm -rf .dart_tool/hooks_runner/shared/sqlite3
flutter build "$@"
