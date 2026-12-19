# CLAUDE.md

## Repository purpose

This repository, `PPBDS/devcontainers`, is the single source of truth for development container infrastructure across the PPBDS GitHub organization. It publishes ONE Docker image to the GitHub Container Registry:

    ghcr.io/ppbds/devcontainer

Every consumer — students taking the course (via `PPBDS/codespace-starter`) and developers working on PPBDS packages (`PPBDS/primer` etc.) — uses this same image, referenced by tag from a short `.devcontainer/devcontainer.json`.

Do not add application code, R packages, or tutorial content to this repo. This repo is infrastructure only.

## One-image architecture (since v1.0.0)

Until v0.9.0 this repo published three images (`base` → `dev`/`student`). That trio was collapsed into one image in v1.0.0: the dev image's delta over base was just qpdf + five R packages (trivial against the ~4.6 GB full image), its only consumer was `PPBDS/primer`, and the base→downstream split cost real money — `BASE_TAG` build-arg threading, a two-job CI dependency, and cross-image permission bugs (the 2026-07 root-vs-rstudio lock-file failure happened exactly at that boundary). The old `devcontainers/base`, `devcontainers/dev`, and `devcontainers/student` packages remain on GHCR at their final tags (0.9.0) so old pins keep working, but they receive no new versions.

Everything lives in the single root `Dockerfile`. (`scripts/` holds maintainer tooling only — currently `check-pins.sh`, the pre-release drift report — and is outside the build context.) Its layer order mirrors the old layering and the comments in it are the canonical documentation of what's installed and why. Summary:

- `ghcr.io/rocker-org/devcontainer/r-ver` as the FROM line since v1.3.9 — `:4.6` (R 4.6.2 on Ubuntu 26.04 "resolute"), pinned by SHA digest (the tag floats as Rocker patches; the digest freezes us at a known build; bumping it is a deliberate commit, and an R-version smoke test fails the build if a bump changes the R minor version unnoticed). Through v1.3.8 the base was Rocker's `tidyverse` devcontainer image (Ubuntu 24.04 "noble"), which carried RStudio Server — about 1.5 GB unpacked that a VS Code image never used. `r-ver` has no RStudio Server and no tidyverse, so the Dockerfile installs the tidyverse set itself (the same packages Rocker's `install_tidyverse.sh` did) and its `-dev` system libraries in the apt block. P3M binary URLs say `resolute`, not `noble`. The user is still `rstudio`.
- System libraries: geospatial (GDAL/PROJ/GEOS/udunits for sf), text shaping (ragg/textshaping), `cmake`, `libuv1-dev` (fs ≥ 2.1.0 sysreq — silences a phantom pak warning), `qpdf` (R CMD check PDF checks).
- The V8 R package needs **no** system lib — its P3M binary is statically linked. A metadata-only `libnode-dev-virtual` package (Provides: libnode-dev/libv8-dev, ships no files) satisfies pak's sysreqs check; see the block in the Dockerfile. Relatedly, `ENV PKG_SYSREQS=false` is set image-wide so pak never tries to `sudo apt` sysreqs (the non-root rstudio user can't); add new system deps to the apt block, not via pak.
- GitHub CLI (`gh`, pinned via `GH_VERSION` from the release .deb since v1.1.6 — the cli.github.com apt repo serves only the current version, so an apt pin would break on the next upstream release; unpinned before that, which is how v1.1.5 silently picked up the clipboard-warning gh); Quarto (pinned ARG); `arf` (Rust R console, pinned ARG, installed as rstudio, symlinked to `/usr/local/bin/arf` for consumer config stability).
- **vscode-R 3.x + `sess` (since v1.1.7):** vscode-R 3.0 replaced the file-watcher session hookup with its bundled `sess` R package (not on CRAN). The image bakes `sess` from the SAME vscode-R .vsix it bakes the extension from, so installed == bundled and the extension's "install sess?" prompt never appears. **Since vscode-R 3.2.0 (image v1.2.9) the match is by the DESCRIPTION field `Config/vscode-R/source-revision`** (R/attach_sess.R accepts any sess on .libPaths() with the same field; version numbers are no longer compared), and the sess source lives at `extension/dist/resources/sess` inside the .vsix (was `extension/sess`); the Dockerfile locates it by its DESCRIPTION and the smoke test enforces revision equality. The v1.1.2–v1.1.6 `.First` shim in `Rprofile.site` (which fired 2.x's `.First.sys` shadow on R 4.6) is GONE — 3.x's profile calls `sess::connect()` directly. Plot backend is httpgd, named explicitly in codespace-starter (`r.plot.backend`), since `auto` would prefer jgd. If plots ever fall back to Rplots.pdf again, check the sess version contract first.
- Five AI coding CLIs, shipped with **no credentials** (sign-in on first run recommended; API keys via Codespaces user secrets as fallback): `claude` (pinned), `codex` (pinned, startup update check pre-disabled), `agy` (Antigravity — pinned since v1.3.9 by `AGY_VERSION` + `AGY_BUILD` + `AGY_SHA512`, the three values in Google's installer manifest, because the unpinned installer grew the layer from 239 MB to 367 MB between two builds; `scripts/check-pins.sh` reads the manifest; replaced the Gemini CLI Google EOL'd 2026-06-18), `grok` (Grok Build, xAI — pinned; sign in with a SuperGrok / X Premium+ plan), `aider` (`uv tool install`, pinned since v1.0.8, key-only).
- `pak` (installer), `httpgd` (graphics device — comes from rocker's r-packages feature; deliberately NOT reinstalled here).
- Modeling: `tidymodels` with the light engines `randomForest`, `ranger`, `glmnet`. **Removed in v1.3.9 to keep the image small (David, 2026-12-18): `xgboost`, `lightgbm`, `catboost`, `bonsai`, and `brms` with Stan.** The first-semester course does not use them; a second-semester course will need them back. The comment at the modeling install in the Dockerfile says exactly what to restore (packages, the CatBoost release binary, the three smoke tests); `git show v1.3.8:Dockerfile` has the lines. A smoke test fails the build if one comes back as a dependency, so restoring is a deliberate act.
- Inference-reporting + presentation set: `gt`, `marginaleffects`, `patchwork`, `easystats` — used pervasively in the primer book and tutorials. Since the course-package install moved to `dependencies = TRUE` (2026-07), most arrive via the tutorial packages' Imports/Suggests anyway; the explicit block stays for `patchwork` (book-only) and as belt-and-suspenders. easystats' on-attach CRAN version check / "needs update" banner is disabled via `Rprofile.site` (`easystats.quiet` + an attach hook that preserves component auto-attach — see the Dockerfile block; do NOT replace it with `EASYSTATS_QUIET=1`, which would stop the components attaching at all).
- Package-development set (the old dev image): `devtools`, `pkgdown`, `roxygen2`, `testthat`, `usethis`.
- Course packages from GitHub source: `PPBDS/techne.tutorials` and `learnr2-tutorials/openintro.modern` (Quarto tutorials on learnr2). **Since v1.3.10 (David, 2026-12-19) `techne.tutorials` replaces `vscode.tutorials` and `misc.tutorials`, and `primer.data` is no longer installed**; learnr2 itself comes from CRAN. PPBDS/primer's devcontainer still runs on this image, so on 1.3.10 or later it must install `primer.data` itself (its `book/DESCRIPTION` already lists it with a `Remotes:` entry). **`tutorial.helpers` and `primer.tutorials` were DROPPED in v1.2.5** (David, 2026-10-08: their classic learnr .Rmd tutorials are retired for students). primer.tutorials has NO remaining tie to this image (David, 2026-10-12): it is not baked, not pinned, and its own CI no longer renders inside the image — do not add it to any list here. **learnr is gone since v1.2.6**: learnr2 is installed in its own call for hard dependencies only, because it *suggests* learnr; a smoke test fails the build if learnr comes back. The R Tutorials extension (>= 1.3.0) shows only tutorials the installed packages can run. Installed **as rstudio** with `upgrade = TRUE` (see the xfun ABI note in the Dockerfile) and `dependencies = TRUE` from the dated P3M snapshot — **each course package's Suggests list is the contract for what students need at tutorial runtime** (2026-07); every Suggests entry is baked and loaded by a smoke test, so keep those lists curated. NONE are refreshed at Codespace create; they ship at image-baked versions, updated via the next release + pin bump (bump `COURSE_PKG_REFRESH`).
- **Baked extensions are PINNED against auto-update (since v1.3.4):** the extension-bake loop also writes `~/.vscode-remote/extensions/extensions.json` with an installed-extension record per baked extension, `pinned: true`, and the Marketplace uuid/publisher ids. Without it VS Code auto-updated a baked extension after attach — vscode-R 3.2.0 → 3.2.1 on 2026-10-24/25, which first produced the "installed sess does not match" prompt and then (once 1.3.3 baked 3.2.1) exposed 3.2.1's broken plot and help viewers (its ejs 3→7 bump compiled every template render to `(void 0)(…)`; reported upstream). `extensions.autoUpdate` is application-scoped and cannot be set from the launcher; the launcher's `@version` pin only chooses what to install at create. vscode-R 3.2.1 was BROKEN (held at 3.2.0 in v1.3.4); **3.2.2 (2026-10-26) fixed the viewers (REditorSupport/vscode-R#1910) and is baked since v1.3.5.** After any vscode-R bump, verify `plot(1:10)` AND `?mean` in a fresh Codespace before repinning. Any extension update is an image release.
- **All student-facing VS Code extensions baked (since v1.1.7):** vscode-R (`VSCODE_R_VERSION`) + r-syntax, quarto, Live Server, PDF viewer, Rainbow CSV, and ours — each from its Open VSX .vsix, pre-extracted into `/home/rstudio/.vscode-remote/extensions/`, so nothing installs at attach and the launcher's "READY" banner is true from first paint. codespace-starter keeps the same ids in its `extensions` list (vscode-R pinned to the same version) so VS Code sees them installed; bump an ARG here and the launcher pin together. Smoke test checks every baked package.json version.
- Interactive viz + Shinylive (R: `plotly`, `leaflet`, `DT`, `crosstalk`, `shiny`, `shinylive`).
- Images + animation (since v1.1.6; R: `magick`, `rsvg`, `webp`, `png`, `jpeg`, `ggimage`, `ggpattern`, `ggfx`, `gganimate` with both renderers `gifski` + `av`, `transformr`, `camcorder`; Python: `Pillow`, `scikit-image`, `imageio` + `imageio-ffmpeg`). System libs in the apt block: `libmagick++-dev`, `gsfonts`, `librsvg2-dev`, `libavfilter-dev`, plus the `ffmpeg` CLI for matplotlib's `FFMpegWriter`. Smoke tests render a GIF and an MP4 on both sides, since a load check cannot prove the ffmpeg/ImageMagick links. `imager` deliberately excluded (X11; overlaps magick); OpenCV excluded (computer vision, not the course).
- Mapping/census stack: `sf`, `tidycensus` (+`tigris`), `mapgl` (token-free WebGL maps via `maplibre()` + CARTO styles), `crsuggest`, `idbr`. Live tidycensus/idbr queries need each student's free Census API key (the API rejects keyless requests). `mapboxapi` deliberately excluded (needs per-student Mapbox account).
- Python data-science stack via `uv` into a group-writable venv at `/opt/venv` from a fully pinned lockfile (`requirements.lock`, compiled from `requirements.txt` — edit the .txt and recompile to bump). System CPython, seeded pip, default `python` on PATH, registered "Python (data science)" Jupyter kernel; Quarto runs Python docs via the jupyter engine, so reticulate is not needed (RETICULATE_PYTHON is still set).
- Observable Framework CLI (pinned npm install); Quarto's `{ojs}` cells need nothing extra.
- Headless workarounds: `BROWSER=/usr/bin/true` (VS Code overrides it in terminals), and an `xdg-open` that forwards URLs to the VS Code client (since v1.3.0; before that it was a pure no-op, which is why Live Server never opened a tab: codespace-starter #74): it prefers the `BROWSER` helper the VS Code server exports into the extension host and terminals, then `code --openExternal` on PATH, then a globbed server install, and exits silently with no server attached. **Since v1.3.1 it also rewrites `http://127.0.0.1:PORT/...` to the forwarded `https://$CODESPACE_NAME-PORT.$GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN/...` itself** — VS Code's own localhost rewrite works for opens from a terminal but silently drops opens that originate in the extension host (verified live 2026-10-24); the forwarded form opens directly. Outside Codespaces the URL passes through unchanged.
- An **empty first-run terminal notice** (`first-run-notice.txt`, zero bytes since v1.1.6). The devcontainers base prints this file once in the first terminal and falls back to GitHub's stock "Welcome to Codespaces" blurb when the file is absent — so it exists, and is empty. Until v1.1.6 it carried a "setup is still finishing, wait for the banner" notice bridging the gap before codespace-starter's postAttach terminal; that terminal is gone (the ready banner now prints from `~/.bashrc` in the first terminal), so the notice would only be noise above it.
- A **`quarto create` shim** in `/etc/bash.bashrc` (since v1.1.6): a bash function that appends `--no-open` to `quarto create` (only `create`, only when neither `--open` nor `--no-open` was given), (`--open=<editor>` is also respected) because `quarto create` detects VS Code from `TERM_PROGRAM` and runs `code <path>`, which in the Codespaces web client opens a duplicate browser tab. Interactive shells only; the Quarto extension execs the binary by path and is unaffected. The tutorials show the flag explicitly regardless.
- **Quarto tutorials pre-rendered at build time (since v1.2.0):** `learnr2::prerender_tutorials()` runs as rstudio with `HOME` pinned, filling `~/.cache/R/learnr2` for every Quarto tutorial in the baked packages (openintro.modern, learnr2's own); `learnr2::run_tutorial()` reuses a cached render while the tutorial files and learnr2 version are unchanged, so a student's first launch is instant instead of 8–30 s. Doubles as a build-time render check. **learnr2 comes from CRAN via the snapshot since v1.3.8** (see Build structure).
- The **R Tutorials VS Code extension** (`PPBDS.vscode-r-tutorials`, pinned via the `RT_EXT_VERSION` build arg; 1.2.0+ closes VS Code's Welcome tab at startup when the launcher sets `rTutorials.closeWelcomeOnStartup`, the only mechanism we control since `workbench.startupEditor` is application-scoped): the Open VSX .vsix is pre-extracted into `/home/rstudio/.vscode-remote/extensions/` at build time (vscode-R itself comes from its GitHub release asset since v1.3.5, because Open VSX did not carry the stable 3.2.2) so the Activity Bar icon exists from the first window paint. It can NOT go in codespace-starter's `extensions` list (that installs from the Microsoft Marketplace only; we publish to Open VSX — the Marketplace copy is abandoned at 0.0.8), and attach-time vsix installs need a window reload before the icon appears (tried, rejected). Deliberate exception to editor-agnosticism — non-VS-Code consumers ignore the dir. Shipping a new extension version = publish to Open VSX by hand (`ovsx publish`, David's call 2026-10-05 — no release workflow), bump `RT_EXT_VERSION`, cut a release. **Since extension 1.1.0 / image v1.1.6 the extension lists and runs tutorials through `PPBDS/learnr2`** (from CRAN since v1.3.8). Bump the extension and learnr2 together; smoke test (d) runs the extension's own listing call.
- **`devcontainer.metadata` label overridden (since v1.1.8):** the rocker base's OCI label asked the Codespaces client to install `RDebugger.r-debugger` and an UNPINNED `REditorSupport.r` at attach on every account (students saw the vscode-R 3.x "R Debugger still registers the legacy r.rpath" warning; vscode-R could float past the launcher's pin). The Dockerfile `LABEL` replaces it with the feature ids + `remoteUser: rstudio` only (remoteUser is load-bearing). build.yml verifies the pushed image's label after every build. Never let image metadata contribute extensions again — bake them, pin them in codespace-starter.
- **`OTEL_R_TRACES_EXPORTER=none`** (since v1.1.7): shiny/knitr/promises import `otel`; the build environment made it try to load the un-baked `otelsdk` and print a red "OpenTelemetry error" on every render (17× per build log since v1.1.5). The R-specific variable wins and `none` is the no-op provider.
- **No Workspace Trust pre-seed.** v1.1.5 baked `~/.vscode-remote/data/User/settings.json` with `security.workspace.trust.enabled: false`; v1.1.6 removed it because it never worked — every `security.workspace.trust.*` setting is application-scoped, read only from the web client's browser-side user settings, so nothing in the image, devcontainer.json, or a container script can suppress the "Do you trust the authors?" modal (the 2026-08-22 "proof" was a folder already trusted by click). Students click "Trust Folder & Continue". Do not spend another release on this.

### Install-user convention (IMPORTANT)

Root installs poison R's site-library for later non-root installs: pak/pkgdepends lock files created by root are group-unreadable and later rstudio-user installs die with `filelock::lock(): Permission denied` (broke the student build, 2026-07). The Dockerfile's rules:

1. R package installs run **as rstudio** wherever possible (everything after the `USER rstudio` divider).
2. The root-installed R stacks (modeling, inference/presentation) are followed by the hardening step: `rm -rf site-library/_cache` + `chmod -R g+rwX`.
3. The "praise" smoke test proves a non-root install works, at build time.

Keep the smoke tests up to date when adding or removing packages — every Dockerfile section ends with one, and the build fails if any baked package can't load (this catches binary-ABI mismatches like the learnr/xfun failure at build time rather than at Codespace launch).

## Build structure (since v1.3.8) — read this before editing the Dockerfile

Where a bullet above disagrees with this section, this section is right.

- **One R repository for the whole build.** An early RUN rewrites rocker's `Rprofile.site` so `CRAN` is the dated snapshot (`P3M_SNAPSHOT`); the last RUN puts P3M `latest` back for students. No install passes `options(repos = ...)`. The entry must be NAMED `CRAN`: pak adds cran.rstudio.com whenever no repo has that name. Until v1.3.7 three installs set a repo named `P3M` and five used `latest`, so the image was not reproducible, and with `upgrade = TRUE` pak compiled 14 dependencies from newer live-CRAN source (duckdb 2.0.0: an hour of build, a 1.17 GB `duckdb.so`). Bumping `P3M_SNAPSHOT` moves every R package together and rebuilds everything.
- **Course packages are the LAST install step.** Their dependencies are installed in an earlier, cached layer (`COURSE_DEPS_REFRESH`: installs the course packages with `dependencies = TRUE`, then removes the course packages in the same RUN). A refresh (`COURSE_PKG_REFRESH`) therefore rebuilds only the course-package install, its smoke tests, the pre-render and the image-wide smoke tests. Never add an install step below the course-package block.
- **learnr2 comes from CRAN** (the snapshot), not GitHub HEAD. No course package names a GitHub learnr2 in `Remotes:` since 2026-12-18, so pak installs the snapshot's build as an ordinary dependency; a smoke test fails the build if a GitHub copy comes back. To move learnr2, bump `P3M_SNAPSHOT`.
- **`openintro.modern`** (repo `learnr2-tutorials/openintro.modern`) is what was `PPBDS/ims.tutorials` until 2026-12-15.
- **Install debris is deleted in the RUN that creates it.** Every RUN that calls pak ends with `rm -rf /tmp/Rtmp* <home>/.cache/R/pkgcache` (pak's background process leaves a temp dir holding a second copy of everything it installed, plus its download cache); the npm/pipx RUNs delete `/root/.npm`, `/root/.cache/pip` and `/root/.grok` (a duplicate grok binary its postinstall writes); the Python RUN deletes imageio-ffmpeg's bundled ffmpeg (`IMAGEIO_FFMPEG_EXE` points at the apt one). A deletion in a LATER layer saves nothing. v1.3.7 shipped about 6.5 GB of debris in a 17.9 GB image (8.2 GB compressed) and 32 GB Codespaces machines ran out of disk pulling it.
- **Consumer tags are gated.** `build.yml` pushes only a candidate tag (`sha-<commit>`), runs the label and size checks against it, and gives it `:latest` / `:X.Y.Z` / `:X.Y` in a final promote step. A build that fails a check publishes no consumer-facing tag.
- **Python is uv's, not Ubuntu's (since v1.3.9).** Ubuntu 26.04 ships Python 3.14; the image installs CPython `PYTHON_VERSION` (3.12) with uv under `/opt/uv/python` and builds both `/opt/venv` and aider's tool environment on it. pipx is gone.
- **Size is enforced.** The Dockerfile's last step fails the build if debris is present; `build.yml` writes the ten largest layers to the job summary and fails when the compressed image passes `IMAGE_BUDGET_MB` (3,500; v1.3.9 measured 2,964 MB, v1.3.8 3,433, v1.3.7 8,186, and a full build took 28 minutes, down from about 100). To inspect a published image's layers without pulling, read the manifest and config blob from `ghcr.io/v2/ppbds/devcontainer/` and pair `layers[]` with the non-empty `history[]` entries.

## Tagging and versioning

Tag families on `ghcr.io/ppbds/devcontainer`:

- `:latest` — most recent successful build from `main`. Convenient for development; not stable.
- `:X.Y.Z` and `:X.Y` — semver tags from a GitHub release on this repo. The canonical stable pin.

Pin policy:

- `codespace-starter` pins a specific `:X.Y.Z` and bumps it deliberately. Never `:latest` in student-facing config.
- `PPBDS/primer` (and other package repos) also pin a specific `:X.Y.Z` (David's call, 2026-07 — previously dev floated on `:latest`).
- Version numbers increment **only the last digit** (0.9.0 → 1.0.0 was an explicit exception for the one-image consolidation; from v1.0.0: 1.0.1, 1.0.2, …). Bump more only when David explicitly asks.

The R version is encoded in the FROM line. We do not publish a separate `:r-4.5`-style tag.

## CI and build

`.github/workflows/build.yml` — a single job that builds and pushes the image on push to `main`, on tagged releases (`v*`), and on `workflow_dispatch` (used for pre-merge branch validation). Builds run on Ubuntu; the image runs on Linux/macOS/Windows hosts via Docker Desktop or Codespaces. A `prune-caches` job runs after every build (standing policy, David 2026-08): Actions caches not used by the last two builds are deleted — `mode=max` caching of this image overflows the 10 GB repo budget in a few builds, and GitHub's LRU eviction then thrashes layers unpredictably.

## Release & rollout runbook

`devcontainers` (this repo) and `codespace-starter` are kept **separate on purpose** (release-tag cleanliness + blast-radius isolation: a bad image push can't break student launches until the pin is bumped). A coordinated change is two PRs across two repos (three if `PPBDS/primer`'s pin should move too).

### Step 0 — does the change need a new image release?

- **YES — image content changed:** the `Dockerfile`, `requirements.txt`/`.lock`, baked packages, or system libs. → Do **A** then **B**.
- **NO — `codespace-starter` launcher-only:** its `devcontainer.json` VS Code `settings`/`extensions`/comments, `connect-repo.sh`, `welcome.sh`, or docs. → Skip **A**. Just merge to `codespace-starter` `main`; the Codespaces prebuild refreshes automatically.

### A — cut an image release (in `devcontainers`)

1. Branch off `main`. Run `scripts/check-pins.sh` first: it prints every pinned version (Dockerfile ARGs, Python pins, extensions, the base digest) against upstream, the course-package commits since `COURSE_PKG_REFRESH`, and the two consumer pins — so the bumps in a release are chosen deliberately. Dependabot sees none of those pins. A differing version is a prompt to read release notes, not an order to bump (vscode-R pre-releases are deliberately not followed).
2. Make the change. Update the matching **smoke test** and **this CLAUDE.md** if the package/lib set changed. **If the release's purpose is refreshing course packages from GitHub HEAD (no other Dockerfile change), bump the `COURSE_PKG_REFRESH` date ARG** — Docker caches RUN layers by instruction text, so without the bump a rebuild is a full cache hit that ships stale packages while reporting success in ~30 s (bit us 2026-07-27). A ~30-second "successful" build is always a cache hit, never a refresh.
3. **Validate before merging:** `gh workflow run build.yml --ref <branch>`, then watch it green. A full build (new snapshot, new base digest, any change above the course-package block) is heavy; a course-package refresh rebuilds only the tail of the Dockerfile. To introspect a published image cheaply, push a throwaway push-triggered workflow that does `docker run <image> …`, read the log, delete the branch.
4. PR → `gh pr merge --merge --delete-branch` → sync `main`.
5. Version: increment the last digit of the latest tag (see Tagging above).
6. `gh release create vX.Y.Z --target main` → the tag build publishes `ghcr.io/ppbds/devcontainer:X.Y.Z` and moves `:X.Y`.
7. Watch the tag build green and **confirm the tag is on GHCR** before repinning (query the GHCR manifest, don't assume).

### B — roll it out (consumers)

**The pin lives in TWO places (since 2026-10-31; it was five from v1.2.5 until then). Bump them together, every release:**

- `codespace-starter` → `.devcontainer/devcontainer.json` (the student launcher; its pin comment repeats this list).
- `PPBDS/primer` → `.devcontainer/devcontainer.json` (only if its pin should move).

The tutorial repos (`techne.tutorials`, `openintro.modern`; also `vscode.tutorials` and `misc.tutorials`, which the image no longer installs) no longer pin it: a small `pin` job in each `R-CMD-check.yaml` reads the tag from codespace-starter's devcontainer.json at run time and the `student-env-render` job renders every tutorial inside that image — so they always test what students actually run and cannot lag.

8. `codespace-starter`: branch; bump the `"image"` pin **and** the "pinned to vX.Y.Z" comment; fold related comment/postCreateCommand edits into the same PR. PR → merge → sync.
9. (Retired 2026-10-31: the tutorial repos' CI follows codespace-starter's pin on its own; their next run validates against the new image with no edit.)
10. Watch the **Codespaces prebuild** — the Actions run named `.devcontainer/devcontainer.json` — go green. **The pin is NOT live for students until this prebuild finishes.** During the ~25 min it builds, a fresh Codespace may be served the PRE-merge snapshot — old image AND stale checkout (observed 2026-08-22) — and `prebuild_availability` reads null meanwhile. Merge when students aren't launching; announce only after green. (An earlier version of this line claimed the prebuild affects speed only; that was wrong.)
11. `PPBDS/primer` (only if its pin should move): same one-line bump.
12. Ask the user to verify in a **fresh** Codespace. (An already-open Codespace won't pick up `devcontainer.json` changes from a `git pull` — it needs *Dev Containers: Rebuild Container*.)

### Conventions

- Commit trailer on every commit, naming whichever Claude model did the work, e.g.: `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- Never pin student-facing config to `:latest`.
- Report build/prebuild results honestly (status + conclusion), and clean up throwaway diagnostic branches/workflows when done.

## Relationship to other PPBDS repos

- **`PPBDS/codespace-starter`**: the repo students launch their Codespace from. Its `.devcontainer/devcontainer.json` references `ghcr.io/ppbds/devcontainer:X.Y.Z`. Students launch a Codespace on `codespace-starter` itself, then run its `connect-repo.sh` to create and clone a separate personal work repo.
- **PPBDS package repos** (`primer`, `tutorial.helpers`, `ai.tutorials`, …): the intent is a short `.devcontainer/devcontainer.json` referencing this image, with per-repo customization (extensions, hooks) in that file. **Current reality (verified 2026-07): only `PPBDS/primer` has one.** Treat broader adoption as aspirational.

Do not put student-facing content (problem sets, tutorial seed files, student instructions) in this repo — that belongs in `codespace-starter`.

## Coding and style conventions

- R style: tidyverse and functional. Base pipe `|>`, lambda syntax `\(x)`. No `magrittr` `%>%`, no `function(x)` where `\(x)` works.
- Shell scripts: bash, `set -euo pipefail` at the top, shellcheck-clean.
- Dockerfile: pin versions where it matters, comment non-obvious choices, group RUN steps to keep layers reasonable but don't over-optimize at the cost of readability.
- Prefer direct, opinionated recommendations over hedged presentations of options.
- Push back on unsupported claims. Accuracy matters more than reassurance.

## What this repo is not

- Not a place for application code, R packages, or course content.
- Not student-facing. Students never consume this repo directly.
- Not a Feature registry. Reusable devcontainer Features would go in a separate repo.
- Not coupled to GitHub Codespaces specifically. The image should work in any devcontainer-compatible environment; avoid Codespaces-only assumptions in the Dockerfile.
