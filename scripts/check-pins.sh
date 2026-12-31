#!/usr/bin/env bash
#
# Print every version this image pins next to what upstream ships now, and
# the launcher's pin. Changes nothing. Run it before a release. A differing
# version is a prompt to read release notes, not an instruction to bump.
# Needs bash, curl, python3 and a logged-in gh.
#
# With --extensions it prints only the VS Code extensions and fails if one
# is behind: a student's Extensions view would offer "Update". The build
# runs it that way.
set -euo pipefail

only_extensions=""; [[ "${1:-}" == "--extensions" ]] && only_extensions=1
behind=0

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dockerfile="$here/Dockerfile"

arg() { grep -oE "^ARG $1=[^ ]+" "$dockerfile" | cut -d= -f2; }
json() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1"; }
row() { # name pinned latest
  local mark="BUMP?"; [[ "$2" == "$3" ]] && mark="OK"
  printf '  %-34s %-16s -> %-16s %s\n' "$1" "$2" "$3" "$mark"
}
gh_latest() { gh api "repos/$1/releases/latest" --jq .tag_name 2>/dev/null | sed 's/^v//' || echo '?'; }
npm_latest() { curl -fsSL "https://registry.npmjs.org/$1/latest" | json 'd["version"]' 2>/dev/null || echo '?'; }
pypi_latest() { curl -fsSL "https://pypi.org/pypi/$1/json" | json 'd["info"]["version"]' 2>/dev/null || echo '?'; }
ovsx_latest() { curl -fsSL "https://open-vsx.org/api/$1" | json 'd["version"]' 2>/dev/null || echo '?'; }
# Newest release on the Visual Studio Marketplace that is not a pre-release:
# the version a Codespace offers as an update.
vsm_latest() {
  curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 -X POST \
    'https://marketplace.visualstudio.com/_apis/public/gallery/extensionquery' \
    -H 'Content-Type: application/json' -H 'Accept: application/json;api-version=7.2-preview.1' \
    -d "{\"filters\":[{\"criteria\":[{\"filterType\":7,\"value\":\"$1\"}]}],\"flags\":17}" \
    | json 'next(v["version"] for v in d["results"][0]["extensions"][0]["versions"] if not any(p["key"] == "Microsoft.VisualStudio.Code.PreRelease" and p["value"] == "true" for p in v.get("properties", [])))' 2>/dev/null || echo '?'
}
ext_row() { # name pinned latest
  row "$@"
  [[ "$2" == "$3" ]] || behind=$((behind + 1))
}

extensions() {
  echo "== VS Code extensions (Visual Studio Marketplace, pre-releases skipped; R Tutorials on Open VSX)"
  ext_row "PPBDS.vscode-r-tutorials" "$(arg RT_EXT_VERSION)"          "$(ovsx_latest PPBDS/vscode-r-tutorials)"
  ext_row "REditorSupport.r"         "$(arg VSCODE_R_VERSION)"        "$(vsm_latest REditorSupport.r)"
  ext_row "REditorSupport.r-syntax"  "$(arg R_SYNTAX_EXT_VERSION)"    "$(vsm_latest REditorSupport.r-syntax)"
  ext_row "quarto.quarto"            "$(arg QUARTO_EXT_VERSION)"      "$(vsm_latest quarto.quarto)"
  ext_row "ritwickdey.LiveServer"    "$(arg LIVESERVER_EXT_VERSION)"  "$(vsm_latest ritwickdey.LiveServer)"
  ext_row "tomoki1207.pdf"           "$(arg PDF_EXT_VERSION)"         "$(vsm_latest tomoki1207.pdf)"
  ext_row "mechatroner.rainbow-csv"  "$(arg RAINBOW_CSV_EXT_VERSION)" "$(vsm_latest mechatroner.rainbow-csv)"
}

if [[ -n "$only_extensions" ]]; then
  extensions
  if [[ "$behind" -gt 0 ]]; then
    echo "$behind extension(s) behind: bump the ARG in the Dockerfile (vscode-R also in the launcher's devcontainer.json)." >&2
    exit 1
  fi
  exit 0
fi

echo "== Base image (digest-pinned; a differing digest means Rocker rebuilt :4.6)"
pinned_digest="$(grep -oE '^FROM .*@sha256:[0-9a-f]+' "$dockerfile" | grep -oE 'sha256:[0-9a-f]+')"
tok="$(curl -fsSL 'https://ghcr.io/token?scope=repository:rocker-org/devcontainer/r-ver:pull' | json 'd["token"]')"
cur_digest="$(curl -fsSI -H "Authorization: Bearer $tok" \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json' \
  https://ghcr.io/v2/rocker-org/devcontainer/r-ver/manifests/4.6 | tr -d '\r' | awk 'tolower($1)=="docker-content-digest:"{print $2}')"
row "rocker r-ver:4.6" "${pinned_digest:7:12}" "${cur_digest:7:12}"

echo "== System tools (Dockerfile ARGs)"
row "gh"            "$(arg GH_VERSION)"      "$(gh_latest cli/cli)"
row "quarto"        "$(arg QUARTO_VERSION)"  "$(gh_latest quarto-dev/quarto-cli)"
row "arf"           "$(arg ARF_VERSION)"     "$(gh_latest eitsupi/arf)"
row "uv (COPY --from)" "$(grep -oE 'astral-sh/uv:[0-9.]+' "$dockerfile" | cut -d: -f2)" "$(gh_latest astral-sh/uv)"
row "node major (vs newest LTS line)" "$(arg NODE_MAJOR)" "$(curl -fsSL https://nodejs.org/dist/index.json | json 'next(v["version"] for v in d if v["lts"]).lstrip("v").split(".")[0]' 2>/dev/null || echo '?')"

echo "== AI CLIs"
row "claude-code"   "$(arg CLAUDE_CODE_VERSION)" "$(npm_latest @anthropic-ai/claude-code)"
row "codex"         "$(arg CODEX_VERSION)"       "$(npm_latest @openai/codex)"
row "grok"          "$(arg GROK_VERSION)"        "$(npm_latest @xai-official/grok)"
row "aider"         "$(arg AIDER_VERSION)"       "$(pypi_latest aider-chat)"
# agy: no package registry; Google's installer reads this manifest. A bump
# needs AGY_VERSION, AGY_BUILD and AGY_SHA512 from it (see the Dockerfile).
row "agy"           "$(arg AGY_VERSION)"         "$(curl -fsSL https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json | json 'd["version"]' 2>/dev/null || echo '?')"
row "observable framework" "$(grep -oE '@observablehq/framework@[0-9.]+' "$dockerfile" | cut -d@ -f3)" "$(npm_latest @observablehq/framework)"

extensions

echo "== Python top-level pins (requirements.txt; recompile the lock after a bump)"
grep -E '^[A-Za-z]' "$here/requirements.txt" | while IFS='=' read -r p _ v; do
  row "$p" "$v" "$(pypi_latest "$p")"
done

echo "== Launcher pin (must equal the latest release tag)"
latest_tag="$(gh_latest PPBDS/devcontainers)"
pin_of() { gh api "repos/$1/contents/$2" --jq .content 2>/dev/null | base64 -d | grep -oE 'ghcr\.io/ppbds/devcontainer:[0-9][0-9.]*' | head -1 | cut -d: -f2 || echo '?'; }
row "PPBDS/codespace-starter"  "$(pin_of PPBDS/codespace-starter .devcontainer/devcontainer.json)" "$latest_tag"

echo "== Lockstep: launcher's vscode-R pin must equal VSCODE_R_VERSION"
launcher_r="$(gh api repos/PPBDS/codespace-starter/contents/.devcontainer/devcontainer.json --jq .content 2>/dev/null | base64 -d | grep -oE 'reditorsupport\.r@[0-9.]+' | cut -d@ -f2 || echo '?')"
row "codespace-starter reditorsupport.r@" "$launcher_r" "$(arg VSCODE_R_VERSION)"
