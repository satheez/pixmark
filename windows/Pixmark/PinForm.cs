namespace Pixmark;

/// <summary>A borderless always-on-top copy of a picture. Drag to move, scroll to resize, double-click or Esc to close.</summary>
internal sealed class PinForm : Form
{
    private readonly Bitmap image;
    private Point dragFrom;
    private bool dragging;

    private PinForm(Bitmap image, float scale)
    {
        this.image = image;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        DoubleBuffered = true;
        StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.None;
        Text = "Pixmark pin";
        Rectangle area = Screen.FromPoint(Cursor.Position).WorkingArea;
        double w = image.Width / (double)scale, h = image.Height / (double)scale;
        double fit = Math.Min(1.0, Math.Min(area.Width * 0.7 / w, area.Height * 0.7 / h));
        Size = new Size(Math.Max(40, (int)(w * fit)), Math.Max(40, (int)(h * fit)));
        Location = new Point(area.X + (area.Width - Width) / 2, area.Y + (area.Height - Height) / 2);

        var menu = new ContextMenuStrip();
        menu.Items.Add("Copy", null, (object? s, EventArgs e) => Export.Copy(this.image));
        menu.Items.Add("Edit", null, (object? s, EventArgs e) => EditorForm.OpenNew(new Bitmap(this.image), scale, false));
        menu.Items.Add("Close", null, (object? s, EventArgs e) => Close());
        ContextMenuStrip = menu;
    }

    public static void Pin(Bitmap image, float scale)
    {
        new PinForm(image, scale).Show();
    }

    protected override bool ShowWithoutActivation => false;

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
        e.Graphics.DrawImage(image, ClientRectangle);
        using (var pen = new Pen(Color.FromArgb(90, 0, 0, 0)))
            e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left)
        {
            if (e.Clicks == 2) { Close(); return; }
            dragging = true;
            dragFrom = e.Location;
        }
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (dragging) Location = new Point(Left + e.X - dragFrom.X, Top + e.Y - dragFrom.Y);
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);
        dragging = false;
    }

    protected override void OnMouseWheel(MouseEventArgs e)
    {
        base.OnMouseWheel(e);
        double factor = e.Delta > 0 ? 1.06 : 1 / 1.06;
        int w = (int)Math.Min(8000, Math.Max(60, Width * factor));
        int h = (int)(w * (double)Height / Width);
        Bounds = new Rectangle(Left + (Width - w) / 2, Top + (Height - h) / 2, w, h);
        Invalidate();
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode == Keys.Escape) Close();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        base.OnFormClosed(e);
        image.Dispose();
        MemoryTrim.Soon();
    }
}
