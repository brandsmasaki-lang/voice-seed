#!/bin/bash
# Miwa-Keita, zenz-v3.2-xsmall-gguf. The downloaded GGUF is not modified.
# https://huggingface.co/Miwa-Keita/zenz-v3.2-xsmall-gguf
# CC BY-SA 4.0 https://creativecommons.org/licenses/by-sa/4.0/
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
dir="$root/.build/zenz-model"
target="$dir/zenz.gguf"
revision=42cab8392a3727d1cf80932cf2275b7d523fbb9f
sha256=00c64b3d318045a708d0cad5434faccab10f5481a49e6362864551fd0995fa58
url="https://huggingface.co/Miwa-Keita/zenz-v3.2-xsmall-gguf/resolve/$revision/ggml-model-Q5_K_M.gguf"

verified() {
    [[ -f "$1" ]] && [[ "$(shasum -a 256 < "$1" | awk '{print $1}')" == "$sha256" ]]
}

if ! verified "$target"; then
    mkdir -p "$dir"
    tmp="$(mktemp "$dir/.zenz.XXXXXXXX")"
    trap 'if [[ -e "$tmp" ]]; then unlink "$tmp"; fi' EXIT
    curl --fail --location --silent --show-error --proto '=https' --proto-redir '=https' \
        --connect-timeout 15 --max-time 180 --retry 3 --output "$tmp" "$url"
    if ! verified "$tmp"; then
        echo 'zenz-v3.2-xsmall: unexpected SHA-256, refusing to install.' >&2
        exit 1
    fi
    chmod 644 "$tmp"
    mv "$tmp" "$target"
fi
echo "zenz-v3.2-xsmall Q5_K_M verified: $target"
