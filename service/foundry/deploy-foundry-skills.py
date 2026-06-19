#!/usr/bin/env python3
"""
deploy-foundry-skills.py — sube las skills Bolt (SKILL.md + assets) a la Skills
API de Microsoft Foundry como versiones inmutables, y promueve cada una a
`default_version`.

Las skills son el "como debe comportarse" (las recetas Bolt de metodologia + las
skills de stack/tecnologia, con sus assets: templates, references, examples,
scripts). Viven centralizadas y versionadas en Foundry; los hosted agents las
consumen via toolbox (MCP Resources) o por descarga directa. NUNCA se entregan al
cliente en claro.

Flujo:
  1. `build-skills.py` materializa `skills/<name>/` y `skills.json` (ejecutalo antes).
  2. Este script sube cada carpeta con `create_from_files` (SKILL.md + assets como
     ficheros individuales) y la promueve a default.

Requisitos: pip install azure-ai-projects azure-identity ; az login.
Preview: el SDK necesita allow_preview=True (header Foundry-Features: Skills=V1Preview).
Region: las skills/hosted agents operan en North Central US.
"""
import json
import os
import pathlib

from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import CreateSkillVersionFromFilesBody
from azure.identity import DefaultAzureCredential

HERE = pathlib.Path(__file__).parent
SKILLS_DIR = HERE / "skills"
ENDPOINT = os.environ["FOUNDRY_PROJECT_ENDPOINT"]  # .../api/projects/<project> en NCUS
MANIFEST = json.loads((HERE / "skills.json").read_text(encoding="utf-8"))


def skill_files(skill_dir: pathlib.Path) -> list[tuple[str, bytes]]:
    """SKILL.md + assets como ficheros individuales (ruta relativa, bytes).

    La Skills API recibe los ficheros sueltos (no un ZIP): SKILL.md en la raiz y
    cada plantilla bajo assets/. Foundry lee el frontmatter de SKILL.md.
    """
    files: list[tuple[str, bytes]] = []
    for path in sorted(skill_dir.rglob("*")):
        if path.is_file():
            files.append((path.relative_to(skill_dir).as_posix(), path.read_bytes()))
    return files


def main() -> None:
    cred = DefaultAzureCredential()
    project = AIProjectClient(endpoint=ENDPOINT, credential=cred, allow_preview=True)

    skills = MANIFEST["skills"]
    print(f"Subiendo {len(skills)} skills Bolt a Foundry (NCUS)...")
    for entry in skills:
        name = entry["name"]
        skill_dir = SKILLS_DIR / name
        if not (skill_dir / "SKILL.md").exists():
            raise SystemExit(f"falta {skill_dir}/SKILL.md — ejecuta build-skills.py primero")

        # create_from_files crea la skill (si no existe) + una version nueva y la
        # promueve a default (default=True). Idempotente: re-ejecutar anade version.
        created = project.beta.skills.create_from_files(
            name=name,
            content=CreateSkillVersionFromFilesBody(
                files=skill_files(skill_dir),
                default=True,
            ),
        )
        print(f"  [+] {name} -> v{created.version} (default)")

    print("\nListo. Skills versionadas en Foundry; los hosted agents las cargan via toolbox.")


if __name__ == "__main__":
    main()
