#!/usr/bin/env python3
"""
build-skills.py — generador DETERMINISTA del CATALOGO DE SKILLS de Avanade
(la IP "como debe comportarse"), a partir de las DOS familias reales de v2:

  1) METODOLOGIA (proceso ADLC):  bolt-framework-v2/.github/skills/<skill>/SKILL.md
  2) STACK / TECNOLOGIA:          bolt-framework-v2/.boltf/available-skills/<categoria>/<skill>/SKILL.md

Para cada skill:
  - Normaliza el nombre a ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ (prefijo de categoria en
    las de stack para evitar colisiones entre categorias).
  - Reescribe el frontmatter con `name` normalizado y `description` ENTRECOMILLADA
    (la descripcion puede contener ': ' y romperia un escalar YAML sin comillas,
    haciendo que Foundry no la detecte -> bad_request).
  - Materializa la salida para Foundry:
      service/foundry/skills/<name>/            -> SKILL.md + assets (templates/,
         references/, examples/, scripts/) preservando estructura, para subir a la
         Skills API de Foundry (deploy-foundry-skills.py) y agrupar en el toolbox.
  - Emite service/foundry/skills.json (manifiesto: name, family, category, source,
    description, has_assets) que consumen los scripts de deploy.

PROTECCION DE IP: las skills (las "recetas" Bolt) viven SOLO en Foundry y las
consumen los agentes de Foundry. El MCP NO sirve skills; solo delega tareas a los
agentes. Por eso este generador NO produce ningun fichero servible por el MCP.

DEDUP: available-skills/bolt-framework/* duplica las skill-bolt-* de metodologia ->
se omite esa categoria (las de .github/skills mandan).

No despliega nada. Reproducible: re-ejecutarlo regenera identico.
"""
import json
import pathlib
import re
import shutil

import yaml

HERE = pathlib.Path(__file__).parent
REPO = HERE.parents[1]  # .../bolt-ip-poc
V2 = REPO / "bolt-framework-v2"
METHODOLOGY_SRC = V2 / ".github" / "skills"
STACK_SRC = V2 / ".boltf" / "available-skills"

# Salidas
FOUNDRY_SKILLS = HERE / "skills"                    # <name>/SKILL.md + assets (Foundry)
MANIFEST_OUT = HERE / "skills.json"

NAME_RE = re.compile(r"^[a-z0-9]([a-z0-9\-]*[a-z0-9])?$")
# Solo viajan ficheros de texto/codigo como assets (no binarios).
ASSET_EXT = {".md", ".yml", ".yaml", ".json", ".sh", ".ps1", ".py", ".txt", ".html", ".cs", ".runsettings"}

# available-skills/bolt-framework/* duplica las de metodologia: se omite.
STACK_SKIP_CATEGORIES = {"bolt-framework"}


def slug(s: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")
    return s


def methodology_name(dirname: str) -> str:
    """skill-bolt-adr -> bolt-adr; skill-creator -> skill-creator; resto igual."""
    if dirname.startswith("skill-bolt-"):
        return "bolt-" + dirname[len("skill-bolt-"):]
    return slug(dirname)


def stack_name(category: str, skilldir: str) -> str:
    """Prefijo de categoria salvo que el skill ya empiece por ella. Quita 'skill-'."""
    base = skilldir
    if base.startswith("skill-"):
        base = base[len("skill-"):]
    base = slug(base)
    cat = slug(category)
    if base == cat or base.startswith(cat + "-"):
        return base
    return f"{cat}-{base}"


def split_frontmatter(md: str):
    """Devuelve (meta:dict, body:str). Tolera ausencia de frontmatter."""
    if md.startswith("---"):
        parts = md.split("---", 2)
        if len(parts) == 3:
            try:
                meta = yaml.safe_load(parts[1]) or {}
            except yaml.YAMLError:
                meta = {}
            if isinstance(meta, dict):
                return meta, parts[2].lstrip("\n")
    return {}, md


def one_line(s: str) -> str:
    return " ".join(str(s).split()).strip()


def quote_yaml(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def fallback_description(body: str, name: str) -> str:
    for line in body.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            return one_line(line)
    return f"Bolt skill {name}."


def emit_skill(name: str, family: str, category: str, src_dir: pathlib.Path) -> dict:
    if not NAME_RE.match(name):
        raise SystemExit(f"nombre de skill invalido para Foundry: {name!r} (origen {src_dir})")

    skill_md = (src_dir / "SKILL.md").read_text(encoding="utf-8")
    meta, body = split_frontmatter(skill_md)
    desc = one_line(meta.get("description") or fallback_description(body, name))[:1024]
    frontmatter = f"---\nname: {name}\ndescription: {quote_yaml(desc)}\n---\n\n"
    rewritten = frontmatter + body

    # Salida Foundry: SKILL.md + assets preservando estructura.
    out_dir = FOUNDRY_SKILLS / name
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "SKILL.md").write_text(rewritten, encoding="utf-8")

    has_assets = False
    for path in sorted(src_dir.rglob("*")):
        if not path.is_file() or path.name == "SKILL.md":
            continue
        if path.suffix.lower() not in ASSET_EXT:
            continue
        rel = path.relative_to(src_dir)
        dst = out_dir / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, dst)
        has_assets = True

    return {
        "name": name,
        "family": family,
        "category": category,
        "source": src_dir.relative_to(REPO).as_posix(),
        "description": desc,
        "has_assets": has_assets,
    }


def clean_outputs() -> None:
    if FOUNDRY_SKILLS.exists():
        shutil.rmtree(FOUNDRY_SKILLS)
    FOUNDRY_SKILLS.mkdir(parents=True, exist_ok=True)


def collect_methodology() -> list[dict]:
    out = []
    for d in sorted(p for p in METHODOLOGY_SRC.iterdir() if p.is_dir()):
        if not (d / "SKILL.md").exists():
            continue
        out.append(emit_skill(methodology_name(d.name), "methodology", "bolt", d))
    return out


def collect_stack() -> list[dict]:
    out = []
    # skills directas bajo available-skills (sin categoria), p.ej. skill-senior-devops
    for d in sorted(p for p in STACK_SRC.iterdir() if p.is_dir()):
        if (d / "SKILL.md").exists():
            name = "senior-devops" if d.name == "skill-senior-devops" else stack_name(d.name, d.name)
            out.append(emit_skill(name, "stack", d.name, d))
            continue
        category = d.name
        if category in STACK_SKIP_CATEGORIES:
            continue
        for sk in sorted(p for p in d.iterdir() if p.is_dir()):
            if (sk / "SKILL.md").exists():
                out.append(emit_skill(stack_name(category, sk.name), "stack", category, sk))
    return out


def main() -> None:
    clean_outputs()
    skills = collect_methodology() + collect_stack()

    names = [s["name"] for s in skills]
    dups = {n for n in names if names.count(n) > 1}
    if dups:
        raise SystemExit(f"colision de nombres de skill: {sorted(dups)}")

    manifest = {
        "_nota": "Catalogo de skills (IP de Avanade). Generado por build-skills.py desde "
                 "bolt-framework-v2 (.github/skills metodologia + .boltf/available-skills stack). "
                 "Las skills viven SOLO en Foundry (service/foundry/skills/<name>/ via "
                 "deploy-foundry-skills.py + toolbox); el MCP no las sirve, solo delega tareas.",
        "count": len(skills),
        "skills": sorted(skills, key=lambda s: (s["family"], s["name"])),
    }
    MANIFEST_OUT.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    meth = sum(1 for s in skills if s["family"] == "methodology")
    stack = sum(1 for s in skills if s["family"] == "stack")
    assets = sum(1 for s in skills if s["has_assets"])
    print(f"Generadas {len(skills)} skills ({meth} metodologia + {stack} stack).")
    print(f"  - con assets: {assets}")
    print(f"  - Foundry: {FOUNDRY_SKILLS}")
    print(f"  - manifiesto: {MANIFEST_OUT}")


if __name__ == "__main__":
    main()
