#!/bin/bash
# Package the Mac app and its setup instructions.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/check-release.py
app="${VOICE_SEED_BUILD_DIR:-dist}/こえのたね.app"
[[ -x "$app/Contents/MacOS/VoiceSeed" ]] || { echo 'Run bash scripts/build.sh first.' >&2; exit 1; }
cmp Resources/Info.plist "$app/Contents/Info.plist"
cmp Resources/PublicAppInfo.json "$app/Contents/Resources/PublicAppInfo.json"
resources="$app/Contents/Resources"
cmp PRIVACY.md "$resources/PRIVACY.md"
cmp LICENSE "$resources/LICENSE.txt"
cmp Resources/SparkleLicense.txt "$resources/SparkleLicense.txt"
cmp THIRD_PARTY_NOTICES.md "$resources/THIRD_PARTY_NOTICES.md"
codesign --verify --strict "$app/Contents/Frameworks/libspeech.4.dylib"
otool -L "$app/Contents/MacOS/VoiceSeed" | grep -F '@rpath/libspeech.4.dylib '
(
    cd "$resources"
    shasum -a 256 -c - <<'SHA256'
6ff90c5240f0778dfb44816916eb3c8e634645e120170d6ae43c0f50a11d79d0  parakeet-ja.gguf
2fc312514e5fc4fa4ffd02b25c76a4853fa4130e8fb9777d01502183b01238cb  silero-vad.gguf
SHA256
)
python3 - "$resources/THIRD_PARTY_NOTICES.md" <<'PY'
import hashlib, pathlib, re, sys

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
# Fingerprint the five reviewed MIT texts, independent of their order or surrounding prose.
licenses = re.findall(r"^### (\S+-MIT)\s+```text\n(.*?)^```$", text, re.S | re.M)
payload = "".join(name + "\n" + body.strip() + "\n" for name, body in sorted(licenses))
if hashlib.sha256(payload.encode()).hexdigest() != "ce9721b8ae303e863e37c8d55808f44aea069c172a91d797a08c451734ada6f5":
    sys.exit("Missing or changed speech.cpp, ggml, Silero VAD, YaRN or llamafile license. Review before packaging.")
for credit in ("nvidia/parakeet-tdt_ctc-0.6b-ja", "sakasegawa/parakeet-tdt_ctc-0.6b-ja-GGUF",
               "Q8_0", "https://creativecommons.org/licenses/by/4.0/"):
    if credit not in text:
        sys.exit("Missing Parakeet attribution: " + credit)
PY
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
archive="voice-seed-${version}-macos-arm64.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "dist/$archive"
cp "dist/$archive" dist/voice-seed-macos-arm64.zip
python3 scripts/export-source.py
(
    cd dist
    shasum -a 256 "$archive" voice-seed-macos-arm64.zip "voice-seed-${version}-source.zip" > "voice-seed-${version}-SHA256SUMS.txt"
)
printf 'Packaged app: dist/%s\n' "$archive"
echo 'Disclose the signing status and include the per-app first-open instructions when publishing.'
