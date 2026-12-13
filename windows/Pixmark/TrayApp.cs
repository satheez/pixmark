using System.Drawing.Imaging;

namespace Pixmark;

/// <summary>The tray icon, the global shortcuts, and the capture flow that ties everything together.</summary>
internal sealed class TrayApp : ApplicationContext
{
    public static readonly Icon AppIcon = LoadIcon();

    private readonly NotifyIcon tray;
    private readonly HotKeyWindow hotkeys;
    private readonly EventWaitHandle wake;
    private readonly SynchronizationContext ui;
    private readonly ContextMenuStrip menu = new ContextMenuStrip();
    private readonly ToolStripMenuItem recentItem = new ToolStripMenuItem("Recent captures");
    private bool busy;
    private bool paused;

    private static Icon LoadIcon()
    {
        try
        {
            Icon? icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath ?? "");
            if (icon != null) return icon;
        }
        catch (Exception)
        {
            // Fall through to the stock icon.
        }
        return SystemIcons.Application;
    }

    public TrayApp(bool background)
    {
        ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        hotkeys = new HotKeyWindow(OnHotKey);

        tray = new NotifyIcon
        {
            Icon = AppIcon,
            Text = "Pixmark",
            ContextMenuStrip = menu,
            Visible = true
        };
        tray.MouseClick += (object? s, MouseEventArgs e) =>
        {
            if (e.Button == MouseButtons.Left) Start(CaptureAction.Area);
        };
        menu.Opening += (object? s, System.ComponentModel.CancelEventArgs e) => BuildMenu();
        BuildMenu();

        // A second launch of the program wakes this copy, which opens Settings.
        wake = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\dev.satheez.pixmark.show");
        ThreadPool.RegisterWaitForSingleObject(wake, (object? state, bool timedOut) =>
            ui.Post(_ => SettingsForm.ShowSettings(this), null), null, -1, false);

        List<string> refused = hotkeys.RegisterAll(Store.Current);
        if (refused.Count > 0)
            Toast.Show("Some shortcuts are used by another program: " + string.Join(", ", refused) + ". Change them in Settings.", 6000);

        if (!Store.Current.Welcomed)
        {
            Store.Current.Welcomed = true;
            Store.Save();
            ShortcutDef? area = Store.Current.Shortcuts.GetValueOrDefault("area");
            tray.ShowBalloonTip(5000, "Pixmark is ready",
                (area != null ? "Press " + area.ToString().Replace("+", " + ") + " to capture an area, or " : "") +
                "click the tray icon.", ToolTipIcon.None);
        }
        else if (!background)
        {
            // Started by hand: show where the app lives.
            tray.ShowBalloonTip(2500, "Pixmark", "Pixmark is in the tray. Click the icon to capture.", ToolTipIcon.None);
        }
    }

    // ----- Menu -----

    private static string ShortcutText(CaptureAction action)
    {
        ShortcutDef? s = Store.Current.Shortcuts.GetValueOrDefault(HotKeyWindow.NameOf(action));
        return s == null ? "" : s.ToString().Replace("+", " + ");
    }

    private ToolStripMenuItem Item(string text, CaptureAction action)
    {
        var item = new ToolStripMenuItem(text) { ShortcutKeyDisplayString = ShortcutText(action) };
        item.Click += (object? s, EventArgs e) => Start(action);
        return item;
    }

    private void BuildMenu()
    {
        menu.Items.Clear();
        menu.Items.Add(Item("Capture area", CaptureAction.Area));
        menu.Items.Add(Item("Capture full screen", CaptureAction.Fullscreen));
        menu.Items.Add(Item("Capture a window", CaptureAction.Window));
        menu.Items.Add(Item("Repeat last area", CaptureAction.Repeat));
        menu.Items.Add(Item("Delayed capture (" + Store.Current.DelaySeconds + " s)", CaptureAction.Delayed));
        menu.Items.Add(Item("Copy text from screen", CaptureAction.Ocr));
        menu.Items.Add(new ToolStripSeparator());

        recentItem.DropDownItems.Clear();
        List<string> recent = History.Recent();
        if (recent.Count == 0)
        {
            recentItem.DropDownItems.Add(new ToolStripMenuItem("No recent captures") { Enabled = false });
        }
        else
        {
            foreach (string path in recent.Take(10))
            {
                string file = path;
                var entry = new ToolStripMenuItem(History.Title(path));
                entry.Click += (object? s, EventArgs e) =>
                {
                    Bitmap? bmp = History.Load(file);
                    if (bmp != null) EditorForm.OpenNew(bmp, Native.ScaleAt(Cursor.Position), false);
                };
                recentItem.DropDownItems.Add(entry);
            }
            recentItem.DropDownItems.Add(new ToolStripSeparator());
            var show = new ToolStripMenuItem("Show folder");
            show.Click += (object? s, EventArgs e) => OpenFolder(History.Folder);
            recentItem.DropDownItems.Add(show);
        }
        menu.Items.Add(recentItem);

        var saved = new ToolStripMenuItem("Open save folder");
        saved.Click += (object? s, EventArgs e) => OpenFolder(Store.Current.ResolvedSaveFolder);
        menu.Items.Add(saved);
        var settings = new ToolStripMenuItem("Settings…");
        settings.Click += (object? s, EventArgs e) => SettingsForm.ShowSettings(this);
        menu.Items.Add(settings);
        menu.Items.Add(new ToolStripSeparator());
        var quit = new ToolStripMenuItem("Quit Pixmark");
        quit.Click += (object? s, EventArgs e) => Quit();
        menu.Items.Add(quit);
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

    private void Quit()
    {
        if (EditorForm.AnyUnsaved)
        {
            DialogResult answer = MessageBox.Show("Some pictures have edits that were not copied or saved. Quit anyway?",
                "Pixmark", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
            if (answer != DialogResult.OK) return;
        }
        ExitThread();
    }

    // ----- Shortcuts -----

    private void OnHotKey(CaptureAction action)
    {
        if (!paused) Start(action);
    }

    /// <summary>Stops reacting to shortcuts while the settings page records a new one.</summary>
    public void PauseShortcuts()
    {
        paused = true;
        hotkeys.UnregisterAll();
    }

    /// <summary>Registers the saved shortcuts again and returns the names of any that another program holds.</summary>
    public List<string> ResumeShortcuts()
    {
        paused = false;
        return hotkeys.RegisterAll(Store.Current);
    }

    // ----- Capture -----

    private async void Start(CaptureAction action)
    {
        if (busy) return;
        busy = true;
        try
        {
            await Run(action);
        }
        catch (Exception ex)
        {
            Toast.Show("Capture failed: " + ex.Message, 5000);
        }
        finally
        {
            busy = false;
            MemoryTrim.Soon();
        }
    }

    private async Task Run(CaptureAction action)
    {
        switch (action)
        {
            case CaptureAction.Area:
                await CaptureArea(false, false, "Drag to select  ·  Click a window  ·  Enter for the whole screen  ·  Esc to cancel");
                break;
            case CaptureAction.Ocr:
                await CaptureArea(true, false, "Drag around the text or QR code to copy it  ·  Esc to cancel");
                break;
            case CaptureAction.Window:
                await CaptureArea(false, true, "Click a window to capture it  ·  Esc to cancel");
                break;
            case CaptureAction.Fullscreen:
                await CaptureScreen();
                break;
            case CaptureAction.Repeat:
                await RepeatArea();
                break;
            case CaptureAction.Delayed:
                for (int left = Store.Current.DelaySeconds; left > 0; left--)
                {
                    Toast.Show("Capturing in " + left + "…", 1100);
                    await Task.Delay(1000);
                }
                Toast.Dismiss();
                await Task.Delay(150);
                await CaptureArea(false, false, "Drag to select  ·  Click a window  ·  Enter for the whole screen  ·  Esc to cancel");
                break;
        }
    }

    /// <summary>Hides our own editors so they are not in the picture, and brings them back afterwards.</summary>
    private static async Task<List<EditorForm>> HideEditors()
    {
        List<EditorForm> hidden = EditorForm.ShownEditors();
        foreach (EditorForm f in hidden) f.Hide();
        Toast.Dismiss();
        // Give Windows time to stop drawing them.
        await Task.Delay(hidden.Count > 0 ? 180 : 60);
        return hidden;
    }

    private static void RestoreEditors(List<EditorForm> hidden)
    {
        foreach (EditorForm f in hidden)
        {
            if (!f.IsDisposed) f.Show();
        }
    }

    private async Task CaptureArea(bool ocr, bool windowOnly, string hint)
    {
        List<EditorForm> hidden = await HideEditors();
        List<ScreenShot> shots = ScreenGrab.GrabAll(Store.Current.CaptureCursor && !ocr);
        Bitmap? picture = null;
        float scale = 1f;
        Rectangle region = Rectangle.Empty;
        try
        {
            Rectangle? chosen = SelectionForm.Pick(shots, WindowList.Visible(), hint, windowOnly);
            if (chosen.HasValue)
            {
                region = chosen.Value;
                picture = ScreenGrab.Crop(shots, region);
                scale = Native.ScaleAt(new Point(region.X + region.Width / 2, region.Y + region.Height / 2));
            }
        }
        finally
        {
            // The monitor pictures can be hundreds of MB; free them before anything else opens.
            foreach (ScreenShot s in shots) s.Dispose();
            shots.Clear();
        }

        if (picture == null)
        {
            RestoreEditors(hidden);
            return;
        }

        if (ocr)
        {
            RestoreEditors(hidden);
            Ocr.CopyText(picture);
            return;
        }

        Store.Current.LastArea = new int[] { region.X, region.Y, region.Width, region.Height };
        Store.Save();
        if (Store.Current.OpenEditor && Store.Current.ReplaceOld) EditorForm.CloseReplaceable();
        RestoreEditors(hidden);
        Deliver(picture, scale);
    }

    private async Task CaptureScreen()
    {
        List<EditorForm> hidden = await HideEditors();
        Rectangle bounds = Screen.FromPoint(Cursor.Position).Bounds;
        Bitmap picture = ScreenGrab.Grab(bounds, Store.Current.CaptureCursor);
        float scale = Native.ScaleAt(new Point(bounds.X + bounds.Width / 2, bounds.Y + bounds.Height / 2));
        if (Store.Current.OpenEditor && Store.Current.ReplaceOld) EditorForm.CloseReplaceable();
        RestoreEditors(hidden);
        Deliver(picture, scale);
    }

    private async Task RepeatArea()
    {
        int[]? a = Store.Current.LastArea;
        if (a == null || a.Length != 4 || a[2] < 2 || a[3] < 2)
        {
            Toast.Show("Capture an area first");
            return;
        }
        var rect = new Rectangle(a[0], a[1], a[2], a[3]);
        if (!Screen.AllScreens.Any(s => s.Bounds.IntersectsWith(rect)))
        {
            Toast.Show("That area is no longer on a screen. Capture a new one.", 3000);
            return;
        }
        List<EditorForm> hidden = await HideEditors();
        Bitmap picture = ScreenGrab.Grab(rect, Store.Current.CaptureCursor);
        float scale = Native.ScaleAt(new Point(rect.X + rect.Width / 2, rect.Y + rect.Height / 2));
        if (Store.Current.OpenEditor && Store.Current.ReplaceOld) EditorForm.CloseReplaceable();
        RestoreEditors(hidden);
        Deliver(picture, scale);
    }

    /// <summary>Handles a new picture: history, clipboard, save, and the editor. Takes ownership of the bitmap.</summary>
    private void Deliver(Bitmap picture, float scale)
    {
        Prefs p = Store.Current;
        History.Add(picture);
        var messages = new List<string>();
        if (p.AutoCopy || (!p.OpenEditor && !p.AutoSave))
        {
            if (Export.Copy(picture)) messages.Add("Copied");
        }
        if (p.AutoSave)
        {
            string? path = Export.SaveToFolder(picture);
            if (path != null)
            {
                messages.Add("Saved " + Path.GetFileName(path));
            }
            else
            {
                // Keep the picture reachable and leave the error on screen.
                Export.Copy(picture);
                messages.Clear();
                Toast.Show("Could not save. Check the save folder in Settings. The picture was copied instead.", 4000);
            }
        }
        if (p.OpenEditor)
        {
            EditorForm.OpenNew(picture, scale, p.KeepHistory);
        }
        else
        {
            picture.Dispose();
            if (messages.Count > 0) Toast.Show(string.Join(" · ", messages));
        }
    }

    protected override void ExitThreadCore()
    {
        tray.Visible = false;
        tray.Dispose();
        hotkeys.Dispose();
        wake.Dispose();
        base.ExitThreadCore();
    }
}
