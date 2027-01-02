#!/bin/bash
# Bake VS Code extensions into the codespace user's VS Code server directory,
# so the editor loads them at the first window paint and installs nothing at
# attach. Run as codespace. Arguments: publisher/name/version, one per extension.
# R Tutorials also takes `latest` for its version.
#
# Each extension is unzipped from its .vsix and recorded in extensions.json
# with `pinned: true`, the only thing that stops VS Code auto-updating a
# baked extension. The .vsix comes from the Visual Studio Marketplace, where
# a Codespace looks for updates; R Tutorials and vscode-R come from their
# GitHub releases. The record needs the ids in the table below: add a row
# for a new extension.
#
# vscode-R talks to R through its bundled `sess` package, which is not on
# CRAN. It is installed from the baked copy so the two always match.
set -euo pipefail

ext_dir="$HOME/.vscode-remote/extensions"
entries="$(mktemp)"
mkdir -p "$ext_dir"

for spec in "$@"; do
    pub="${spec%%/*}"; rest="${spec#*/}"; name="${rest%%/*}"; ver="${rest#*/}"
    case "$pub.$name" in
        REditorSupport.r)         ids="4dfff9f4-ff9b-47bb-b0d1-c54e18d8febb|e361ca93-f309-41ab-9a77-8a4a9c10c6d1|REditorSupport" ;;
        REditorSupport.r-syntax)  ids="69e0a24d-f5ef-485f-bca2-4dbef825005d|e361ca93-f309-41ab-9a77-8a4a9c10c6d1|REditorSupport" ;;
        quarto.quarto)            ids="a1be81fc-0f3a-4f2e-92ee-3fdc7ab96c73|b21355c9-18d2-46e4-95da-d2d98de81e96|Quarto" ;;
        ritwickdey.LiveServer)    ids="46cc5bbd-b098-4568-9b87-f91e07d26f2d|17fd9a78-e430-4a78-add2-ade4a8830352|Ritwick Dey" ;;
        tomoki1207.pdf)           ids="6db08635-0c6a-45ba-9a4b-8c3e192c63c2|36dae390-559e-4374-bca8-a49ec1616c36|tomoki1207" ;;
        PPBDS.vscode-r-tutorials) ids="959ecd0d-2a3a-44e1-9d05-57daaadf7d11|00290cd8-4697-4abc-848c-6e398a7682e9|Preceptor's Primer for Bayesian Data Science" ;;
        *) echo "no Marketplace ids for $pub.$name: add them to the table" >&2; exit 1 ;;
    esac

    url="https://marketplace.visualstudio.com/_apis/public/gallery/publishers/${pub}/vsextensions/${name}/${ver}/vspackage"
    case "$pub.$name" in
        PPBDS.vscode-r-tutorials) url="https://github.com/PPBDS/vscode-r-tutorials/releases/download/v${ver}/r-tutorials.vsix"
                                  [ "$ver" = latest ] && url="https://github.com/PPBDS/vscode-r-tutorials/releases/latest/download/r-tutorials.vsix" ;;
        REditorSupport.r)         url="https://github.com/REditorSupport/vscode-R/releases/download/v${ver}/r-${ver}.vsix" ;;
    esac
    tmp="$(mktemp -d)"
    curl -fsSL --compressed --retry 5 --retry-all-errors --retry-delay 10 -o "$tmp/ext.vsix" "$url"
    python3 -m zipfile -e "$tmp/ext.vsix" "$tmp/x"
    [ "$ver" = latest ] && ver="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$tmp/x/extension/package.json")"
    dir="$(printf '%s.%s-%s' "$pub" "$name" "$ver" | tr '[:upper:]' '[:lower:]')"
    mkdir -p "$ext_dir/$dir"
    cp -R "$tmp/x/extension/." "$ext_dir/$dir/"
    rm -rf "$tmp"

    EXT_ID="$(printf '%s.%s' "$pub" "$name" | tr '[:upper:]' '[:lower:]')" \
    EXT_VER="$ver" EXT_DIR="$dir" EXT_ROOT="$ext_dir" EXT_IDS="$ids" python3 - >> "$entries" <<'PY'
import json, os
uuid, publisher_id, publisher = os.environ["EXT_IDS"].split("|")
d, root, ver = os.environ["EXT_DIR"], os.environ["EXT_ROOT"], os.environ["EXT_VER"]
found = json.load(open(f"{root}/{d}/package.json"))["version"]
assert found == ver, f"{d}: the .vsix holds version {found}, not {ver}"
print(json.dumps({
    "identifier": {"id": os.environ["EXT_ID"], "uuid": uuid},
    "version": ver,
    "location": {"$mid": 1, "path": f"{root}/{d}", "scheme": "file"},
    "relativeLocation": d,
    "metadata": {"id": uuid, "publisherDisplayName": publisher, "publisherId": publisher_id,
                 "isPreReleaseVersion": False, "pinned": True},
}))
PY
    echo "baked $pub.$name $ver"
done

python3 -c 'import json, sys; json.dump([json.loads(l) for l in open(sys.argv[1])], open(sys.argv[2], "w"), indent=2)' \
    "$entries" "$ext_dir/extensions.json"
rm -f "$entries"

# sess: install from a copy, so the build leaves the baked extension untouched.
sess_src="$(dirname "$(find "$ext_dir" -path '*/reditorsupport.r-*/*' -path '*/sess/DESCRIPTION' | head -1)")"
test -f "$sess_src/DESCRIPTION" || { echo "bundled sess not found in the vscode-R extension" >&2; exit 1; }
tmp="$(mktemp -d)"
cp -R "$sess_src" "$tmp/sess"
R CMD INSTALL "$tmp/sess"
rm -rf "$tmp" /tmp/Rtmp*
