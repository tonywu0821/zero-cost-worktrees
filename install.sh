#!/usr/bin/env bash
# Link the tools into ~/.local/bin (or $PREFIX/bin).
set -euo pipefail
src=$(cd "$(dirname "$0")/bin" && pwd)
dest="${PREFIX:-$HOME/.local}/bin"
mkdir -p "$dest"
for f in "$src"/*; do
  ln -sfn "$f" "$dest/$(basename "$f")"
  echo "linked $dest/$(basename "$f")"
done
case ":$PATH:" in *":$dest:"*) ;; *) echo "note: add $dest to your PATH" ;; esac
