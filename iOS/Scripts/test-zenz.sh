#!/bin/bash
# Run after swift test --package-path iOS and preparing the keyboard assets.
set -euo pipefail
cd "$(dirname "$0")/../.."
modules="${1:-$PWD/iOS/.build/debug}"
checkouts="${2:-$PWD/iOS/.build/checkouts}"
f="$PWD/.build/zenz-runtime/llama.xcframework/macos-arm64_x86_64"
dir=$(mktemp -d "$PWD/.build/kanji-test.XXXXXX")
trap 'rm -rf "$dir"' EXIT
ln -s "$modules/AzooKeyKanaKanjiConverter_KanaKanjiConverterModuleWithDefaultDictionary.bundle" "$dir/"
clang -target arm64-apple-macosx26.0 -fobjc-arc -fmodules -F"$f" -c iOS/Keyboard/VSZenzRanker.m -o "$dir/Ranker.o"
opts=(-target arm64-apple-macosx26.0 -parse-as-library -I "$modules"
    -I "$checkouts/swift-numerics/Sources/_NumericsShims/include" "$modules"/*.o
    iOS/Core/*.swift iOS/Tests/KanaContextBenchmark.swift)
# Optional local comparison using a previous version of the composer.
if [[ -n "${BASE_COMPOSER:-}" ]]; then
    swiftc "${opts[@]}" "$BASE_COMPOSER" -o "$dir/baseline"
    "$dir/baseline" | grep '^BENCH'
fi
ln -s "$PWD/.build/azoo-dictionary/Dictionary" "$dir/"
swiftc "${opts[@]}" -D RANKING -F "$f" -framework llama -Xlinker -rpath -Xlinker "$f" \
    -import-objc-header iOS/Keyboard/VSZenzRanker.h "$dir/Ranker.o" \
    iOS/Keyboard/JapaneseComposer.swift -o "$dir/ranked"
"$dir/ranked" "$PWD/.build/zenz-model/zenz.gguf" | grep '^BENCH'
