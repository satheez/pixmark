namespace Pixmark;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        // One copy only. A second launch just asks the first to open Settings.
        bool first;
        using (var mutex = new Mutex(true, "Local\\dev.satheez.pixmark", out first))
        {
            if (!first)
            {
                try
                {
                    using (EventWaitHandle wake = EventWaitHandle.OpenExisting("Local\\dev.satheez.pixmark.show"))
                        wake.Set();
                }
                catch (Exception)
                {
                    // The first copy is still starting; nothing to do.
                }
                return;
            }

            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.ThreadException += (object sender, ThreadExceptionEventArgs e) =>
                Toast.Show("Something went wrong: " + e.Exception.Message, 5000);

            using (var app = new TrayApp(args.Contains("--background")))
                Application.Run(app);
        }
    }
}
