#!/bin/bash
# End-of-build checks on the finished image. Run as codespace, the user a
# student is. Any failure stops the build. The R and Python checks are in
# smoke.R and smoke.py next to this file.
set -euo pipefail
here="$(dirname "$0")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Everything the checks write to a temporary directory goes with it.
export TMPDIR="$work"
cd "$work"

# Command-line tools are on PATH and run.
for tool in gh quarto claude codex agy grok aider observable; do
    "$tool" --version > /dev/null || { echo "$tool does not run" >&2; exit 1; }
done
test -x "$(command -v arf)"
echo "OK   command-line tools"
# agy sits where the Antigravity extension looks for it.
test -x "$HOME/.gemini/bin/agy"
test "$(readlink -f "$(command -v agy)")" = "$HOME/.gemini/bin/agy"
echo "OK   agy at ~/.gemini/bin"
# agy stays at the pinned version only while this is set.
test "${AGY_CLI_DISABLE_AUTO_UPDATE:-}" = true
echo "OK   agy $(agy --version) will not update itself"

Rscript "$here/smoke.R"
python "$here/smoke.py"

# A student can pip-install into the Python environment.
pip install --no-cache-dir --quiet cowsay
python -c "import cowsay"
pip uninstall -y --quiet cowsay
echo "OK   codespace can pip install"

# Quarto renders an R document (knitr) and a Python document (jupyter). The
# Python chunk writes a file, which shows it ran.
printf '%s\n' '---' 'title: r' 'format: html' '---' '' '```{r}' 'summary(cars$speed)' '```' > r.qmd
printf '%s\n' '---' 'title: py' 'format: html' '---' '' '```{python}' 'import pandas as pd' \
    'open("chunk-ran", "w").write(str(int(pd.Series([1, 2, 3]).sum())))' '```' > py.qmd
quarto render r.qmd --to html > /dev/null 2>&1
test -s r.html
quarto render py.qmd --to html > /dev/null 2>&1
test -s py.html
grep -qx 6 chunk-ran
echo "OK   quarto renders R and Python documents"

# xdg-open: silent with no VS Code server; hands the URL to the BROWSER
# helper when there is one; rewrites localhost URLs in a Codespace.
printf '#!/bin/sh\necho "got: $1"\n' > helper.sh
chmod +x helper.sh
test -z "$(BROWSER=/usr/bin/true xdg-open http://127.0.0.1:5500/a.html 2>&1)"
test "$(BROWSER=$work/helper.sh xdg-open http://127.0.0.1:5500/a.html)" = "got: http://127.0.0.1:5500/a.html"
test "$(BROWSER=$work/helper.sh CODESPACE_NAME=my-space GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN=app.github.dev \
        xdg-open http://127.0.0.1:5500/a.html)" = "got: https://my-space-5500.app.github.dev/a.html"
echo "OK   xdg-open"

# The first-run notice is empty, and the shell start-up file still prints it.
notice=/usr/local/etc/vscode-dev-containers/first-run-notice.txt
test -f "$notice"
test ! -s "$notice"
grep -q "first-run-notice" /etc/bash.bashrc
# A new user's first terminal in the editor prints nothing from the image.
mkdir "$work/home"
said="$(HOME="$work/home" TERM_PROGRAM=vscode script -qec 'bash -ic true' /dev/null 2>&1 | tr -d '\r')"
if [ -n "${said//[[:space:]]/}" ]; then echo "a first terminal prints: $said" >&2; exit 1; fi
echo "OK   first-run notice"
test -x /usr/sbin/sshd
echo "OK   SSH server installed"

# Every baked extension is recorded as pinned and its directory exists.
python3 - <<'PY'
import json, os
root = os.path.expanduser("~/.vscode-remote/extensions")
entries = json.load(open(f"{root}/extensions.json"))
dirs = [d for d in os.listdir(root) if os.path.isdir(f"{root}/{d}")]
assert entries and len(entries) == len(dirs), f"{len(entries)} records for {len(dirs)} extension directories"
for e in entries:
    assert os.path.isdir(e["location"]["path"]), e["location"]["path"]
    assert e["metadata"]["pinned"] is True, e["identifier"]["id"]
print("OK   extensions pinned:", ", ".join(f'{e["identifier"]["id"]}@{e["version"]}' for e in entries))
PY

# The tutorials are pre-rendered.
test -f "$HOME/.cache/R/learnr2/techne.tutorials/orientation/index.html"
extra=$(ls "$HOME/.cache/R/learnr2" | grep -vxE 'techne\.tutorials|openintro\.modern|learnr2' || true)
test -z "$extra"
echo "OK   tutorials pre-rendered"
echo "SMOKE TESTS PASSED"
