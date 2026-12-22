# PPBDS devcontainer

Container infrastructure for the PPBDS GitHub organization. This repo publishes **one Docker image** to the GitHub Container Registry:

    ghcr.io/ppbds/devcontainer

It is the environment students get when they launch a Codespace from [codespace-starter](https://github.com/PPBDS/codespace-starter).

## Consuming

In a downstream repo's `.devcontainer/devcontainer.json`:

```jsonc
{
  "image": "ghcr.io/ppbds/devcontainer:X.Y.Z"
}
```

Replace `X.Y.Z` with the latest tag from the [releases page](https://github.com/PPBDS/devcontainers/releases). Pin to a specific tag: `:latest` moves with every build of `main`.

## Tag families

- `:latest` — most recent successful build from `main`. Convenient, not stable.
- `:X.Y.Z` and `:X.Y` — semver tags from a GitHub release on this repo. The canonical stable pin.

## What's inside

- **R** 4.6 on Rocker's `r-ver` base (Ubuntu 26.04), with the `arf` console, Quarto, `httpgd` and `pak`.
- **R packages**: the tidyverse, `tidymodels` with three light engines, tables and reporting (`gt`, `marginaleffects`, `patchwork`), maps and census data (`sf`, `tidycensus`, `mapgl`), interactive output (`plotly`, `leaflet`, `shiny`, `shinylive`), images and animation (`magick`, `gganimate`), and package development (`devtools`, `pkgdown`). The full list is [image/r-packages.txt](image/r-packages.txt).
- **Course packages**: `techne.tutorials` and `openintro.modern`, with every tutorial pre-rendered.
- **Python** 3.12 at `/opt/venv`, from a pinned lockfile: numpy, pandas, matplotlib, seaborn, scikit-learn, statsmodels, Jupyter and more ([requirements.txt](requirements.txt)). `pip install` works.
- **Observable Framework** for standalone data apps. Quarto's `{ojs}` cells need nothing extra.
- **VS Code extensions**, baked and pinned: vscode-R, Quarto, Live Server, a PDF viewer, Rainbow CSV and R Tutorials. Nothing installs when a Codespace starts.
- **AI coding assistants**: see below.

`xgboost`, `lightgbm`, `catboost` and `brms` with Stan were removed to keep the image small. A second-semester course will need them; `image/r-packages.txt` says how to restore them.

## AI coding assistants

The image ships five AI coding CLIs so users can pick the model that fits their cost and quality needs:

- **`claude`** — [Claude Code](https://docs.anthropic.com/claude-code). Anthropic's CLI, single-provider, uses Claude models. Highest quality, highest cost.
- **`codex`** — [Codex CLI](https://developers.openai.com/codex/cli). OpenAI's CLI, uses GPT/Codex models. Included with a ChatGPT Plus/Pro plan.
- **`agy`** — [Antigravity CLI](https://antigravity.google/docs/cli-overview). Google's terminal coding agent — the successor to the Gemini CLI, which Google [retired on 2026-06-18](https://developers.googleblog.com/an-important-update-transitioning-gemini-cli-to-antigravity-cli/).
- **`grok`** — [Grok Build](https://x.ai/news/grok-build-cli). xAI's terminal coding agent. Sign in with a SuperGrok or X Premium+ subscription (`grok login`).
- **`aider`** — [Aider](https://aider.chat). Multi-provider. Point it at DeepSeek, OpenRouter, OpenAI, Anthropic, or any OpenAI-compatible endpoint. The cost-flexible option.

The image ships **no credentials**. The recommended way to authenticate is to **sign in on first run**: start the CLI and complete the account sign-in (a ChatGPT plan for `codex`, a Claude plan for `claude`, a Google account for `agy`). This bills against a flat-rate subscription rather than metered API calls. As a fallback — and the only option for `aider` — supply an API key via Codespaces user secrets (below); each CLI stays inert until it has either a sign-in or a key.

### Setting up API keys (the fallback path, per-user, one-time)

Configure each key as a personal Codespaces secret so it appears as an environment variable in every Codespace you launch.

1. Go to **https://github.com/settings/codespaces**.
2. Under **Codespaces secrets**, click **New secret**.
3. Add the secret name and value for each tool you plan to use:

   | Secret name | Used by | Where to get it |
   |---|---|---|
   | `ANTHROPIC_API_KEY` | `claude` (or sign in instead) | https://console.anthropic.com |
   | `GEMINI_API_KEY` | `agy` (or sign in instead; the key also needs `"modelProvider": "gemini"` in `~/.gemini/antigravity-cli/settings.json`) | https://aistudio.google.com/apikey |
   | `OPENAI_API_KEY` | `aider` → OpenAI models | https://platform.openai.com/api-keys |
   | `DEEPSEEK_API_KEY` | `aider` → DeepSeek directly | https://platform.deepseek.com |
   | `OPENROUTER_API_KEY` | `aider` → any model via OpenRouter | https://openrouter.ai/keys |

   (`codex` authenticates by signing in with a ChatGPT plan, or via `codex login`; it does not read `OPENAI_API_KEY`.)

4. Under **Repository access**, grant access to the repos you launch Codespaces from.
5. Save. The next Codespace you launch will have those env vars available.

### Using cheaper models via Aider

```bash
# DeepSeek directly — typically ~$0.02–0.05 per 50K-token coding session
aider --model deepseek/deepseek-chat

# Or via OpenRouter — one key, hundreds of models you can swap between
aider --model openrouter/deepseek/deepseek-chat
aider --model openrouter/qwen/qwen-3-coder
aider --model openrouter/google/gemini-2.5-flash
```

For frontier-quality answers on hard problems, use `claude` directly (charged at Anthropic's rates) or `aider --model anthropic/claude-sonnet-4-6`.

## How it is built

See [CLAUDE.md](CLAUDE.md) and the comments in the [Dockerfile](Dockerfile).
