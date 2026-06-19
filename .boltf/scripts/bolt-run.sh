#!/usr/bin/env bash
# Orquestacion end-to-end DETERMINISTA: master -> sub-orquestador -> especialista
# -> escribe el artefacto. El binario fija la secuencia; Foundry decide la fase.
# Uso:
#   bolt-run.sh --goal "Construir Lupulo Feliz desde el RFP" --root ./demo-lupulo-feliz [--state "..."] [--max-steps 1] [--dry-run]
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
boltf="$(dirname "$here")"
bin="$boltf/bin/boltf"
[ -x "$bin" ] || { echo "Binario no encontrado: $bin. Compila con .boltf/scripts/build-bolt.sh" >&2; exit 1; }

exec "$bin" run "$@"
