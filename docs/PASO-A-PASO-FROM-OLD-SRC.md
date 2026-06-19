# Paso a paso — Modernizar el COBOL legacy con Bolt Framework (CLI → MCP → Foundry)

> Demo **`from_old_src`**: partimos de una calculadora **COBOL** legacy
> (`CALCMAIN.cbl` + `CALCENGN.cbl`) y un **RFP** de reemplazo
> (`from_rfp/RFP-Calculator.md`), y dejamos que **Bolt Framework** haga la
> **arqueología** y proponga la **arquitectura destino** — **delegando en los
> agentes que corren en Azure AI Foundry** a través del MCP `boltf-skills`.
>
> El recorrido está escrito **como si tú lanzaras el Copilot CLI**: tú conduces, el
> CLI lee/escribe ficheros y el MCP (cerebro en Foundry) solo **genera contenido**.
> Las recetas (skills + `instructions` de los agentes) **nunca tocan tu disco**.

---

## 0. El mapa mental de esta demo

```mermaid
flowchart LR
    Dev["👨‍💻 Tú<br/>Copilot CLI"]
    subgraph Cliente["Repo del cliente (local)"]
      SRC["📜 COBOL legacy<br/>from_old_src/*.cbl"]
      RFP["📄 RFP de reemplazo<br/>from_rfp/RFP-Calculator.md"]
      ART["📝 Artefactos<br/>ARQUEOLOGIA.md, ADRs, spec"]
    end
    Dev -->|"lee COBOL + RFP / escribe artefactos"| Cliente
    Dev -->|"① OAuth Device Code"| IdP["🪪 Keycloak<br/>(licencia / JWT)"]
    Dev -->|"② MCP / HTTP + Bearer"| Svc["☁️ Servicio MCP Bolt Framework<br/>Azure Container Apps"]
    Svc -->|"verifica JWT (RS256/JWKS)"| IdP
    Svc -->|"③ A2A · Responses API"| Fdry["💎 Agentes joya<br/>Azure AI Foundry"]
    Fdry -.->|"el TRABAJO, no la receta"| Svc
    Svc -.->|"solo el trabajo"| Dev

    classDef jewel fill:#e7d9ff,stroke:#7b3ff2,stroke-width:2px;
    classDef cloud fill:#d9ecff,stroke:#1f78d1,stroke-width:2px;
    class Fdry jewel;
    class Svc,IdP cloud;
```

**Reparto de roles (la regla de oro):**

- **Machinery** (skills + definiciones de agentes) = IP → corre en Foundry, nunca en disco.
- **Artefactos** (arqueología, ADRs, spec, código) = salida del cliente → sí se escriben en el repo.
- El COBOL y el RFP son **fuentes del cliente** (no IP de Bolt): se pueden enviar a los agentes sin problema.

---

## 1. Qué vamos a producir

| Paso | Agente (en Foundry) | Fase | Artefacto que escribe el CLI |
|---|---|---|---|
| A · Detectar fase | `bolt-framework` (maestro) | — | *(plan de orquestación)* |
| B · **Arqueología** | `bolt-researcher` | SOLUTIONING | `demo-original-bolt-framework-v2/ARQUEOLOGIA.md` |
| C · Viabilidad (GO/NO-GO) | `bolt-alignment` | SOLUTIONING | `demo-original-bolt-framework-v2/FEASIBILITY.md` |
| D · Arquitectura destino | `bolt-architect` | DISCOVERY | `demo-original-bolt-framework-v2/docs/architecture/target.md` |
| E · Decisión registrada | `bolt-adr` | DISCOVERY | `demo-original-bolt-framework-v2/docs/adr/ADR-001.md` |

> La **arqueología** la genera `bolt-researcher` (investiga el código, patrones y
> restricciones, y sintetiza hallazgos). No hay agente "archaeology" aparte: en Bolt
> la ingeniería inversa de un legacy es trabajo de research dentro de SOLUTIONING.

---

## 2. Arranque del MCP (puesta a punto)

### 2.1 · Endpoints vigentes

El despliegue actual está en `northcentralus`. Si tu config apunta a un despliegue
viejo verás un error de DNS al llamar al MCP (p. ej.
`getaddrinfo ENOTFOUND boltf-svc.ambitiousocean-…eastus2…`). Estos son los endpoints
correctos (ya actualizados en los ficheros de config del repo):

| Recurso | Endpoint vigente |
| --- | --- |
| Servicio MCP | `https://boltf-svc.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/mcp` |
| Keycloak (IdP) | `https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io` |
| Realm | `boltf` |

Ficheros donde vive esa URL (por si necesitas revisarlos):
[.vscode/mcp.json](../.vscode/mcp.json) ·
[plugin/mcp-servers/bolt-skills.json](../plugin/mcp-servers/bolt-skills.json) ·
[.boltf/config.json](../.boltf/config.json) ·
[plugin/login/boltf-login.ps1](../plugin/login/boltf-login.ps1) ·
[plugin/login/boltf-login.sh](../plugin/login/boltf-login.sh).

### 2.2 · Login + registrar el MCP

Idéntico al recorrido principal — ver [PASO-A-PASO.md §2–§4](PASO-A-PASO.md). En resumen:

```powershell
# 1) Licencia (JWT) por Device Code  → guarda .boltf-token.txt y $env:BOLTF_TOKEN
pwsh -NoProfile -File .\plugin\login\boltf-login.ps1      # usuario test

# 2) Identidad GitHub del CLI (una sola vez)
copilot login

# 3) Registrar el servicio MCP remoto con el token de licencia
$svc = "https://boltf-svc.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io/mcp"
$tok = (Get-Content .boltf-token.txt -Raw).Trim()
copilot mcp remove bolt-skills 2>$null
copilot mcp add --transport http --header "Authorization: Bearer $tok" bolt-skills $svc
# → Added server "bolt-skills"  (Tools: list_agents · orchestrate · ask_agent · ask_architect)
```

> Sin token → `Acceso denegado`. El `initialize` del MCP es público; las
> `tools/call` exigen licencia válida.

**Para el chat de VS Code** (en vez del CLT): paleta → *MCP: List Servers* →
`bolt-skills` → **Restart**, y pega el token cuando lo pida el input `boltf_token`.

> 🔒 **Seguridad:** nunca pegues un `access_token` literal en `mcp.json`. Usa
> `${input:boltf_token}` (lo pide al arrancar) o `${BOLTF_TOKEN}` por variable de
> entorno. Los tokens son de vida corta (~30 min); si caduca, repite el login y
> reinicia el servidor MCP.

### 2.3 · Checklist de arranque

- [ ] Endpoints apuntando al despliegue vigente (`thankfulhill/northcentralus`).
- [ ] `BOLTF_TOKEN` fresco obtenido con el login Device Code.
- [ ] MCP `bolt-skills` registrado (CLI) o reiniciado con token (VS Code).
- [ ] `list_agents` responde sin error de DNS.

---

## 3. Paso A · Orquestar (que el maestro detecte la fase)

```powershell
copilot -p @'
Usa orchestrate del MCP bolt-skills con:
  goal  = "Modernizar la calculadora COBOL legacy hacia una aplicación moderna
           según el RFP de reemplazo (precisión decimal, API REST, auditoría)."
  state = "El repo tiene el código fuente legacy en
           demo-original-bolt-framework-v2/from_old_src/ (CALCMAIN.cbl, CALCENGN.cbl)
           y el RFP en demo-original-bolt-framework-v2/from_rfp/RFP-Calculator.md.
           No existe aún ningún análisis ni arquitectura destino."
Muéstrame la fase detectada y el siguiente agente.
'@ --allow-all-tools -s
```

→ Esperado: fase **SOLUTIONING**, siguiente agente **`bolt-researcher`** (arqueología/research).

---

## 4. Paso B · Arqueología del COBOL (`bolt-researcher`)

El reparto de roles es la clave: **el CLI lee los `.cbl` y el RFP y escribe el
fichero**; el agente **solo razona** y devuelve el markdown.

```powershell
copilot -p @'
Tienes acceso al filesystem del repo Y al MCP bolt-skills.
Reparto de roles: TÚ lees y escribes ficheros; el MCP (agentes en Foundry) SOLO
genera contenido.

1) Lee con tus tools de filesystem:
   - demo-original-bolt-framework-v2/from_old_src/CALCMAIN.cbl
   - demo-original-bolt-framework-v2/from_old_src/CALCENGN.cbl
   - demo-original-bolt-framework-v2/from_rfp/RFP-Calculator.md
2) Llama a ask_agent del MCP bolt-skills con name="bolt-researcher" y task =
   "Arqueología de modernización del sistema COBOL adjunto. Produce un informe en
    markdown con: (1) inventario de programas y responsabilidades; (2) arquitectura
    as-is (frontend CALCMAIN / engine CALCENGN, CALL por LINKAGE); (3) modelo de
    datos (WORKING-STORAGE, LINKAGE, fichero CALC-LOG, PIC/precisión); (4) reglas de
    negocio y códigos de error (00/01/02/03, overflow, división por cero); (5) flujo
    de control (paragraphs, PERFORM); (6) dependencias y E/S; (7) deuda técnica y
    riesgos (timestamp sin hora, dead code, colisión de nombres LOG-OPERATION,
    operandos sin signo, truncado de decimales); (8) casos de prueba a preservar;
    (9) gaps frente al RFP; (10) recomendación de arquitectura destino y estrategia
    de migración. ---CALCMAIN--- <pega CALCMAIN.cbl> ---CALCENGN--- <pega
    CALCENGN.cbl> ---RFP--- <pega RFP-Calculator.md>"
3) Escribe el markdown devuelto, tal cual, en
   demo-original-bolt-framework-v2/ARQUEOLOGIA.md (crea carpetas si hace falta).
4) Confirma la ruta y el número de líneas.

No generes tú la arqueología: usa exactamente lo que devuelva ask_agent(bolt-researcher).
'@ --allow-all-tools -s
```

Lo que ocurre por dentro (MCP + A2A):

```mermaid
sequenceDiagram
    autonumber
    participant CLI as Copilot CLI
    participant Svc as Servicio MCP (boltf-svc)
    participant IdP as Keycloak
    participant Fdry as Foundry (agentes)
    CLI->>CLI: lee CALCMAIN.cbl + CALCENGN.cbl + RFP-Calculator.md
    CLI->>Svc: tools/call ask_agent {name:"bolt-researcher", task: COBOL+RFP} + Bearer JWT
    Svc->>IdP: verifica firma RS256 (JWKS)
    Svc->>Fdry: A2A · Responses API (agent_reference: bolt-researcher-agent)
    Fdry->>Fdry: ejecuta su receta propietaria (instructions NO salen)
    Fdry-->>Svc: output_text = arqueología en markdown
    Svc-->>CLI: el TRABAJO (sin la definición del agente)
    CLI->>CLI: escribe demo-original-bolt-framework-v2/ARQUEOLOGIA.md
```

---

## 5. Paso C · Viabilidad GO/NO-GO (`bolt-alignment`)

```powershell
copilot -p @'
TÚ lees/escribes; el MCP solo genera.
1) Lee demo-original-bolt-framework-v2/ARQUEOLOGIA.md y
   demo-original-bolt-framework-v2/from_rfp/RFP-Calculator.md.
2) ask_agent del MCP bolt-skills, name="bolt-alignment", task =
   "A partir de esta arqueología y este RFP, valida alineamiento negocio<->técnico
    y emite un veredicto GO/NO-GO con riesgos, supuestos y condiciones."
3) Escribe el resultado en demo-original-bolt-framework-v2/FEASIBILITY.md.
4) Confirma ruta y líneas.
No generes tú el informe: usa lo que devuelva ask_agent(bolt-alignment).
'@ --allow-all-tools -s
```

---

## 6. Paso D · Arquitectura destino (`bolt-architect`)

```powershell
copilot -p @'
TÚ lees/escribes; el MCP solo genera.
1) Lee demo-original-bolt-framework-v2/ARQUEOLOGIA.md,
   demo-original-bolt-framework-v2/FEASIBILITY.md y el RFP.
2) ask_agent del MCP bolt-skills, name="bolt-architect", task =
   "Diseña la arquitectura destino moderna que reemplaza el COBOL: separa motor de
    cálculo (puro, precisión decimal exacta) de la interfaz (API REST + cliente),
    mapea cada regla legacy a su equivalente, y cubre auditoría/seguridad del RFP.
    Incluye diagrama y tabla de mapeo legacy->moderno."
3) Escribe el resultado en
   demo-original-bolt-framework-v2/docs/architecture/target.md (crea carpetas).
4) Confirma ruta y líneas.
No generes tú la arquitectura: usa lo que devuelva ask_agent(bolt-architect).
'@ --allow-all-tools -s
```

(Opcional · Paso E) Registrar la decisión con `ask_agent name="bolt-adr"` y escribir
`demo-original-bolt-framework-v2/docs/adr/ADR-001.md`.

---

## 7. Resultado — artefactos en el repo

```
demo-original-bolt-framework-v2/
├── from_old_src/            # entrada: COBOL legacy (intacto)
├── from_rfp/                # entrada: RFP de reemplazo
├── ARQUEOLOGIA.md           # ← bolt-researcher
├── FEASIBILITY.md           # ← bolt-alignment
└── docs/
    ├── architecture/target.md   # ← bolt-architect
    └── adr/ADR-001.md           # ← bolt-adr (opcional)
```

Todo son **artefactos del cliente** (la salida). Las skills y las `instructions` de
`bolt-researcher` / `bolt-architect` **siguen en Foundry** — al cliente solo le llegó
el trabajo, vía A2A.

---

## 8. El mismo recorrido desde el chat de VS Code

Cualquier cliente MCP sirve. Con el servidor `bolt-skills` registrado en
[.vscode/mcp.json](../.vscode/mcp.json) y arrancado (paleta → *MCP: List Servers* →
Start), basta con **nombrar las tools en lenguaje natural** en el chat en modo agente:

```text
Tienes acceso al filesystem Y al MCP bolt-skills.
Lee from_old_src/CALCMAIN.cbl, from_old_src/CALCENGN.cbl y from_rfp/RFP-Calculator.md.
Llama a ask_agent name="bolt-researcher" con esa arqueología como task y escribe el
resultado en demo-original-bolt-framework-v2/ARQUEOLOGIA.md. No la generes tú.
```

> 🔒 Da igual el front (CLI, VS Code, Claude…): todos necesitan el **token de
> licencia** y solo reciben el **trabajo**. La barrera de IP es idéntica; cambiar de
> cliente solo cambia **dónde se registra el MCP**.
