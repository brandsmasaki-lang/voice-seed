#!/bin/bash
# Build the in-process speech.cpp C API for the app target only. No signing or model downloads.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/.build/speech-ios"
mkdir -p "$out/include"
cd "$out"
version=0.14.0
ggml=2e0321200c448d94b3528ff69e432125967a8430
src="$out/speech.cpp-$version"
jobs="${SPEECH_IOS_JOBS:-8}"

verify() {
    [[ -f "$1" && ! -L "$1" ]] && [[ "$(shasum -a 256 < "$1" | cut -d' ' -f1)" == "$2" ]]
}

fetch() {
    local file="$1" hash="$2" url="$3" tmp
    if verify "$file" "$hash"; then return; fi
    tmp=$(mktemp "$out/.fetch.XXXXXX")
    curl --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 30 --speed-limit 1024 --speed-time 120 -fsSL "$url" -o "$tmp"
    verify "$tmp" "$hash" || { echo "SHA-256 mismatch: $file" >&2; exit 1; }
    mv -f "$tmp" "$file"
}

# The Mac release is a dylib for macOS. Build the same API from the tag and its exact ggml submodule.
fetch "speech-v$version.tar.gz" 31f58748700bbf40e78fa06e115da9c8d6a0f678cad47ccf3630387894a823c5 \
    "https://codeload.github.com/nyosegawa/speech.cpp/tar.gz/refs/tags/v$version"
fetch ggml.tar.gz a3f6c98374cc0a2ccb006998fb07e1ad905d955f860c7355d897c43fc0e1ee14 \
    "https://codeload.github.com/nyosegawa/ggml/tar.gz/$ggml"
tar -xzf "speech-v$version.tar.gz"
tar -xzf ggml.tar.gz --strip-components=1 -C "$src/ggml"
verify "$src/include/speech.h" 85a5c7268cf52417ea2363552e698774f14f499123d73a2bc709be8c911d657c
cp "$src/include/speech.h" include/speech.h

# Limit the library to FastConformer (Japanese Parakeet) and Silero VAD. Neither the CLI
# nor shared libraries, servers, downloaders, model converters or test programs are built.
python3 - "$src/CMakeLists.txt" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
start = text.index('set(SPEECH_ALL_FAMILIES ')
end = text.index('# A family', start)
text = text[:start] + 'set(SPEECH_FAMILIES fastconformer silero-vad)\n' + text[end:]
text = text[:text.index('add_library(speech SHARED ')]
path.write_text(text)
PY

# Use a local CMake when installed. Otherwise unpack the pinned macOS universal wheel
# inside the build directory. This does not install software or modify the user's PATH.
if command -v cmake >/dev/null; then
    cmake=$(command -v cmake)
else
    fetch cmake.whl da9d4fd9abd571fd016ddb27da0428b10277010b23bb21e3678f8b9e96e1686e \
        'https://files.pythonhosted.org/packages/7f/09/516b0d709672bc430eb13278f0316acd34869269447744f5d136daeef689/cmake-3.31.6-py3-none-macosx_10_10_universal2.whl'
    unzip -oq cmake.whl 'cmake/data/*'
    cmake="$out/cmake/data/bin/cmake"
fi

build() {
    local sdk="$1" target="$2" dir="$out/$1" build="$out/build-$1" sysroot
    sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
    mkdir -p "$dir"
    "$cmake" -S "$src" -B "$build" -G 'Unix Makefiles' \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=arm64 -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DCMAKE_OSX_SYSROOT="$sysroot" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS=-fno-common -DCMAKE_C_VISIBILITY_PRESET=hidden -DCMAKE_CXX_VISIBILITY_PRESET=hidden -DCMAKE_VISIBILITY_INLINES_HIDDEN=ON \
        -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_BACKEND_DL=OFF -DGGML_CPU=ON \
        -DGGML_BLAS=OFF -DGGML_ACCELERATE=ON -DGGML_METAL=OFF -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF
    "$cmake" --build "$build" --target speech-static --parallel "$jobs"
    # Resolve ggml inside a single relocatable object and localize all symbols except
    # the public speech_* functions. Another dependency may provide its own ggml.
    xcrun --sdk "$sdk" clang++ -target "$target" -isysroot "$sysroot" -nostdlib -r \
        -Wl,-all_load '-Wl,-exported_symbol,_speech_*' \
        "$build"/lib{speech-static,speechcommon,fastconformer,silerovad}.a \
        "$build"/ggml/src/lib{ggml,ggml-base,ggml-cpu}.a -o "$dir/speech.o"
    xcrun --sdk "$sdk" libtool -static -o "$dir/speech.a" "$dir/speech.o"
    xcrun nm -gjU "$dir/speech.o" > "$dir/exports.txt"
    grep -qx _speech_transcribe "$dir/exports.txt"
    grep -qx _speech_detect "$dir/exports.txt"
    if grep -v '^_speech_' "$dir/exports.txt"; then echo 'Unexpected public symbols' >&2; exit 1; fi
    # Verify platform and complete linkage without launching the app or signing code.
    printf '#include "speech.h"\nint main(void) { return speech_api_version_major() != SPEECH_API_VERSION_MAJOR; }\n' \
        > "$dir/link-test.c"
    xcrun --sdk "$sdk" clang -target "$target" -isysroot "$sysroot" -I "$out/include" \
        "$dir/link-test.c" "$dir/speech.a" -lc++ -framework Accelerate -Wl,-no_adhoc_codesign -o "$dir/link-test"
    mv -f "$dir/speech.a" "$dir/libspeech.a"
    echo "Verified $target: $dir/libspeech.a"
}

case "${1:-all}" in
    all) build iphonesimulator arm64-apple-ios26.0-simulator; build iphoneos arm64-apple-ios26.0 ;;
    iphoneos) build iphoneos arm64-apple-ios26.0 ;;
    iphonesimulator) build iphonesimulator arm64-apple-ios26.0-simulator ;;
    *) echo "Usage: $0 [iphoneos|iphonesimulator|all]" >&2; exit 2 ;;
esac
