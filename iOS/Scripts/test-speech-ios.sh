#!/bin/bash
# Run after build-speech-ios.sh iphonesimulator and prepare-speech-models.sh.
# Only the test app is installed. No microphone, network or App Group access.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $# != 1 ]]; then echo "Usage: $0 <isolated iOS simulator UUID>" >&2; exit 2; fi
device=$1
bundle=jp.ainotane.phone-speech-qa
lib="$PWD/.build/speech-ios/iphonesimulator/libspeech.a"
header="$PWD/.build/speech-ios/include/speech.h"
models="$PWD/.build/speech-models"
for asset in "$header" "$lib" "$models/parakeet-ja.gguf" "$models/silero-vad.gguf"; do
    [[ -s "$asset" ]] || { echo "Missing $asset. Run build-speech-ios.sh iphonesimulator and prepare-speech-models.sh first." >&2; exit 1; }
done
root="$PWD/.build/phone-speech-qa"
mkdir -p "$root"
stage=$(mktemp -d "$root/run.XXXXXX")
run=$(basename "$stage")
app="$stage/PhoneSpeechQA.app"
mkdir -p "$app"
trap 'rm -rf "$stage"' EXIT
say -v Kyoko -r 190 -o "$stage/meeting.aiff" '明日の打ち合わせは午後三時からです。資料を忘れずに持ってきてください。'
afconvert -f WAVE -d LEI16@48000 -c 1 "$stage/meeting.aiff" "$app/meeting.wav"
# Locate the pause in the actual Kyoko rendition rather than assuming a fixed voice duration.
breakTime=$(python3 - "$app/silence.wav" "$app/meeting.wav" <<'PY'
import array, sys, wave
with wave.open(sys.argv[1], 'wb') as w:
    w.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
    w.writeframes(bytes(48000 * 2))
with wave.open(sys.argv[2], 'rb') as w:
    assert (w.getframerate(), w.getnchannels(), w.getsampwidth()) == (48000, 1, 2)
    audio = array.array("h", w.readframes(w.getnframes()))
quiet = 0
pauses = []
for start in range(0, len(audio), 960):
    if max(map(abs, audio[start:start+960])) < 328:
        quiet += 960
    else:
        if quiet and 0.3 < (start - quiet/2) / len(audio) < 0.7:
            pauses.append((quiet, start))
        quiet = 0
length, end = max(pauses)
assert length >= 0.18 * 48000, "No sentence boundary in Kyoko fixture"
print((end - length / 4) / 48000)
PY
)
if [[ "${SPEECH_PAUSES:-0}" == 1 ]]; then
    python3 iOS/Scripts/make-speech-pauses.py "$app"
fi
for model in parakeet-ja.gguf silero-vad.gguf; do
    cp -c "$models/$model" "$app/$model" || cp "$models/$model" "$app/$model"
done
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle</string>
<key>CFBundleExecutable</key><string>PhoneSpeechQA</string>
<key>CFBundleName</key><string>PhoneSpeechQA</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>SpeechTestBreak</key><real>$breakTime</real>
<key>SpeechTestRun</key><string>$run</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/><key>UISceneConfigurations</key><dict/></dict>
</dict></plist>
PLIST
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -swift-version 5 \
    -parse-as-library -module-cache-path "$root/module-cache" -import-objc-header "$header" \
    iOS/Core/*.swift Sources/MicrophoneLevel.swift iOS/App/{AudioStreamPump,OnDeviceSpeech,PhoneParakeet}.swift \
    iOS/Tests/PhoneSpeechTests.swift "$lib" -lc++ -framework Accelerate -o "$app/PhoneSpeechQA"
codesign --force --sign - "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
data=$(xcrun simctl get_app_container "$device" "$bundle" data)
report="$data/Documents/$run.json"
xcrun simctl launch --terminate-running-process "$device" "$bundle"
for attempt in {1..90}; do
    [[ -s "$report" ]] && break
    sleep 1
done
xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1 || true
[[ -s "$report" ]] || { echo "No test report in 90 seconds. Check PhoneSpeechQA crash logs." >&2; exit 1; }
out="$root/$device.json"
cp "$report" "$out"
python3 - "$out" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    result = json.load(f)
print(json.dumps(result, indent=2, ensure_ascii=False))
if not result['passed']:
    sys.exit(1)
print("PASS: Simulator on-device speech pipeline. Report:", sys.argv[1])
PY
