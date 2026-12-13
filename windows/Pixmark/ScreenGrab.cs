using System.Drawing.Imaging;

namespace Pixmark;

/// <summary>One monitor's picture. Bounds are in virtual-screen pixels.</summary>
internal sealed class ScreenShot : IDisposable
{
    public Rectangle Bounds;
    public Bitmap Image = null!;
    public float Scale = 1f;

    public void Dispose()
    {
        Image?.Dispose();
    }
}

internal static class ScreenGrab
{
    public static Bitmap Grab(Rectangle area, bool withCursor)
    {
        var bmp = new Bitmap(area.Width, area.Height, PixelFormat.Format24bppRgb);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            // CaptureBlt includes layered (see-through) windows, which a plain copy leaves out.
            g.CopyFromScreen(area.Location, Point.Empty, area.Size, CopyPixelOperation.SourceCopy | CopyPixelOperation.CaptureBlt);
            if (withCursor) DrawCursor(g, area);
        }
        return bmp;
    }

    public static List<ScreenShot> GrabAll(bool withCursor)
    {
        var shots = new List<ScreenShot>();
        foreach (Screen screen in Screen.AllScreens)
        {
            Rectangle b = screen.Bounds;
            shots.Add(new ScreenShot
            {
                Bounds = b,
                Image = Grab(b, withCursor),
                Scale = Native.ScaleAt(new Point(b.X + b.Width / 2, b.Y + b.Height / 2))
            });
        }
        return shots;
    }

    /// <summary>The union of all monitors.</summary>
    public static Rectangle VirtualBounds(IEnumerable<ScreenShot> shots)
    {
        Rectangle all = Rectangle.Empty;
        foreach (ScreenShot s in shots) all = all.IsEmpty ? s.Bounds : Rectangle.Union(all, s.Bounds);
        return all;
    }

    /// <summary>Copies a region out of the monitor pictures into a new bitmap that owns its pixels.</summary>
    public static Bitmap Crop(IEnumerable<ScreenShot> shots, Rectangle region)
    {
        var result = new Bitmap(region.Width, region.Height, PixelFormat.Format24bppRgb);
        using (Graphics g = Graphics.FromImage(result))
        {
            g.Clear(Color.Black);
            foreach (ScreenShot s in shots)
            {
                Rectangle inter = Rectangle.Intersect(s.Bounds, region);
                if (inter.IsEmpty) continue;
                var dest = new Rectangle(inter.X - region.X, inter.Y - region.Y, inter.Width, inter.Height);
                var src = new Rectangle(inter.X - s.Bounds.X, inter.Y - s.Bounds.Y, inter.Width, inter.Height);
                g.DrawImage(s.Image, dest, src, GraphicsUnit.Pixel);
            }
        }
        return result;
    }

    private static void DrawCursor(Graphics g, Rectangle area)
    {
        var info = new Native.CURSORINFO { cbSize = System.Runtime.InteropServices.Marshal.SizeOf(typeof(Native.CURSORINFO)) };
        if (!Native.GetCursorInfo(ref info) || (info.flags & 1) == 0 || info.hCursor == IntPtr.Zero) return;
        Native.ICONINFO icon;
        int hotX = 0, hotY = 0;
        if (Native.GetIconInfo(info.hCursor, out icon))
        {
            hotX = icon.xHotspot;
            hotY = icon.yHotspot;
            if (icon.hbmMask != IntPtr.Zero) Native.DeleteObject(icon.hbmMask);
            if (icon.hbmColor != IntPtr.Zero) Native.DeleteObject(icon.hbmColor);
        }
        int x = info.ptScreenPos.X - hotX - area.X;
        int y = info.ptScreenPos.Y - hotY - area.Y;
        IntPtr hdc = g.GetHdc();
        try
        {
            Native.DrawIconEx(hdc, x, y, info.hCursor, 0, 0, 0, IntPtr.Zero, 3);
        }
        finally
        {
            g.ReleaseHdc(hdc);
        }
    }
}

/// <summary>The visible top-level windows, front to back, for "click a window to capture it".</summary>
internal static class WindowList
{
    public static List<Rectangle> Visible()
    {
        var list = new List<Rectangle>();
        uint self = (uint)Environment.ProcessId;
        var name = new System.Text.StringBuilder(64);
        Native.EnumWindows((hWnd, lParam) =>
        {
            if (!Native.IsWindowVisible(hWnd) || Native.IsIconic(hWnd)) return true;
            uint pid;
            Native.GetWindowThreadProcessId(hWnd, out pid);
            if (pid == self) return true;
            int cloaked;
            if (Native.DwmGetWindowAttribute(hWnd, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
            if ((Native.GetWindowLong(hWnd, -20) & 0x80) != 0) return true;   // tool windows such as tray pop-ups
            name.Clear();
            Native.GetClassName(hWnd, name, name.Capacity);
            string cls = name.ToString();
            if (cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd") return true;
            Native.RECT r;
            if (Native.DwmGetWindowAttribute(hWnd, 9, out r, System.Runtime.InteropServices.Marshal.SizeOf(typeof(Native.RECT))) != 0)
                Native.GetWindowRect(hWnd, out r);
            Rectangle rect = r.ToRectangle();
            if (rect.Width >= 24 && rect.Height >= 24) list.Add(rect);
            return true;
        }, IntPtr.Zero);
        return list;
    }
}
