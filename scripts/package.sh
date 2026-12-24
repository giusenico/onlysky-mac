#!/usr/bin/env bash
# Builds the app that people download: build/OnlySky.dmg, with its SHA-256 beside it.
#   ./scripts/package.sh            build, check, package
#   ./scripts/package.sh --launch   also open the built app for a few seconds, to see that it starts (GitHub's Mac does this)
# The app is signed ad hoc, that is, without an Apple developer account: macOS asks once for confirmation before opening it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
APP="$ROOT/build/OnlySky.app"

# Always ad hoc: a certificate of whoever builds it would put their name and e-mail address in the download.
ONLYSKY_SIGN_IDENTITY=- ./scripts/make-app.sh
version="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"

echo "==> Checking what is inside"
fail() { echo "ERROR: $1" >&2; exit 1; }
codesign --verify --strict --deep "$APP"
signature="$(codesign -dvv "$APP" 2>&1)"
[[ "$signature" == *"Signature=adhoc"* && "$signature" != *"Authority="* ]] || fail "signed with somebody's certificate"
[[ "$(lipo -archs "$APP/Contents/MacOS/OnlySky")" == "arm64" ]] || fail "not an Apple silicon app"
# GPL-3.0 and CC BY-SA word lists of a voice OnlySky does not use.
[[ -z "$(find "$APP" -iname '*LuxTts*' -print -quit)" ]] || fail "the LuxTTS word lists are inside"
[[ -s "$APP/Contents/Resources/Licenses/FluidAudio/LICENSE" && -s "$APP/Contents/Resources/Licenses/LICENSE" ]] || fail "the licences are missing"
# The folder of whoever builds it must not travel with the app.
if grep -rqF "$HOME/" "$APP/Contents/Info.plist" "$APP/Contents/Resources"; then fail "a path of this Mac is in the resources"; fi
paths="$(strings -a "$APP/Contents/MacOS/OnlySky" | grep -F "$ROOT/" | head -5 || true)"
if [[ -n "$paths" ]]; then echo "    note: the program names files of this folder, for example: $paths"; fi

if [[ "${1:-}" == "--launch" ]]; then
    echo "==> Opening it for 15 seconds"
    "$APP/Contents/MacOS/OnlySky" > "$ROOT/build/launch.log" 2>&1 &
    pid=$!
    for _ in $(seq 15); do
        sleep 1
        kill -0 "$pid" 2>/dev/null || { cat "$ROOT/build/launch.log"; fail "the app closed by itself"; }
    done
    kill "$pid"
    wait "$pid" 2>/dev/null || true
fi

echo "==> Packaging"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
ditto "$APP" "$stage/OnlySky.app"
ln -s /Applications "$stage/Applications"
for file in LICENSE THIRD_PARTY_NOTICES.md; do cp "$ROOT/$file" "$stage/"; done
dmg="$ROOT/build/OnlySky.dmg"
hdiutil create -quiet -volname "OnlySky $version" -srcfolder "$stage" -format ULFO -ov "$dmg"
hdiutil verify -quiet "$dmg"
(cd "$ROOT/build" && shasum -a 256 "OnlySky.dmg" | tee "OnlySky.dmg.sha256")
echo "==> Done: $dmg"
