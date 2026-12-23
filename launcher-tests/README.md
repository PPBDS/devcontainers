# Tests for PPBDS/codespace-starter

The launcher repo holds only what a student's Codespace needs. Its tests
live here and run through `.github/workflows/launcher-tests.yml`, which the
launcher's one workflow calls on every pull request and push to `main`.

Every script but `codespace-check.sh` reads the launcher's files from
`LAUNCHER`, the path to its `.devcontainer` folder:

    LAUNCHER=../codespace-starter/.devcontainer bash launcher-tests/about-check.sh

| Script | What it checks | Where it runs |
|---|---|---|
| `launcher-tests.sh` | `setup.sh`, `welcome.sh`, the settings in `devcontainer.json` | the student image |
| `connect-repo-tests.sh` | which steps `connect-repo` runs or skips, and when a repo gets `AGENTS.md`; with `signin.py`, that its sign-in reaches GitHub's one-time code | the student image |
| `editor-e2e/run.sh` | VS Code itself: terminals, R session, plots, help, notifications | the student image |
| `tutorial-e2e/run.sh` | one tutorial, start to finish | the student image |
| `about-check.sh` | the launcher's About text names the pinned release | anywhere |
| `codespace-check.sh` | a real Codespace starts on the latest commit and image | after a push to `main` |

To try a change to these tests before merging it, point a launcher branch's
workflow at this repo's branch: `uses: ...launcher-tests.yml@<branch>` with
`tests_ref: <branch>`.
