#!/usr/bin/env python3
"""Install skills in the OpenCode plugin-style vault, with pointers and @-loadable IDs."""

import argparse
import json
import os
import re
import shutil
import sys
from pathlib import Path

MANIFEST_PREFIX = ".skiss-installed-"


def arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", required=True)
    parser.add_argument("--source", action="append", required=True)
    parser.add_argument("--vault-root", type=Path)
    parser.add_argument("--skill-dir", type=Path)
    parser.add_argument("--config", type=Path)
    parser.add_argument("--agents-source", type=Path)
    parser.add_argument("--agents-dir", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--uninstall", action="store_true")
    return parser.parse_args()


def home():
    value = os.environ.get("HOME")
    if not value:
        raise ValueError("HOME no está definido")
    return Path(value).resolve()


def paths_for(args):
    base = home() / ".config" / "opencode"
    return {
        "vault": (args.vault_root or (base / "skill-libraries")).resolve(),
        "skills": (args.skill_dir or (base / "skills")).resolve(),
        "config": (args.config or (base / "opencode.jsonc")).resolve(),
        "agents": (args.agents_dir or (base / "agents")).resolve(),
    }


def skill_dirs(source):
    found = {}
    for child in sorted(source.iterdir()):
        if child.is_dir() and (child / "SKILL.md").is_file() and not child.is_symlink():
            found[child.name] = child
    return found


def frontmatter(text):
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}
    end = None
    for index in range(1, len(lines)):
        if lines[index].strip() == "---":
            end = index
            break
    if end is None:
        return {}
    data = {}
    current = None
    for line in lines[1:end]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith((" ", "\t")):
            match = re.match(r"^([A-Za-z0-9_-]+)\s*:\s*(.*)$", line)
            if not match:
                continue
            current = match.group(1)
            data[current] = match.group(2).strip().strip('"').strip("'")
        elif current:
            data[current] = (data[current] + " " + line.strip()).strip()
    return data


def skill_meta(directory):
    text = (directory / "SKILL.md").read_text(encoding="utf-8")
    meta = frontmatter(text)
    name = meta.get("name") or directory.name
    if not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", name):
        name = directory.name
    description = re.sub(r"\s+", " ", meta.get("description") or name).strip()
    return name, description


def pointer_text(library, entries, vault_path):
    lines = [
        "---",
        f"name: {library}-suite",
        f'description: "Colección completa de {len(entries)} skills de {library}. Mapa global y enrutado a skills específicas."',
        "---",
        "",
        f"# {library} (colección completa)",
        "",
        f"{len(entries)} skills disponibles. Puedes usar esta skill como mapa global o cargar una skill específica con `@id`.",
        "",
        "## Skills",
        "",
    ]
    for name, description in entries:
        lines.append(f"- **{name}** — {description}")
    lines += [
        "",
        "## Cómo cargar una skill",
        "",
        "1. Para el conjunto completo, carga esta skill (`@" + library + "-suite`).",
        "2. Para una específica, menciónala en el prompt con `@id` (por ejemplo `@tdd-red-green-refactor`).",
        "3. Si el ID no aparece, lee el `SKILL.md` correspondiente desde el vault con `view_file`.",
        "",
        f"**Vault:** `{vault_path / library}`",
        "",
        "> No invocar skills de forma recursiva: carga una sola vez por petición.",
        "",
    ]
    return "\n".join(lines)


def write_if_changed(path, text, dry_run):
    if path.exists() and path.read_text(encoding="utf-8") == text:
        return False
    if not dry_run:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
    return True


def copy_skill(source, destination, dry_run):
    if dry_run:
        print(f"[dry-run] copy: {source} -> {destination}")
        return
    if destination.is_symlink():
        destination.unlink()
    for path in sorted(source.rglob("*")):
        relative = path.relative_to(source)
        target = destination / relative
        if path.is_dir():
            target.mkdir(parents=True, exist_ok=True)
        elif path.is_file():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)


def update_config(config_path, vault_paths, dry_run, remove=False):
    if config_path.exists():
        text = config_path.read_text(encoding="utf-8")
    else:
        text = '{\n  "$schema": "https://opencode.ai/config.json",\n  "skills": [\n  ]\n}\n'

    changed = False
    if remove:
        for value in vault_paths:
            pattern = re.compile(r'\s*,\s*"' + re.escape(str(value)) + r'"|"' + re.escape(str(value)) + r'"\s*,?')
            new_text, count = pattern.subn("", text)
            if count:
                changed = True
                text = new_text
    else:
        for value in vault_paths:
            if f'"{value}"' in text:
                continue
            match = re.search(r'("skills"\s*:\s*\[)([^\]]*)(\])', text, re.S)
            if match:
                inner = match.group(2)
                separator = "," if inner.strip() else ""
                addition = f"{separator}\n    {json.dumps(str(value))}\n  "
                text = text[: match.start(2)] + inner.rstrip() + addition + text[match.end(2) :]
            else:
                insertion = f'  "skills": [\n    {json.dumps(str(value))}\n  ],\n'
                schema = re.search(r'^\s*"\$schema"[^\n]*\n', text, re.M)
                index = schema.end() if schema else (text.index("{") + 1 if "{" in text else 0)
                text = text[:index] + insertion + text[index:]
            changed = True

    if changed and not dry_run:
        config_path.parent.mkdir(parents=True, exist_ok=True)
        config_path.write_text(text, encoding="utf-8")
    if changed:
        action = "removed from" if remove else "added to"
        print(f"{action} opencode config: {config_path}")


def install(args, paths):
    sources = [Path(source).resolve() for source in args.source]
    all_skills = {}
    for source in sources:
        if not source.is_dir():
            raise ValueError(f"source no encontrado: {source}")
        for name, directory in skill_dirs(source).items():
            if name in all_skills:
                raise ValueError(f"skill duplicada: {name}")
            all_skills[name] = directory
    if not all_skills:
        raise ValueError("no hay skills para instalar")

    vault_path = paths["vault"] / args.library
    pointer_path = paths["skills"] / f"{args.library}-suite"
    entries = [skill_meta(directory) for _, directory in sorted(all_skills.items())]
    manifest_path = paths["vault"] / f"{MANIFEST_PREFIX}{args.library}.json"

    for name, directory in sorted(all_skills.items()):
        copy_skill(directory, vault_path / name, args.dry_run)

    pointer = pointer_text(args.library, entries, paths["vault"])
    if write_if_changed(pointer_path / "SKILL.md", pointer, args.dry_run):
        print(f"[dry-run] pointer: {pointer_path}" if args.dry_run else f"Pointer instalado: {pointer_path / 'SKILL.md'}")

    update_config(paths["config"], [vault_path], args.dry_run)

    agents = []
    if args.agents_source:
        agents_source = args.agents_source.resolve()
        for profile in sorted(agents_source.glob("*.md")):
            destination = paths["agents"] / profile.name
            agents.append(profile.name)
            if args.dry_run:
                print(f"[dry-run] agent: {profile} -> {destination}")
            else:
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(profile, destination)

    if not args.dry_run:
        manifest = {
            "library": args.library,
            "skills": sorted(all_skills),
            "pointer": str(pointer_path / "SKILL.md"),
            "vault": str(vault_path),
            "config": str(paths["config"]),
            "agents": agents,
        }
        manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(f"Instaladas {len(all_skills)} skills en {vault_path}")
    if agents:
        print(f"Instalados {len(agents)} agentes en {paths['agents']}")
    print(f"Puntero: {pointer_path / 'SKILL.md'}")
    print(f"Config: {paths['config']}")


def uninstall(args, paths):
    manifest_path = paths["vault"] / f"{MANIFEST_PREFIX}{args.library}.json"
    if not manifest_path.is_file():
        print(f"Sin instalación registrada: {manifest_path}")
        return
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    vault_path = Path(manifest["vault"])
    for name in manifest.get("skills", []):
        destination = vault_path / name
        if args.dry_run:
            print(f"[dry-run] remove: {destination}")
        elif destination.is_dir():
            shutil.rmtree(destination)
    pointer = Path(manifest["pointer"])
    if args.dry_run:
        print(f"[dry-run] remove: {pointer.parent}")
    elif pointer.parent.is_dir():
        shutil.rmtree(pointer.parent)
    for name in manifest.get("agents", []):
        destination = paths["agents"] / name
        if args.dry_run:
            print(f"[dry-run] remove: {destination}")
        elif destination.is_file():
            destination.unlink()
    update_config(paths["config"], [vault_path], args.dry_run, remove=True)
    if not args.dry_run:
        manifest_path.unlink()
    print(f"Desinstalado: {args.library}")


def main():
    args = arguments()
    try:
        paths = paths_for(args)
        if args.uninstall:
            uninstall(args, paths)
        else:
            install(args, paths)
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f"Install failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
