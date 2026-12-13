#!/usr/bin/env bash
# Installs BepInEx 6 (IL2CPP) and the RaotPerf Linux port into a RAoT installation.
#
# Usage: ./install.sh [--game DIR] [--data DIR] [--no-data] [--force]
#   --game DIR   RAoT folder (default: $RAOT_DIR, or the folder that contains this script)
#   --data DIR   use local .rmerge files instead of downloading them
#   --no-data    skip the merge data (static mesh merging stays off)
#   --force      reinstall even if BepInEx is already present
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES="$ROOT/files"

BEP_VERSION="6.0.0-be.793"
BEP_URL="https://builds.bepinex.dev/projects/bepinex_be/793/BepInEx-Unity.IL2CPP-linux-x64-${BEP_VERSION}%2Bdbc82f0.zip"
BEP_SHA256="0fce7375836e5383b7927807679fdbefc7bf88ed2073ef83a0f8d086cadbafed"

# Static mesh merging data: taken from the upstream project at a pinned commit, not re-hosted here.
DATA_COMMIT="57aa85a"
DATA_URL="https://raw.githubusercontent.com/ReKara12/Raot-Performance-Mod/${DATA_COMMIT}/files/Mods/RaotMerge"
declare -A DATA_SHA=(
    [City.rmerge]="c2c5a3849276eaf004ac26efcbfd9b9399d377a2c52651b62f76235501a0d050"
    [CrystalCave.rmerge]="12d801cbe503a89c4d9d973f47f1f2641e370892c9f3b5047817bc958b7b6733"
    [ForestTraining.rmerge]="c3210f894e8a622fcfd78e08340a6c3ca3810997567645dd4a2de93eb1f5f54e"
    [Slums.rmerge]="f6f65766d3096bd35234434d8b3b1cda0afd251f4a86e196f274af7ded463fa2"
    [UtgardCastle.rmerge]="df0e53e8cd96c689f02361b481dc99b9ac0a98f8aaf5e4771e762930506d2bba"
)

GAME="${RAOT_DIR:-}"
DATA_DIR=""
WITH_DATA=1
FORCE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --game) GAME="${2:?--game needs a path}"; shift 2 ;;
        --data) DATA_DIR="${2:?--data needs a path}"; shift 2 ;;
        --no-data) WITH_DATA=0; shift ;;
        --force) FORCE=1; shift ;;
        -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 1 ;;
    esac
done

[ -n "$GAME" ] || GAME="$ROOT"
if [ ! -x "$GAME/raot" ] || [ ! -d "$GAME/raot_Data" ] || [ ! -f "$GAME/GameAssembly.so" ]; then
    echo "error: $GAME does not look like a RAoT installation" >&2
    echo "       (expected raot, raot_Data/ and GameAssembly.so)" >&2
    echo "       run: ./install.sh --game /path/to/RAoT" >&2
    exit 1
fi
GAME="$(cd "$GAME" && pwd)"

for tool in curl unzip sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found in PATH" >&2; exit 1; }
done

if [ -d "$GAME/BepInEx" ] && [ "$FORCE" = 0 ]; then
    echo "error: BepInEx is already installed in $GAME" >&2
    echo "       run ./uninstall.sh first, or pass --force to overwrite" >&2
    exit 1
fi

MANIFEST="$GAME/.raot-perf-installed"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

say() { printf '==> %s\n' "$*"; }

# The uninstaller removes BepInEx only if this script created it.
OWNS_BEPINEX=0
[ -d "$GAME/BepInEx" ] || OWNS_BEPINEX=1
printf '#owns_bepinex=%s\n' "$OWNS_BEPINEX" > "$MANIFEST"

# ---------------------------------------------------------------- BepInEx
if [ "$OWNS_BEPINEX" = 1 ]; then
    say "downloading BepInEx $BEP_VERSION"
    curl -fL --retry 3 -o "$TMP/bepinex.zip" "$BEP_URL"

    echo "$BEP_SHA256  $TMP/bepinex.zip" | sha256sum -c - >/dev/null || {
        echo "error: BepInEx archive checksum mismatch" >&2; exit 1; }

    say "unpacking BepInEx"
    # changelog.txt would replace the game's own file; everything else is new.
    unzip -q -o "$TMP/bepinex.zip" -d "$GAME" -x changelog.txt
    [ -f "$GAME/run_bepinex.sh" ] || { echo "error: run_bepinex.sh not found after unpack" >&2; exit 1; }
    chmod +x "$GAME/run_bepinex.sh"
fi

# ---------------------------------------------------------------- plugin
say "installing RaotPerf"
mkdir -p "$GAME/BepInEx/plugins/RaotPerf"
cp "$FILES/RaotPerf/RaotPerf.dll"        "$GAME/BepInEx/plugins/RaotPerf/RaotPerf.dll"
cp "$FILES/RaotPerf/RaotPerfNative.so"   "$GAME/BepInEx/plugins/RaotPerf/RaotPerfNative.so"
printf '%s\n' \
    "BepInEx/plugins/RaotPerf/RaotPerf.dll" \
    "BepInEx/plugins/RaotPerf/RaotPerfNative.so" >> "$MANIFEST"

# BepInEx's own config: silence the Unity log listener (the IL2CPP one costs and breaks on this build).
mkdir -p "$GAME/BepInEx/config"
if [ ! -f "$GAME/BepInEx/config/BepInEx.cfg" ]; then
    cp "$FILES/BepInEx.cfg" "$GAME/BepInEx/config/BepInEx.cfg"
    printf '%s\n' "BepInEx/config/BepInEx.cfg" >> "$MANIFEST"
fi

# Patched Il2CppInterop: the stock one crashes on this Unity/IL2CPP combination. LGPL-3.0, see NOTICE.md.
INTEROP="$GAME/BepInEx/core/Il2CppInterop.Runtime.dll"
if [ ! -f "$INTEROP.orig" ]; then
    cp "$INTEROP" "$INTEROP.orig"
    printf '%s\n' "BepInEx/core/Il2CppInterop.Runtime.dll.orig" >> "$MANIFEST"
fi
cp "$FILES/Il2CppInterop.Runtime.dll" "$INTEROP"
printf '%s\n' "BepInEx/core/Il2CppInterop.Runtime.dll" >> "$MANIFEST"

# ---------------------------------------------------------------- merge data
if [ "$WITH_DATA" = 1 ]; then
    mkdir -p "$GAME/Mods/RaotMerge"
    for name in "${!DATA_SHA[@]}"; do
        target="$GAME/Mods/RaotMerge/$name"
        if [ -n "$DATA_DIR" ]; then
            say "data: $name (local)"
            cp "$DATA_DIR/$name" "$target"
        else
            say "data: $name"
            curl -fL --retry 3 -o "$target" "$DATA_URL/$name"
        fi
        echo "${DATA_SHA[$name]}  $target" | sha256sum -c - >/dev/null || {
            echo "error: $name checksum mismatch" >&2; exit 1; }
        printf '%s\n' "Mods/RaotMerge/$name" >> "$MANIFEST"
    done
else
    say "skipping merge data (--no-data)"
fi

# ---------------------------------------------------------------- launcher
LAUNCHER="Play RAOT (Linux).sh"
cp "$FILES/Play RAOT (Linux).sh" "$GAME/$LAUNCHER"
chmod +x "$GAME/$LAUNCHER"
printf '%s\n' "$LAUNCHER" >> "$MANIFEST"

say "done"
echo
echo "Start the game with:  \"$GAME/$LAUNCHER\""
echo "  double-click it in your file manager, or run it from a terminal"
echo "  --gl        OpenGL backend (restores the character skins, slower)"
echo "  --vanilla   start without BepInEx"
echo
if [ "$WITH_DATA" = 1 ]; then
    echo "Static mesh merging is on. Press F8 in game for the status box."
else
    echo "Merge data not installed: static mesh merging stays off."
fi
