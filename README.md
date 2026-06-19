# boltf-secure — PoC: skills y agentes de Bolt Framework sin fichero plano en el repo del cliente

Objetivo: conservar la forma de trabajar de Bolt Framework (Copilot/Claude usando 
skills y agentes en tu repo) pero **sin** entregar los `.md` 
en claro en `.github`/`.boltf` — porque eso es lo
que los hace copiables. Debajo, la licencia (BUSL-1.1 + comercial).

## Contenido

1. [La idea en una frase](#la-idea-en-una-frase)
2. [Dos clases de ficheros, dos tratamientos](#dos-clases-de-ficheros-dos-tratamientos)
3. [Cómo funciona (explicado paso a paso)](#cómo-funciona-explicado-paso-a-paso)
4. [Despliegue actual (PoC en Azure)](#despliegue-actual-poc-en-azure)
5. [Multi-agente: orquestación del ciclo de vida Bolt completo](#multi-agente-orquestación-del-ciclo-de-vida-bolt-completo)
6. [Login del usuario (test) por Device Code](#login-del-usuario-test-por-device-code)
7. [Estructura](#estructura)
8. [El plugin de Copilot CLI: qué hace y cómo probarlo](#el-plugin-de-copilot-cli-qué-hace-y-cómo-probarlo)
9. [De la PoC a real](#de-la-poc-a-real)
10. [Cómo evolucionó Bolt v2 a protección de IP: qué ganamos y qué perdimos](#cómo-evolucionó-bolt-v2-a-protección-de-ip-qué-ganamos-y-qué-perdimos)
11. [Caveats (honestos)](#caveats-honestos)

> 📘 También: **[Paso a paso — Demo real: del RFP a la constitution (MCP + A2A)](docs/PASO-A-PASO.md)**.

## La idea en una frase

El cliente instala un plugin que **no contiene skills ni definiciones de agente**.
Toda la maquinaria de Bolt (las **skills** y las **definiciones de los agentes**)
vive **solo en Azure AI Foundry**; el servicio MCP (autenticado con Keycloak)
**no sirve recetas**: únicamente **delega tareas** a los agentes por la Responses
API y devuelve **el trabajo terminado**. El cliente recibe el *resultado*, nunca
la *receta* — ni un solo `.md` de maquinaria toca su disco.

> 📘 **¿Quieres verlo funcionando de verdad?** Lee el
> **[Paso a paso — Demo real: del RFP a la constitution (MCP + A2A)](docs/PASO-A-PASO.md)**:
> recorrido completo con el proyecto de ejemplo "Lúpulo Feliz", explicando dónde
> entra **MCP**, dónde entra **A2A**, qué comandos se lanzan desde el Copilot CLI y
> por qué la IP queda asegurada.

## Dos clases de ficheros, dos tratamientos

| Activo | Dónde vive | Cómo se entrega | Protección |
|---|---|---|---|
| **Maquinaria** (skills + definiciones de agentes) | **Azure AI Foundry** (server-side) | **no se entrega**: se delega la tarea y vuelve el trabajo (A2A · Responses API) | máxima: la receta nunca sale de Foundry |
| **Artefactos** (constitution, ADRs, specs, `src/`) | repo del cliente | el cliente los escribe con sus propias tools de filesystem | ninguna (es la salida del cliente, no IP de Avanade) |

**El triángulo inevitable** (sé honesto con esto): fichero local plano (gran UX,
cero protección) ↔ inyección en sesión (UX casi igual, frena el copy-paste casual,
trazable) ↔ server-side (protección real de la definición, UX remota). La PoC
arrancó repartiendo activos por todo el triángulo; el diseño actual **colapsa toda
la maquinaria al extremo server-side** y deja en local únicamente los artefactos de
salida. Es la postura más protectora a coste de que toda generación sea remota.

## Cómo funciona (explicado paso a paso)

### En palabras sencillas

Imagina que Avanade tiene una "receta secreta" (las skills y, sobre todo, los
**agentes** del método Bolt) que aporta mucho valor. Si esa receta se entrega como
un fichero de texto dentro del repositorio del cliente, cualquiera puede copiarla y
llevársela. Esta PoC evita eso con tres ideas:

1. **El plugin del cliente está vacío de IP.** Lo que se instala (`plugin.json`)
   declara `skills:[]` y `agents:[]`: no trae ninguna receta. Solo sabe *a qué
   servicio llamar*.
2. **La maquinaria nunca se entrega; se ejecuta a distancia.** Tanto las skills
   como las definiciones de los agentes viven en Azure AI Foundry. El cliente le
   manda una **tarea** ("diseña esta arquitectura") y recibe **el trabajo
   terminado** (un documento de decisión), pero jamás las instrucciones ni las
   skills que lo generaron. No se transmite ni un `.md` de maquinaria.
3. **El cliente solo se queda con la salida.** Los artefactos (constitution, ADRs,
   código) sí se escriben en su repo — son su entregable —, pero la *receta* que
   los produjo queda íntegra en Foundry.

Y antes de entregar nada, el servicio comprueba que quien pregunta **tiene
licencia válida** (un carnet digital firmado, el JWT). Sin licencia, no hay nada.

### Glosario rápido

| Término | Qué es, en cristiano |
|---|---|
| **MCP** | El "idioma" estándar con el que Copilot/Claude hablan con herramientas externas. El servicio de Avanade habla MCP por HTTP. |
| **JWT (RS256)** | Un carnet digital firmado por el emisor de licencias. El servicio verifica la firma con la clave pública; no necesita guardar contraseñas. |
| **Keycloak / Entra (IdP)** | El "registro civil" que emite esos carnets (la licencia) y los firma. |
| **JWKS** | La lista pública de claves del IdP que permite verificar la firma del carnet. |
| **Skill** | Una guía de procedimiento (un `.md`) que orienta a la IA. Es IP: vive en Foundry como contexto de los agentes y **nunca** se transmite al cliente. |
| **Agente** | Una "receta" propietaria (instrucciones + skills + modelo). Vive en Foundry y se invoca a distancia; su definición nunca viaja. |
| **A2A (agent-to-agent)** | El canal por el que el servicio le pide trabajo a los agentes de Foundry y recibe el resultado. |
| **Memory store (preview)** | Memoria por usuario en Foundry: cada licenciatario tiene su propio contexto persistente (30 días), aislado por el `sub` de su JWT. |

### Las piezas y cómo se conectan

```mermaid
flowchart LR
    Dev["👨‍💻 Desarrollador<br/>(repo del cliente)"] --> CLI["Copilot / Claude CLI<br/>plugin boltf-secure<br/>(skills:[] agents:[])"]
    CLI -- "1 · pide licencia" --> IdP["🪪 Keycloak / Entra<br/>emite el JWT firmado"]
    CLI -- "2 · llama con el token (MCP/HTTP)" --> Svc["☁️ Servicio MCP Bolt Framework<br/>Azure Container Apps"]
    Svc -- "3 · verifica firma" --> IdP
    Svc -- "4 · delega la tarea (A2A)" --> Fdry["💎 Maquinaria Bolt<br/>Azure AI Foundry<br/>(skills + agentes server-side)"]
    Svc -- "registra cada decisión" --> Audit["📒 Auditoría<br/>stdout → Log Analytics"]
    Fdry -. "el trabajo terminado, sin la receta" .-> Svc
    Svc -. "solo el resultado" .-> CLI

    classDef jewel fill:#e7d9ff,stroke:#7b3ff2,stroke-width:2px;
    classDef cloud fill:#d9ecff,stroke:#1f78d1,stroke-width:2px;
    class Fdry jewel;
    class Svc,IdP cloud;
```

### El flujo completo (diagrama de secuencia)

```mermaid
sequenceDiagram
    autonumber
    actor Dev as Desarrollador<br/>(repo cliente)
    participant CLI as Copilot/Claude CLI<br/>(plugin boltf-secure)
    participant IdP as Keycloak / Entra<br/>(emisor de licencia)
    participant Svc as Servicio MCP Bolt Framework<br/>(Azure Container Apps)
    participant Fdry as Maquinaria Bolt<br/>(Azure AI Foundry · A2A)
    participant Audit as Auditoría<br/>(state/audit.jsonl)

    Note over CLI: plugin.json → skills:[] agents:[]<br/>nada se escribe en .boltf

    Dev->>CLI: "diseña la arquitectura"
    CLI->>IdP: OAuth2 (client_credentials / PKCE)
    IdP-->>CLI: access_token RS256 (scope boltf:skills)

    CLI->>Svc: initialize / tools/list (MCP HTTP)
    Svc-->>CLI: list_agents · orchestrate · ask_agent · ask_architect

    rect rgb(228,245,228)
    Note over CLI,Fdry: Camino CON licencia
    CLI->>Svc: tools/call ask_architect / orchestrate (Bearer token)
    Svc->>Svc: verifyJwt (RS256 contra JWKS)
    Svc->>Audit: CONCEDIDO (sub, licensee)
    Svc->>Fdry: Responses API (delega la tarea, x-memory-user-id=sub)
    Fdry->>Fdry: ejecuta la receta propietaria<br/>(skills + instructions NUNCA salen de Foundry)
    Fdry-->>Svc: el TRABAJO (ADR / diseño)
    Svc-->>CLI: resultado (sin la definición ni las skills)
    end

    rect rgb(250,228,228)
    Note over CLI,Svc: Camino SIN licencia
    CLI->>Svc: tools/call (sin token o inválido)
    Svc->>Svc: verifyJwt → falla
    Svc->>Audit: DENEGADO (reason)
    Svc-->>CLI: Acceso denegado
    end
```

### Qué pasa en cada paso

1. **El desarrollador pide algo** ("diseña la arquitectura") desde Copilot/Claude.
2. **El cliente saca su carnet.** El CLI pide un token al IdP (Keycloak/Entra)
   mediante OAuth2. El IdP devuelve un **JWT firmado** con el permiso `boltf:skills`.
3. **Saludo MCP.** El CLI se conecta al servicio (`initialize`) y pregunta qué
   herramientas hay (`tools/list`): `list_agents`, `orchestrate`, `ask_agent`,
   `ask_architect`. Todas son de **delegación**: ninguna devuelve recetas.
4. **Delegar trabajo (`orchestrate` / `ask_agent` / `ask_architect`).** El servicio
   **verifica la firma** del token contra la clave pública del IdP (JWKS). Si es
   válido, registra "CONCEDIDO" y reenvía la tarea a Foundry por la **Responses
   API** (con la cabecera `x-memory-user-id` = `sub` del JWT, para la memoria por
   usuario). El agente ejecuta su receta propietaria *dentro* de Foundry — skills e
   instructions incluidas — y devuelve **el resultado** (un ADR / diseño / plan de
   orquestación). El cliente recibe el trabajo; la receta nunca se transmite.
5. **Sin licencia, puerta cerrada.** Si no hay token o es inválido, la
   verificación falla, se registra "DENEGADO" con el motivo y el cliente recibe
   *Acceso denegado*. No se entrega ni una línea.

> **La idea de fondo:** la maquinaria (skills + agentes) se ejecuta a distancia y
> **nunca** se entrega; el cliente solo se queda con los artefactos de salida. Cada
> activo va al nivel de protección que le corresponde — y la maquinaria está toda
> en el extremo más protegido.

## Despliegue actual (PoC en Azure)

Infra desplegada y **verificada de punta a punta** en la suscripción
`Azure MVP Subscription - Prod`, resource group **`rg-boltf-ncus`** (región `northcentralus`).
Todo corre en la nube — incluido el emisor de licencias (Keycloak):

| Recurso | Nombre | Notas |
|---|---|---|
| Container App (servicio MCP) | `boltf-svc` | responde a `POST /mcp`; valida JWT + delega a Foundry. Imagen `boltf-svc:v4` |
| Container App (IdP) | `boltf-idp` | **Keycloak 26 en la nube**, realm `boltf` importado |
| Container Registry | `boltfacrrjp3xvmpizilm` | imágenes del servicio y de Keycloak (AcrPull vía managed identity) |
| Azure AI Foundry (AIServices) | `boltffdryrjp3xvmpizilm` | cuenta + project `boltf-project` (`allowProjectManagement=true`) |
| Despliegue de modelo (chat) | `gpt-4o` (GlobalStandard) | lo usan los agentes |
| Despliegue de modelo (embeddings) | `text-embedding-3-small` (GlobalStandard) | requerido por los memory stores |
| Maquinaria Bolt | **40 agentes** (1 orquestador maestro + 7 sub-orquestadores + 32 especialistas) + **51 skills** + toolbox | definiciones server-side; invocadas por **Responses API** |
| Memory stores (preview) | `boltf-memory` | memoria **por usuario** (scope `{{$userId}}`), TTL 30 días, en los 8 orquestadores |
| App Insights + Log Analytics | `boltf-appi` / `boltf-law` | trazas de agentes (OTEL) y del servicio + auditoría |
| Managed Identity | `boltf-id` | el servicio la usa para hablar con Foundry (rol *Foundry User*) |

Endpoints:

```text
Servicio MCP    : https://boltf-svc.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/mcp
Keycloak (IdP)  : https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io
Issuer del JWT  : https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/realms/boltf
Foundry         : https://boltffdryrjp3xvmpizilm.services.ai.azure.com/api/projects/boltf-project
```

### Probar el flujo real (ya funciona)

**Paso 1 — pedir la licencia (token) a Keycloak en la nube:**

```bash
TOKEN=$(curl -s -X POST \
  https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/realms/boltf/protocol/openid-connect/token \
  -d grant_type=client_credentials -d client_id=boltf-cli \
  -d client_secret=boltf-poc-secret -d scope=boltf:skills | jq -r .access_token)
```

**Paso 2 — orquestar (detectar fase + siguiente agente, generado en Foundry):**

```bash
curl -s -X POST https://boltf-svc.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/mcp \
  -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"orchestrate","arguments":{"goal":"Modernizar una API de pedidos","state":"repo vacio"}}}'
# → devuelve el plan de orquestación (fase + siguiente agente + ruta del artefacto)
```

**Paso 3 — pedir trabajo al agente arquitecto (lo genera gpt-4o dentro de Foundry):**

```bash
curl -s -X POST https://boltf-svc.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/mcp \
  -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ask_architect","arguments":{"task":"Tienda online B2C, equipo de 4, time-to-market agresivo"}}}'
# → devuelve un ADR real (Contexto/Decisión/Alternativas/Score de reversibilidad...)
```

**Sin token → puerta cerrada:** la misma llamada sin `authorization` responde
`Acceso denegado: no_token. Solicita/renueva licencia a Avanade.`

> El método `initialize` no requiere licencia (es solo el saludo MCP); las
> `tools/call` sí exigen el JWT firmado por Keycloak. La verificación es RS256
> contra el JWKS del realm, y el `issuer` del servicio coincide exactamente con el
> de los tokens emitidos por el Keycloak en la nube.

## Multi-agente: orquestación del ciclo de vida Bolt completo

El servicio expone el **método Bolt Framework completo**: **40 agentes**
especializados orquestados, todos corriendo en Foundry (sus definiciones nunca se
entregan). No es un slice de juguete — es la maquinaria entera del framework,
protegida server-side.

La jerarquía de orquestación tiene **8 orquestadores**:

- **`bolt-framework`** — orquestador **maestro**: detecta la **fase** del ciclo de
  vida y enruta al sub-orquestador correcto.
- **7 sub-orquestadores** por fase: `bolt-solutioning`, `bolt-inception`,
  `bolt-discovery`, `bolt-construction`, `bolt-transition`, `bolt-production`,
  `bolt-retirement`.
- **32 agentes especialistas** que ejecutan el trabajo concreto.

Algunos de los especialistas más representativos:

| Agente (lógico) | Agente en Foundry | Qué hace | Artefacto que produce |
|---|---|---|---|
| `bolt-constitution` | `bolt-constitution-agent` | define la **constitution** (ley del proyecto) | `.boltf/memory/constitution.md` |
| `bolt-architect` | `bolt-architect-agent` | diseño + **ADRs** | `docs/adr/ADR-XXX.md` |
| `bolt-implement` | `bolt-implement-agent` | implementa con **quality gates** | `src/…` |
| `bolt-specify` | `bolt-specify-agent` | especificaciones funcionales | `specs/…` |
| `bolt-testing` | `bolt-testing-agent` | estrategia y suites de test | `tests/…` |

> Los 8 orquestadores llevan además **memoria por usuario** (memory store
> `boltf-memory`, scope `{{$userId}}`, TTL 30 días): cada licenciatario acumula su
> propio contexto entre sesiones, aislado por el `sub` de su JWT.

Las herramientas del MCP (todas bajo licencia, todas de **delegación**):

- **`list_agents`** — lista el catálogo (nombres + descripciones), nunca definiciones.
- **`orchestrate`** `{goal, state?}` — el orquestador maestro detecta la fase y
  recomienda **qué agente sigue, con qué tarea y en qué ruta escribir el artefacto**.
- **`ask_agent`** `{name, task}` — delega a un agente concreto y devuelve el trabajo.
- **`ask_architect`** `{task}` — atajo de `ask_agent name=bolt-architect`.

### Machinery vs artefactos (clave del diseño)

Bolt Framework genera dos tipos de ficheros y los tratamos distinto:

- **Machinery** (definiciones de agentes + skills + prompts) = **IP** → vive **solo**
  en Foundry; **nunca** se transmite ni como fichero plano ni como texto en sesión.
- **Artefactos** (constitution, ADRs, specs, `src/`) = **salida del cliente** →
  **sí** se escriben en el repo, igual que con Bolt Framework clásico. Por eso modernizar
  una app sigue generando `.boltf/memory/constitution.md`, `docs/adr/…`, etc.; lo
  único que cambia es que la *receta* que los produce no se entrega.

### Probarlo (con el token del paso 1)

```bash
# catálogo de agentes
curl -s -X POST $SVC/mcp -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_agents","arguments":{}}}'

# orquestar: ¿qué fase y qué agente sigue?
curl -s -X POST $SVC/mcp -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"orchestrate","arguments":{"goal":"Modernizar una API de pedidos","state":"repo vacio"}}}'

# pedir trabajo a un agente concreto
curl -s -X POST $SVC/mcp -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ask_agent","arguments":{"name":"bolt-constitution","task":"Constitution para una API Node.js greenfield"}}}'
```

## Login del usuario (test) por Device Code

La PoC client_credentials (cliente `boltf-cli`) es máquina-a-máquina. Para el flujo
**de usuario** hay un usuario de prueba **`test`** y un cliente público
`boltf-cli-device` con **OAuth 2.0 Device Authorization Grant**. El usuario `test`
lleva el rol `boltf-user` y el atributo `licensee=ACME Corp`, que viajan en el token.

```powershell
# Windows / PowerShell
pwsh ./plugin/login/boltf-login.ps1        # abre el navegador, inicias sesión como 'test', y exporta BOLTF_TOKEN
```

```bash
# Linux / macOS (requiere curl + jq)
source ./plugin/login/boltf-login.sh
```

El script pide un *device code*, te muestra una URL + código, abres, te logueas
como `test` (password de PoC), aceptas, y el script sondea hasta recibir el
`access_token` (RS256, `aud=boltf-skills`, `scope=boltf:skills`, `licensee=ACME Corp`,
`realm_roles=[boltf-user]`). Lo deja en `BOLTF_TOKEN` y en `.boltf-token.txt`.

> Verificado de punta a punta: tras el login del usuario `test`, `list_agents`,
> `orchestrate` y `ask_agent` responden con el trabajo generado en Foundry.

## Estructura

```
boltf-secure-poc/
├── LICENSE                       BUSL-1.1 (Avanade)
├── LICENSE.commercial.md         compañera comercial (el disuasor que muerde)
├── docs/PASO-A-PASO.md           ← recorrido real (MCP + A2A) con la demo "Lúpulo Feliz"
├── infra/main.bicep              Azure: Container Apps (svc + Keycloak) + ACR + Foundry + App Insights
├── identity/                     Keycloak (se despliega como Container App boltf-idp)
│   ├── Dockerfile                imagen Keycloak 26 con el realm boltf horneado
│   ├── compose.yaml              (opción local con Podman, alternativa al cloud)
│   └── boltf-realm.json          realm: cliente boltf-cli + scope boltf:skills + usuario test + cliente device
├── service/                      servicio Avanade (se despliega en Azure)
│   ├── server.mjs                MCP HTTP: valida JWT, orquesta y delega a Foundry (NO sirve skills)
│   ├── jwt.mjs                   validación RS256 contra JWKS (camino exacto de Keycloak)
│   ├── telemetry.mjs             Azure Monitor OpenTelemetry (trazas → App Insights)
│   ├── audit.mjs                 log append-only de cada decisión de acceso
│   ├── package.json / Dockerfile imagen del servicio (boltf-svc)
│   └── foundry/                  ← JOYAS: toda la maquinaria, NUNCA se entrega
│       ├── agents.json                       manifiesto de los 40 agentes (8 orquestadores + 32 especialistas)
│       ├── skills.json + skills/             las 51 skills (contexto de los agentes, server-side)
│       ├── bolt-*.agent.md                   las 40 definiciones de agente (propietarias)
│       ├── build-skills.py                   ingiere y normaliza las skills desde bolt-framework-v2
│       ├── deploy-foundry-agent.py           despliega TODOS los agentes (memoria auto en orquestadores)
│       ├── deploy-foundry-skills.py          sube las skills a Foundry
│       ├── deploy-foundry-toolbox.py         publica el toolbox
│       └── deploy-foundry-memory.py          crea el memory store boltf-memory (por usuario, 30d)
├── plugin/                       lo que instala el cliente — skills:[] agents:[]
│   ├── plugin.json
│   ├── login/                    login del usuario (Device Code) antes de usar las tools
│   │   ├── boltf-login.ps1
│   │   └── boltf-login.sh
│   └── mcp-servers/bolt-skills.json
```

> El servicio crea en runtime `state/audit.jsonl` (solo dentro del Container App;
> no se versiona en el repo). La auditoría real se observa vía stdout → Log
> Analytics (`boltf-law`).

> Además, `demo-lupulo-feliz/` es el **repo de ejemplo del cliente** generado en el
> [Paso a paso](docs/PASO-A-PASO.md): contiene la RFP de entrada y la `constitution.md`
> producida por los agentes (artefactos, no maquinaria).

## El plugin de Copilot CLI: qué hace y cómo probarlo

### ¿Para qué sirve?

El plugin (`plugin/`) es **lo único que instala el cliente**, y su gracia es que
**no contiene IP**: solo registra el servicio MCP de Avanade como una fuente de
herramientas. Mira `plugin/plugin.json`:

```jsonc
{ "skills": [], "agents": [], "mcpServers": "./mcp-servers/bolt-skills.json" }
```

`skills:[]` y `agents:[]` significan literalmente *cero recetas en el repo del
cliente*. El plugin solo dice **a qué URL llamar** y **qué token usar**
(`plugin/mcp-servers/bolt-skills.json`):

```jsonc
{ "bolt-skills": { "type": "http",
  "url": "https://boltf-svc.….azurecontainerapps.io/mcp",
  "headers": { "Authorization": "Bearer ${BOLTF_TOKEN}" } } }
```

Así, cuando el desarrollador usa Copilot CLI, este descubre las herramientas
`list_agents`, `orchestrate`, `ask_agent` y `ask_architect` **por la red**, en el
momento, y las ofrece al modelo. Toda la maquinaria (skills + agentes) se ejecuta
en Foundry: el cliente solo recibe el trabajo, nada queda en disco.

### ¿Por qué NO hay una carpeta `.github/agents` ni `.boltf`?

**Es el objetivo del diseño, no un olvido.** Si la skill o la definición del
agente vivieran en un `.md` dentro de `.github/agents/` (como en el Bolt Framework clásico),
cualquiera con acceso al repo podría copiarlas. Aquí:

- las **definiciones de los agentes** viven solo en Foundry (server-side) — nunca
  se descargan;
- las **skills** también viven en Foundry como contexto de los agentes y **nunca**
  se transmiten al cliente (ni siquiera en sesión);
- el plugin declara `agents:[]`/`skills:[]`, de modo que el cliente **no tiene**
  carpeta de agentes/skills que copiar.

Ver un repo “sin agentes a la vista” es exactamente la señal de que la protección
está funcionando.

### Probarlo con Copilot CLI

Copilot CLI carga servidores MCP desde `~/.copilot/mcp-config.json` (usuario),
`.mcp.json` (workspace) o plugins instalados. El flujo recomendado es **login del
usuario primero**, luego registrar el servicio:

```bash
# 1) LOGIN del usuario 'test' (Device Code) → exporta BOLTF_TOKEN
pwsh ./plugin/login/boltf-login.ps1          # Windows
# source ./plugin/login/boltf-login.sh       # Linux/macOS

# 2) registrar el servicio MCP del cloud en Copilot CLI
copilot mcp add --transport http bolt-skills \
  https://boltf-svc.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/mcp \
  --header "Authorization: Bearer $BOLTF_TOKEN"

# 3) (la primera vez) iniciar sesión de GitHub en Copilot CLI
copilot         # dentro: ejecuta  /login

# 4) pedirle a Copilot que orqueste el ciclo de vida Bolt
copilot -p "Usa las herramientas MCP de bolt-skills: llama a orchestrate con \
goal='Modernizar una API de pedidos' para saber la fase y el siguiente agente, \
y luego ask_agent con ese agente. Escribe el artefacto en la ruta que indique." --allow-all
```

> Alternativa máquina-a-máquina (sin usuario): el token de `boltf-cli` por
> `client_credentials` (ver "Probar el flujo real", paso 1).

> En esta PoC el token viaja como cabecera estática. En producción, Copilot CLI
> hace el flujo OAuth 2.1 + PKCE contra Keycloak/Entra y ni siquiera se maneja un
> token a mano.

## De la PoC a real

1. **Keycloak — ya en la nube (Container App `boltf-idp`).** La imagen
   (`identity/Dockerfile`) hornea el realm `boltf`; el servicio deriva
   `JWKS_URL`/`JWT_ISSUER` del FQDN del propio Keycloak. Token de prueba:
   ```bash
   curl -s -X POST https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/realms/boltf/protocol/openid-connect/token \
     -d grant_type=client_credentials -d client_id=boltf-cli -d client_secret=boltf-poc-secret -d scope=boltf:skills
   ```
   (Alternativa local: `podman compose -f identity/compose.yaml up -d`.) En prod,
   Copilot CLI hace OAuth 2.1 + PKCE; o Keycloak federa la identidad del cliente
   (Entra) y tú emites el entitlement.
2. **Azure:** `az bicep build -f infra/main.bicep` y `az deployment group create`.
   `az acr build --registry <acr> --image boltf-svc:<tag> --file service/Dockerfile .`
   y actualiza la imagen del Container App (`az containerapp update`).
   > ⚠️ No redespliegues el Bicep completo sin pasar `serviceImage` **y**
   > `keycloakImage`: sus defaults son placeholders y resetearían ambas imágenes
   > (romperían el servicio y el login).
3. **Foundry (maquinaria):** `pip install azure-ai-projects azure-identity requests`, `az login`,
   y con `FOUNDRY_PROJECT_ENDPOINT=...`:
   - `python service/foundry/build-skills.py` → normaliza las 51 skills.
   - `python service/foundry/deploy-foundry-skills.py` + `deploy-foundry-toolbox.py` → suben skills + toolbox.
   - `python service/foundry/deploy-foundry-memory.py` → crea el memory store `boltf-memory` (por usuario, 30d).
   - `python service/foundry/deploy-foundry-agent.py` → despliega los **40 agentes** (memoria automática en los 8 orquestadores).
   El servicio los invoca con la **Responses API** usando su **managed identity**
   (rol *Foundry User*); no hace falta gestionar tokens.
4. **Plugin:** publica `plugin/` en un marketplace privado de Avanade o vía
   *enterprise-managed plugins* de Copilot CLI; apunta la `url` al FQDN del Container App.

## Cómo evolucionó Bolt v2 a protección de IP: qué ganamos y qué perdimos

> Esta sección es el "artículo": cuenta cómo pasamos del **Bolt Framework v2**
> (clásico, basado en ficheros) a esta PoC de **protección de IP server-side**, y
> hace balance honesto del intercambio.

### El punto de partida: Bolt v2 clásico

El Bolt Framework v2 (`bolt-framework-v2/`) es un método de ingeniería asistida por
IA que vive **como ficheros en el repo del cliente**: skills (`.github/skills/`,
`.boltf/available-skills/`) y agentes que Copilot/Claude cargan localmente. Esa
arquitectura es **excelente para la UX** — todo es local, inspeccionable, versionable
y funciona sin red — pero tiene un problema de negocio fatal: **la IP es el fichero**.
Cualquiera con acceso al repo copia las skills y los agentes y se lleva el método
entero. No hay licencia técnica que lo impida; solo la legal.

### El viaje en tres saltos

```mermaid
flowchart TB
    V2["Bolt v2 clásico<br/>ficheros .md en el repo<br/>(UX 10 / protección 0)"]
    -->|"1 · meter una puerta"| GATE["Servicio MCP + JWT<br/>las skills se sirven en sesión<br/>watermark + auditoría"]
    -->|"2 · sacar la receta del cliente"| FDRY["Agentes en Foundry (A2A)<br/>la definición no viaja"]
    -->|"3 · endurecer: nada de recetas"| HARD["MCP solo delega<br/>skills + agentes 100% server-side<br/>(UX remota / protección máxima)"]

    classDef now fill:#e7d9ff,stroke:#7b3ff2,stroke-width:2px;
    class HARD now;
```

1. **Puerta de licencia (MCP + JWT).** Lo primero fue envolver el método en un
   servicio MCP autenticado con Keycloak (JWT RS256). Las skills se servían **en
   sesión**, con marca de agua y auditoría: ya no estaban en disco, pero seguían
   llegando como texto al cliente.
2. **Agentes a Foundry (A2A).** El segundo salto movió las **definiciones de los
   agentes** a Azure AI Foundry y las invocó por la Responses API: el cliente
   empezó a recibir **el trabajo, no la receta**.
3. **Endurecimiento (estado actual).** El paso final **eliminó la vía `get_skill`**:
   las skills dejaron de servirse en sesión y pasaron a vivir **dentro de Foundry**
   como contexto de los agentes. Hoy el MCP **no devuelve recetas por ningún
   camino** — solo `list_agents`, `orchestrate`, `ask_agent`, `ask_architect`. Toda
   la maquinaria (51 skills + 40 agentes) es server-side; en el repo del cliente
   solo quedan los artefactos de salida.

### Qué ganamos

- **Protección real de la IP.** Ni skills ni definiciones de agente se transmiten.
  No hay fichero ni texto en sesión que copiar: la receta es **inextraíble** porque
  no viaja por el cable.
- **Licenciamiento técnico, no solo legal.** Sin un JWT válido de Keycloak/Entra,
  el servicio no entrega nada. La licencia ahora **muerde de verdad**, no solo en el
  contrato.
- **Trazabilidad y control central.** Cada acceso queda auditado (quién, qué,
  cuándo) y la maquinaria se actualiza en un solo sitio (Foundry): no hay que
  redistribuir ficheros a cada cliente.
- **Método completo, no un slice.** Los 40 agentes orquestados del framework
  entero corren protegidos, con **memoria por usuario** (contexto persistente por
  licenciatario, aislado por su `sub`).
- **Ingreso recurrente.** Al ejecutarse la inferencia en la infraestructura de
  Avanade, el consumo es medible y facturable: la protección y el modelo de negocio
  son la misma pieza.
- **Cliente agnóstico.** Cualquier cliente MCP (Copilot CLI, VS Code, Claude…)
  sirve; cambiar de front no cambia la barrera de IP.

### Qué perdimos (y mitigaciones)

- **Funcionamiento offline.** El método ya **no funciona sin red**: toda generación
  necesita llegar a Foundry. *Mitigación:* es inherente al modelo; se compensa con
  disponibilidad gestionada (Container Apps + Foundry).
- **Inspeccionabilidad local.** El cliente ya no puede leer/auditar las skills y
  agentes que usa — son una caja negra. *Mitigación:* documentación pública de
  *qué* hace cada agente (vía `list_agents`), aunque nunca el *cómo*.
- **Latencia y coste de inferencia.** Cada paso es una llamada remota a un LLM, con
  su latencia y su coste (que ahora paga Avanade). *Mitigación:* es el precio de la
  protección y a la vez la fuente de ingreso; requiere metering.
- **Dependencia de infraestructura.** Pasamos de "unos `.md` en un repo" a Keycloak
  + Container Apps + Foundry + memory stores. *Mitigación:* todo está como IaC
  (Bicep) y scripts de despliegue reproducibles.
- **Personalización local.** El cliente ya no puede ajustar una skill a mano en su
  repo. *Mitigación:* la personalización se modela server-side (memory stores por
  usuario, parámetros de tarea), no editando ficheros.

### El balance en una frase

Cambiamos **UX local total y cero protección** por **UX remota y protección
máxima de la IP**, convirtiendo el método de Avanade en un **servicio licenciado y
medible** en lugar de un paquete de ficheros copiable. Para un activo cuya razón de
ser es la propiedad intelectual, el intercambio merece la pena — y la licencia
BUSL + comercial cubre el resto.

## Caveats (honestos)

- Es **grado-piloto, no producción**: sin TLS propio (lo pone Container Apps),
  sin rate-limiting, MCP simplificado, Keycloak corre en modo `start-dev`.
- **Los agentes se invocan con la Responses API de Foundry** (`/openai/v1/responses`
  con `agent_reference`) autenticando con la **managed identity** del servicio
  (rol *Foundry User*). Sus definiciones (`instructions`) y skills nunca salen de Foundry.
- **El Bicep ya se compiló y desplegó** (`rg-boltf-ncus`, `northcentralus`): incluye
  despliegues de modelo `gpt-4o` (chat) y `text-embedding-3-small` (memoria), ambos
  GlobalStandard. Revisa los tipos de Foundry (`AIServices` + `projects` +
  `deployments`) contra la API-version vigente si cambias de región o suscripción.
- **Memory stores en preview:** la memoria por usuario usa la API
  `2025-11-15-preview` y consolida con `update_delay` (≈5 min de inactividad).
  Las opciones del store solo se fijan al crearlo.
- **Protección máxima de la maquinaria:** ni las skills ni las definiciones de
  agente se transmiten — corren en Foundry y solo vuelve el trabajo. No hay
  superficie de inyección en sesión que un usuario pueda extraer.
- **Modelo de coste:** con la maquinaria en Foundry, la inferencia la paga Avanade
  (necesitas metering). Es el precio de la protección real — y a la vez tu ingreso
  recurrente.
- Debajo de todo, la **licencia BUSL + comercial + NDA** es lo que muerde cuando
  el techo técnico se alcanza.