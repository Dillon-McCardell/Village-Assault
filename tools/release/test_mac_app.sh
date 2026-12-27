#!/usr/bin/env bash
# Copies the game out of a disk image like a player would, then runs it.
#   tools/release/test_mac_app.sh dist/VillageAssault-0.1.0.dmg 0.1.0
set -euo pipefail

image="$1"
version="$2"
work="$(mktemp -d)"
mount="$work/mount"
app="$work/Village Assault.app"
cleanup() {
  hdiutil detach "$mount" -quiet 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

check() {
  if ! "${@:2}"; then
    echo "FAILED: $1" >&2
    exit 1
  fi
  echo "ok: $1"
}

hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$image" >/dev/null
check "the image has a link to Applications" test -L "$mount/Applications"
cp -R "$mount/Village Assault.app" "$app"
check "the signature is intact" codesign --verify --deep --strict "$app"
check "it runs on Apple silicon and Intel" test "$(lipo -archs "$app/Contents/MacOS/Village Assault")" = "x86_64 arm64"
check "it is version $version" test "$(defaults read "$app/Contents/Info" CFBundleShortVersionString)" = "${version%%-*}"
log="$work/run.log"
run_game() { "$app/Contents/MacOS/Village Assault" --headless --quit-after 120 >"$log" 2>&1; }
check "it starts and closes" run_game
check "its log has no errors" bash -c '! grep -n "ERROR" "$1"' _ "$log"
echo "Mac app passed."
