#!/usr/bin/env bash
# Wrapper fino sobre el binario boltf para delegar una tarea a un agente joya.
# Uso:
#   invoke-bolt-agent.sh --agent bolt-constitution --task-file rfp.md --out .boltf/memory/constitution.md
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
boltf="$(dirname "$here")"
bin="$boltf/bin/boltf"
[ -x "$bin" ] || { echo "Binario no encontrado: $bin. Compila con .boltf/scripts/build-bolt.sh" >&2; exit 1; }

exec "$bin" ask "$@"
