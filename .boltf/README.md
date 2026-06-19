# `.boltf/` — Maquinaria de cliente de Bolt Framework

Esta carpeta es lo único de Bolt que vive en el repo del cliente. **No contiene
IP**: son las "manos" (I/O determinista). El "cerebro" (skills + definiciones de
agentes) vive en Azure AI Foundry y se invoca por A2A a través del servicio MCP.

> Regla de oro: **Machinery (recetas) = server-side, nunca en disco. Artefactos
> (constitution, ADRs, código) = salida del cliente, sí en disco.**

## Estructura

```
.boltf/
├── config.json          # endpoint del servicio MCP + ruta del token de licencia
├── engine/              # motor de determinismo (Rust) -> binario `boltf`
│   ├── Cargo.toml
│   └── src/main.rs
├── bin/                 # binario compilado (gitignored): boltf / boltf.exe
└── scripts/
    ├── Build-Bolt.ps1 / build-bolt.sh         # compila el binario
    ├── Invoke-BoltAgent.ps1 / .sh             # delega 1 tarea a 1 agente
    └── Bolt-Run.ps1 / bolt-run.sh             # cadena end-to-end (run)
```

## El binario `boltf` (motor de determinismo)

`boltf` es un binario nativo (Rust, sin runtime). Fija de forma reproducible la
**secuencia de llamadas** al MCP y la **escritura de artefactos**; el enrutado de
fase lo deciden los orquestadores en Foundry.

```
boltf list-agents
boltf list-skills
boltf get-skill   --name <n> [--out <ruta>]
boltf orchestrate --goal <g> [--state <s>] [--out <ruta>]
boltf ask         --agent <name> (--task <t> | --task-file <f>) [--out <ruta>]
boltf run         --goal <g> [--state <s>] [--root <dir>] [--max-steps <n>] [--dry-run]
```

Config (precedencia: flag > env > `config.json` > default):

| Ajuste | Flag | Env | config.json |
|---|---|---|---|
| Endpoint MCP | `--service` | `BOLTF_SERVICE` | `service` |
| Token licencia | `--token` | `BOLTF_TOKEN` | — |
| Fichero token | `--token-file` | — | `tokenFile` |

## Topología de agentes (Foundry, server-side)

```
bolt-framework (MAESTRO: detecta FASE)
 ├─ bolt-solutioning   → researcher · clarify · alignment
 ├─ bolt-inception     → constitution · provisioner · templates
 ├─ bolt-discovery     → feature · specify · ddd · usecase · gherkin · architect · adr · deps · plan · tasks
 ├─ bolt-construction  → micro-iterator · testing · implement · review · security · analyze
 ├─ bolt-transition    → cicd · docs · release
 ├─ bolt-production    → monitoring · ops · status · improve · postmortem
 └─ bolt-retirement    → retire
   (transversal) bolt-skill-creator
```

El catálogo vive en [`../service/foundry/agents.json`](../service/foundry/agents.json)
y se despliega en Foundry con
[`../service/foundry/deploy-foundry-agent.py`](../service/foundry/deploy-foundry-agent.py).

## Requisitos de build (solo para compilar; no para usar el binario ya compilado)

El binario se compila con el toolchain **GNU** de Rust + un **mingw-w64** completo
(aporta `as`/`ld`/`dlltool`, que el toolchain autocontenido no incluye):

```powershell
winget install --id Rustlang.Rustup --exact
rustup default stable-x86_64-pc-windows-gnu
winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
```

`Build-Bolt.ps1` localiza cargo y el mingw de WinLibs automaticamente. El binario
resultante es **autocontenido** (no requiere mingw ni DLLs en runtime).

## Flujo de uso

```powershell
# 0) Compila el binario (una vez; requiere Rust + mingw, ver arriba)
pwsh -NoProfile -File .\.boltf\scripts\Build-Bolt.ps1

# 1) Login de licencia (genera .boltf-token.txt)
pwsh -NoProfile -File .\plugin\login\boltf-login.ps1

# 2) Cadena determinista end-to-end (master -> sub -> especialista -> escribe)
pwsh -NoProfile -File .\.boltf\scripts\Bolt-Run.ps1 `
  -Goal "Construir la plataforma Lúpulo Feliz desde el RFP" `
  -Root .\demo-lupulo-feliz

# o delega una sola tarea a un agente concreto
pwsh -NoProfile -File .\.boltf\scripts\Invoke-BoltAgent.ps1 `
  -Agent bolt-constitution `
  -TaskFile .\demo-lupulo-feliz\docs\rfp\RFP-lupulo-feliz.md `
  -Out .\demo-lupulo-feliz\.boltf\memory\constitution.md
```

Equivalente Bash: `build-bolt.sh`, `invoke-bolt-agent.sh`, `bolt-run.sh`.

## Por qué un binario (y no un script)

- **Determinismo**: la lógica de orquestación (qué llamar y en qué orden, cómo
  parsear la respuesta y dónde escribir) es código compilado y reproducible, no
  improvisación del LLM cliente.
- **Distribución**: un único ejecutable autocontenido (TLS nativa del SO vía
  native-tls/SChannel en Windows, sin OpenSSL ni runtime). Portable a
  Linux/macOS recompilando (allí native-tls usa la TLS del sistema).
- **Barrera de IP intacta**: el binario solo sabe *llamar* al MCP y *escribir*
  ficheros; nunca contiene skills ni definiciones de agentes.
