#!/usr/bin/env bash
# Builds the plugin and the native throttle shim into files/.
# Usage: ./build.sh <game-dir>
#   <game-dir>  RAoT folder that already contains BepInEx (used for the managed references)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME="${1:-${RAOT_DIR:-}}"

if [ -z "$GAME" ]; then
    echo "usage: ./build.sh <game-dir>" >&2
    exit 1
fi
if [ ! -d "$GAME/BepInEx/core" ] || [ ! -d "$GAME/BepInEx/interop" ]; then
    echo "error: $GAME does not look like a BepInEx RAoT install" >&2
    echo "       (expected BepInEx/core and BepInEx/interop)" >&2
    exit 1
fi

GAME="$(cd "$GAME" && pwd)"

for tool in dotnet gcc make; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found in PATH" >&2; exit 1; }
done

echo "==> plugin"
dotnet build "$ROOT/src/RaotPerf/RaotPerf.csproj" -c Release -p:RaotDir="$GAME" -v quiet -nologo

echo "==> native"
make -C "$ROOT/src/RaotPerfNative" clean all

echo "==> copy to files/"
mkdir -p "$ROOT/files/RaotPerf"
cp "$ROOT/src/RaotPerf/bin/Release/net6.0/RaotPerf.dll" "$ROOT/files/RaotPerf/RaotPerf.dll"
cp "$ROOT/src/RaotPerfNative/RaotPerfNative.so" "$ROOT/files/RaotPerf/RaotPerfNative.so"

ls -l "$ROOT/files/RaotPerf"
