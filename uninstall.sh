#!/usr/bin/env bash
# Removes the RaotPerf Linux port and, if this project installed it, BepInEx.
#
# Usage: ./uninstall.sh [--game DIR] [--force]
#   --game DIR   RAoT folder (default: $RAOT_DIR, or the folder that contains this script)
#   --force      skip the confirmation prompt
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME="${RAOT_DIR:-}"
FORCE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --game) GAME="${2:?--game needs a path}"; shift 2 ;;
        --force) FORCE=1; shift ;;
        -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 1 ;;
    esac
done

[ -n "$GAME" ] || GAME="$ROOT"
GAME="$(cd "$GAME" && pwd)"
MANIFEST="$GAME/.raot-perf-installed"

if [ ! -f "$MANIFEST" ]; then
    echo "error: $GAME has no .raot-perf-installed manifest" >&2
    echo "       this uninstaller only removes installations made by install.sh" >&2
    exit 1
fi

OWNS_BEPINEX="$(sed -n 's/^#owns_bepinex=//p' "$MANIFEST" | head -1)"

if [ "$FORCE" = 0 ]; then
    echo "This removes RaotPerf from:"
    echo "  $GAME"
    if [ "$OWNS_BEPINEX" = 1 ]; then
        echo "and BepInEx as well (this project installed it)."
    else
        echo "BepInEx stays, because it was already there before the install."
    fi
    read -r -p "Continue? [y/N] " answer
    case "$answer" in y|Y) ;; *) echo "Aborted."; exit 1 ;; esac
fi

# Patched interop: put the stock file back before deleting the backup.
INTEROP="$GAME/BepInEx/core/Il2CppInterop.Runtime.dll"
if [ -f "$INTEROP.orig" ]; then
    mv -f "$INTEROP.orig" "$INTEROP"
    echo "restored BepInEx/core/Il2CppInterop.Runtime.dll"
fi

while IFS= read -r rel; do
    case "$rel" in ''|'#'*) continue ;; esac
    [ "$rel" = "BepInEx/core/Il2CppInterop.Runtime.dll.orig" ] && continue
    rm -f "$GAME/$rel"
done < "$MANIFEST"

rmdir "$GAME/Mods/RaotMerge" 2>/dev/null || true
rmdir "$GAME/Mods" 2>/dev/null || true
rmdir "$GAME/BepInEx/plugins/RaotPerf" 2>/dev/null || true

if [ "$OWNS_BEPINEX" = 1 ]; then
    rm -rf "$GAME/BepInEx" "$GAME/dotnet"
    rm -f "$GAME/run_bepinex.sh" "$GAME/libdoorstop.so" "$GAME/.doorstop_version"
fi

rm -f "$MANIFEST"
echo "Done. $GAME is back to its pre-mod state."
