#!/usr/bin/env bash
#
# Tests for connect-repo.sh's decisions: which steps run and which print
# "skipped:", for a student with a dotfiles repo and a GH_TOKEN secret, for a
# student with neither, and for a second run; and when a repo gets AGENTS.md.
#
# For those, GitHub is never contacted: `gh` and `code` are stand-ins on
# PATH, and HOME is a throwaway folder. A last check runs the image's real
# gh as far as GitHub's one-time code. Needs a writable /workspaces, so it
# runs in CI (.github/workflows/launcher-tests.yml), as root in the student
# image.
set -euo pipefail

here="$(cd "${LAUNCHER:?set LAUNCHER to the .devcontainer folder of the launcher}" && pwd)"
fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }
ok()   { echo "  ok: $*"; }

work="$(mktemp -d)"
repo="connect-repo-test-$$"
mkdir -p /workspaces
trap 'rm -rf "$work" "/workspaces/$repo"' EXIT

# Stand-in gh: signed in when GH_TOKEN or GITHUB_TOKEN is set or `gh auth
# login` has run, and it prefers them in that order, as gh does. "Creates"
# and "clones" a repo with git init. Every call is logged.
mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$GH_STUB_DIR/calls"
case "${1:-} ${2:-}" in
  "auth status") [[ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" || -f "$GH_STUB_DIR/signed-in" ]] ;;
  "auth login")  touch "$GH_STUB_DIR/signed-in" ;;
  "auth token")  echo "${GH_TOKEN:-${GITHUB_TOKEN:-token-from-login}}" ;;
  "repo view")   [[ -f "$GH_STUB_DIR/repo-exists" ]] ;;
  "repo create") git init -q "$3" ;;
  "repo clone")  git init -q "$4" ;;
  *)             exit 1 ;;
esac
STUB
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/bin/code"
chmod +x "$work/bin/gh" "$work/bin/code"

# connect <home> [VAR=value ...]: run connect-repo with that HOME and only
# the named variables; output lands in $out. The arguments are $repo unless
# cr_args is set; the script is $here/connect-repo.sh unless cr_script is set.
cr_args=()
cr_script=""
connect() {
  local home="$1"; shift
  mkdir -p "$home"
  [[ "${#cr_args[@]}" -gt 0 ]] || cr_args=("$repo")
  out="$(env -i PATH="$work/bin:$PATH" HOME="$home" GH_STUB_DIR="$home" \
         GITHUB_TOKEN=built-in-token "$@" \
         bash "${cr_script:-$here/connect-repo.sh}" "${cr_args[@]}" 2>&1)" || fail "connect-repo exited non-zero: $out"
  cr_args=()
  cr_script=""
}
# Files in the repo, .git aside, one per line.
files()   { find "/workspaces/$repo" -mindepth 1 -maxdepth 1 ! -name .git -printf '%f\n' | sort; }
skipped() { grep -c '^→ skipped:' <<<"$out" || true; }
has()     { grep -qF -- "$1" <<<"$out"; }
expect()  { if has "$1"; then ok "$2"; else fail "$2 — output was: $out"; fi; }
refute()  { if has "$1"; then fail "$2 — output was: $out"; else ok "$2"; fi; }

# ---- dotfiles + GH_TOKEN secret: nothing to set up ------------------------
home="$work/dotfiles"
mkdir -p "$home"
HOME="$home" git config --global credential.https://github.com.helper '!gh auth git-credential'
connect "$home" GH_TOKEN=secret-token
if [[ "$(skipped)" -eq 3 ]]; then ok "dotfiles: exactly three steps skipped"; else fail "dotfiles: $(skipped) steps skipped, expected 3: $out"; fi
expect "skipped: unset GITHUB_TOKEN"              "dotfiles: unset GITHUB_TOKEN skipped"
expect "skipped: gh auth login"                   "dotfiles: sign-in skipped"
expect "skipped: git config credential.helper"    "dotfiles: credential store skipped"
expect "→ gh repo create $repo --public --clone"  "dotfiles: repo created"
expect "Connected: /workspaces/$repo"             "dotfiles: ends with the Connected line"
refute "secret-token"                             "dotfiles: the token is never printed"
if [[ ! -e "$home/.git-credentials" && ! -e "$home/.config/codespace-starter/bashrc.d/30-github-token.sh" ]]; then
  ok "dotfiles: no credentials file and no unset-token snippet written"
else
  fail "dotfiles: wrote ~/.git-credentials or the unset-token snippet"
fi
if grep -q '^auth login' "$home/calls"; then fail "dotfiles: gh auth login was run"; else ok "dotfiles: gh auth login not run"; fi
if [[ "$(cat "$home/.config/codespace-starter/student-repo")" == "$repo" ]]; then
  ok "dotfiles: marker written"
else
  fail "dotfiles: marker missing"
fi
# A new repo holds AGENTS.md and nothing else, and the file is not committed.
if [[ "$(files)" == "AGENTS.md" ]] && cmp -s "$here/student-AGENTS.md" "/workspaces/$repo/AGENTS.md"; then
  ok "new repo: AGENTS.md is the only file and matches student-AGENTS.md"
else
  fail "new repo: expected only AGENTS.md, identical to student-AGENTS.md; found: $(files)"
fi
expect "added AGENTS.md" "new repo: the line saying AGENTS.md was added"
expect "--clean skips it" "new repo: that line names --clean"
if [[ "$(git -C "/workspaces/$repo" status --porcelain)" == "?? AGENTS.md" ]]; then
  ok "new repo: AGENTS.md is left uncommitted"
else
  fail "new repo: git status is not one untracked AGENTS.md: $(git -C "/workspaces/$repo" status --porcelain)"
fi

# A second run on the folder adds nothing and leaves the student's edits.
echo "my own rules" > "/workspaces/$repo/AGENTS.md"
connect "$home" GH_TOKEN=secret-token
if [[ "$(files)" == "AGENTS.md" && "$(cat "/workspaces/$repo/AGENTS.md")" == "my own rules" ]]; then
  ok "existing folder: nothing added, the student's AGENTS.md unchanged"
else
  fail "existing folder: files or AGENTS.md changed: $(files)"
fi
refute "AGENTS.md" "existing folder: no line about AGENTS.md"
rm "/workspaces/$repo/AGENTS.md"
connect "$home" GH_TOKEN=secret-token
if [[ -z "$(files)" ]]; then ok "existing folder without AGENTS.md: none added"; else fail "existing folder: AGENTS.md was added: $(files)"; fi
rm -rf "/workspaces/$repo"

# --clean and -c, before and after the name: no file, and a skipped line.
n=0
for form in "--clean $repo" "$repo --clean" "-c $repo" "$repo -c"; do
  n=$((n + 1))
  read -r -a cr_args <<<"$form"
  connect "$work/clean-$n" GH_TOKEN=secret-token
  if [[ -d "/workspaces/$repo/.git" && -z "$(files)" ]] && has "skipped: AGENTS.md"; then
    ok "clean: '${form/$repo/<name>}' creates the repo without AGENTS.md"
  else
    fail "clean: '${form/$repo/<name>}' — files: $(files 2>&1) — output was: $out"
  fi
  rm -rf "/workspaces/$repo"
done

# Cloning a repo that exists on GitHub: no file.
home="$work/clone"
mkdir -p "$home"
touch "$home/repo-exists"
connect "$home" GH_TOKEN=secret-token
expect "→ gh repo clone $repo" "clone: the repo is cloned"
if [[ -d "/workspaces/$repo/.git" && -z "$(files)" ]]; then ok "clone: no AGENTS.md added"; else fail "clone: files were added: $(files 2>&1)"; fi
refute "AGENTS.md" "clone: no line about AGENTS.md"
rm -rf "/workspaces/$repo"

# An unknown option: usage, exit 2, nothing created.
for form in "--bogus $repo" "$repo -x"; do
  read -r -a bad <<<"$form"
  rc=0
  out="$(env -i PATH="$work/bin:$PATH" HOME="$work/bad" GH_STUB_DIR="$work/bad" GH_TOKEN=secret-token \
         bash "$here/connect-repo.sh" "${bad[@]}" 2>&1)" || rc=$?
  if [[ "$rc" -eq 2 ]] && has "Usage: connect-repo" && [[ ! -e "/workspaces/$repo" ]]; then
    ok "unknown option: '${form/$repo/<name>}' prints usage and exits 2"
  else
    fail "unknown option: '${form/$repo/<name>}' exited $rc — output was: $out"
  fi
done

# Run by a relative path, the way a student types it.
home="$work/relative"
mkdir -p "$home"
rc=0
out="$(cd "$here/.." && env -i PATH="$work/bin:$PATH" HOME="$home" GH_STUB_DIR="$home" GH_TOKEN=secret-token \
       bash "${here##*/}/connect-repo.sh" "$repo" 2>&1)" || rc=$?
if [[ "$rc" -eq 0 ]] && cmp -s "$here/student-AGENTS.md" "/workspaces/$repo/AGENTS.md"; then
  ok "relative path: AGENTS.md still arrives"
else
  fail "relative path: exited $rc or AGENTS.md missing — output was: $out"
fi
rm -rf "/workspaces/$repo"

# The copy fails (no source file): a warning, and everything else happens.
mkdir -p "$work/no-source"
cp "$here/connect-repo.sh" "$work/no-source/"
home="$work/copy-fails"
cr_script="$work/no-source/connect-repo.sh"
connect "$home" GH_TOKEN=secret-token
expect "Could not add AGENTS.md" "copy fails: a warning is printed"
expect "Connected: /workspaces/$repo" "copy fails: still ends with the Connected line"
if [[ "$(cat "$home/.config/codespace-starter/student-repo" 2>/dev/null)" == "$repo" && -z "$(files)" ]]; then
  ok "copy fails: marker written, repo left empty"
else
  fail "copy fails: marker missing or files present: $(files 2>&1)"
fi
rm -rf "/workspaces/$repo"

# ---- neither: every step runs --------------------------------------------
home="$work/fresh"
connect "$home"
if [[ "$(skipped)" -eq 0 ]]; then ok "fresh: nothing skipped"; else fail "fresh: $(skipped) steps skipped, expected 0: $out"; fi
expect "→ unset GITHUB_TOKEN"                          "fresh: unset GITHUB_TOKEN printed"
expect "→ gh auth login --hostname github.com"         "fresh: sign-in printed"
expect "→ git config --global credential.helper store" "fresh: credential store printed"
expect "→ gh repo create $repo --public --clone"       "fresh: repo created"
refute "token-from-login"                              "fresh: the token is never printed"
if grep -q 'built-in-token' "$home/.git-credentials"; then
  fail "fresh: the built-in token was saved, so GITHUB_TOKEN was still set when gh ran"
else
  ok "fresh: gh never saw the built-in token"
fi
if grep -qxF 'https://x-access-token:token-from-login@github.com' "$home/.git-credentials" \
   && [[ "$(stat -c %a "$home/.git-credentials")" == "600" ]] \
   && [[ "$(HOME="$home" git config --global --get-all credential.helper | tail -1)" == "store" ]]; then
  ok "fresh: token saved in ~/.git-credentials (mode 600), store is the helper"
else
  fail "fresh: ~/.git-credentials, its mode, or credential.helper is wrong"
fi
if grep -qx 'unset GITHUB_TOKEN' "$home/.config/codespace-starter/bashrc.d/30-github-token.sh"; then
  ok "fresh: unset-token snippet written for new terminals"
else
  fail "fresh: unset-token snippet missing"
fi

# ---- second run: sign-in, credentials and repo are already done -----------
connect "$home"
if [[ "$(skipped)" -eq 3 ]]; then ok "re-run: exactly three steps skipped"; else fail "re-run: $(skipped) steps skipped, expected 3: $out"; fi
expect "skipped: gh auth login"                 "re-run: sign-in skipped"
expect "skipped: git config credential.helper"  "re-run: credential store skipped"
expect "skipped: gh repo create/clone"          "re-run: repo step skipped"
if [[ "$(grep -c '^auth login' "$home/calls")" -eq 1 ]]; then ok "re-run: gh auth login ran once in total"; else fail "re-run: gh auth login ran again"; fi

# ---- the real gh: sign-in goes straight to GitHub's one-time code ----------
# connect-repo's own `gh auth login` line, run by signin.py with the image's
# gh in a terminal, signed out. It presses Enter at the one question a
# student expects; gh must then show a one-time code (it asks github.com
# for one, so this needs the network). A gh that asks anything else fails.
login="$(grep -E '^ *NODE_NO_WARNINGS=1 gh auth login ' "$here/connect-repo.sh" | head -1 | sed 's/^ *//')"
if [[ -z "$login" ]]; then
  fail "sign-in: cannot find the gh auth login line in connect-repo.sh"
else
  mkdir -p "$work/signed-out"
  out="$(env -i PATH="$PATH" HOME="$work/signed-out" TERM=xterm BROWSER=true \
         timeout -k 5 70 python3 "$(dirname "${BASH_SOURCE[0]}")/signin.py" "$login" 2>&1 || true)"
  if has "one-time code" && [[ "$(grep -c '^? ' <<<"$out")" -le 2 ]] && ! has "[Use arrows"; then
    ok "sign-in: one Enter leads to GitHub's one-time code"
  else
    fail "sign-in: did not reach the one-time code after one Enter — gh showed: $out"
  fi
fi

echo
if [[ "$fails" -gt 0 ]]; then
  echo "$fails connect-repo test(s) failed" >&2
  exit 1
fi
echo "all connect-repo tests passed"
