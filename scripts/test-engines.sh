#!/bin/bash
# Opt-in test. Downloads the Apple Japanese model if needed and uses the Kyoko voice.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/fetch-speech-cpp.sh
bash scripts/fetch-sparkle.sh
sparkle="$PWD/.build/dependencies/sparkle-2.10.1"
sdk="$PWD/.build/dependencies/speech-cpp"
dir=$(mktemp -d "$PWD/.build/engines.XXXXXX")
for model in parakeet-ja silero-vad; do ln -s "$sdk/$model.gguf" "$dir/$model.gguf"; done
sources=()
for source in Sources/*.swift; do
    [[ "$source" == Sources/Main.swift ]] || sources+=("$source")
done
swiftc -target arm64-apple-macosx26.0 -swift-version 5 -parse-as-library -D SPEECH_CPP \
    -import-objc-header "$sdk/speech.h" "$sdk/libspeech.4.dylib" -Xlinker -rpath -Xlinker "$sdk" \
    -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker "$sparkle" \
    "${sources[@]}" Tests/EngineSwitchTests.swift -o "$dir/VoiceSeedEngineSwitchTests"
say -v Kyoko -r 190 -o "$dir/test.aiff" '明日の打ち合わせは午後三時からです。'
afconvert -f WAVE -d LEI16@16000 -c 1 "$dir/test.aiff" "$dir/test.wav"
"$dir/VoiceSeedEngineSwitchTests" "$dir/test.wav"
