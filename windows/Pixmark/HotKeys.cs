namespace Pixmark;

/// <summary>A hidden window that receives WM_HOTKEY for the capture shortcuts.</summary>
internal sealed class HotKeyWindow : NativeWindow, IDisposable
{
    private readonly Dictionary<int, CaptureAction> byId = new Dictionary<int, CaptureAction>();
    private readonly Action<CaptureAction> pressed;

    public HotKeyWindow(Action<CaptureAction> pressed)
    {
        this.pressed = pressed;
        CreateHandle(new CreateParams());
    }

    private static int IdFor(CaptureAction action) => 100 + (int)action;

    public static CaptureAction? ActionFromName(string name)
    {
        switch (name)
        {
            case "area": return CaptureAction.Area;
            case "fullscreen": return CaptureAction.Fullscreen;
            case "window": return CaptureAction.Window;
            case "repeat": return CaptureAction.Repeat;
            case "delayed": return CaptureAction.Delayed;
            case "ocr": return CaptureAction.Ocr;
            default: return null;
        }
    }

    public static string NameOf(CaptureAction action) => action.ToString().ToLowerInvariant();

    /// <summary>Registers one shortcut. Returns false when another program already owns it.</summary>
    public bool Register(CaptureAction action, ShortcutDef? shortcut)
    {
        Unregister(action);
        if (shortcut == null) return true;
        uint vk = KeyMap.ToVirtualKey(shortcut.Key);
        if (vk == 0) return false;
        uint mods = Native.MOD_NOREPEAT;
        if (shortcut.Ctrl) mods |= Native.MOD_CONTROL;
        if (shortcut.Alt) mods |= Native.MOD_ALT;
        if (shortcut.Shift) mods |= Native.MOD_SHIFT;
        if (shortcut.Win) mods |= Native.MOD_WIN;
        int id = IdFor(action);
        if (!Native.RegisterHotKey(Handle, id, mods, vk)) return false;
        byId[id] = action;
        return true;
    }

    public void Unregister(CaptureAction action)
    {
        int id = IdFor(action);
        if (byId.Remove(id)) Native.UnregisterHotKey(Handle, id);
    }

    public void UnregisterAll()
    {
        foreach (int id in byId.Keys.ToList()) Native.UnregisterHotKey(Handle, id);
        byId.Clear();
    }

    /// <summary>Registers every saved shortcut and returns the names of those that were refused.</summary>
    public List<string> RegisterAll(Prefs prefs)
    {
        UnregisterAll();
        var failed = new List<string>();
        foreach (KeyValuePair<string, ShortcutDef?> pair in prefs.Shortcuts)
        {
            CaptureAction? action = ActionFromName(pair.Key);
            if (action == null || pair.Value == null) continue;
            if (!Register(action.Value, pair.Value)) failed.Add(pair.Key);
        }
        return failed;
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == Native.WM_HOTKEY)
        {
            CaptureAction action;
            if (byId.TryGetValue(m.WParam.ToInt32(), out action)) pressed(action);
            return;
        }
        base.WndProc(ref m);
    }

    public void Dispose()
    {
        UnregisterAll();
        DestroyHandle();
    }
}
