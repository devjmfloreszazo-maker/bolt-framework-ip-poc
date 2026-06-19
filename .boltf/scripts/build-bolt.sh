#!/usr/bin/env bash
# Build del motor boltf (Rust) -> binario nativo en .boltf/bin.
# Requiere Rust (cargo). Instala con: curl https://sh.rustup.rs -sSf | sh
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
boltf="$(dirname "$here")"          # .boltf
engine="$boltf/engine"
bin="$boltf/bin"

if ! command -v cargo >/dev/null 2>&1; then
  echo "cargo no encontrado. Instala Rust: curl https://sh.rustup.rs -sSf | sh" >&2
  exit 1
fi

echo "[build] cargo build --release ($engine)"
( cd "$engine" && cargo build --release )

mkdir -p "$bin"
cp "$engine/target/release/boltf" "$bin/boltf"
chmod +x "$bin/boltf"
echo "[build] OK -> $bin/boltf"
