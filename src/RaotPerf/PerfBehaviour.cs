using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace RaotPerf;

// Per-frame driver: port of RaotPerf's MelonLoader Mod plus the RaotMerge scene hook.
public class PerfBehaviour : MonoBehaviour
{
    private const int ScalerEvery = 16;

    private bool _inMatch;
    private bool _menuOpen;
    private string _lastUpdateError;

    // CanvasScaler throttle
    private bool _throttleTried;
    private int _scalerEvery = -1;
    private int _screenW;
    private int _screenH;
    private float _screenChangedAt;

    // camera OnMouse raycasts
    private readonly Dictionary<IntPtr, int> _savedEventMasks = new Dictionary<IntPtr, int>();
    private bool _eventMasksOff;
    private bool _eventMaskWarned;
    private float _nextEventMask;

    // upload buffer
    private bool _uploadSaved;
    private bool _uploadApplied;
    private bool _origUploadPersistent;
    private int _origUploadSize;

    // FPS
    private readonly float[] _frameTimes = new float[600];
    private int _frameIndex;
    private int _frameCount;
    private float _fpsAvg;
    private float _fps1Low;
    private float _nextFpsCalc;

    // scenes
    private readonly Dictionary<int, string> _loadedScenes = new Dictionary<int, string>();
    private readonly Dictionary<string, List<Mesh>> _mergeMeshes = new Dictionary<string, List<Mesh>>();
    private readonly List<(Scene scene, float since)> _pendingMerges = new List<(Scene, float)>();

    public PerfBehaviour(IntPtr ptr) : base(ptr) { }

    private void Update()
    {
        NativeThrottle.FrameTick();
        float now = Time.unscaledTime;
        RecordFrame(now);

        if (Input.GetKeyDown(Plugin.MenuKey.Value)) _menuOpen = !_menuOpen;

        if (!_throttleTried && Plugin.CanvasScalerThrottle.Value)
        {
            _throttleTried = true;
            string error = NativeThrottle.TryHook();
            if (error != null)
                Plugin.Log.LogWarning($"CanvasScaler throttle unavailable: {error}");
        }

        UpdateScenes();

        try
        {
            bool playing = _inMatch && !Cursor.visible && Cursor.lockState == CursorLockMode.Locked;
            UpdateThrottle(now, playing);
            ApplyUploadBuffer(Plugin.LargeUploadBuffer.Value);
            if (now >= _nextEventMask)
            {
                _nextEventMask = now + 0.5f;
                ApplyCameraEventMask(Plugin.CameraMouseEventsOff.Value && playing);
            }
        }
        catch (Exception e)
        {
            // Logged once per message so a repeating error can't flood the console.
            if (_lastUpdateError != e.Message)
            {
                _lastUpdateError = e.Message;
                Plugin.Log.LogError($"Update: {e.Message}\n{e.StackTrace}");
            }
        }
    }

    private void UpdateThrottle(float now, bool playing)
    {
        if (!NativeThrottle.Hooked) return;

        if (Screen.width != _screenW || Screen.height != _screenH)
        {
            _screenW = Screen.width;
            _screenH = Screen.height;
            _screenChangedAt = now;
        }

        int every = (Plugin.CanvasScalerThrottle.Value && playing && now - _screenChangedAt > 2f) ? ScalerEvery : 0;
        if (every != _scalerEvery)
        {
            _scalerEvery = every;
            NativeThrottle.SetEvery(every);
        }
    }

    private void UpdateScenes()
    {
        int count = SceneManager.sceneCount;
        bool changed = false;

        for (int i = 0; i < count; i++)
        {
            Scene scene = SceneManager.GetSceneAt(i);
            int handle = scene.handle;
            if (_loadedScenes.ContainsKey(handle)) continue;

            string name = scene.name;
            _loadedScenes[handle] = name;
            changed = true;

            if (Plugin.MergeEnabled.Value && name != "Persistent" && name != "MainMenu")
                _pendingMerges.Add((scene, Time.unscaledTime));
        }

        _inMatch = false;
        foreach (string loaded in _loadedScenes.Values)
            if (loaded != "Persistent" && loaded != "MainMenu") { _inMatch = true; break; }

        ProcessPendingMerges();

        if (_loadedScenes.Count == count && !changed) return;

        var present = new HashSet<int>();
        for (int i = 0; i < count; i++) present.Add(SceneManager.GetSceneAt(i).handle);

        var stale = new List<int>();
        foreach (int handle in _loadedScenes.Keys)
            if (!present.Contains(handle)) stale.Add(handle);

        foreach (int handle in stale)
        {
            OnSceneUnloaded(_loadedScenes[handle]);
            _loadedScenes.Remove(handle);
        }
    }

    // A scene shows up in SceneManager.sceneCount before its objects are activated, so merging has to wait for
    // Scene.isLoaded; otherwise the renderers it looks for are not there yet.
    private void ProcessPendingMerges()
    {
        if (_pendingMerges.Count == 0) return;

        float now = Time.unscaledTime;
        for (int i = _pendingMerges.Count - 1; i >= 0; i--)
        {
            (Scene scene, float since) = _pendingMerges[i];
            if (!scene.IsValid() || !scene.isLoaded)
            {
                if (now - since > 20f) _pendingMerges.RemoveAt(i);
                continue;
            }

            _pendingMerges.RemoveAt(i);
            if (!Merge.TryApply(scene.name, out List<Mesh> meshes)) continue;
            _mergeMeshes[scene.name] = meshes;
        }
    }

    private void OnSceneUnloaded(string name)
    {
        if (!_mergeMeshes.TryGetValue(name, out List<Mesh> meshes)) return;

        foreach (Mesh mesh in meshes)
            if (mesh != null) UnityEngine.Object.Destroy(mesh);
        _mergeMeshes.Remove(name);
    }

    // Unity raycasts from every camera every frame for OnMouse events; not needed while the cursor is locked.
    private void ApplyCameraEventMask(bool off)
    {
        if (!off && !_eventMasksOff) return;

        Il2CppInterop.Runtime.InteropTypes.Arrays.Il2CppReferenceArray<Camera> cams;
        int count;
        try
        {
            cams = Camera.allCameras;
            count = cams?.Length ?? 0;
        }
        catch (Exception e)
        {
            WarnEventMask(e.Message);
            return;
        }

        for (int i = 0; i < count; i++)
        {
            try
            {
                Camera cam = cams[i];
                if (cam == null || cam.WasCollected) continue;

                if (off)
                {
                    int mask = cam.eventMask;
                    if (mask != 0)
                    {
                        _savedEventMasks[cam.Pointer] = mask;
                        cam.eventMask = 0;
                    }
                }
                else if (_savedEventMasks.TryGetValue(cam.Pointer, out int mask))
                {
                    cam.eventMask = mask;
                }
            }
            catch (Exception e)
            {
                // cameras destroyed during a map change or respawn
                WarnEventMask(e.Message);
            }
        }

        if (!off) _savedEventMasks.Clear();
        _eventMasksOff = off;
    }

    private void WarnEventMask(string message)
    {
        if (_eventMaskWarned) return;
        _eventMaskWarned = true;
        Plugin.Log.LogWarning("Camera mouse raycasts: " + message);
    }

    // With the default 4 MB buffer Unity creates and frees a temporary buffer for every larger upload.
    private void ApplyUploadBuffer(bool on)
    {
        if (!_uploadSaved)
        {
            _uploadSaved = true;
            _origUploadSize = QualitySettings.asyncUploadBufferSize;
            _origUploadPersistent = QualitySettings.asyncUploadPersistentBuffer;
        }

        if (on == _uploadApplied) return;
        _uploadApplied = on;

        QualitySettings.asyncUploadPersistentBuffer = on || _origUploadPersistent;
        QualitySettings.asyncUploadBufferSize = on ? Math.Max(_origUploadSize, 64) : _origUploadSize;
    }

    private void RecordFrame(float now)
    {
        _frameTimes[_frameIndex] = Time.unscaledDeltaTime;
        _frameIndex = (_frameIndex + 1) % _frameTimes.Length;
        if (_frameCount < _frameTimes.Length) _frameCount++;

        if (now < _nextFpsCalc || _frameCount < 10) return;
        _nextFpsCalc = now + 0.5f;

        var sorted = new float[_frameCount];
        Array.Copy(_frameTimes, sorted, _frameCount);

        float sum = 0f;
        foreach (float f in sorted) sum += f;
        _fpsAvg = _frameCount / Math.Max(sum, 1e-6f);

        Array.Sort(sorted);
        _fps1Low = 1f / Math.Max(sorted[Math.Min(sorted.Length - 1, (int)(sorted.Length * 0.99f))], 1e-6f);
    }

    private void OnGUI()
    {
        if (!_menuOpen) return;

        string scaler = !NativeThrottle.Hooked ? "unavailable" : (_scalerEvery > 0 ? $"every {ScalerEvery} frames" : "every frame (menu)");
        string text =
            $"RaotPerf {Plugin.Version}   [{Plugin.MenuKey.Value}]\n" +
            $"FPS {_fpsAvg:F0}   1% low: {_fps1Low:F0}\n" +
            $"Graphics API: {SystemInfo.graphicsDeviceType}\n" +
            $"CanvasScaler: {scaler}\n" +
            $"Camera mouse raycasts: {(_eventMasksOff ? "off" : "on")}\n" +
            $"Upload buffer: {QualitySettings.asyncUploadBufferSize} MB\n" +
            $"Mesh merging: {(Plugin.MergeEnabled.Value ? "on" : "off")}";

        GUI.Box(new Rect(20f, 20f, 380f, 180f), string.Empty);
        GUI.Label(new Rect(32f, 28f, 360f, 170f), text);
    }
}
