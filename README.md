# RaotPerf for Linux

A Linux port of [ReKara12/Raot-Performance-Mod](https://github.com/ReKara12/Raot-Performance-Mod)
(**RaotPerf** + **RaotMerge**) for *Roark's Attack on Titan Fan Game* (RAoT).

Upstream is a Windows **MelonLoader** mod. This port runs on the native Linux IL2CPP build
with **BepInEx 6**, and keeps the same feature set with the same merge data.

Everything is client-side: no server, no netcode change, nothing sent to other players.

---

## What it does

| Feature | What it changes |
|---|---|
| **Static mesh merging** | On the supported maps, the static batches the game draws in 1808 separate renderers are replaced by pre-merged meshes (ForestTraining: 1808 -> 488). Fewer draw calls, less CPU time per frame. |
| **CanvasScaler throttling** | The UI scaler runs every 16th frame during a match instead of every frame, and goes back to full rate when the window size changes. |
| **Camera `OnMouse` raycasts off** | Unity raycasts from every camera every frame for `OnMouse` messages. Turned off while the cursor is locked in a match. |
| **Persistent upload buffer** | Uses a 64 MB persistent async upload buffer, so large texture uploads stop allocating and freeing a temporary buffer each time. |
| **F8 overlay** | Average FPS, 1% low, graphics API and which optimizations are active. |

## Differences from the upstream mod

- **Loader**: MelonLoader 0.5.7 -> BepInEx 6.0.0-be.793 (IL2CPP). BepInEx needs a patched
  `Il2CppInterop.Runtime.dll` on this Unity build; the patch is in `src/patches/` and the
  built file is in `files/` (LGPL-3.0, see [NOTICE.md](NOTICE.md)).
- **FPS cap removed**: upstream's `FpsCap` had no effect, because the game sets
  `Application.targetFrameRate` itself. Use vsync (or the in-game options) instead.
- **Network tweak removed**: upstream also halves the netcode `updateTime`. It only causes
  more thread wakeups for no measurable gain, so it is not ported.
- **Launcher**: the game is started on the discrete GPU (PRIME render offload) with
  GameMode, Vulkan by default, and a persistent shader-cache directory.
- **Merge data is not bundled**: `install.sh` downloads it from upstream at a pinned
  commit and verifies the checksums. Nothing derived from the game is re-hosted here.

## Requirements

To play (no .NET runtime needed, BepInEx brings its own):

- Linux x86-64, glibc 2.31 or newer, `libstdc++6`, `libgcc-s1`
- Vulkan: `libvulkan1` plus a working driver (NVIDIA proprietary, or Mesa for AMD/Intel)
- X11 or Wayland
- Optional: `gamemoderun` (GameMode), `nvidia-smi`, `prime-run`

To build from source, additionally:

- .NET SDK 6.0 or newer (built with 8.0.428), `gcc`, `make`
- a RAoT folder with BepInEx already installed (used for the managed references)

## Install

```sh
git clone https://github.com/alessiodev-it/Raot-Performance-Mod.git raot-perf
cd raot-perf
./install.sh --game "/path/to/RAoT"
```

The script downloads BepInEx `6.0.0-be.793`, checks its SHA-256, unpacks it, installs the
mod and the patched interop, then fetches the merge data from upstream (about 194 MB) and
verifies every file.

Then start the game with the launcher that was copied into the game folder:

```
"Play RAOT (Linux).sh"
```

Double-click it in your file manager, or run it from a terminal. On GNOME the first
double-click of a `.sh` may need *Preferences -> Executable Text Files -> Run*; the file
is already executable.

Options:

```sh
./install.sh --game DIR --data DIR    # use local .rmerge files instead of downloading
./install.sh --game DIR --no-data     # no merge data, static mesh merging stays off
./install.sh --game DIR --force       # reinstall over an existing BepInEx
```

`--game` defaults to `$RAOT_DIR`, or to the folder that contains `install.sh` if you copy
the repository into the game folder.

### Uninstall

```sh
./uninstall.sh --game "/path/to/RAoT"
```

It removes exactly what `install.sh` created (tracked in `.raot-perf-installed`), restores
the stock `Il2CppInterop.Runtime.dll`, and removes BepInEx too if this project installed it.

### Optional: 60 FPS cap

The game stores its own settings in `~/.config/unity3d/RoarkInc/raot/persistent.json`.
For a stable 60 FPS with vsync:

```json
"graphics_vsync": true,
"graphics_max_framerate": 60
```

The in-game options menu can change it back at any time.

## Merge data

`Mods/RaotMerge/*.rmerge` is a precomputed list of which static renderers to replace and
the merged geometry for each map. It is not generated at runtime: the game's static
batches have `m_IsReadable = false`, so their vertex data only exists in VRAM and cannot
be read back by a mod.

The files are downloaded from upstream (`ReKara12/Raot-Performance-Mod`, commit `57aa85a`)
and checked against pinned SHA-256 hashes. If a file does not match, or if a map's
renderers do not match the data, merging is skipped for that map and the map is left
untouched.

A map is only merged when **every** listed renderer matches, so after a game update the
worst case is that merging simply stops working; nothing breaks.

## Performance

Measured on the City map, laptop with an i7-8565U and a GeForce MX150, at the lowest
in-game quality with vsync at 60:

| | average FPS | 1% low (median) |
|---|---|---|
| merging on | ~60 | 41.7 |
| merging off | ~60 | 38.6 |

The game is CPU-bound here (GPU at about 40% SM utilization), so the frame cap hides the
average gain; what improves is frame pacing, about +8% on the 1% low. Numbers from
upstream (Windows, different hardware) are not directly comparable.

## Known limitations

- **Black character skins on Vulkan.** The game's `RealToon` shader has no Vulkan variant
  (`Shader Unsupported ... All passes removed`). Start with `--gl` to get the skins back,
  at the cost of the Vulkan performance.
- **Linux x86-64 only.** This is a port, not a replacement for the Windows mod.
- **Pinned versions.** BepInEx `be.793` and the patched Il2CppInterop are required;
  a different BepInEx build may not start.
- **No merge data for new maps.** Only the five maps upstream provides are covered.
- **Rare startup crash of the loader.** BepInEx 6 IL2CPP occasionally segfaults at the
  moment the preloader hands control back to Unity, about one launch in ten on the test
  machine, with or without this mod loaded. The launcher retries once automatically when
  the game dies within 45 seconds with a signal.

## Configuration

Press **F8** in game for the status overlay.

Settings live in `BepInEx/config/raot.perf.cfg`:

| Key | Default | Meaning |
|---|---|---|
| `MenuKey` | `F8` | Key for the overlay |
| `ThrottleCanvasScaler` | `true` | Run the UI scaler every 16th frame in a match |
| `CameraMouseEventsOff` | `true` | Disable camera `OnMouse` raycasts in a match |
| `LargeUploadBuffer` | `true` | 64 MB persistent async upload buffer |
| `Enabled` (RaotMerge) | `true` | Static mesh merging |
| `DataDir` (RaotMerge) | `Mods/RaotMerge` | Merge data folder, relative to the game |

## Build from source

```sh
./build.sh "/path/to/RAoT"     # writes files/RaotPerf/*.dll and *.so
```

The patched interop is not rebuilt by that script. To rebuild it, apply
`src/patches/il2cppinterop-1.5.3-linux.patch` on Il2CppInterop `dbda1cb` (v1.5.3) and
build `Il2CppInterop.Runtime`.

## Credits

- **ReKara12** for the original mod, the merge data and the feature design.
- **BepInEx** and **Il2CppInterop** for the loader and the interop layer.
- Built with AI assistance (DeepSeek models through the OpenCode agent); all changes
  were reviewed and tested on real hardware.

## License

[Unlicense](LICENSE): public domain, do whatever you want.

Exception: `src/patches/` and `files/Il2CppInterop.Runtime.dll` are derivative works of
Il2CppInterop and remain **LGPL-3.0**. The merge data belongs to the upstream project and
is downloaded, not redistributed. See [NOTICE.md](NOTICE.md).

Not affiliated with the RAoT developers or with ReKara12. Only use modded clients where
the server you play on allows them.
