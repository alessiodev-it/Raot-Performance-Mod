using System;
using System.IO;
using System.Runtime.InteropServices;

namespace RaotPerf;

// Bridge to RaotPerfNative.so: it replaces MethodInfo::methodPointer so an engine-called method runs every Nth
// frame. The thunk stays in native code so the IL2CPP callback never crosses into the managed runtime.
internal static class NativeThrottle
{
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int ThrottleUpdateFn([MarshalAs(UnmanagedType.LPUTF8Str)] string ns,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string cls, [MarshalAs(UnmanagedType.LPUTF8Str)] string method);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void SetThrottleFn(int slot, int every);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void FrameTickFn();

    private static ThrottleUpdateFn _throttleUpdate;
    private static SetThrottleFn _setThrottle;
    private static FrameTickFn _frameTick;

    public static bool Loaded => _frameTick != null;
    public static bool Hooked => Slot >= 0;
    public static int Slot { get; private set; } = -1;

    public static string TryLoad()
    {
        if (Loaded) return null;

        string dir = Path.GetDirectoryName(typeof(NativeThrottle).Assembly.Location);
        string path = Path.Combine(dir ?? ".", "RaotPerfNative.so");
        if (!File.Exists(path)) return $"not found: {path}";

        if (!NativeLibrary.TryLoad(path, out IntPtr lib)) return $"could not load {path}";

        if (!NativeLibrary.TryGetExport(lib, "RaotPerf_ThrottleUpdate", out IntPtr p1) ||
            !NativeLibrary.TryGetExport(lib, "RaotPerf_SetThrottle", out IntPtr p2) ||
            !NativeLibrary.TryGetExport(lib, "RaotPerf_FrameTick", out IntPtr p3))
            return "RaotPerfNative.so is missing functions";

        _throttleUpdate = Marshal.GetDelegateForFunctionPointer<ThrottleUpdateFn>(p1);
        _setThrottle = Marshal.GetDelegateForFunctionPointer<SetThrottleFn>(p2);
        _frameTick = Marshal.GetDelegateForFunctionPointer<FrameTickFn>(p3);
        return null;
    }

    public static string TryHook()
    {
        if (Hooked) return null;

        string loadError = TryLoad();
        if (loadError != null) return loadError;

        try
        {
            int slot = _throttleUpdate("UnityEngine.UI", "CanvasScaler", "Canvas_preWillRenderCanvases");
            if (slot < 0)
                return slot switch
                {
                    -1 => "GameAssembly.so not found",
                    -2 => "il2cpp exports not found",
                    -3 => "CanvasScaler::Canvas_preWillRenderCanvases not found",
                    -4 => "unexpected MethodInfo layout",
                    -5 => "no free hook slot",
                    -6 => "could not unlock the MethodInfo page",
                    _ => $"error {slot}"
                };

            Slot = slot;
            return null;
        }
        catch (Exception e)
        {
            return e.Message;
        }
    }

    public static void SetEvery(int every)
    {
        if (Hooked) _setThrottle(Slot, every);
    }

    public static void FrameTick()
    {
        _frameTick?.Invoke();
    }
}
