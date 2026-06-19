#!/usr/bin/env python3
"""
deploy-foundry-toolbox.py — crea/actualiza el toolbox "bolt-framework" que
referencia el CATALOGO DE SKILLS compartido (metodologia ADLC + skills de stack)
para que cualquier cliente MCP (incluidos los hosted agents) las descubra y cargue
por progressive disclosure (MCP Resources). Lee `skills.json` (build-skills.py).

Las tres responsabilidades de la arquitectura:
  - Skills    -> "como debe comportarse" (subidas por deploy-foundry-skills.py).
  - Toolbox   -> "que puede usar": agrupa skills (+ tools/conexiones) en un unico
                 endpoint MCP descubrible (resources/list -> resources/read).
  - Hosted agent -> runtime que combina ambas por sesion (carpeta hosted/).

NOTA sobre tools: aqui solo referenciamos skills. Para exponer ademas el servicio
MCP boltf (get_skill/ask_agent/get_template) como herramientas del toolbox, hay
que crear una conexion MCP en el proyecto y anadirla a `tools=[...]`; se deja
documentado y vacio por defecto para no acoplar credenciales.

Requisitos: pip install azure-ai-projects azure-identity ; az login (NCUS).
"""
import json
import os
import pathlib

from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import ToolboxSkillReference
from azure.identity import DefaultAzureCredential

HERE = pathlib.Path(__file__).parent
ENDPOINT = os.environ["FOUNDRY_PROJECT_ENDPOINT"]
TOOLBOX_NAME = os.environ.get("BOLT_TOOLBOX_NAME", "bolt-framework")
MANIFEST = json.loads((HERE / "skills.json").read_text(encoding="utf-8"))


def main() -> None:
    cred = DefaultAzureCredential()
    project = AIProjectClient(endpoint=ENDPOINT, credential=cred, allow_preview=True)

    catalog = MANIFEST["skills"]
    skills = [ToolboxSkillReference(name=s["name"]) for s in catalog]
    meth = sum(1 for s in catalog if s["family"] == "methodology")
    stack = sum(1 for s in catalog if s["family"] == "stack")
    version = project.beta.toolboxes.create_version(
        name=TOOLBOX_NAME,
        description=f"Bolt Framework: {len(skills)} skills ({meth} metodologia ADLC + {stack} de stack/tecnologia) + assets.",
        tools=[],  # anadir aqui la conexion MCP de boltf cuando se cree
        skills=skills,
    )
    print(f"Toolbox '{TOOLBOX_NAME}' version {version.version} con {len(skills)} skills.")
    print("Los hosted agents la consumen via AgentSkillsProvider / UseMcpSkills.")


if __name__ == "__main__":
    main()
