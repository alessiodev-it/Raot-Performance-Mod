# RAoT Performance Mod (Linux)

A Linux port of [ReKara12/Raot-Performance-Mod](https://github.com/ReKara12/Raot-Performance-Mod)
(**RaotPerf** + **RaotMerge**) for *Roark's Attack on Titan Fan Game* (RAoT), reworked to run
on the native Linux IL2CPP build via **BepInEx 6**, plus a handful of extra optimizations.

> **This repository contains only this README.** It documents a Linux port of the upstream
> project; the port itself lives with the local game install. It is published here so the
> upstream author can read it.

> Fan project. Not affiliated with Roark or ReKara12. Only use where modded clients are
> explicitly allowed on the server you play on.

---

## What it does

- **Static mesh merging** (RaotMerge): on the supported maps it validates and replaces the
  game's static batches with pre-merged meshes, cutting draw calls substantially
  (e.g. ForestTraining: **1808 renderers → 488**).
- **CanvasScaler throttling**: the UI scaler runs every 16th frame while you are in a match,
  instead of every frame.
- **Camera `OnMouse` raycast disabling**: Unity raycasts every camera each frame for
  `OnMouse` events; turned off while the cursor is locked in a match.
- **Persistent 64 MB async upload buffer**: avoids allocating a temporary buffer on every
  large texture upload, reducing streaming stutter.
- **F8 status overlay**: average FPS + 1% low and the active settings.
- **Launcher hardening**: forces the discrete NVIDIA GPU via PRIME render offload, Vulkan
  backend, GameMode, and a persistent shader-cache directory (no recompile stutter after
  reboots).

All features are **client-side only**.

---

## Differences from the upstream repo

Upstream is a Windows **MelonLoader** mod. This port:

- keeps the feature set and the `.rmerge` merge data from upstream;
- reimplements the whole thing as a **BepInEx 6 IL2CPP** plugin for Linux;
- adds a native shim (`RaotPerfNative.so`) for the CanvasScaler throttle, because the
  managed hook crashes on this IL2CPP build;
- skips the Windows-only raw-input/cursor-message features (no Linux equivalent);
- drops the 15→5 ms network polling tweak (3× more thread wakeups for negligible benefit);
- adds the PRIME/GameMode/cache launcher and a 60 FPS + vsync cap.

---

## Requirements

- **RAoT 2.086** (Linux build, Unity 2019.4.37f1 IL2CPP).
- A Linux distro with the NVIDIA driver and `nvidia-smi` / PRIME (the launcher targets the
  dGPU; adjust `play-raot.sh` if your setup differs).
- `gamemoderun` (optional, auto-detected).
- To *build from source*: .NET SDK 8+ and `gcc`.

---

## Installation

Place the following into the game folder (the one containing the `raot` executable):

```
BepInEx/                 # mod loader, config, plugin, patched Il2CppInterop
dotnet/                  # CoreCLR runtime bundled with BepInEx (IL2CPP)
libdoorstop.so
.doorstop_version
run_bepinex.sh
play-raot.sh
Mods/RaotMerge/          # the .rmerge data files (~194 MB)
```

The bundled `BepInEx/core/Il2CppInterop.Runtime.dll` is a **patched** 1.5.3 build (see
*Building from source*). Do not replace it with a stock DLL: stock Il2CppInterop crashes on
this Linux build at startup.

A full pre-mod game backup is recommended before installing.

---

## Usage

```bash
./play-raot.sh                  # normal launch: mods on, Vulkan, dGPU, GameMode
./play-raot.sh --gl             # OpenGL backend (see "Known issues")
./play-raot.sh --nomerge        # mods on but mesh merging off (A/B testing)
./play-raot.sh --vanilla        # plain game, no BepInEx / no mods
```

In game, press **F8** to toggle the status box.

---

## Configuration

`BepInEx/config/raot.perf.cfg`:

| Section | Key | Default | Meaning |
| --- | --- | --- | --- |
| RaotPerf | `MenuKey` | `F8` | Key to toggle the status box |
| RaotPerf | `ThrottleCanvasScaler` | `true` | Run the UI scaler every 16th frame in match |
| RaotPerf | `CameraMouseEventsOff` | `true` | Disable camera `OnMouse` raycasts in match |
| RaotPerf | `LargeUploadBuffer` | `true` | Persistent 64 MB async upload buffer |
| RaotMerge | `Enabled` | `true` | Static mesh merging |
| RaotMerge | `DataDir` | `Mods/RaotMerge` | Folder with the `.rmerge` files |

---

## Known issues / notes

- **Black character skins and menu background on Vulkan.** The game's `RealToon` shader has
  no Vulkan passes in this build (`Shader Unsupported: ... - All passes removed`), so those
  surfaces render black. Launch with `--gl` to see them. It is purely a game-build/driver
  limitation, not caused by the mods.
- The in-game FPS cap set by a plugin does **not** stick (the game overrides
  `Application.targetFrameRate`). The 60 FPS + vsync cap is set in the game's own settings
  (`persistent.json`), which the user can still change in the graphics menu.

---

## Building from source

### Plugin

```bash
cd RaotPerf
dotnet build RaotPerf.csproj -c Release
```

`RaotPerf.csproj` references `BepInEx/core` and `BepInEx/interop` via the `RaotDir`
property (default: the installed game folder).

### Native shim

```bash
gcc -shared -fPIC -O2 -o RaotPerfNative.so native/RaotPerfNative.c -ldl
```

### Patched Il2CppInterop (1.5.3)

Required changes, backported/added on top of stock 1.5.3:

- backport #301 (thunk-walk self-target guard);
- backport #290 (non-Windows `Class::GetDefaultFieldValue` resolution);
- ELF `.symtab` symbol lookup for `MetadataCache::GetTypeInfoFromTypeDefinitionIndex`
  (the upstream xref heuristic follows a PLT stub into PLT0 on this build);
- skip the `Class::GetDefaultFieldValue` hook when the symbol is absent (it otherwise
  detours a wrong address and corrupts memory at random).

---

## Testing & measurement

```bash
./test-run.sh matchA                 # records FPS (every 30 s) + GPU (every 2 s)
./test-run.sh matchB --nomerge       # same, with merging off
```

Logs land in `~/.cache/raot-fps/<label>.fps.csv` and `<label>.gpu.csv`.

A quick A/B on the `City` map showed identical average FPS (~60, CPU-bound) but a
**~8% better 1% low** with merging on — i.e. fewer frame-time spikes, not more FPS.

---

## Uninstall

```bash
./uninstall-mod.sh
```

Removes BepInEx, the mods, the loader files and restores `boot.config` and the launcher.

---

## Project layout

```
RaotPerf/
├── RaotPerf.csproj
├── src/
│   ├── Plugin.cs           # BepInEx entry point + config
│   ├── PerfBehaviour.cs    # per-frame driver (throttle, camera, buffer, overlay)
│   ├── Merge.cs            # static mesh merging (.rmerge)
│   └── NativeThrottle.cs   # bridge to the native shim
├── native/
│   ├── RaotPerfNative.c    # CanvasScaler throttle thunk
│   └── RaotPerfNative.so
└── README.md
```

`play-raot.sh`, `test-run.sh` and `uninstall-mod.sh` live in the game folder.

---

## Credits

- [ReKara12/Raot-Performance-Mod](https://github.com/ReKara12/Raot-Performance-Mod) — original mod (features and `.rmerge` data).
- [BepInEx](https://github.com/BepInEx/BepInEx) — mod loader.
- [Il2CppInterop](https://github.com/BepInEx/Il2CppInterop) — IL2CPP interop layer.
- *Roark's Attack on Titan Fan Game* — the game.

> This port was developed with the assistance of an LLM (AI assistant), which was used for
> porting, debugging and documentation.

## License

This port is provided as-is for interoperability; the merge data and feature design belong
to their original authors. See the upstream repositories for their respective licenses.

## Permission

The author of the upstream project (ReKara12) is free to read, reuse, modify and
redistribute this work (README and port) as they see fit.
