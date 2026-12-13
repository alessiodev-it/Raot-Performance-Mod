#!/usr/bin/env bash
# Launch RAoT with BepInEx and the RaotPerf mods.
# Usage: "$0" [--gl] [--vanilla] [extra game arguments]
#   --gl       OpenGL backend (fallback: restores the character skins, which the
#              game's RealToon shader cannot render on Vulkan)
#   --vanilla  start the plain game, without BepInEx
set -euo pipefail

GAME_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$GAME_DIR"

BACKEND=vulkan
USE_BEPINEX=1
ARGS=()
for arg in "$@"; do
    case "$arg" in
        --gl) BACKEND=gl ;;
        --vulkan) BACKEND=vulkan ;;
        --vanilla) USE_BEPINEX=0 ;;
        *) ARGS+=("$arg") ;;
    esac
done

# PRIME render offload: Mesa picks the integrated GPU by default, these force the NVIDIA one.
export __NV_PRIME_RENDER_OFFLOAD=1
export __GLX_VENDOR_LIBRARY_NAME=nvidia
export __VK_LAYER_NV_optimus=NVIDIA_only

# OpenGL tuning, harmless when the Vulkan backend is used.
export __GL_THREADED_OPTIMIZATIONS=1
export __GL_MaxFramesAllowed=1
export __GL_SYNC_TO_VBLANK=0
export __GL_SHADER_DISK_CACHE=1
export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1

# Unity keeps its shader/PSO caches under $TMPDIR, which is wiped on boot; a persistent
# directory avoids recompiling everything after every reboot.
export TMPDIR="$HOME/.cache/raot-tmp"
mkdir -p "$TMPDIR"

[ "$BACKEND" = vulkan ] && ARGS+=(-force-vulkan)

if [ "$USE_BEPINEX" = 1 ] && [ -x ./run_bepinex.sh ] && [ -d ./BepInEx ]; then
    LAUNCH=(./run_bepinex.sh ./raot)
else
    LAUNCH=(./raot)
fi

if command -v gamemoderun >/dev/null 2>&1; then
    LAUNCH=(gamemoderun "${LAUNCH[@]}")
fi

attempt=1
while :; do
    start=$SECONDS
    set +e
    "${LAUNCH[@]}" "${ARGS[@]}"
    rc=$?
    set -e
    elapsed=$((SECONDS - start))

    # BepInEx 6 IL2CPP sometimes segfaults at the moment the preloader hands control back to
    # Unity (a few seconds in, roughly one launch in ten on this build). One silent retry is
    # enough to hide it; a crash later in the session is reported as usual.
    if [ "$attempt" -eq 1 ] && [ "$rc" -ge 128 ] && [ "$elapsed" -lt 45 ]; then
        echo "RAoT exited with signal $((rc - 128)) during startup; starting it once more." >&2
        attempt=2
        continue
    fi
    exit "$rc"
done
