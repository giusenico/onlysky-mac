#!/usr/bin/env bash
# First run: checks that this Mac can build OnlySky, builds build/OnlySky.app, and says what to do next.
#   ./scripts/setup.sh           check, then build
#   ./scripts/setup.sh --check   check only
# It installs nothing, asks for no password, and does not open the app: permissions are asked by OnlySky itself, one click at a time.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK_ONLY=false
case "${1:-}" in
    "") ;;
    --check) CHECK_ONLY=true ;;
    -h | --help) sed -n '2,5p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)" >&2; exit 64 ;;
esac

problems=0
ok() { printf '  ok    %s\n' "$1"; }
note() { printf '  note  %s\n' "$1"; }
bad() { printf '  STOP  %s\n' "$1"; problems=$((problems + 1)); }

echo "Checking this Mac"

if [[ "$(uname -s)" != "Darwin" ]]; then
    bad "OnlySky runs on macOS only."
else
    system="$(sw_vers -productVersion)"
    if [[ "${system%%.*}" -ge 26 ]]; then ok "macOS $system"; else bad "macOS $system: OnlySky needs macOS 26.0 or later."; fi
    # `uname -m` says x86_64 in a terminal that runs under Rosetta: ask for the chip instead.
    if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" == "1" ]]; then
        ok "Apple silicon"
    else
        bad "Intel Mac: the speech model does not load on it."
    fi
fi

if ! command -v swift >/dev/null || ! xcode-select -p >/dev/null 2>&1; then
    bad "No Swift. Install Xcode from the App Store, open it once, then run this again."
else
    ok "$(swift --version 2>/dev/null | grep -m1 -oE 'Swift version [0-9.]+' || echo 'Swift found')"
    sdk="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || echo 0)"
    if [[ "${sdk%%.*}" -ge 26 ]]; then
        ok "macOS SDK $sdk"
    else
        bad "macOS SDK $sdk: the macOS 26 SDK or later is needed. Update Xcode, or choose it with: sudo xcode-select -s /Applications/Xcode.app"
    fi
fi

free_gb="$(df -g "$ROOT" | awk 'NR == 2 { print $4 }')"
if [[ "${free_gb:-0}" -ge 6 ]]; then ok "$free_gb GB free"; else note "Only ${free_gb:-?} GB free: the build and the speech model want about 5."; fi

if [[ -n "$(security find-identity -v -p codesigning 2>/dev/null | grep -E '^ *[0-9]+\)' || true)" ]]; then
    ok "A code-signing identity: permissions will survive a rebuild"
else
    note "No code-signing identity: the app will be signed ad hoc, and macOS will ask for its permissions again after every rebuild (see README, Signing)"
fi

if command -v claude >/dev/null; then ok "Claude Code (for «in background …»)"; else note "No Claude Code: everything works but «in background …»"; fi

if [[ "$problems" -gt 0 ]]; then
    echo
    echo "OnlySky cannot be built here yet: see the lines marked STOP."
    exit 1
fi
if "$CHECK_ONLY"; then
    echo
    echo "Ready to build: ./scripts/setup.sh"
    exit 0
fi

echo
echo "Building (the first time takes a few minutes and downloads one library from GitHub)"
"$ROOT/scripts/make-app.sh"

cat <<'NEXT'

Next:
  1. open build/OnlySky.app        a small cloud appears in the menu bar
  2. in the window that opens, grant the permissions and download the speech model (about 480 MB)
  3. menu › Impostazioni… › Chiave API: paste your own Anthropic API key
     (none yet? instant commands such as «scorri giù» work without)
  4. menu › Impostazioni… › Limiti: choose a monthly spending cap you are comfortable with

It starts in «Guida»: it shows, and touches nothing.
NEXT
