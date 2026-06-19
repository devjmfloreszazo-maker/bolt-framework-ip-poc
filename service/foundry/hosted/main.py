"""
main.py — entry point del runtime hosted Bolt Framework (Microsoft Foundry).

Patron de tres responsabilidades:
  - Skills   = "como comportarse" (40 SKILL.md + plantillas-asset, en Foundry).
  - Toolbox  = "que puede usar"  (toolbox 'bolt-framework' que agrupa las skills
               como MCP Resources descubribles por progressive disclosure).
  - Hosted   = este runtime, que por sesion: detecta fase -> elige especialista ->
               carga su skill desde el toolbox -> ejecuta -> devuelve SOLO artefacto.

PREVIEW: Skills/Toolboxes son preview; el cliente del SDK requiere allow_preview=True
(header Foundry-Features: Skills=V1Preview). Region: North Central US.

El binding concreto a la plataforma de hosted agents lo gestiona `azd ai agent run`
/ `azd deploy`; aqui se concentra la logica de carga de skills y orquestacion.
"""
import os

from azure.ai.projects import AIProjectClient
from azure.identity import DefaultAzureCredential

ENDPOINT = os.environ["FOUNDRY_PROJECT_ENDPOINT"]
TOOLBOX_NAME = os.environ.get("BOLT_TOOLBOX_NAME", "bolt-framework")


def _project() -> AIProjectClient:
    return AIProjectClient(
        endpoint=ENDPOINT,
        credential=DefaultAzureCredential(),
        allow_preview=True,
    )


def list_available_skills(project: AIProjectClient) -> list[str]:
    """Progressive disclosure paso 1: anuncia las skills del toolbox (resources/list)."""
    tb = project.beta.toolboxes.get(TOOLBOX_NAME)
    return [s.name for s in tb.skills]


def load_skill(project: AIProjectClient, name: str) -> str:
    """Progressive disclosure paso 2-3: lee el SKILL.md del especialista bajo demanda."""
    version = project.beta.skills.get(name).default_version
    return project.beta.skills.get_content(name, version=version)


def run(task: str) -> str:
    """Punto de entrada de una sesion: enruta y ejecuta con la skill cargada.

    El modelo del agente (definido en agent.yaml -> instructions) decide el
    especialista; aqui se materializa la carga de su skill para inyectarla en
    el contexto antes de producir el artefacto.
    """
    project = _project()
    available = list_available_skills(project)
    # El runtime del agente selecciona el especialista; ejemplo de carga directa:
    specialist = _route(task, available)
    skill_md = load_skill(project, specialist)
    return _execute_with_skill(task, specialist, skill_md)


def _route(task: str, available: list[str]) -> str:
    """Heuristica minima de enrutado; en produccion lo decide el modelo orquestador."""
    lowered = task.lower()
    for name in available:
        if name.replace("bolt-", "") in lowered:
            return name
    return "bolt-framework"  # orquestador maestro por defecto


def _execute_with_skill(task: str, specialist: str, skill_md: str) -> str:
    """Stub de ejecucion: el runtime hosted combina instructions + skill_md + task.

    Devuelve SOLO el artefacto resultante (la barrera de IP se mantiene: el cliente
    nunca ve skill_md). Se completa con el bucle del modelo en `azd ai agent run`.
    """
    raise NotImplementedError(
        f"Ejecutar especialista '{specialist}' con su skill cargada y devolver el artefacto."
    )


if __name__ == "__main__":
    import sys

    print(run(" ".join(sys.argv[1:]) or "genera un ADR de ejemplo"))
