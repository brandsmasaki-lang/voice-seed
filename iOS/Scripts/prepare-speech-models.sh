#!/bin/bash
# Build-time only. Never fetch or update a model from the application.
set -euo pipefail
cd "$(dirname "$0")/../.."
dest="$PWD/.build/speech-models"
mkdir -p "$dest"
stage=$(mktemp -d "$dest/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
matches() { [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$2" ]]; }
fetch() {
    local name=$1 hash=$2 source=$3
    if matches "$dest/$name" "$hash"; then return; fi
    if [[ -n "${SPEECH_MODEL_DIR:-}" ]] && matches "$SPEECH_MODEL_DIR/$name" "$hash"; then
        cp -c "$SPEECH_MODEL_DIR/$name" "$stage/$name" || cp "$SPEECH_MODEL_DIR/$name" "$stage/$name"
    else
        curl --proto '=https' --proto-redir '=https' -fLsS --retry 3 "https://huggingface.co/sakasegawa/$source" -o "$stage/$name"
    fi
    matches "$stage/$name" "$hash" || { echo "Model checksum mismatch: $name" >&2; exit 1; }
    mv "$stage/$name" "$dest/$name"
}
fetch parakeet-ja.gguf 6ff90c5240f0778dfb44816916eb3c8e634645e120170d6ae43c0f50a11d79d0 \
    parakeet-tdt_ctc-0.6b-ja-GGUF/resolve/a9bbd064d7bfb57804f5a919bb0446292e600e0d/parakeet-tdt_ctc-0.6B-ja-Q8_0.gguf
fetch silero-vad.gguf 2fc312514e5fc4fa4ffd02b25c76a4853fa4130e8fb9777d01502183b01238cb \
    silero-vad-GGUF/resolve/7fcb7aa2a70c312f8579fc987b3e1cdecf9321ca/silero-vad-309K-v6.2-F32.gguf
echo "Verified both on-device speech models."
