# Il2CppInterop patch

`il2cppinterop-1.5.3-linux.patch` is the difference between
[BepInEx/Il2CppInterop](https://github.com/BepInEx/Il2CppInterop) v1.5.3
(commit `dbda1cb353b0f4253345dc45136d170b9e50a5a0`) and the build shipped in `files/`.

Apply and build:

```sh
git clone https://github.com/BepInEx/Il2CppInterop.git
cd Il2CppInterop
git checkout dbda1cb353b0f4253345dc45136d170b9e50a5a0
git apply /path/to/il2cppinterop-1.5.3-linux.patch
dotnet build Il2CppInterop.Runtime/Il2CppInterop.Runtime.csproj -c Release
```

Why the patch is needed, in short:

1. the game's `GameAssembly.so` has no usable dynamic symbol table for the few il2cpp
   entry points BepInEx looks up, so `ElfSymbols.cs` falls back to `.symtab`;
2. `Class::GetFieldDefaultValue` is not exported by this build; hooking it aborts startup,
   so it is skipped when the symbol is missing;
3. `MetadataCache::GetTypeInfoFromTypeDefinitionIndex` needs a bounds guard;
4. `Class::Init` is not found by the x64 signature scan, and the fallback substitute
   (`il2cpp_class_has_references`) does not initialize anything: injected classes stay
   half-set up and the game segfaults at random a few seconds after startup. The real
   `il2cpp::vm::Runtime::ClassInit` is read from `.symtab` instead;
5. `InjectorHelpers.cs` carries the matching small fixes.

The patched library stays **LGPL-3.0**, like upstream. See `NOTICE.md`.
