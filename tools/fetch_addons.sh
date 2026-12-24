#!/usr/bin/env bash
# Downloads the optional native addons into addons/. Run on your own machine:
#   bash tools/fetch_addons.sh
# The game runs WITHOUT them (built-in fallbacks), so this is optional.
#
# Pinned versions (see docs/TECH_STACK.md):
#   Godot          4.7.2-stable  (Jolt physics + Recast navmesh are built in)
#   Terrain3D      v1.1.0-stable (GDExtension)
#   Effekseer      1.80.5.1      (GDExtension, fixes Godot 4.7)
#   Dialogue Mgr   v4.3.0        (MIT, pure GDScript - NPC greetings from data/dialogue/*.dialogue)
#   Phantom Camera v0.12.1.1     (MIT, pure GDScript - boss fight framing)
#   LimboAI        v1.8.1        (MIT, GDExtension built for 4.6 - loads in 4.7.2; v1.9 needs Godot 4.8)
#   Voxel Tools    v1.7          (custom Godot 4.7.2 editor build - download manually)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p addons .addon_cache

fetch() { # repo tag pattern
  local repo=$1 tag=$2 pat=$3
  local url
  url=$(curl -fsSL "https://api.github.com/repos/$repo/releases/tags/$tag" \
        | grep -oE '"browser_download_url": *"[^"]+"' | cut -d'"' -f4 | grep -iE "$pat" | head -1)
  if [ -z "$url" ]; then echo "!! no asset matching '$pat' in $repo $tag"; return 1; fi
  echo "-> $url"
  curl -fL -o ".addon_cache/$(basename "$url")" "$url"
  unzip -oq ".addon_cache/$(basename "$url")" -d .addon_cache/"$(basename "$repo")"
  # Copy any addons/* folder found in the archive.
  find .addon_cache/"$(basename "$repo")" -type d -path '*/addons/*' -maxdepth 3 -prune \
    -exec cp -r {} addons/ \;
}

fetch TokisanGames/Terrain3D v1.1.0-stable '\.zip$' || true
fetch effekseer/EffekseerForGodot4 1.80.5.1 '\.zip$' || true

# Dialogue Manager: plain git (no GitHub API needed).
if [ ! -d addons/dialogue_manager ]; then
  rm -rf .addon_cache/dm
  git clone -q --depth 1 --branch v4.3.0 https://github.com/nathanhoad/godot_dialogue_manager .addon_cache/dm \
    && cp -r .addon_cache/dm/addons/dialogue_manager addons/ || echo "!! Dialogue Manager clone failed"
fi

# Phantom Camera: plain git; GDScript only (C# wrappers dropped).
if [ ! -d addons/phantom_camera ]; then
  rm -rf .addon_cache/pcam
  git clone -q --depth 1 --branch v0.12.1.1 https://github.com/ramokz/phantom-camera .addon_cache/pcam \
    && cp -r .addon_cache/pcam/addons/phantom_camera addons/ \
    && find addons/phantom_camera -name '*.cs' -o -name '*.cs.uid' | xargs rm -f \
    || echo "!! Phantom Camera clone failed"
fi

# LimboAI: direct release URL (no GitHub API needed).
if [ ! -d addons/limboai ]; then
  curl -fL -o .addon_cache/limboai.zip \
    "https://github.com/limbonaut/limboai/releases/download/v1.8.1/limboai+v1.8.1.gdextension-4.6.zip" \
    && unzip -oq .addon_cache/limboai.zip 'addons/*' -d .addon_cache/limboai \
    && cp -r .addon_cache/limboai/addons/limboai addons/ \
    || echo "!! LimboAI download failed"
fi

cat <<MSG

Voxel Tools needs Zylann's custom editor build (module compiled in):
  https://github.com/Zylann/godot_voxel/releases/tag/v1.7
Download the build for your OS and open this project with it.
(Optional - only the planned undercity caves use it.)

Then enable the plugins in Project > Project Settings > Plugins.
MSG
