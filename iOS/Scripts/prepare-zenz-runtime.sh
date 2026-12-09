#!/bin/bash
# Build-time dependency for the keyboard and the macOS comparison harness.
# Pinned to the same archive and checksum as AzooKeyKanaKanjiConverter v0.11.2.
set -euo pipefail
cd "$(dirname "$0")/../.."
dest="$PWD/.build/zenz-runtime"
mkdir -p "$dest"
stage=$(mktemp -d "$dest/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
archive=signed-llama.xcframework.zip
url=https://github.com/azooKey/llama.cpp/releases/download/b4846/$archive
sha=db3b13169df8870375f212e6ac21194225f1c85f7911d595ab64c8c790068e0a
license_url=https://raw.githubusercontent.com/azooKey/llama.cpp/10131b23ee0dbd9d03dfc618cec9fe3402919277/LICENSE
license_sha=e562a2ddfaf8280537795ac5ecd34e3012b6582a147ef69ba6a6a5c08c84757d
matches() {
    [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$2" ]]
}
fetch() {
    local name=$1 expected=$2 source=$3 cache=${4:-}
    if matches "$dest/$name" "$expected"; then return; fi
    if matches "$cache" "$expected"; then
        cp "$cache" "$stage/$name"
    else
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 20 "$source" -o "$stage/$name"
    fi
    matches "$stage/$name" "$expected" || { echo "Checksum mismatch: $name" >&2; exit 1; }
    mv "$stage/$name" "$dest/$name"
}
fetch "$archive" "$sha" "$url" \
    "$HOME/Library/Caches/org.swift.swiftpm/artifacts/https___github_com_azooKey_llama_cpp_releases_download_b4846_signed_llama_xcframework_zip"
fetch LICENSE "$license_sha" "$license_url"
ditto -x -k "$dest/$archive" "$stage"
framework=llama.xcframework
codesign --verify --strict --deep "$stage/$framework"
for slice in ios-arm64 ios-arm64_x86_64-simulator macos-arm64_x86_64; do
    directory="$stage/$framework/$slice/llama.framework"
    test -s "$directory/Headers/llama.h"
    lipo -verify_arch arm64 "$directory/llama"
done
# Avoid touching Xcode inputs on repeated runs.
if ! diff -qr "$stage/$framework" "$dest/$framework" >/dev/null 2>&1; then
    if [[ -e "$dest/$framework" ]]; then mv "$dest/$framework" "$stage/old"; fi
    mv "$stage/$framework" "$dest/$framework"
fi
echo "Verified azooKey llama.cpp b4846 for iOS, iOS Simulator and macOS."
