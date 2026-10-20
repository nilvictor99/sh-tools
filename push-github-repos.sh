#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Subida masiva de proyectos a GitHub (organización o usuario).
#
#  Genérico y reutilizable:
#   · Autodescubre los proyectos de una carpeta (subcarpetas con Cargo.toml).
#   · Pide organización/usuario y carpeta de forma interactiva
#     (o se fijan por flags/env para uso no interactivo).
#   · Sin límite de proyectos ni listas fijas.
#   · Usa el NOMBRE DE LA CARPETA como nombre del repositorio.
#   · Idempotente: crea el repo remoto si no existe; si ya hay
#     'origin' en local, lo salta (salvo --include-existing).
#
#  Requisitos: git  y  gh (GitHub CLI) autenticado con acceso al destino.
#     gh auth login
#     gh auth setup-git
#
#  Uso:
#     ./push-github-repos.sh                     # interactivo
#     ./push-github-repos.sh ~/dev               # carpeta por argumento
#     ./push-github-repos.sh --org cli-labv      # destino por flag
#     ./push-github-repos.sh --org cli-labv --public -y
#     ./push-github-repos.sh --dry-run
#     ./push-github-repos.sh --exclude duplix --exclude otro
#
#  También por variables de entorno:
#     GITHUB_ORG, VISIBILITY, DRY_RUN=1, ASSUME_YES=1
# ─────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ORG="${GITHUB_ORG:-}"
VISIBILITY="${VISIBILITY:-private}"
VIS_EXPLICIT=0
[ -n "${VISIBILITY:-}" ] && [ "${VISIBILITY}" != "private" ] && VIS_EXPLICIT=1
BASE_DIR=""
DRY_RUN="${DRY_RUN:-0}"
ASSUME_YES="${ASSUME_YES:-0}"
INCLUDE_EXISTING=0
EXCLUDES=()

# ── Utilidades ───────────────────────────────────────────────
info() { printf '\033[36m·\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '\033[33m!\033[0m %s\n' "$*"; }
fail() { printf '\033[31m✗\033[0m %s\n' "$*" >&2; exit 1; }

run() {
  if [ "$DRY_RUN" = "1" ]; then printf '   [dry-run] %s\n' "$*"; else "$@"; fi
}

ask() { # mensaje  valor_por_defecto
  local msg="$1" def="${2:-}" ans
  if [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then printf '%s' "$def"; return 0; fi
  if [ -n "$def" ]; then read -r -p "$msg [$def]: " ans; else read -r -p "$msg: " ans; fi
  printf '%s' "${ans:-$def}"
}

confirm() {
  local msg="$1" ans
  [ "$ASSUME_YES" = "1" ] && return 0
  if [ ! -t 0 ]; then warn "sin TTY y sin -y → cancelo"; return 1; fi
  read -r -p "$msg [y/N]: " ans
  [[ "$ans" =~ ^[Yy]$ ]]
}

usage() {
  sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# ── Argumentos ───────────────────────────────────────────────
while [ $# -gt 0 ]; do
  case "$1" in
    --org)                ORG="$2"; shift 2 ;;
    --org=*)              ORG="${1#*=}"; shift ;;
    --public)             VISIBILITY="public";  VIS_EXPLICIT=1; shift ;;
    --private)            VISIBILITY="private"; VIS_EXPLICIT=1; shift ;;
    --base)               BASE_DIR="$2"; shift 2 ;;
    --base=*)             BASE_DIR="${1#*=}"; shift ;;
    --exclude)            EXCLUDES+=("$2"); shift 2 ;;
    --exclude=*)          EXCLUDES+=("${1#*=}"); shift ;;
    --include-existing)   INCLUDE_EXISTING=1; shift ;;
    --dry-run)            DRY_RUN=1; shift ;;
    -y|--yes)             ASSUME_YES=1; shift ;;
    -h|--help)            usage; exit 0 ;;
    -*)                   fail "opción desconocida: $1 (usa --help)" ;;
    *)                    BASE_DIR="$1"; shift ;;
  esac
done

# ── Normalizar organización (acepta URL, ssh o slug) ─────────
normalize_org() {
  local o="$1"
  o="${o#https://github.com/}"; o="${o#http://github.com/}"
  o="${o#git@github.com:}";     o="${o#github.com/}"
  o="${o%.git}";                o="${o%/}"
  printf '%s' "$o"
}

# ── Resolver carpeta base ────────────────────────────────────
if [ -z "$BASE_DIR" ]; then
  BASE_DIR="$(ask 'Carpeta con los proyectos a subir' "$SCRIPT_DIR")"
fi
BASE_DIR="$(cd "$BASE_DIR" 2>/dev/null && pwd)" || fail "no existe la carpeta: $BASE_DIR"

# ── Resolver organización destino ────────────────────────────
if [ -z "$ORG" ]; then
  if [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then
    fail "falta el destino. Usa --org <org|usuario|url> o la env GITHUB_ORG"
  fi
  ORG="$(ask 'Organización/usuario de GitHub destino (nombre o URL)')"
fi
ORG="$(normalize_org "$ORG")"
[ -n "$ORG" ] || fail "el destino (--org) no puede estar vacío"

# ── Resolver visibilidad ─────────────────────────────────────
if [ "$VIS_EXPLICIT" = "0" ] && [ "$ASSUME_YES" != "1" ] && [ -t 0 ]; then
  ans="$(ask 'Visibilidad de los repos (private/public)' "$VISIBILITY")"
  VISIBILITY="$ans"
fi
case "$VISIBILITY" in
  private|public) ;;
  *) fail "visibilidad inválida: $VISIBILITY (usa private o public)" ;;
esac

# ── Autodescubrir proyectos ──────────────────────────────────
in_list() { local n="$1"; shift; for x in "$@"; do [ "$x" = "$n" ] && return 0; done; return 1; }

PROJECTS=()
SKIPPED=()
for d in "$BASE_DIR"/*/; do
  [ -d "$d" ] || continue
  name="$(basename "$d")"
  [ -f "$d/Cargo.toml" ] || continue
  if in_list "$name" ${EXCLUDES[@]+"${EXCLUDES[@]}"}; then SKIPPED+=("$name (excluido)"); continue; fi
  if [ -f "$d/.nopush" ]; then SKIPPED+=("$name (.nopush)"); continue; fi
  if [ "$INCLUDE_EXISTING" != "1" ] && git -C "$d" remote get-url origin >/dev/null 2>&1; then
    SKIPPED+=("$name (ya tiene origin)"); continue
  fi
  PROJECTS+=("$name")
done
IFS=$'\n' PROJECTS=($(printf '%s\n' ${PROJECTS[@]+"${PROJECTS[@]}"} | sort)); unset IFS

# ── Resumen y confirmación ───────────────────────────────────
echo "Carpeta base : $BASE_DIR"
echo "Destino      : https://github.com/$ORG"
echo "Visibilidad  : $VISIBILITY"
echo "Modo         : $([ "$DRY_RUN" = "1" ] && echo DRY-RUN || echo REAL)"
echo
if [ "${#PROJECTS[@]}" -eq 0 ]; then
  warn "no encontré proyectos (subcarpetas con Cargo.toml) para subir"
  [ "${#SKIPPED[@]}" -gt 0 ] && printf '  saltados: %s\n' "${SKIPPED[*]}"
  exit 0
fi
echo "Proyectos a subir (${#PROJECTS[@]}):"
printf '  · %s\n' "${PROJECTS[@]}"
[ "${#SKIPPED[@]}" -gt 0 ] && { echo "Saltados:"; printf '  - %s\n' "${SKIPPED[@]}"; }
echo

if [ "$DRY_RUN" != "1" ]; then
  command -v git >/dev/null 2>&1 || fail "falta 'git'"
  command -v gh  >/dev/null 2>&1 || fail "falta 'gh' (GitHub CLI). Corre: gh auth login"
  gh auth status >/dev/null 2>&1 || fail "gh no autenticado. Corre: gh auth login"
  git config user.name  >/dev/null 2>&1 || warn "git user.name no configurado (los commits podrían fallar)"
  git config user.email >/dev/null 2>&1 || warn "git user.email no configurado (los commits podrían fallar)"
  confirm "¿Subir estos ${#PROJECTS[@]} proyectos a $ORG?" || { echo "Cancelado."; exit 0; }
fi

# ── Bucle principal ──────────────────────────────────────────
for name in "${PROJECTS[@]}"; do
  dir="$BASE_DIR/$name"
  echo "══════════ $name ══════════"

  if [ ! -d "$dir/.git" ]; then
    info "git init"
    run git -C "$dir" init -q -b main 2>/dev/null || { run git -C "$dir" init -q; run git -C "$dir" symbolic-ref HEAD refs/heads/main; }
  fi

  run git -C "$dir" add -A
  if git -C "$dir" diff --cached --quiet 2>/dev/null; then
    info "sin cambios nuevos"
  else
    run git -C "$dir" commit -q -m "Initial commit: $name"
    ok "commit creado"
  fi

  if [ "$DRY_RUN" != "1" ] && gh repo view "$ORG/$name" >/dev/null 2>&1; then
    info "el repo $ORG/$name ya existe → aseguro remote + push"
    git -C "$dir" remote get-url origin >/dev/null 2>&1 || run git -C "$dir" remote add origin "https://github.com/$ORG/$name.git"
    run git -C "$dir" push -u origin HEAD
  else
    info "creando $ORG/$name ($VISIBILITY) y subiendo"
    run gh repo create "$ORG/$name" "--$VISIBILITY" --source="$dir" --remote=origin --push
  fi

  ok "$name → https://github.com/$ORG/$name"
  echo
done

echo "════════════════════════════════════════════"
ok "Proceso terminado (${#PROJECTS[@]} proyectos)."
[ "$DRY_RUN" = "1" ] && warn "fue DRY_RUN: no se creó ni se subió nada"
exit 0
