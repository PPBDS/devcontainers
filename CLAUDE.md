# CLAUDE.md

Guidance for Claude Code when working in this repository.

## What this repo is

It builds one Docker image, `ghcr.io/ppbds/devcontainer`, the environment students get when they launch a Codespace from `PPBDS/codespace-starter`. Students never use this repo directly. It holds no course content.

| File | What it is |
|---|---|
| `Dockerfile` | The whole build, in the order things are installed. Its comments say why each step exists. |
| `image/r-packages.txt` | Every R package baked in, one per line. |
| `requirements.txt`, `requirements.lock` | The Python packages. Edit the `.txt`, then `uv pip compile requirements.txt -o requirements.lock`. |
| `image/bake-extensions.sh` | Installs and pins the VS Code extensions and vscode-R's `sess` package. |
| `image/xdg-open` | Forwards URLs to the VS Code client (Live Server needs it). |
| `image/smoke.sh`, `smoke.R`, `smoke.py` | Tests run on the finished image as the last build step. |
| `scripts/check-pins.sh` | Prints every pinned version against upstream. Run it before a release. With `--extensions` it fails if a baked extension is behind; every build runs that. |
| `.github/workflows/build.yml` | Builds, checks, and publishes the image. |

## What is in the image

- Rocker's `r-ver` devcontainer base: R 4.6 on Ubuntu 26.04, user `codespace`, renamed from the base's `rstudio`. No RStudio Server.
- R packages from `image/r-packages.txt`, and the course packages `PPBDS/techne.tutorials` and `learnr2-tutorials/openintro.modern`, with every tutorial pre-rendered. `learnr2` is its development version, pinned to one commit by `LEARNR2_COMMIT`.
- A Python 3.12 data-science environment at `/opt/venv`.
- Quarto, the GitHub CLI, the `arf` R console, Observable Framework.
- Five AI coding tools with no credentials: `claude`, `codex`, `agy`, `grok`, `aider`.
- Seven VS Code extensions, baked and pinned, so nothing installs when a Codespace starts.

## Rules that are easy to break

- **One R repository, named `CRAN`.** The build points R at a dated Posit Package Manager snapshot (`P3M_SNAPSHOT`) and back at `latest` at the end. No install passes its own `repos`. If no repository is named `CRAN`, pak adds a live CRAN mirror and compiles newer versions from source, which once added an hour and a gigabyte.
- **A `RUN` deletes its own debris.** pak leaves `/tmp/Rtmp*` and `~/.cache/R/pkgcache`; npm, pip and uv leave caches. A file deleted in a later `RUN` still ships. The last step of the Dockerfile fails the build if debris remains.
- **Each version `ARG` sits just above the step that uses it.** An `ARG` invalidates the cache of every `RUN` below it.
- **Course packages are the last install step,** so refreshing them rebuilds only the end of the file. Docker reuses that layer until its text changes, so `build.yml` sets `COURSE_PKG_REFRESH` to the newest commits of the two tutorial packages: every build, and so every release, has their latest. learnr2 moves only when `LEARNR2_COMMIT` does.
- **Add an R package by adding a line to `image/r-packages.txt`.** `smoke.R` loads everything listed. A package needing a system library also needs a line in the Dockerfile's apt list; pak cannot install system libraries (`PKG_SYSREQS=false`).
- **Updating an extension is an image release.** Bump its `ARG`. vscode-R must match the `reditorsupport.r@` pin in codespace-starter's `devcontainer.json`, and after a vscode-R bump check `plot(1:10)` and `?mean` in a fresh Codespace before repinning.
- **Removed on purpose:** `xgboost`, `lightgbm`, `catboost`, `bonsai`, and `brms` with Stan. A second-semester course will need them back; `image/r-packages.txt` says how. `smoke.R` fails the build if one returns as a dependency.
- **The image is checked before it gets its names.** `build.yml` pushes a candidate tag (`sha-<commit>`), checks its label and its size (`IMAGE_BUDGET_MB`), and only then tags it `:latest`, `:X.Y.Z` and `:X.Y`.

## Versions and tags

- `:X.Y.Z` comes from a GitHub release and is what `codespace-starter` pins. Never pin student-facing config to `:latest`.
- Increment only the last digit unless David asks otherwise.
- Ask David before cutting a release.

## Releasing

A launcher-only change (settings, scripts or docs in `codespace-starter`) needs no image release.

The launcher's tests live here, in `launcher-tests/`, so the launcher holds only what a student's Codespace needs. Its one workflow calls `.github/workflows/launcher-tests.yml`. Changes under `launcher-tests/` do not rebuild the image.

1. Branch off `main`. Run `scripts/check-pins.sh` and decide which pins to bump.
2. Make the change. Update `image/smoke.*` and this file if what the image contains changed.
3. Validate on the branch: `gh workflow run build.yml --ref <branch>`, and watch it go green.
4. Open a pull request and merge it. Wait for the `main` build to go green: the tag build reuses its cache.
5. Create the release `vX.Y.Z` on `main`. Use `gh api repos/PPBDS/devcontainers/releases`; `gh release create` can hang after it has succeeded.
6. Confirm `ghcr.io/ppbds/devcontainer:X.Y.Z` exists on GHCR.
7. In `codespace-starter`, bump the `"image"` pin in `.devcontainer/devcontainer.json` on a branch. Its pull request runs the launcher tests and a tutorial end to end inside the new image.
8. Merge, then watch the Codespaces prebuild (the Actions run named for `devcontainer.json`) go green. The pin is not live for students until it does.
9. Ask David to check a fresh Codespace. An open Codespace does not pick up the change.

The tutorial repositories do not pin the image; their CI reads the tag from `codespace-starter`.

## Conventions

- Commit trailer naming the Claude model that did the work, for example `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Shell scripts: bash, `set -euo pipefail`, shellcheck-clean.
- Comments say what a step does and any reason that is not obvious. History belongs in commit messages, not comments.
- Report build results as they are, and delete throwaway branches when done.
