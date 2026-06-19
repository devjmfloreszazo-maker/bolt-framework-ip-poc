# Bolt Framework — capa server-side en Foundry

Toda la "maquinaria" Bolt (recetas + plantillas + definiciones de agentes) vive
en Azure AI Foundry. El cliente la invoca via el servicio MCP autenticado
(Keycloak JWT) y **solo recibe artefactos**, nunca las recetas.

## Componentes

| Carpeta / archivo | Que es |
|---|---|
| `agents.json` | Manifiesto: 1 orquestador maestro + 7 sub-orquestadores + 32 especialistas (40). |
| `*.agent.md` | Definicion de cada agente (prompt-agent). YAML frontmatter + system prompt. |
| `templates/` | 24 plantillas canonicas del ADLC (ADR, spec, plan, gherkin, runbook...). |
| `skills/<name>/SKILL.md` | **Skill por agente** (comportamiento) + `assets/` con sus plantillas. Generado. |
| `hosted/` | Runtime **hosted agent** que consume las skills via toolbox (North Central US). |

## Por que Skills + Toolbox + Hosted

Tres responsabilidades:

- **Skills** = *como comportarse* — los `SKILL.md` (recetas) con las plantillas como assets.
- **Toolbox** = *que puede usar* — agrupa las 40 skills como MCP Resources descubribles.
- **Hosted agent** = *runtime* — combina ambas por sesion (progressive disclosure).

> Los **prompt agents** (`deploy-foundry-agent.py`) NO pueden consumir Skills. Para
> usar las skills hay que desplegar el runtime hosted. Skills/Toolboxes son **preview**
> y operan en **North Central US**.

## Pipeline de despliegue

```text
1. build-skills.py            # genera skills/<name>/ (SKILL.md + assets) desde agents.json + *.agent.md + templates/
2. deploy-foundry-skills.py   # sube las 40 skills (ZIP) a la Skills API y las promueve a default
3. deploy-foundry-toolbox.py  # crea el toolbox 'bolt-framework' referenciando las 40 skills
4. hosted/  -> azd ai agent   # despliega el runtime hosted (NCUS) que carga skills via toolbox
```

### 1. Generar las skills (determinista, idempotente)

```powershell
& .\.venv\Scripts\python.exe .\service\foundry\build-skills.py
```

### 2. Subir skills a Foundry

```powershell
$env:FOUNDRY_PROJECT_ENDPOINT = "https://<account>.services.ai.azure.com/api/projects/<project>"  # NCUS
& .\.venv\Scripts\python.exe .\service\foundry\deploy-foundry-skills.py
```

### 3. Crear el toolbox

```powershell
& .\.venv\Scripts\python.exe .\service\foundry\deploy-foundry-toolbox.py
```

### 4. Desplegar el runtime hosted (NCUS)

```powershell
cd service\foundry\hosted
azd ai agent init --no-prompt -m <manifestUrl> --deploy-mode code --runtime python_3_13 --entry-point main.py
azd ai agent run                      # inner-loop local
azd provision; azd deploy             # publicar en North Central US
```

`agent.yaml` define el orquestador maestro; `main.py` carga la skill del
especialista adecuado desde el toolbox y devuelve solo el artefacto.

## Ruta prompt-agent (sin skills, comparativa)

`deploy-foundry-agent.py` sigue desplegando los 40 como prompt agents con A2A. Es
mas rapido pero **no usa skills/plantillas server-side**; se mantiene para
retrocompatibilidad.

## Requisitos

```powershell
.\.venv\Scripts\python.exe -m pip install azure-ai-projects azure-identity requests
az login
```
