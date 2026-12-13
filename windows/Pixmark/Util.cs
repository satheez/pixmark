using System.Drawing.Imaging;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace Pixmark;

internal static class Naming
{
    private static readonly Regex Bad = new Regex("[\\\\/:*?\"<>|\\u0000-\\u001f]", RegexOptions.Compiled);
    private static readonly Regex Reserved = new Regex("^(con|prn|aux|nul|com[0-9]|lpt[0-9])$", RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>Expands {date}, {time} and {n}, and removes what Windows cannot use in a file name.</summary>
    public static string Expand(string? template, DateTime when, int counter = 1)
    {
        string date = when.ToString("yyyy-MM-dd");
        string time = when.ToString("HH.mm.ss");
        string name = string.IsNullOrWhiteSpace(template) ? "Pixmark {date} {time}" : template;
        name = name.Replace("{date}", date).Replace("{time}", time).Replace("{n}", counter.ToString());
        name = Bad.Replace(name, "-").Trim().TrimEnd('.', ' ');
        if (name.Length == 0) name = "Pixmark " + date;
        if (Reserved.IsMatch(name)) name = "_" + name;
        return name.Length > 120 ? name.Substring(0, 120) : name;
    }

    public static string FreePath(string folder, string name, string extension)
    {
        string path = Path.Combine(folder, name + "." + extension);
        int n = 2;
        while (File.Exists(path))
        {
            path = Path.Combine(folder, name + " " + n + "." + extension);
            n++;
        }
        return path;
    }
}

internal static class Export
{
    /// <summary>Decodes "data:image/png;base64,..." sent by the editor.</summary>
    public static Bitmap? FromDataUrl(string dataUrl)
    {
        int comma = dataUrl.IndexOf(',');
        if (comma < 0) return null;
        try
        {
            byte[] bytes = Convert.FromBase64String(dataUrl.Substring(comma + 1));
            using (var stream = new MemoryStream(bytes))
            using (var decoded = new Bitmap(stream))
            {
                // Copy so the stream can go away.
                return new Bitmap(decoded);
            }
        }
        catch (Exception)
        {
            return null;
        }
    }

    public static bool Copy(Bitmap image)
    {
        try
        {
            Clipboard.SetImage(image);
            return true;
        }
        catch (Exception)
        {
            return false;
        }
    }

    public static void Write(Bitmap image, string path, bool jpeg)
    {
        if (!jpeg)
        {
            image.Save(path, ImageFormat.Png);
            return;
        }
        ImageCodecInfo? codec = ImageCodecInfo.GetImageEncoders().FirstOrDefault(c => c.FormatID == ImageFormat.Jpeg.Guid);
        if (codec == null)
        {
            image.Save(path, ImageFormat.Jpeg);
            return;
        }
        using (var flat = new Bitmap(image.Width, image.Height, PixelFormat.Format24bppRgb))
        using (Graphics g = Graphics.FromImage(flat))
        using (var parameters = new EncoderParameters(1))
        {
            g.Clear(Color.White);
            g.DrawImage(image, 0, 0, image.Width, image.Height);
            parameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 92L);
            flat.Save(path, codec, parameters);
        }
    }

    /// <summary>Saves into the configured folder with the configured name. Returns the path, or null on failure.</summary>
    public static string? SaveToFolder(Bitmap image)
    {
        Prefs prefs = Store.Current;
        try
        {
            string folder = prefs.ResolvedSaveFolder;
            Directory.CreateDirectory(folder);
            string path = Naming.FreePath(folder, Naming.Expand(prefs.NameTemplate, DateTime.Now), prefs.Extension);
            Write(image, path, prefs.SaveAsJpeg);
            return path;
        }
        catch (Exception)
        {
            return null;
        }
    }
}

internal static class StartupEntry
{
    private const string RunKey = "Software\\Microsoft\\Windows\\CurrentVersion\\Run";

    public static void Set(bool on)
    {
        try
        {
            using (RegistryKey? key = Registry.CurrentUser.OpenSubKey(RunKey, true))
            {
                if (key == null) return;
                if (on) key.SetValue("Pixmark", "\"" + Environment.ProcessPath + "\"");
                else key.DeleteValue("Pixmark", false);
            }
        }
        catch (Exception)
        {
            // Not fatal; the switch simply does not take effect.
        }
    }

    public static bool IsOn()
    {
        try
        {
            using (RegistryKey? key = Registry.CurrentUser.OpenSubKey(RunKey, false))
                return key?.GetValue("Pixmark") != null;
        }
        catch (Exception)
        {
            return false;
        }
    }
}

internal static class MemoryTrim
{
    private static System.Threading.Timer? timer;

    /// <summary>Collects garbage and hands unused pages back to Windows a moment after a window closes.</summary>
    public static void Soon()
    {
        timer?.Dispose();
        timer = new System.Threading.Timer(_ =>
        {
            GC.Collect(2, GCCollectionMode.Forced, true, true);
            GC.WaitForPendingFinalizers();
            Native.SetProcessWorkingSetSize(System.Diagnostics.Process.GetCurrentProcess().Handle, new IntPtr(-1), new IntPtr(-1));
        }, null, 1500, System.Threading.Timeout.Infinite);
    }
}

internal static class KeyMap
{
    /// <summary>Maps a key name from the settings page ("A", "F8", "PrtSc", "Space"…) to a virtual-key code.</summary>
    public static uint ToVirtualKey(string key)
    {
        if (string.IsNullOrEmpty(key)) return 0;
        if (key.Length == 1)
        {
            char c = char.ToUpperInvariant(key[0]);
            if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) return c;
            switch (c)
            {
                case ';': return 0xBA;
                case '=': return 0xBB;
                case ',': return 0xBC;
                case '-': return 0xBD;
                case '.': return 0xBE;
                case '/': return 0xBF;
                case '`': return 0xC0;
                case '[': return 0xDB;
                case '\\': return 0xDC;
                case ']': return 0xDD;
                case '\'': return 0xDE;
                default: return 0;
            }
        }
        if (key.Length >= 2 && key[0] == 'F' && int.TryParse(key.AsSpan(1), out int f) && f >= 1 && f <= 24) return (uint)(0x70 + f - 1);
        switch (key)
        {
            case "PrtSc": return 0x2C;
            case "Space": return 0x20;
            case "Esc": return 0x1B;
            case "Enter": return 0x0D;
            case "Tab": return 0x09;
            case "Up": return 0x26;
            case "Down": return 0x28;
            case "Left": return 0x25;
            case "Right": return 0x27;
            case "Home": return 0x24;
            case "End": return 0x23;
            case "PageUp": return 0x21;
            case "PageDown": return 0x22;
            case "Insert": return 0x2D;
            case "Delete": return 0x2E;
            default: return 0;
        }
    }
}
