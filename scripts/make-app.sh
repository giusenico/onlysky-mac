#!/usr/bin/env bash
# Builds OnlySkyApp in release and wraps it in build/OnlySky.app.
# Signs with a local code-signing identity, referenced by its SHA-1 hash, so macOS permissions survive
# rebuilds: the one named by ONLYSKY_SIGN_IDENTITY (its SHA-1, or its exact name as
# `security find-identity -v -p codesigning` lists it) when set — a value that matches no valid identity, or
# a name that matches several, stops the build — otherwise the first one listed. It prints the identity's
# name and SHA-1 so it can be pinned. With no identity at all (and no ONLYSKY_SIGN_IDENTITY) it signs ad hoc
# and warns; ONLYSKY_SIGN_IDENTITY=- signs ad hoc in any case, with nobody's name in the app.
# The signature uses the hardened runtime with one entitlement only: the microphone
# (com.apple.security.device.audio-input). Nothing that disables library validation or allows unsigned
# executable memory or DYLD_* variables.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/OnlySky.app"
ENTITLEMENTS="$ROOT/build/OnlySky.entitlements"
BUNDLE_ID="local.onlysky.app"
EXECUTABLE="OnlySky"
VERSION="${ONLYSKY_VERSION:-0.3.0}"

echo "==> Building OnlySkyApp (release)"
swift build -c release --product OnlySkyApp
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/OnlySkyApp" "$APP/Contents/MacOS/$EXECUTABLE"
printf 'APPL????' > "$APP/Contents/PkgInfo"
# Finder's and System Settings' icon: `AppIcon.swift` drawn at every size (the running app draws its own).
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# SwiftPM resource bundles of the dependencies (e.g. FluidAudio's): the generated `Bundle.module` accessor
# looks in Contents/Resources first, so the app does not depend on the build folder at run time.
shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
    # The word lists of a voice OnlySky does not use (LuxTTS), under GPL-3.0 and CC BY-SA: they stay out of the app.
    if [[ "$(basename "$bundle")" == *LuxTtsG2p* ]]; then continue; fi
    echo "==> Copying resource bundle $(basename "$bundle")"
    cp -R "$bundle" "$APP/Contents/Resources/"
done
shopt -u nullglob

# The licences of what is compiled in travel with the app.
LICENSES="$APP/Contents/Resources/Licenses"
FLUIDAUDIO="$ROOT/.build/checkouts/FluidAudio"
mkdir -p "$LICENSES/FluidAudio"
cp "$FLUIDAUDIO/LICENSE" "$LICENSES/FluidAudio/LICENSE"
cp -R "$FLUIDAUDIO/ThirdPartyLicenses" "$LICENSES/FluidAudio/ThirdPartyLicenses"
rm -f "$LICENSES/FluidAudio/ThirdPartyLicenses/LuxTtsEnglishG2P-LICENSE.md" # its data is left out, above
for file in LICENSE THIRD_PARTY_NOTICES.md; do
    if [[ -f "$ROOT/$file" ]]; then cp "$ROOT/$file" "$LICENSES/$file"; fi
done

# What macOS says when it asks for the microphone, in the language of the Mac.
MICROPHONE_EN="OnlySky listens to your voice while you hold the talk key, or while continuous listening is on, to understand your commands."
MICROPHONE_IT="OnlySky ascolta la tua voce mentre tieni premuto il tasto per parlare o mentre l'ascolto continuo è acceso, per capire i comandi."
# The same for the three folders it asks about, the first time a background task is to work in one.
FOLDER_EN="OnlySky works in this folder only when you ask it to: it reads the files and moves or renames them, and never deletes or changes any."
FOLDER_IT="OnlySky lavora in questa cartella solo quando glielo chiedi: legge i file e li sposta o rinomina, non ne cancella e non ne modifica."
for language in en it; do
    mkdir -p "$APP/Contents/Resources/$language.lproj"
    if [[ "$language" == it ]]; then text="$MICROPHONE_IT"; folder="$FOLDER_IT"; else text="$MICROPHONE_EN"; folder="$FOLDER_EN"; fi
    {
        printf '"NSMicrophoneUsageDescription" = "%s";\n' "$text"
        for place in Downloads Desktop Documents; do printf '"NS%sFolderUsageDescription" = "%s";\n' "$place" "$folder"; done
    } > "$APP/Contents/Resources/$language.lproj/InfoPlist.strings"
    plutil -lint -s "$APP/Contents/Resources/$language.lproj/InfoPlist.strings"
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>OnlySky</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>it</string>
    </array>
    <key>CFBundleName</key>
    <string>OnlySky</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>$MICROPHONE_EN</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>$FOLDER_EN</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>$FOLDER_EN</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>$FOLDER_EN</string>
</dict>
</plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"

# The only entitlement: microphone input under the hardened runtime (talk key and continuous listening).
cat > "$ENTITLEMENTS" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.device.audio-input</key>
    <true/>
</dict>
</plist>
PLIST
plutil -lint -s "$ENTITLEMENTS"

# First valid code-signing identity: keep only its SHA-1 hash (second field of the "1) <SHA-1> "name"" line).
# Prints "SHA-1<TAB>name" for every valid code-signing identity matching $1 (all of them when $1 is empty),
# from `security find-identity` lines such as:   1) 0123…CDEF "Apple Development: … (TEAMID)"
matching_identities() {
    security find-identity -v -p codesigning 2>/dev/null | awk -v want="$1" '
        /^[[:space:]]*[0-9]+\)[[:space:]]+[0-9A-Fa-f]{40}[[:space:]]+"/ {
            sha = toupper($2)
            name = $0
            sub(/^[^"]*"/, "", name)
            sub(/"[^"]*$/, "", name)
            if (want == "" || toupper(want) == sha || want == name) print sha "\t" name
        }' || true
}

REQUESTED="${ONLYSKY_SIGN_IDENTITY:-}"   # "-" signs ad hoc whatever identities there are
MATCHES="$(matching_identities "$REQUESTED")"
if [[ "$REQUESTED" == "-" ]]; then
    MATCHES=""   # ad hoc, asked for: package.sh does
elif [[ -n "$REQUESTED" ]]; then
    COUNT="$(printf '%s' "$MATCHES" | grep -c . || true)"
    if [[ "$COUNT" -eq 0 ]]; then
        echo "ERROR: ONLYSKY_SIGN_IDENTITY matches no valid code-signing identity (security find-identity -v -p codesigning)." >&2
        exit 1
    elif [[ "$COUNT" -gt 1 ]]; then
        echo "ERROR: ONLYSKY_SIGN_IDENTITY matches $COUNT identities with that name; set it to one SHA-1 instead." >&2
        exit 1
    fi
fi
CHOSEN="$(printf '%s\n' "$MATCHES" | head -n 1)"
IDENTITY="${CHOSEN%%$'\t'*}"
IDENTITY_NAME="${CHOSEN#*$'\t'}"
if [[ -n "$IDENTITY" ]]; then
    if [[ -n "$REQUESTED" ]]; then
        echo "==> Signing with the identity chosen by ONLYSKY_SIGN_IDENTITY, hardened runtime"
    else
        echo "==> Signing with the first code-signing identity listed, hardened runtime"
    fi
    echo "    Identity: $IDENTITY_NAME"
    echo "    SHA-1:    $IDENTITY"
    echo "    To keep it with several identities: export ONLYSKY_SIGN_IDENTITY=$IDENTITY"
    codesign --force --timestamp=none --options runtime --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP"
else
    if [[ "$REQUESTED" == "-" ]]; then echo "==> Signing ad hoc, as asked"; else echo "WARNING: no code-signing identity found; signing ad hoc." >&2; fi
    echo "WARNING: with an ad hoc signature macOS asks for the permissions again after every rebuild." >&2
    codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign - "$APP"
fi
codesign --verify --strict "$APP"

echo "==> Done: $APP"
