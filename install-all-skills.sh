#!/bin/sh
set -eu

# Instalador dinámico de proyectos de skills locales (estilo plugin/caveman).
# Descubre cualquier directorio hermano que tenga install.sh y skills/agents.
#
# Uso:
#   sh install-all-skills.sh
#   sh install-all-skills.sh --list
#   sh install-all-skills.sh --dry-run
#   sh install-all-skills.sh --uninstall
#   sh install-all-skills.sh --root /ruta/con/proyectos
#   sh install-all-skills.sh --exclude nombre --only nombre

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ACTION="install"
EXCLUDES=""
ONLY=""

usage() {
  sed -n '2,12p' "$0"
  exit "${1:-0}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?--root requiere valor}"; shift 2 ;;
    --root=*) ROOT="${1#--root=}"; shift ;;
    --exclude) EXCLUDES="$EXCLUDES ${2:?--exclude requiere valor}"; shift 2 ;;
    --only) ONLY="${2:?--only requiere valor}"; shift 2 ;;
    --dry-run) ACTION="dry-run"; shift ;;
    --uninstall) ACTION="uninstall"; shift ;;
    --list) ACTION="list"; shift ;;
    -h|--help) usage 0 ;;
    *) echo "Opción desconocida: $1" >&2; usage 1 ;;
  esac
done

ROOT=$(CDPATH= cd -- "$ROOT" && pwd) || exit 1

has_skill_marker() {
  # Un proyecto de skills se reconoce por install.sh + SKILL.md en skills/ o extras/, o agentes.
  for marker_root in "$1/skills" "$1/extras"; do
    [ -d "$marker_root" ] || continue
    for marker in "$marker_root"/*; do
      [ -f "$marker/SKILL.md" ] && return 0
    done
  done
  for marker in "$1"/.opencode/agents/*.md; do
    [ -f "$marker" ] && return 0
  done
  return 1
}

is_selected() {
  name="$1"
  case " $EXCLUDES " in *" $name "*) return 1 ;; esac
  if [ -n "$ONLY" ] && [ "$ONLY" != "$name" ]; then return 1; fi
  return 0
}

discover() {
  for candidate in "$ROOT"/*; do
    [ -d "$candidate" ] || continue
    [ -f "$candidate/install.sh" ] || continue
    has_skill_marker "$candidate" || continue
    printf '%s\n' "${candidate##*/}"
  done | sort
}

if [ "$ACTION" = "list" ]; then
  discover
  exit 0
fi

projects=$(discover)
if [ -z "$projects" ]; then
  echo "No se encontraron proyectos de skills en $ROOT"
  echo "Requisitos: directorio con install.sh y al menos un SKILL.md en skills/ o extras/ (o agentes en .opencode/agents/)."
  exit 1
fi

case "$ACTION" in
  dry-run) flag="--dry-run" ;;
  uninstall) flag="--uninstall" ;;
  *) flag="" ;;
esac

count=0
echo "Proyectos detectados en $ROOT:"
printf '%s\n' "$projects" | sed 's/^/  - /'

for name in $projects; do
  is_selected "$name" || continue
  count=$((count + 1))
  echo ""
  echo "=== [$count] $name ==="
  if [ -n "$flag" ]; then
    sh "$ROOT/$name/install.sh" "$flag"
  else
    sh "$ROOT/$name/install.sh"
  fi
done

echo ""
if [ "$count" -eq 0 ]; then
  echo "Ningún proyecto coincidió con el filtro."
else
  echo "Procesados $count proyecto(s). Revisa ~/.config/opencode/skill-libraries/ y ~/.config/opencode/skills/."
fi
