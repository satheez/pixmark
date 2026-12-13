using System.Drawing.Drawing2D;

namespace Pixmark;

/// <summary>
/// Covers every monitor with a frozen, dimmed picture of itself. Drag to select an area, click a window,
/// press Enter for the whole monitor under the pointer, Esc or right-click to cancel.
/// </summary>
internal sealed class SelectionForm : Form
{
    private readonly List<ScreenShot> shots;
    private readonly List<Rectangle> windows;
    private readonly Rectangle virt;
    private readonly string hint;
    private readonly bool windowOnly;
    private Point? start;
    private Point current;
    private Rectangle selection = Rectangle.Empty;
    private Rectangle hovered = Rectangle.Empty;
    private bool dragging;
    private readonly Font labelFont = new Font("Segoe UI Semibold", 10f);
    private readonly SolidBrush dim = new SolidBrush(Color.FromArgb(120, 0, 0, 0));
    private readonly SolidBrush pill = new SolidBrush(Color.FromArgb(215, 20, 20, 24));
    private readonly Pen outline = new Pen(Color.White, 1f);
    private readonly Pen accent = new Pen(Color.FromArgb(20, 184, 166), 2f);

    /// <summary>The chosen region in virtual-screen pixels, or empty if cancelled.</summary>
    public Rectangle Result { get; private set; } = Rectangle.Empty;

    private SelectionForm(List<ScreenShot> shots, List<Rectangle> windows, string hint, bool windowOnly)
    {
        this.shots = shots;
        this.windows = windows;
        this.hint = hint;
        this.windowOnly = windowOnly;
        virt = ScreenGrab.VirtualBounds(shots);

        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.Manual;
        ShowInTaskbar = false;
        TopMost = true;
        DoubleBuffered = true;
        KeyPreview = true;
        AutoScaleMode = AutoScaleMode.None;
        Cursor = Cursors.Cross;
        Bounds = virt;
        BackColor = Color.Black;
        Text = "Pixmark capture";
    }

    /// <summary>Shows the overlay and returns the region, or null if the user cancelled.</summary>
    public static Rectangle? Pick(List<ScreenShot> shots, List<Rectangle> windows, string hint, bool windowOnly)
    {
        using (var form = new SelectionForm(shots, windows, hint, windowOnly))
        {
            form.ShowDialog();
            return form.Result.IsEmpty ? (Rectangle?)null : form.Result;
        }
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        // Windows may rescale a form that spans monitors of different sizes, so set the bounds directly.
        Native.SetWindowPos(Handle, Native.HWND_TOPMOST, virt.X, virt.Y, virt.Width, virt.Height, Native.SWP_SHOWWINDOW);
        Native.SetForegroundWindow(Handle);
        Activate();
        Focus();
        Point p = Cursor.Position;
        current = new Point(p.X - virt.X, p.Y - virt.Y);
        UpdateHover();
        Invalidate();
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == Native.WM_DPICHANGED) return;   // keep the bounds we set
        base.WndProc(ref m);
    }

    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x80;   // WS_EX_TOOLWINDOW: no taskbar button, no Alt+Tab entry
            return cp;
        }
    }

    private Point ToScreen(Point local) => new Point(local.X + virt.X, local.Y + virt.Y);

    private Rectangle ToLocal(Rectangle screenRect) =>
        new Rectangle(screenRect.X - virt.X, screenRect.Y - virt.Y, screenRect.Width, screenRect.Height);

    private void UpdateHover()
    {
        Point screenPoint = ToScreen(current);
        hovered = Rectangle.Empty;
        foreach (Rectangle w in windows)
        {
            if (w.Contains(screenPoint))
            {
                hovered = Rectangle.Intersect(w, virt);
                break;
            }
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        foreach (ScreenShot s in shots)
            g.DrawImageUnscaled(s.Image, s.Bounds.X - virt.X, s.Bounds.Y - virt.Y);

        Rectangle hole = !selection.IsEmpty ? selection : (dragging ? Rectangle.Empty : ToLocal(hovered));
        Region? saved = null;
        if (!hole.IsEmpty)
        {
            saved = g.Clip;
            g.ExcludeClip(hole);
        }
        g.FillRectangle(dim, new Rectangle(0, 0, virt.Width, virt.Height));
        if (saved != null)
        {
            g.Clip = saved;
            saved.Dispose();
        }

        if (!selection.IsEmpty)
        {
            g.DrawRectangle(outline, selection.X, selection.Y, selection.Width - 1, selection.Height - 1);
            DrawPill(g, selection.Width + " × " + selection.Height, selection.X, selection.Y - 28);
        }
        else if (!hovered.IsEmpty && !dragging)
        {
            Rectangle h = ToLocal(hovered);
            g.DrawRectangle(accent, h.X, h.Y, h.Width - 1, h.Height - 1);
            DrawPill(g, h.Width + " × " + h.Height, h.X, h.Y + 6);
        }

        // The hint sits on the monitor that has the pointer.
        Rectangle home = ToLocal(MonitorAt(ToScreen(current)));
        SizeF size = g.MeasureString(hint, labelFont);
        DrawPill(g, hint, home.X + (home.Width - size.Width) / 2f, home.Y + 18);
    }

    private Rectangle MonitorAt(Point screenPoint)
    {
        foreach (ScreenShot s in shots) if (s.Bounds.Contains(screenPoint)) return s.Bounds;
        return shots[0].Bounds;
    }

    private void DrawPill(Graphics g, string text, float x, float y)
    {
        SizeF size = g.MeasureString(text, labelFont);
        float w = size.Width + 16, h = size.Height + 6;
        if (y < 2) y = 2;
        if (x < 2) x = 2;
        g.FillRectangle(pill, x, y, w, h);
        g.DrawString(text, labelFont, Brushes.White, x + 8, y + 3);
    }

    private static Rectangle Norm(Point a, Point b) =>
        Rectangle.FromLTRB(Math.Min(a.X, b.X), Math.Min(a.Y, b.Y), Math.Max(a.X, b.X), Math.Max(a.Y, b.Y));

    private void InvalidateAround(Rectangle a, Rectangle b)
    {
        Rectangle area = Rectangle.Union(a, b);
        if (area.IsEmpty) { Invalidate(); return; }
        area.Inflate(40, 40);
        Invalidate(area);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Right) { Close(); return; }
        if (e.Button != MouseButtons.Left) return;
        start = e.Location;
        dragging = false;
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        current = e.Location;
        Rectangle before = selection;
        Rectangle hoverBefore = ToLocal(hovered);
        if (start.HasValue && !windowOnly)
        {
            Point s = start.Value;
            if (dragging || Math.Abs(e.X - s.X) >= 4 || Math.Abs(e.Y - s.Y) >= 4)
            {
                dragging = true;
                selection = Norm(s, e.Location);
                selection.Intersect(new Rectangle(0, 0, virt.Width, virt.Height));
            }
        }
        else if (!start.HasValue)
        {
            UpdateHover();
        }
        InvalidateAround(Rectangle.Union(before, hoverBefore), Rectangle.Union(selection, ToLocal(hovered)));
        // The hint pill follows the pointer between monitors.
        Invalidate(new Rectangle(0, 0, virt.Width, 60));
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);
        if (e.Button != MouseButtons.Left || !start.HasValue) return;
        start = null;
        if (dragging && selection.Width >= 2 && selection.Height >= 2)
        {
            Result = new Rectangle(selection.X + virt.X, selection.Y + virt.Y, selection.Width, selection.Height);
            Close();
            return;
        }
        dragging = false;
        selection = Rectangle.Empty;
        UpdateHover();
        if (!hovered.IsEmpty)
        {
            Result = hovered;
            Close();
            return;
        }
        Invalidate();
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode == Keys.Escape)
        {
            Close();
        }
        else if (e.KeyCode == Keys.Enter && !windowOnly)
        {
            Result = MonitorAt(ToScreen(current));
            Close();
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            labelFont.Dispose();
            dim.Dispose();
            pill.Dispose();
            outline.Dispose();
            accent.Dispose();
        }
        base.Dispose(disposing);
    }
}
