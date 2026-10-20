<div align="center">

# 🧰 sh-tools

**Caja de herramientas en shell: scripts pequeños, genéricos y potentes.**

![bash](https://img.shields.io/badge/bash-5.2%2B-4EAA25?logo=gnubash&logoColor=white)
![license](https://img.shields.io/badge/license-MIT-blueviolet)
![style](https://img.shields.io/badge/herramientas-🧹%20autodescubiertas-orange)
![dry-run](https://img.shields.io/badge/soporta--dry--run-✅-success)

_💡 Sin listas fijas, sin configuración rígida: los datos se autodescubren y todo se parametriza por flags, argumentos o variables de entorno._

</div>

---

## 📚 Herramientas

### 🚀 [`push-github-repos.sh`](./push-github-repos.sh)

> Sube en masa todos los proyectos de una carpeta a GitHub (organización o usuario), usando el nombre de cada carpeta como nombre del repositorio.

|  | Característica |
|---|---|
| 🔍 | **Autodescubre** los proyectos: subcarpetas que contengan `Cargo.toml` |
| ♻️ | **Idempotente**: crea el repo remoto solo si no existe; si la carpeta ya tiene `origin`, la salta (salvo `--include-existing`) |
| 🚫 | **Opt-out** por proyecto: archivo `.nopush` dentro de la carpeta |
| 💬 | **Interactivo o no interactivo**: pregunta lo que falte, o todo por flags/env para usarlo en pipes y CI |

<br>

#### 🛠️ Requisitos

```bash
gh auth login
gh auth setup-git
```

#### ▶️ Uso

```bash
./push-github-repos.sh                              # 💬 interactivo
./push-github-repos.sh ~/dev                        # 📂 carpeta por argumento
./push-github-repos.sh --org cli-labv --public -y   # 🤖 no interactivo
./push-github-repos.sh --dry-run                    # 👀 simular, no toca nada
./push-github-repos.sh --exclude duplix --exclude otro  # 🚫 excluir proyectos
```

#### ⚙️ Flags y variables de entorno

| 🚩 Flag / 🌍 Env | 📝 Efecto |
|---|---|
| `--org <org\|usuario\|url>` · `GITHUB_ORG` | 🎯 Destino en GitHub (acepta URL o slug) |
| `--public` / `--private` · `VISIBILITY` | 👁️ Visibilidad de los repos (default: `private`) |
| `--base <carpeta>` | 📂 Carpeta con los proyectos (default: la del script) |
| `--exclude <nombre>` | 🚫 Excluir un proyecto (repetible) |
| `--include-existing` | 🔁 También subir carpetas que ya tienen `origin` |
| `--dry-run` · `DRY_RUN=1` | 👀 Simular: no crea ni sube nada |
| `-y` / `--yes` · `ASSUME_YES=1` | 🤖 No preguntar, usar defaults |

---

## ✨ Convenciones

- 📦 Cada herramienta es un **script autocontenido** en la raíz, con su cabecera documentando uso, flags y ejemplos.
- 🔧 **Genérico por defecto**: sin listas de proyectos ni rutas fijas hardcodeadas.
- 🛡️ Siempre modo simulación (`--dry-run`) para acciones destructivas.
- 🌍 **Detección de entorno**: si no hay TTY, no pregunta — o usa `-y` o falla explícitamente.

---

## ➕ Añadir una herramienta

1. 📝 Crea `nombre-herramienta.sh` con `#!/usr/bin/env bash` y `set -euo pipefail`.
2. 📖 Documenta en la cabecera: qué hace, flags, env vars y ejemplos de uso.
3. ⚙️ Soporta `-h/--help`, `--dry-run` y modo no interactivo.
4. 📚 Añádela a la tabla de herramientas de arriba.

---

<div align="center">

**🫶 Hecho con bash y ❤️**

_«Un script corto vale más que mil reuniones.»_

</div>
