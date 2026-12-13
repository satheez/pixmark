using System.Text.Json;
using System.Text.Json.Serialization;

namespace Pixmark;

internal sealed class ShortcutDef
{
    public bool Ctrl { get; set; }
    public bool Alt { get; set; }
    public bool Shift { get; set; }
    public bool Win { get; set; }
    public string Key { get; set; } = "";

    public bool SameAs(ShortcutDef? other) =>
        other != null && other.Ctrl == Ctrl && other.Alt == Alt && other.Shift == Shift && other.Win == Win &&
        string.Equals(other.Key, Key, StringComparison.OrdinalIgnoreCase);

    public override string ToString()
    {
        var parts = new List<string>();
        if (Ctrl) parts.Add("Ctrl");
        if (Alt) parts.Add("Alt");
        if (Shift) parts.Add("Shift");
        if (Win) parts.Add("Win");
        parts.Add(Key);
        return string.Join("+", parts);
    }
}

internal enum CaptureAction { Area, Fullscreen, Window, Repeat, Delayed, Ocr }

internal sealed class Prefs
{
    public bool OpenEditor { get; set; } = true;
    public bool ReplaceOld { get; set; } = true;
    public bool EscCopies { get; set; }
    public bool AutoCopy { get; set; }
    public bool AutoSave { get; set; }
    public bool CaptureCursor { get; set; }
    public bool KeepHistory { get; set; } = true;
    public bool KeepLineBreaks { get; set; }
    public bool StartWithWindows { get; set; }
    public string SaveFolder { get; set; } = "";
    public string NameTemplate { get; set; } = "Pixmark {date} {time}";
    public string ImageFormat { get; set; } = "png";
    public int DelaySeconds { get; set; } = 3;
    public string LastTool { get; set; } = "arrow";
    public int StrokeWidth { get; set; } = 4;
    public int[]? LastArea { get; set; }
    public bool Welcomed { get; set; }
    public Dictionary<string, ShortcutDef?> Shortcuts { get; set; } = DefaultShortcuts();

    public static Dictionary<string, ShortcutDef?> DefaultShortcuts()
    {
        return new Dictionary<string, ShortcutDef?>
        {
            ["area"] = new ShortcutDef { Ctrl = true, Alt = true, Key = "A" },
            ["fullscreen"] = new ShortcutDef { Ctrl = true, Alt = true, Key = "F" },
            ["window"] = new ShortcutDef { Ctrl = true, Alt = true, Key = "W" },
            ["repeat"] = new ShortcutDef { Ctrl = true, Alt = true, Key = "R" },
            ["delayed"] = new ShortcutDef { Ctrl = true, Alt = true, Key = "D" },
            ["ocr"] = new ShortcutDef { Ctrl = true, Alt = true, Key = "T" }
        };
    }

    [JsonIgnore]
    public string ResolvedSaveFolder =>
        string.IsNullOrWhiteSpace(SaveFolder)
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Pixmark")
            : SaveFolder;

    [JsonIgnore]
    public bool SaveAsJpeg => string.Equals(ImageFormat, "jpg", StringComparison.OrdinalIgnoreCase);

    [JsonIgnore]
    public string Extension => SaveAsJpeg ? "jpg" : "png";
}

/// <summary>Settings kept as one small JSON file in %APPDATA%\Pixmark.</summary>
internal static class Store
{
    public static readonly JsonSerializerOptions Json = new JsonSerializerOptions
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        WriteIndented = true
    };

    public static string Folder =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Pixmark");

    public static string LocalFolder =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Pixmark");

    private static string FilePath => Path.Combine(Folder, "settings.json");

    public static Prefs Current { get; private set; } = Load();

    private static Prefs Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                Prefs? loaded = JsonSerializer.Deserialize<Prefs>(File.ReadAllText(FilePath), Json);
                if (loaded != null)
                {
                    // Fill in actions that an older file did not know about.
                    foreach (KeyValuePair<string, ShortcutDef?> d in Prefs.DefaultShortcuts())
                        if (!loaded.Shortcuts.ContainsKey(d.Key)) loaded.Shortcuts[d.Key] = d.Value;
                    return loaded;
                }
            }
        }
        catch (Exception)
        {
            // A damaged file is replaced by the defaults rather than stopping the app.
        }
        return new Prefs();
    }

    public static void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            string temp = FilePath + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(Current, Json));
            File.Move(temp, FilePath, true);
        }
        catch (Exception)
        {
            // Settings are a convenience; a locked file must not crash a capture.
        }
    }
}
