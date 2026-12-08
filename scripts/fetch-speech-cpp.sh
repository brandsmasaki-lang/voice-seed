#!/bin/bash
# Build-time only. Prefer verified local files; never invoke a downloaded executable.
set -euo pipefail
cd "$(dirname "$0")/.."
dest=".build/dependencies/speech-cpp"
root="${SPEECH_CPP_ROOT:-$HOME/Documents/StudioAI/TTS-lab/speech.cpp}"
models="${SPEECH_MODEL_DIR:-$root/models}"
version=0.14.0
archive_sha=b1b75241d7a925b65568080520bf488e3c2664afb475ee92a6d1af0ed5c16a88
header_sha=85a5c7268cf52417ea2363552e698774f14f499123d73a2bc709be8c911d657c
library_sha=5dfbcfe18c87154934213d65d8c1a5cb11b7a6e5c596e25c100f1bdc25d8454b
mkdir -p "$dest"
stage=$(mktemp -d "$dest/.download.XXXXXX")
trap 'rm -rf "$stage"' EXIT

matches() {
    [[ -f "$1" && ! -L "$1" ]] && [[ "$(shasum -a 256 < "$1" | cut -d' ' -f1)" == "$2" ]]
}

download() {
    echo "Downloading ${1##*/}" >&2
    curl --proto '=https' --proto-redir '=https' --fail --location --silent --show-error \
        --retry 3 --connect-timeout 30 --speed-limit 1024 --speed-time 120 -o "$2" "$1"
}

# Publish only complete, verified files, even when multiple builds run at once.
install_checked() {
    matches "$stage/$1" "$2" || { echo "SHA-256 mismatch: $1" >&2; exit 1; }
    mv -f "$stage/$1" "$dest/$1"
}

if ! matches "$dest/speech.h" "$header_sha" || ! matches "$dest/libspeech.4.dylib" "$library_sha"; then
    sdk="$root/v$version"
    if matches "$sdk/speech.h" "$header_sha" && matches "$sdk/libspeech.4.dylib" "$library_sha"; then
        cp "$sdk/speech.h" "$sdk/libspeech.4.dylib" "$stage/"
    else
        download "https://github.com/nyosegawa/speech.cpp/releases/download/v$version/speech-$version-macos-arm64-metal.zip" "$stage/sdk.zip"
        matches "$stage/sdk.zip" "$archive_sha" || { echo 'SHA-256 mismatch: speech.cpp archive' >&2; exit 1; }
        unzip -q "$stage/sdk.zip" speech.h libspeech.4.dylib -d "$stage"
    fi
    install_checked speech.h "$header_sha"
    install_checked libspeech.4.dylib "$library_sha"
fi

model() {
    local repo="$1" revision="$2" file="$3" sha="$4" name="$5"
    local cached="$models/sakasegawa--$repo/$sha/$file"
    if matches "$dest/$name" "$sha"; then return; fi
    if matches "$cached" "$sha"; then
        cp -c "$cached" "$stage/$name" || cp "$cached" "$stage/$name"
    else
        download "https://huggingface.co/sakasegawa/$repo/resolve/$revision/$file" "$stage/$name"
    fi
    install_checked "$name" "$sha"
}

model parakeet-tdt_ctc-0.6b-ja-GGUF a9bbd064d7bfb57804f5a919bb0446292e600e0d \
    parakeet-tdt_ctc-0.6B-ja-Q8_0.gguf 6ff90c5240f0778dfb44816916eb3c8e634645e120170d6ae43c0f50a11d79d0 parakeet-ja.gguf
model silero-vad-GGUF 7fcb7aa2a70c312f8579fc987b3e1cdecf9321ca \
    silero-vad-309K-v6.2-F32.gguf 2fc312514e5fc4fa4ffd02b25c76a4853fa4130e8fb9777d01502183b01238cb silero-vad.gguf
echo "speech.cpp $version (arm64 Metal), Parakeet JA and Silero VAD: SHA-256 OK"
