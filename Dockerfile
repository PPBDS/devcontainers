# syntax=docker/dockerfile:1.7
#
# ghcr.io/ppbds/devcontainer: the image behind PPBDS/codespace-starter.
#
# Order: system libraries and command-line tools, R packages, Python, VS Code
# extensions, and last the course packages, the one part that changes often.
# Three rules keep the build fast and the image small:
#  - Each version ARG sits just above the step that uses it. An ARG
#    invalidates the cache of every RUN below it.
#  - A RUN deletes its own caches and temporary files. A file deleted in a
#    later RUN still ships in the earlier layer.
#  - R packages come from one dated snapshot, so nothing compiles from source.
# The lists and the tests live in image/.

# Rocker's R-only devcontainer base, pinned by digest because the :4.6 tag
# floats. To bump, copy the new index digest of :4.6 from GHCR.
FROM ghcr.io/rocker-org/devcontainer/r-ver:4.6@sha256:e9ebf6110b9c1cf3c1002a21a2ef554fee21a7b3c2cd8cb49fd5352623acfa2f

# The base image's user is `rstudio`. Renamed here, before anything is
# installed in its home, to the name GitHub's own Codespaces image uses.
RUN usermod -l codespace -d /home/codespace -m rstudio \
    && groupmod -n codespace rstudio \
    && mv /etc/sudoers.d/rstudio /etc/sudoers.d/codespace \
    && sed -i 's/rstudio/codespace/' /etc/sudoers.d/codespace \
    && ! grep -rl rstudio /etc/passwd /etc/group /etc/sudoers.d

# OTEL: stop R printing an OpenTelemetry error on every render.
# PKG_SYSREQS: pak must not apt-get system libraries on its own; it can take
#   a library that is already here for a missing one. New system libraries
#   go in the apt list below.
# BROWSER: there is no desktop. VS Code replaces this inside its terminals.
ENV OTEL_R_TRACES_EXPORTER=none \
    PKG_SYSREQS=false \
    BROWSER=/usr/bin/true

# System libraries for the R packages: geospatial (sf), fonts and text
# shaping (ragg), image and video (magick, av, and the ffmpeg command),
# database clients, and what the tidyverse set links against.
RUN apt-get update && apt-get install -y --no-install-recommends \
        cmake \
        default-libmysqlclient-dev \
        ffmpeg \
        gsfonts \
        libavfilter-dev \
        libcairo2-dev \
        libcurl4-openssl-dev \
        libfontconfig1-dev \
        libfreetype6-dev \
        libfribidi-dev \
        libgdal-dev \
        libgeos-dev \
        libgit2-dev \
        libharfbuzz-dev \
        libjpeg-dev \
        libmagick++-dev \
        libpng-dev \
        libpq-dev \
        libproj-dev \
        librsvg2-dev \
        libsasl2-dev \
        libsqlite3-dev \
        libssh2-1-dev \
        libtiff-dev \
        libudunits2-dev \
        libuv1-dev \
        libwebp-dev \
        libxml2-dev \
        libxtst6 \
        qpdf \
        unixodbc-dev \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

# GitHub CLI, from its release .deb: the apt repository serves only the
# newest version, so it cannot be pinned there.
ARG GH_VERSION=2.108.0
RUN set -eu; \
    curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 -o /tmp/gh.deb \
        "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_$(dpkg --print-architecture).deb"; \
    dpkg -i /tmp/gh.deb; \
    rm /tmp/gh.deb; \
    gh --version | grep -F "gh version ${GH_VERSION}"

# Node, for the npm-installed tools below.
ARG NODE_MAJOR=26
RUN curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# pak believes the V8 R package needs Debian's libnode-dev. It does not (the
# binary bundles its own), and the real libnode-dev conflicts with the Node
# just installed. This empty package claims to provide it, so pak stops
# warning students that a system package is missing. smoke.R checks that.
RUN mkdir -p /tmp/libnode-dev-virtual/DEBIAN \
    && printf '%s\n' \
        'Package: libnode-dev-virtual' \
        'Version: 1.0' \
        'Architecture: all' \
        'Maintainer: PPBDS <noreply@ppbds.invalid>' \
        'Provides: libnode-dev, libv8-dev' \
        'Description: Empty package that provides libnode-dev and libv8-dev' \
        > /tmp/libnode-dev-virtual/DEBIAN/control \
    && dpkg-deb --build /tmp/libnode-dev-virtual /tmp/libnode-dev-virtual.deb \
    && dpkg -i /tmp/libnode-dev-virtual.deb \
    && rm -rf /tmp/libnode-dev-virtual /tmp/libnode-dev-virtual.deb \
    && dpkg-query -W -f='${Provides}\n' libnode-dev-virtual | grep -q libnode-dev

# uv, and a uv-managed Python 3.12 for aider and the data-science environment
# below. Ubuntu's own Python is 3.14, which the pinned Python packages were
# not built for.
COPY --from=ghcr.io/astral-sh/uv:0.14.0 /uv /usr/local/bin/uv
ARG PYTHON_VERSION=3.12
RUN UV_PYTHON_INSTALL_DIR=/opt/uv/python uv python install --no-cache "${PYTHON_VERSION}" \
    && rm -rf /root/.cache/uv

# AI coding tools: claude, codex and grok from npm, aider in its own Python
# environment. None ships with credentials; students sign in on first use.
# /root/.grok is a second copy of the grok binary that its installer leaves.
ARG CLAUDE_CODE_VERSION=2.1.354
ARG CODEX_VERSION=0.179.0
ARG GROK_VERSION=1.0.116
ARG AIDER_VERSION=0.86.2
RUN npm install -g \
        "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
        "@openai/codex@${CODEX_VERSION}" \
        "@xai-official/grok@${GROK_VERSION}" \
    && UV_PYTHON_INSTALL_DIR=/opt/uv/python UV_TOOL_DIR=/opt/uv/tools UV_TOOL_BIN_DIR=/usr/local/bin \
       uv tool install --no-cache --python "${PYTHON_VERSION}" "aider-chat==${AIDER_VERSION}" \
    && rm -rf /root/.npm /root/.cache/pip /root/.cache/uv /root/.grok

# codex: no update check at startup; students cannot update a baked tool.
RUN install -d -o codespace -g codespace /home/codespace/.codex \
    && printf '%s\n' 'check_for_update_on_startup = false' > /home/codespace/.codex/config.toml \
    && chown codespace:codespace /home/codespace/.codex/config.toml

ARG QUARTO_VERSION=1.11.10
RUN set -eu; \
    curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 -o /tmp/quarto.deb \
        "https://github.com/quarto-dev/quarto-cli/releases/download/v${QUARTO_VERSION}/quarto-${QUARTO_VERSION}-linux-$(dpkg --print-architecture).deb"; \
    dpkg -i /tmp/quarto.deb; \
    rm /tmp/quarto.deb; \
    quarto --version

# arf (the R console) and agy (Google's Antigravity CLI) install into the
# codespace user's home; the symlinks give them a path that names no user.
# agy has no package registry and its installer always fetches the newest
# build, so the file is pinned by version, build id and checksum. All three
# values come from the installer's manifest; scripts/check-pins.sh reads it.
# agy goes where the Antigravity VS Code extension looks for it, so a student
# who installs that extension does not download a second copy. agy replaces
# itself with the newest version in the background unless told not to; the
# variable keeps students on the pinned one.
ARG ARF_VERSION=0.7.4
ENV AGY_CLI_DISABLE_AUTO_UPDATE=true
ARG AGY_VERSION=1.6.7
ARG AGY_BUILD=6098544143237120
ARG AGY_SHA512=2de21550d8eebf98b21e7c5bbb430dadece3dc66a1ae021cab3feeab2fe42b76fc5729f446f4d7158f645225034b78465dcbdbcda4b7cab20500744de58fba6b
USER codespace
RUN set -eu; \
    curl --proto '=https' --tlsv1.2 -fsSL --retry 5 --retry-all-errors --retry-delay 10 \
        "https://github.com/eitsupi/arf/releases/download/v${ARF_VERSION}/arf-console-installer.sh" | sh; \
    mkdir -p "$HOME/.gemini/bin"; \
    curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 -o /tmp/agy.tar.gz \
        "https://storage.googleapis.com/antigravity-public/antigravity-cli/${AGY_VERSION}-${AGY_BUILD}/linux-x64/cli_linux_x64.tar.gz"; \
    echo "${AGY_SHA512}  /tmp/agy.tar.gz" | sha512sum -c -; \
    tar -xzf /tmp/agy.tar.gz -C /tmp antigravity; \
    install -m 755 /tmp/antigravity "$HOME/.gemini/bin/agy"; \
    rm -f /tmp/agy.tar.gz /tmp/antigravity; \
    "$HOME/.gemini/bin/agy" install || true
USER root
RUN ln -sf /home/codespace/.cargo/bin/arf /usr/local/bin/arf \
    && ln -s /home/codespace/.gemini/bin/agy /usr/local/bin/agy

# An SSH server, so `gh codespace ssh` works: the launcher's Codespace check
# runs its commands that way. Nothing starts it until gh asks.
RUN apt-get update && apt-get install -y --no-install-recommends openssh-server \
    && rm -rf /var/lib/apt/lists/*

# Small fixes for a container with no desktop:
#  - xdg-open forwards URLs to the VS Code client (Live Server needs it).
#  - An empty first-run notice replaces GitHub's "Welcome to Codespaces" text.
COPY --chmod=755 image/xdg-open /usr/local/bin/xdg-open
RUN : > /usr/local/etc/vscode-dev-containers/first-run-notice.txt

# One R repository for the whole build: a dated snapshot of Posit Package
# Manager, which serves ready-built binaries. The entry must stay named
# CRAN, or pak adds a live CRAN mirror and compiles newer versions from
# source. The end of this file points R back at "latest" for students.
ARG P3M_SNAPSHOT=2026-12-22
RUN sed -i "s#https://p3m.dev/cran/__linux__/resolute/latest#https://packagemanager.posit.co/cran/__linux__/resolute/${P3M_SNAPSHOT}#" /usr/local/lib/R/etc/Rprofile.site \
 && R -q -e 'r <- getOption("repos"); print(r); stopifnot(identical(names(r), "CRAN"), grepl("/resolute/[0-9]{4}-[0-9]{2}-[0-9]{2}$", r[["CRAN"]]))'

# R packages: everything in image/r-packages.txt, in one step. The chmod
# lets the codespace user (in group staff) install and update packages later;
# _cache holds lock files that root would leave unreadable to that user.
COPY image/r-packages.txt /tmp/r-packages.txt
RUN R -q -e 'p <- trimws(readLines("/tmp/r-packages.txt")); pak::pkg_install(p[nzchar(p) & !startsWith(p, "#")], upgrade = TRUE)' \
 && rm -rf /usr/local/lib/R/site-library/_cache \
 && chmod -R g+rwX /usr/local/lib/R/site-library \
 && rm -rf /tmp/r-packages.txt /tmp/Rtmp* /root/.cache/R/pkgcache

# Python data-science environment at /opt/venv, from the pinned
# requirements.lock (regenerate with `uv pip compile requirements.txt`). The
# loop fails the build if requirements.txt names a package the lock lacks.
# --seed adds pip, and the venv is group-writable, so students can pip
# install. The ffmpeg bundled with imageio duplicates the system one.
COPY requirements.txt requirements.lock /tmp/
RUN set -eu; \
    grep -E '^[A-Za-z]' /tmp/requirements.txt | while IFS= read -r line; do \
        pkg="${line%%[=<>!~ ]*}"; \
        grep -qiE "^${pkg}==" /tmp/requirements.lock || { echo "requirements.lock is stale: ${pkg} is missing" >&2; exit 1; }; \
    done; \
    UV_PYTHON_INSTALL_DIR=/opt/uv/python uv venv --seed --python "${PYTHON_VERSION}" /opt/venv; \
    uv pip install --python /opt/venv/bin/python --no-cache -r /tmp/requirements.lock; \
    /opt/venv/bin/python -m ipykernel install --prefix /usr/local --name python3 --display-name "Python (data science)"; \
    rm -f /opt/venv/lib/python3.*/site-packages/imageio_ffmpeg/binaries/ffmpeg-*; \
    chgrp -R staff /opt/venv; \
    chmod -R g+w /opt/venv; \
    rm -rf /tmp/requirements.txt /tmp/requirements.lock /root/.cache/uv
ENV PATH=/opt/venv/bin:$PATH \
    RETICULATE_PYTHON=/opt/venv/bin/python \
    IMAGEIO_FFMPEG_EXE=/usr/bin/ffmpeg

# Observable Framework, for standalone data apps. Quarto's own {ojs} cells
# need nothing extra.
RUN npm install -g @observablehq/framework@1.13.4 && observable --version \
    && rm -rf /root/.npm

# VS Code extensions, baked and pinned so nothing installs or updates when a
# Codespace starts. Updating one means bumping its ARG here; vscode-R must
# also match the launcher's pin. The build fails if one is behind its newest
# release (scripts/check-pins.sh --extensions). R Tutorials is ours and has
# no pin: build.yml sets RT_EXT_VERSION to its newest release, so every
# build has the latest. See image/bake-extensions.sh.
ARG RT_EXT_VERSION=latest
ARG VSCODE_R_VERSION=3.8.0
ARG R_SYNTAX_EXT_VERSION=0.1.5
ARG QUARTO_EXT_VERSION=1.142.0
ARG LIVESERVER_EXT_VERSION=5.7.10
ARG PDF_EXT_VERSION=1.2.2
COPY image/bake-extensions.sh /tmp/bake-extensions.sh
USER codespace
RUN bash /tmp/bake-extensions.sh \
        "PPBDS/vscode-r-tutorials/${RT_EXT_VERSION}" \
        "REditorSupport/r/${VSCODE_R_VERSION}" \
        "REditorSupport/r-syntax/${R_SYNTAX_EXT_VERSION}" \
        "quarto/quarto/${QUARTO_EXT_VERSION}" \
        "ritwickdey/LiveServer/${LIVESERVER_EXT_VERSION}" \
        "tomoki1207/pdf/${PDF_EXT_VERSION}"

# The base image's label asks Codespaces to install an unpinned vscode-R at
# attach. This replaces it: no extensions, and the user stays codespace.
# build.yml checks the label on the pushed image.
LABEL devcontainer.metadata="[{\"id\":\"ghcr.io/devcontainers/features/common-utils:2\"},{\"id\":\"ghcr.io/rocker-org/devcontainer-features/pandoc:1\"},{\"id\":\"ghcr.io/rocker-org/devcontainer-features/r-rig:2\"},{\"id\":\"ghcr.io/rocker-org/devcontainer-features/r-packages:2\"},{\"remoteUser\":\"codespace\"}]"

# Course packages, from GitHub, with the packages they suggest
# (dependencies = TRUE): a tutorial package's Suggests are what its tutorials
# load. learnr2 is its development version, at one pinned commit. Docker
# reuses this layer until its text changes, so build.yml sets
# COURSE_PKG_REFRESH to the tutorial packages' newest commits: every build
# has their latest. Then pre-render every tutorial, one per core, so a
# student's first launch of one is instant.
ARG LEARNR2_COMMIT=12eaf3106eb9f29caed828d9a4b207b6addce0d0
ARG COURSE_PKG_REFRESH=local
RUN echo "course-package refresh: ${COURSE_PKG_REFRESH}" \
 && R -q -e 'pak::pkg_install(c(paste0("PPBDS/learnr2@", Sys.getenv("LEARNR2_COMMIT")), "PPBDS/techne.tutorials", "learnr2-tutorials/openintro.modern"), dependencies = TRUE)' \
 && HOME=/home/codespace R -q -e 'learnr2::prerender_tutorials(workers = parallel::detectCores())' \
 && rm -rf /tmp/Rtmp* /home/codespace/.cache/R/pkgcache
USER root

# Students install from "latest", not the build's snapshot.
RUN sed -i "s#https://packagemanager.posit.co/cran/__linux__/resolute/${P3M_SNAPSHOT}#https://p3m.dev/cran/__linux__/resolute/latest#" /usr/local/lib/R/etc/Rprofile.site

# Tests of the finished image, run as the user a student is.
COPY image/smoke.sh image/smoke.R image/smoke.py image/r-packages.txt /tmp/smoke/
USER codespace
RUN bash /tmp/smoke/smoke.sh
USER root

# Image-size guard: fail the build if a step left its caches behind.
RUN set -eu; \
    rm -rf /tmp/smoke /tmp/bake-extensions.sh; \
    for d in /root/.cache/R/pkgcache /home/codespace/.cache/R/pkgcache /root/.npm /root/.cache/pip /root/.cache/uv /root/.grok /tmp; do \
        [ -e "$d" ] || continue; \
        mb="$(du -sm "$d" | cut -f1)"; limit=10; [ "$d" = /tmp ] && limit=50; \
        echo "image-size guard: $d is ${mb} MB (limit ${limit})"; \
        if [ "$mb" -gt "$limit" ]; then echo "image-size guard: $d holds install debris; delete it in the RUN that created it" >&2; ls -A "$d" >&2; exit 1; fi; \
    done
