#!/usr/bin/env python3
"""
deploy-foundry-memory.py — crea/actualiza el MEMORY STORE (preview) que usan los
agentes Bolt marcados con "memory": true en agents.json.

La memoria vive 100% server-side en Foundry (igual que skills y agentes): el MCP
solo pasa x-memory-user-id (el sub del JWT de Keycloak) y el store aisla la memoria
por usuario via el parametro `scope`. El cliente nunca ve el contenido.

Requisitos:
  - azure-ai-projects >= 2.0.0, azure-identity ; az login (o managed identity).
  - Un deployment de CHAT (gpt-4o) y uno de EMBEDDINGS (text-embedding-3-small) en
    el proyecto (ver infra/main.bicep: modelDeployment + embeddingDeployment).
  - Rol Azure AI User para tu identidad y para la MI del proyecto sobre la cuenta.

Variables de entorno:
  FOUNDRY_PROJECT_ENDPOINT                       (obligatorio)
  FOUNDRY_MEMORY_STORE_NAME                      (def: boltf-memory)
  MEMORY_STORE_CHAT_MODEL_DEPLOYMENT_NAME        (def: FOUNDRY_MODEL_DEPLOYMENT_NAME o gpt-4o)
  MEMORY_STORE_EMBEDDING_MODEL_DEPLOYMENT_NAME   (def: text-embedding-3-small)
  FOUNDRY_MEMORY_TTL_DAYS                         (def: 30 ; 0 = sin expiracion)
"""
import os

from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import MemoryStoreDefaultDefinition, MemoryStoreDefaultOptions
from azure.identity import DefaultAzureCredential

ENDPOINT = os.environ["FOUNDRY_PROJECT_ENDPOINT"]
STORE_NAME = os.environ.get("FOUNDRY_MEMORY_STORE_NAME", "boltf-memory")
CHAT_MODEL = os.environ.get(
    "MEMORY_STORE_CHAT_MODEL_DEPLOYMENT_NAME",
    os.environ.get("FOUNDRY_MODEL_DEPLOYMENT_NAME", "gpt-4o"),
)
EMBEDDING_MODEL = os.environ.get("MEMORY_STORE_EMBEDDING_MODEL_DEPLOYMENT_NAME", "text-embedding-3-small")
TTL_DAYS = int(os.environ.get("FOUNDRY_MEMORY_TTL_DAYS", "30"))

cred = DefaultAzureCredential()
# allow_preview habilita las APIs en preview (memory_stores vive bajo client.beta).
client = AIProjectClient(endpoint=ENDPOINT, credential=cred, allow_preview=True)

options = MemoryStoreDefaultOptions(
    chat_summary_enabled=True,
    user_profile_enabled=True,
    procedural_memory_enabled=True,
    default_ttl_seconds=TTL_DAYS * 24 * 60 * 60,  # 0 => sin expiracion
    # Mantiene la memoria util y respetuosa con la privacidad.
    user_profile_details=(
        "Store project/stack conventions, preferred patterns and decisions relevant to "
        "code generation. Avoid irrelevant or sensitive data such as credentials, secrets, "
        "precise location, financials or personal identifiers."
    ),
)

definition = MemoryStoreDefaultDefinition(
    chat_model=CHAT_MODEL,
    embedding_model=EMBEDDING_MODEL,
    options=options,
)

# Idempotente: si ya existe, lo deja como esta (las opciones por defecto solo se
# fijan en la creacion segun la doc de preview).
existing = {s.name for s in client.beta.memory_stores.list()}
if STORE_NAME in existing:
    print(f"[=] Memory store ya existe: {STORE_NAME} (chat={CHAT_MODEL}, embeddings={EMBEDDING_MODEL})")
else:
    store = client.beta.memory_stores.create(
        name=STORE_NAME,
        definition=definition,
        description=f"Bolt memory store (chat={CHAT_MODEL}, embeddings={EMBEDDING_MODEL}, ttl_days={TTL_DAYS})",
    )
    print(f"[+] Memory store creado: {store.name}")

print("\nListo. Marca los agentes con \"memory\": true en agents.json y re-ejecuta")
print("deploy-foundry-agent.py para adjuntarles el tool memory_search_preview.")
