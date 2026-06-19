#!/usr/bin/env python3
"""
deploy-foundry-agent.py — despliega los AGENTES JOYA del slice Bolt en Azure AI
Foundry como PROMPT AGENTS y habilita A2A entrante (preview) para cada uno. Las
definiciones (instructions) se suben a Foundry y NUNCA se entregan al cliente: el
cliente solo invoca el endpoint y recibe el resultado.

Lee el manifiesto `agents.json` (orquestador + especialistas) y despliega cada
agente como su propia version en Foundry.

NOTA (Skills): los PROMPT AGENTS no pueden consumir Foundry Skills/Toolboxes. Para
usar las 40 skills Bolt (build-skills.py -> deploy-foundry-skills.py ->
deploy-foundry-toolbox.py) hay que correr el runtime HOSTED de `hosted/` en North
Central US, que carga las skills por sesion via el toolbox. Este script mantiene la
ruta prompt-agent (rapida, sin skills) para retrocompatibilidad / comparativa.

Requisitos: pip install azure-ai-projects azure-identity requests ; az login.
"""
import json
import os
import pathlib

import requests
from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import PromptAgentDefinition
from azure.identity import DefaultAzureCredential

try:
    # Tool de memoria (preview). Disponible en azure-ai-projects >= 2.0.0.
    from azure.ai.projects.models import MemorySearchPreviewTool
except ImportError:  # pragma: no cover - fallback si el SDK no expone el modelo
    MemorySearchPreviewTool = None

HERE = pathlib.Path(__file__).parent
ENDPOINT = os.environ["FOUNDRY_PROJECT_ENDPOINT"]   # https://<account>.services.ai.azure.com/api/projects/<project>
MODEL = os.environ.get("FOUNDRY_MODEL_DEPLOYMENT_NAME", "gpt-4o")
# Memory store (preview) a adjuntar a los agentes marcados con "memory": true en agents.json.
MEMORY_STORE_NAME = os.environ.get("FOUNDRY_MEMORY_STORE_NAME", "boltf-memory")
# Segundos de inactividad antes de consolidar memoria (300 = 5 min, valor recomendado).
MEMORY_UPDATE_DELAY = int(os.environ.get("FOUNDRY_MEMORY_UPDATE_DELAY", "300"))

MANIFEST = json.loads((HERE / "agents.json").read_text(encoding="utf-8"))

cred = DefaultAzureCredential()
client = AIProjectClient(endpoint=ENDPOINT, credential=cred)
token = cred.get_token("https://ai.azure.com/.default").token


def deploy(entry):
    foundry_name = entry["foundry"]
    instructions = (HERE / entry["file"]).read_text(encoding="utf-8")

    # Tools del agente. Los ORQUESTADORES (maestro + sub-orquestadores) llevan memoria
    # por usuario por defecto; cualquier otro agente puede optar marcando "memory": true.
    # El tool (preview) usa scope "{{$userId}}", que se resuelve a partir del header
    # x-memory-user-id que envia el MCP (el sub del JWT de Keycloak).
    wants_memory = entry.get("memory") or entry.get("orchestrator") or entry.get("sub_orchestrator")
    tools = []
    if wants_memory:
        if MemorySearchPreviewTool is None:
            print(f"      (aviso memoria {foundry_name}: el SDK no expone MemorySearchPreviewTool; actualiza azure-ai-projects)")
        else:
            tools.append(MemorySearchPreviewTool(
                memory_store_name=MEMORY_STORE_NAME,
                scope="{{$userId}}",
                update_delay=MEMORY_UPDATE_DELAY,
            ))

    # 1) Crear/versionar el agente (definicion server-side).
    definition = PromptAgentDefinition(model=MODEL, instructions=instructions, tools=tools) if tools \
        else PromptAgentDefinition(model=MODEL, instructions=instructions)
    client.agents.create_version(
        agent_name=foundry_name,
        definition=definition,
    )
    mem = " (+memoria)" if tools else ""
    print(f"  [+] Agente desplegado en Foundry: {foundry_name}{mem}")

    # 2) Habilitar A2A entrante (no configurable en portal; via REST PATCH).
    resp = requests.patch(
        f"{ENDPOINT}/agents/{foundry_name}?api-version=v1",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
        json={
            "agent_card": {
                "description": entry["desc"],
                "version": "1.0",
                "skills": [{"id": entry["name"], "name": entry["name"], "description": entry["desc"]}],
            },
            "agent_endpoint": {"protocols": ["responses", "a2a"]},
        },
    )
    if resp.status_code >= 400:
        print(f"      (aviso A2A {foundry_name}: {resp.status_code} {resp.text[:200]})")
    else:
        print(f"      A2A entrante habilitado: {foundry_name}")


print(f"Desplegando {len(MANIFEST['agents'])} agentes del slice Bolt en Foundry...")
for entry in MANIFEST["agents"]:
    deploy(entry)
print("\nListo. Las definiciones viven en Foundry; el servicio boltf delega y solo devuelve el trabajo.")
