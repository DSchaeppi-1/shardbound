#!/usr/bin/env bash
# Downloads the optional native addons into addons/. Run on your own machine:
#   bash tools/fetch_addons.sh
# The game runs WITHOUT them (built-in fallbacks), so this is optional.
#
# Pinned versions (see docs/TECH_STACK.md):
#   Godot          4.7.2-stable  (Jolt physics + Recast navmesh are built in)
#   Terrain3D      v1.1.0-stable (GDExtension)
#   Effekseer      1.80.5.1      (GDExtension, fixes Godot 4.7)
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

cat <<MSG

Voxel Tools needs Zylann's custom editor build (module compiled in):
  https://github.com/Zylann/godot_voxel/releases/tag/v1.7
Download the build for your OS and open this project with it.
(Optional - only the planned undercity caves use it.)

Then enable the plugins in Project > Project Settings > Plugins.
MSG
