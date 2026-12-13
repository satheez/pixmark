using System.Reflection;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace Pixmark;

/// <summary>The settings window: web/settings.html, which asks this class to change values.</summary>
internal sealed class SettingsForm : Form
{
    private static SettingsForm? instance;

    private readonly WebView2 view = new WebView2();
    private readonly TrayApp app;
    private string? firstPane;

    private SettingsForm(TrayApp app)
    {
        this.app = app;
        Text = "Pixmark Settings";
        Icon = TrayApp.AppIcon;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(820, 580);
        MinimumSize = new Size(700, 480);
        BackColor = Color.FromArgb(36, 38, 44);
        view.Dock = DockStyle.Fill;
        view.DefaultBackgroundColor = Color.FromArgb(36, 38, 44);
        Controls.Add(view);
    }

    public static async void ShowSettings(TrayApp app, string? pane = null)
    {
        if (instance != null && !instance.IsDisposed)
        {
            instance.WindowState = FormWindowState.Normal;
            instance.Activate();
            if (pane != null) WebHost.Post(instance.view, new { t = "pane", name = pane });
            return;
        }
        var form = new SettingsForm(app);
        form.firstPane = pane;
        instance = form;
        form.Show();
        try
        {
            await form.StartAsync();
        }
        catch (Exception ex)
        {
            form.Close();
            Toast.Show("Settings could not start. Install the Microsoft Edge WebView2 Runtime. (" + ex.Message + ")", 6000);
        }
    }

    private async Task StartAsync()
    {
        await WebHost.InitAsync(view);
        view.CoreWebView2.WebMessageReceived += (object? sender, CoreWebView2WebMessageReceivedEventArgs e) =>
        {
            try
            {
                using (JsonDocument doc = JsonDocument.Parse(e.WebMessageAsJson))
                    OnWebMessage(doc.RootElement);
            }
            catch (Exception ex)
            {
                Toast.Show("Settings message failed: " + ex.Message, 4000);
            }
        };
        view.CoreWebView2.Navigate("https://app.pixmark/settings.html");
    }

    private void Push()
    {
        Prefs p = Store.Current;
        p.StartWithWindows = StartupEntry.IsOn();
        string version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.0.0";
        WebHost.Post(view, new
        {
            t = "settings",
            data = new { values = p, shortcuts = p.Shortcuts, folder = p.ResolvedSaveFolder, version = version }
        });
    }

    private void OnWebMessage(JsonElement m)
    {
        Prefs p = Store.Current;
        switch (WebHost.Str(m, "t"))
        {
            case "ready":
                Push();
                if (firstPane != null) WebHost.Post(view, new { t = "pane", name = firstPane });
                break;
            case "set":
                SetValue(WebHost.Str(m, "key"), m.GetProperty("value"));
                Store.Save();
                break;
            case "setShortcut":
                ChangeShortcut(m);
                break;
            case "pauseShortcuts":
                app.PauseShortcuts();
                break;
            case "resumeShortcuts":
                app.ResumeShortcuts();
                break;
            case "resetShortcuts":
                p.Shortcuts = Prefs.DefaultShortcuts();
                Store.Save();
                app.ResumeShortcuts();
                Push();
                break;
            case "chooseFolder":
                using (var dialog = new FolderBrowserDialog())
                {
                    dialog.Description = "Where should Pixmark save pictures?";
                    dialog.SelectedPath = Directory.Exists(p.ResolvedSaveFolder) ? p.ResolvedSaveFolder : "";
                    if (dialog.ShowDialog(this) == DialogResult.OK)
                    {
                        p.SaveFolder = dialog.SelectedPath;
                        Store.Save();
                        Push();
                    }
                }
                break;
            case "openFolder":
                OpenFolder(p.ResolvedSaveFolder);
                break;
            case "openHistory":
                OpenFolder(History.Folder);
                break;
            case "clearHistory":
                if (MessageBox.Show(this, "Delete all recent captures?\n\nFiles you saved to your own folder are not affected. This cannot be undone.",
                        "Pixmark", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) == DialogResult.OK)
                {
                    History.Clear();
                    WebHost.Post(view, new { t = "toast", text = "Recent captures deleted" });
                }
                break;
        }
    }

    private static void OpenFolder(string folder)
    {
        try
        {
            Directory.CreateDirectory(folder);
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo { FileName = folder, UseShellExecute = true });
        }
        catch (Exception ex)
        {
            Toast.Show("Could not open the folder: " + ex.Message, 3000);
        }
    }

    private void SetValue(string key, JsonElement v)
    {
        Prefs p = Store.Current;
        bool on = v.ValueKind == JsonValueKind.True;
        switch (key)
        {
            case "openEditor": p.OpenEditor = on; break;
            case "replaceOld": p.ReplaceOld = on; break;
            case "escCopies": p.EscCopies = on; break;
            case "autoCopy": p.AutoCopy = on; break;
            case "autoSave": p.AutoSave = on; break;
            case "captureCursor": p.CaptureCursor = on; break;
            case "keepHistory": p.KeepHistory = on; break;
            case "keepLineBreaks": p.KeepLineBreaks = on; break;
            case "startWithWindows":
                p.StartWithWindows = on;
                StartupEntry.Set(on);
                break;
            case "nameTemplate":
                if (v.ValueKind == JsonValueKind.String) p.NameTemplate = (v.GetString() ?? "").Trim();
                break;
            case "imageFormat":
                if (v.ValueKind == JsonValueKind.String) p.ImageFormat = v.GetString() == "jpg" ? "jpg" : "png";
                break;
            case "delaySeconds":
                if (v.ValueKind == JsonValueKind.Number && v.TryGetInt32(out int seconds)) p.DelaySeconds = Math.Max(1, Math.Min(30, seconds));
                break;
        }
    }

    private void ChangeShortcut(JsonElement m)
    {
        string name = WebHost.Str(m, "action");
        CaptureAction? action = HotKeyWindow.ActionFromName(name);
        if (action == null) return;
        Prefs p = Store.Current;
        JsonElement raw = m.GetProperty("shortcut");
        ShortcutDef? def = null;
        if (raw.ValueKind == JsonValueKind.Object)
        {
            def = JsonSerializer.Deserialize<ShortcutDef>(raw.GetRawText(), Store.Json);
            if (def != null && KeyMap.ToVirtualKey(def.Key) == 0)
            {
                WebHost.Post(view, new { t = "toast", text = "That key cannot be used for a shortcut." });
                app.ResumeShortcuts();
                Push();
                return;
            }
        }
        if (def != null)
        {
            // One shortcut can only do one thing, so take it away from any other action.
            foreach (string other in p.Shortcuts.Keys.ToList())
            {
                if (other != name && def.SameAs(p.Shortcuts[other]))
                {
                    p.Shortcuts[other] = null;
                    WebHost.Post(view, new { t = "toast", text = def + " moved from another action" });
                }
            }
        }
        p.Shortcuts[name] = def;
        Store.Save();
        List<string> refused = app.ResumeShortcuts();
        if (def != null && refused.Contains(name))
        {
            WebHost.Post(view, new { t = "toast", text = def + " is already used by another program. Choose another." });
            p.Shortcuts[name] = null;
            Store.Save();
            app.ResumeShortcuts();
        }
        Push();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        base.OnFormClosed(e);
        app.ResumeShortcuts();
        view.Dispose();
        instance = null;
        MemoryTrim.Soon();
    }
}
