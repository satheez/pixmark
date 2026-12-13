using System.Text.Json;
using Microsoft.Web.WebView2.WinForms;

namespace Pixmark;

/// <summary>One editor window: a WebView2 showing web/editor.html, with the picture handed over as a temporary file.</summary>
internal sealed class EditorForm : Form
{
    private static readonly List<EditorForm> Open = new List<EditorForm>();

    private readonly WebView2 view = new WebView2();
    private readonly Bitmap? pending;
    private readonly float scale;
    private readonly string captureName = Guid.NewGuid().ToString("N") + ".bmp";
    private bool allowClose;
    private bool jsReady;
    private System.Windows.Forms.Timer? closeGuard;
    private string? savedPath;
    private readonly int width;
    private readonly int height;

    /// <summary>True for a capture that is also in Recent Captures, so closing it unedited loses nothing.</summary>
    public bool Replaceable { get; set; }
    public bool Modified { get; private set; }

    private EditorForm(Bitmap image, float scale)
    {
        pending = image;
        this.scale = scale;
        width = image.Width;
        height = image.Height;

        Text = "Pixmark: " + width + " × " + height;
        Icon = TrayApp.AppIcon;
        StartPosition = FormStartPosition.CenterScreen;
        Rectangle work = Screen.FromPoint(Cursor.Position).WorkingArea;
        int w = Math.Min(work.Width - 40, Math.Max(1000, (int)(width / scale) + 80));
        int h = Math.Min(work.Height - 40, Math.Max(640, (int)(height / scale) + 180));
        ClientSize = new Size(Math.Max(760, w), Math.Max(520, h));
        BackColor = Color.FromArgb(27, 28, 32);
        view.Dock = DockStyle.Fill;
        view.DefaultBackgroundColor = Color.FromArgb(27, 28, 32);
        Controls.Add(view);
    }

    /// <summary>Opens a picture in a new editor. The editor takes ownership of the bitmap.</summary>
    public static async void OpenNew(Bitmap image, float scale, bool replaceable)
    {
        var form = new EditorForm(image, scale);
        form.Replaceable = replaceable;
        Open.Add(form);
        try
        {
            form.Show();
            form.Activate();
            await form.StartAsync();
        }
        catch (Exception ex)
        {
            Open.Remove(form);
            form.allowClose = true;
            form.Close();
            Toast.Show("The editor could not start. Install the Microsoft Edge WebView2 Runtime. (" + ex.Message + ")", 6000);
        }
    }

    public static bool AnyUnsaved => Open.Any(f => f.Modified);

    /// <summary>Closes the windows of earlier captures that were never edited, so a new capture does not pile up on them.</summary>
    public static void CloseReplaceable()
    {
        foreach (EditorForm f in Open.Where(x => x.Replaceable && !x.Modified).ToList())
        {
            f.allowClose = true;
            f.Close();
        }
    }

    public static List<EditorForm> ShownEditors() => Open.Where(f => f.Visible).ToList();

    private async Task StartAsync()
    {
        await WebHost.InitAsync(view);
        view.CoreWebView2.WebMessageReceived += (object? sender, Microsoft.Web.WebView2.Core.CoreWebView2WebMessageReceivedEventArgs e) =>
        {
            try
            {
                using (JsonDocument doc = JsonDocument.Parse(e.WebMessageAsJson))
                    OnWebMessage(doc.RootElement);
            }
            catch (Exception ex)
            {
                Toast.Show("Editor message failed: " + ex.Message, 4000);
            }
        };
        // The picture goes to disk as an uncompressed BMP: far quicker than a PNG and read once by the page.
        Directory.CreateDirectory(WebHost.CaptureDir);
        string file = Path.Combine(WebHost.CaptureDir, captureName);
        pending!.Save(file, System.Drawing.Imaging.ImageFormat.Bmp);
        view.CoreWebView2.Navigate("https://app.pixmark/editor.html");
    }

    private void OnWebMessage(JsonElement m)
    {
        switch (WebHost.Str(m, "t"))
        {
            case "ready":
                jsReady = true;
                WebHost.Post(view, new
                {
                    t = "load",
                    url = "https://cap.pixmark/" + captureName,
                    scale = scale,
                    tool = Store.Current.LastTool,
                    width = Store.Current.StrokeWidth,
                    prefs = new { escCopies = Store.Current.EscCopies }
                });
                break;
            case "opened":
                pending?.Dispose();
                try { File.Delete(Path.Combine(WebHost.CaptureDir, captureName)); } catch (IOException) { }
                break;
            case "openFailed":
                Toast.Show("Could not open the picture in the editor.", 4000);
                allowClose = true;
                Close();
                break;
            case "modified":
                Modified = true;
                break;
            case "tool":
                Store.Current.LastTool = WebHost.Str(m, "tool");
                Store.Save();
                break;
            case "width":
                if (m.TryGetProperty("width", out JsonElement w) && w.TryGetInt32(out int widthValue))
                {
                    Store.Current.StrokeWidth = Math.Max(1, Math.Min(16, widthValue));
                    Store.Save();
                }
                break;
            case "copy":
                using (Bitmap? bmp = Export.FromDataUrl(WebHost.Str(m, "png")))
                {
                    if (bmp == null || !Export.Copy(bmp)) Toast.Show("Could not copy to the clipboard", 3000);
                }
                break;
            case "save":
                SaveFromEditor(WebHost.Str(m, "png"), WebHost.Flag(m, "as"), WebHost.Flag(m, "thenClose"));
                break;
            case "pin":
                using (Bitmap? pinImage = Export.FromDataUrl(WebHost.Str(m, "png")))
                {
                    if (pinImage != null) PinForm.Pin(new Bitmap(pinImage), scale);
                }
                break;
            case "ocr":
                using (Bitmap? ocrImage = Export.FromDataUrl(WebHost.Str(m, "png")))
                {
                    if (ocrImage != null) Ocr.CopyText(new Bitmap(ocrImage));
                }
                break;
            case "prompting":
            case "closeNow":
                closeGuard?.Stop();
                if (WebHost.Str(m, "t") == "closeNow")
                {
                    allowClose = true;
                    Close();
                }
                break;
            case "close":
                Close();
                break;
        }
    }

    private void SaveFromEditor(string dataUrl, bool saveAs, bool thenClose)
    {
        using (Bitmap? bmp = Export.FromDataUrl(dataUrl))
        {
            if (bmp == null)
            {
                WebHost.Post(view, new { t = "saveFailed", text = "Could not read the picture" });
                return;
            }
            string? path = savedPath;
            if (saveAs || path == null)
            {
                if (saveAs)
                {
                    using (var dialog = new SaveFileDialog())
                    {
                        dialog.Filter = "PNG image|*.png|JPEG image|*.jpg";
                        dialog.FilterIndex = Store.Current.SaveAsJpeg ? 2 : 1;
                        dialog.InitialDirectory = Directory.Exists(Store.Current.ResolvedSaveFolder) ? Store.Current.ResolvedSaveFolder : "";
                        dialog.FileName = Naming.Expand(Store.Current.NameTemplate, DateTime.Now);
                        dialog.OverwritePrompt = true;
                        if (dialog.ShowDialog(this) != DialogResult.OK)
                        {
                            WebHost.Post(view, new { t = "saveFailed", text = "Not saved" });
                            return;
                        }
                        path = dialog.FileName;
                    }
                }
                else
                {
                    path = SaveToFolder(bmp);
                }
            }
            if (path == null)
            {
                WebHost.Post(view, new { t = "saveFailed", text = "Could not save. Check the save folder in Settings." });
                return;
            }
            try
            {
                if (saveAs || savedPath != null) Export.Write(bmp, path, path.EndsWith(".jpg", StringComparison.OrdinalIgnoreCase));
                savedPath = path;
                WebHost.Post(view, new { t = "saved", name = Path.GetFileName(path), thenClose = thenClose });
            }
            catch (Exception ex)
            {
                WebHost.Post(view, new { t = "saveFailed", text = "Could not save: " + ex.Message });
            }
        }
    }

    private static string? SaveToFolder(Bitmap bmp) => Export.SaveToFolder(bmp);

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        base.OnFormClosing(e);
        if (allowClose || !jsReady || view.CoreWebView2 == null) return;
        // Let the page decide: it asks about unsaved edits, then answers with closeNow.
        e.Cancel = true;
        WebHost.Post(view, new { t = "beforeClose" });
        closeGuard?.Dispose();
        closeGuard = new System.Windows.Forms.Timer { Interval = 3000 };
        closeGuard.Tick += (object? s, EventArgs a) =>
        {
            // The page did not answer; do not trap the user.
            closeGuard?.Stop();
            allowClose = true;
            Close();
        };
        closeGuard.Start();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        base.OnFormClosed(e);
        closeGuard?.Dispose();
        Open.Remove(this);
        pending?.Dispose();
        try { File.Delete(Path.Combine(WebHost.CaptureDir, captureName)); } catch (IOException) { }
        view.Dispose();
        MemoryTrim.Soon();
    }
}
