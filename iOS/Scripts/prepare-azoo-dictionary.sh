#!/bin/bash
# Build time only. Use the unmodified upstream files, including LICENSE and README.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
dest="$PWD/.build/azoo-dictionary"
version=v3.1.3-beta.1
revision=2b30cca79a7c8486cdb01e205cd120b7a82478d7
archive_sha=6ef8c80b140bcc458d5ee4397f147e4257d634d8f0734ef53df403216a7a2095
url="https://codeload.github.com/azooKey/azooKey_dictionary_storage/tar.gz/$revision"

# Check every file, including when reusing an offline build cache. Normalize the
# relative paths because macOS and Git can use different Unicode representations.
verified() {
    [[ -d "$1/Dictionary" ]] || return 1
    python3 - "$1" <<'PY'
from pathlib import Path
from hashlib import sha256
import sys
import unicodedata

root = Path(sys.argv[1])
files = {}
for path in root.rglob("*"):
    if path.is_symlink():
        sys.exit(1)
    if path.is_file():
        name = unicodedata.normalize("NFC", path.relative_to(root).as_posix())
        if name in files:
            sys.exit(1)
        files[name] = path
digest = sha256()
for name, path in sorted(files.items()):
    digest.update(name.encode() + b"\0" + sha256(path.read_bytes()).digest())
sys.exit(0 if digest.hexdigest() == "aa74a6001135f6e32066ef84ec0701b44bc238ebe7fb1678f7bcb0ffe3a4bcca" else 1)
PY
}

if ! verified "$dest"; then
    mkdir -p "$PWD/.build"
    stage=$(mktemp -d "$PWD/.build/azoo-stage.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    if [[ -n "${AZOO_DICTIONARY_ARCHIVE:-}" ]]; then
        cp "$AZOO_DICTIONARY_ARCHIVE" "$stage/dictionary.tar.gz"
    else
        curl --proto '=https' --proto-redir '=https' -fLsS --retry 3 --connect-timeout 20 \
            "$url" -o "$stage/dictionary.tar.gz"
    fi
    [[ "$(shasum -a 256 "$stage/dictionary.tar.gz" | cut -d' ' -f1)" == "$archive_sha" ]] ||
        { echo "azooKey archive checksum mismatch" >&2; exit 1; }
    mkdir "$stage/verified"
    tar -xzf "$stage/dictionary.tar.gz" --strip-components=1 -C "$stage/verified"
    verified "$stage/verified" || { echo "azooKey dictionary checksum mismatch" >&2; exit 1; }
    if [[ -e "$dest" ]]; then mv "$dest" "$stage/old"; fi
    if ! mv "$stage/verified" "$dest"; then
        if [[ -d "$stage/old" ]]; then mv "$stage/old" "$dest"; fi
        exit 1
    fi
fi
echo "Verified azooKey dictionary $version ($revision)"
