namespace Pixmark;

/// <summary>A short message near the top of the screen that never takes the keyboard focus.</summary>
internal sealed class Toast : Form
{
    private static Toast? current;
    private readonly string message;
    private readonly Font font = new Font("Segoe UI Semibold", 11f);
    private readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();

    private Toast(string message, int milliseconds)
    {
        this.message = message.Replace("\r", " ").Replace("\n", " ");
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        TopMost = true;
        AutoScaleMode = AutoScaleMode.None;
        BackColor = Color.FromArgb(28, 28, 32);
        DoubleBuffered = true;
        Size textSize = TextRenderer.MeasureText(this.message, font);
        Rectangle area = Screen.FromPoint(Cursor.Position).WorkingArea;
        int w = Math.Min(textSize.Width + 40, area.Width - 80);
        Bounds = new Rectangle(area.X + (area.Width - w) / 2, area.Y + 48, w, textSize.Height + 22);
        timer.Interval = Math.Max(800, milliseconds);
        timer.Tick += (object? s, EventArgs e) => Close();
    }

    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x80 | 0x08000000 | 0x20;   // tool window, no activate, click-through
            return cp;
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        TextRenderer.DrawText(e.Graphics, message, font, ClientRectangle, Color.White,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        timer.Start();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        base.OnFormClosed(e);
        timer.Dispose();
        font.Dispose();
        if (current == this) current = null;
    }

    public static void Show(string message, int milliseconds = 1800)
    {
        Dismiss();
        var toast = new Toast(message, milliseconds);
        current = toast;
        toast.Show();
    }

    public static void Dismiss()
    {
        if (current != null && !current.IsDisposed) current.Close();
        current = null;
    }
}
