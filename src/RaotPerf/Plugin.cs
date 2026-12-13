using BepInEx;
using BepInEx.Configuration;
using BepInEx.Logging;
using BepInEx.Unity.IL2CPP;
using UnityEngine;

namespace RaotPerf;

// BepInEx entry point. Linux port of ReKara12/Raot-Performance-Mod (RaotPerf + RaotMerge).
[BepInPlugin(Guid, "RaotPerf", Version)]
public class Plugin : BasePlugin
{
    public const string Guid = "raot.perf";
    public const string Version = "1.0.0";

    internal static Plugin Instance;
    internal static new ManualLogSource Log;

    // RaotPerf
    internal static ConfigEntry<KeyCode> MenuKey;
    internal static ConfigEntry<bool> CanvasScalerThrottle;
    internal static ConfigEntry<bool> CameraMouseEventsOff;
    internal static ConfigEntry<bool> LargeUploadBuffer;

    // RaotMerge
    internal static ConfigEntry<bool> MergeEnabled;
    internal static ConfigEntry<string> MergeDataDir;

    public override void Load()
    {
        Instance = this;
        Log = base.Log;

        MenuKey = Config.Bind("RaotPerf", "MenuKey", KeyCode.F8, "Key for the status box (UnityEngine.KeyCode name).");
        CanvasScalerThrottle = Config.Bind("RaotPerf", "ThrottleCanvasScaler", true, "While playing, run CanvasScaler every 16th frame unless the screen size changes.");
        CameraMouseEventsOff = Config.Bind("RaotPerf", "CameraMouseEventsOff", true, "Turn off the cameras' OnMouse raycasts while playing.");
        LargeUploadBuffer = Config.Bind("RaotPerf", "LargeUploadBuffer", true, "Use a persistent 64 MB async texture upload buffer.");

        MergeEnabled = Config.Bind("RaotMerge", "Enabled", true, "Static mesh merging on.");
        MergeDataDir = Config.Bind("RaotMerge", "DataDir", "Mods/RaotMerge", "Folder with the .rmerge files, relative to the game directory.");

        AddComponent<PerfBehaviour>();
    }
}
