# Third-party software and provenance

This project is a Linux port of
[ReKara12/Raot-Performance-Mod](https://github.com/ReKara12/Raot-Performance-Mod)
(**RaotPerf** + **RaotMerge**) for *Roark's Attack on Titan Fan Game* (RAoT).

## What comes from upstream

- The feature set and its behaviour: static mesh merging, CanvasScaler throttling,
  the camera `OnMouse` raycast switch, the persistent async upload buffer, the F8 overlay.
- The `.rmerge` merge data format and the merge data itself.
- Several source files are direct ports of upstream code (`Merge.cs`, parts of
  `PerfBehaviour.cs`, `RaotPerfNative.c`) with the MelonLoader APIs replaced by
  BepInEx/Il2CppInterop equivalents.

Upstream has **no license file**, so its contents are "all rights reserved". This
repository therefore does **not** redistribute any upstream file:

- the `.rmerge` files are downloaded by `install.sh` from upstream at the pinned commit
  `57aa85a`, not re-hosted here;
- no upstream binary, script or asset is included.

If you are the upstream author and want this port handled differently, open an issue.

## Il2CppInterop (LGPL-3.0)

`files/Il2CppInterop.Runtime.dll` is a **modified** build of
[BepInEx/Il2CppInterop](https://github.com/BepInEx/Il2CppInterop) v1.5.3, base commit
`dbda1cb353b0f4253345dc45136d170b9e50a5a0`.

The stock library crashes on this Unity 2019.4.37 IL2CPP build; the changes are:

- ELF `.symtab` fallback when the dynamic symbol table is stripped (`ElfSymbols.cs`);
- skip the `Class::GetFieldDefaultValue` hook when the symbol is absent;
- guard `MetadataCache::GetTypeInfoFromTypeDefinitionIndex` against missing metadata;
- resolve `il2cpp::vm::Runtime::ClassInit` from the symbol table instead of falling back to
  `il2cpp_class_has_references` (the wrong substitute leaves injected classes
  half-initialized and the game crashes at random);
- small fixes in `InjectorHelpers.cs`.

The corresponding source is available as
`src/patches/il2cppinterop-1.5.3-linux.patch` against the commit above. The patched
binary and that patch are distributed under the **LGPL-3.0**, like the upstream library.
They are **not** covered by this project's Unlicense.

## BepInEx (LGPL-2.1)

BepInEx 6 IL2CPP `6.0.0-be.793` is downloaded by `install.sh` from the official builds
server and is not bundled here. See <https://github.com/BepInEx/BepInEx>.

## Game assets

No RAoT asset, executable or data file is included. The `.rmerge` files are derived from
the game's meshes and are only usable with a legitimate copy of the game.

RAoT is the property of its developers. This project is not affiliated with or endorsed
by them, nor by ReKara12.
