using System.Drawing.Imaging;

namespace Pixmark;

/// <summary>The last 20 captures, kept as PNG files so they can be reopened from the tray menu.</summary>
internal static class History
{
    private const int Limit = 20;

    public static string Folder => Path.Combine(Store.LocalFolder, "History");

    public static List<string> Recent()
    {
        try
        {
            if (!Directory.Exists(Folder)) return new List<string>();
            return Directory.GetFiles(Folder, "*.png").OrderByDescending(f => f, StringComparer.Ordinal).ToList();
        }
        catch (IOException)
        {
            return new List<string>();
        }
    }

    public static string Title(string path)
    {
        string stem = Path.GetFileNameWithoutExtension(path);
        DateTime when;
        if (DateTime.TryParseExact(stem, "yyyy-MM-dd HH.mm.ss.fff", System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.None, out when))
        {
            string day = when.Date == DateTime.Today ? "Today" : when.Date == DateTime.Today.AddDays(-1) ? "Yesterday" : when.ToString("d MMM");
            return day + " at " + when.ToString("h:mm:ss tt");
        }
        return stem;
    }

    /// <summary>Saves a copy on a background thread so the capture is not delayed.</summary>
    public static void Add(Bitmap image)
    {
        if (!Store.Current.KeepHistory) return;
        Bitmap copy = new Bitmap(image);
        string name = DateTime.Now.ToString("yyyy-MM-dd HH.mm.ss.fff");
        Task.Run(() =>
        {
            try
            {
                Directory.CreateDirectory(Folder);
                copy.Save(Path.Combine(Folder, name + ".png"), ImageFormat.Png);
                foreach (string old in Recent().Skip(Limit)) File.Delete(old);
            }
            catch (Exception)
            {
                // History is a convenience only.
            }
            finally
            {
                copy.Dispose();
            }
        });
    }

    public static Bitmap? Load(string path)
    {
        try
        {
            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (var loaded = new Bitmap(stream))
                return new Bitmap(loaded);
        }
        catch (Exception)
        {
            return null;
        }
    }

    public static void Clear()
    {
        foreach (string f in Recent())
        {
            try { File.Delete(f); } catch (IOException) { }
        }
    }
}
