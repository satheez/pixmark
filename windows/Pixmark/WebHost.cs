using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace Pixmark;

/// <summary>Shared setup for the two WebView2 windows (editor and settings).</summary>
internal static class WebHost
{
    private static Task<CoreWebView2Environment>? environment;

    public static string WebDir => Path.Combine(AppContext.BaseDirectory, "web");
    public static string CaptureDir => Path.Combine(Path.GetTempPath(), "Pixmark", "cap");
    private static string UserData => Path.Combine(Store.LocalFolder, "WebView2");

    private static Task<CoreWebView2Environment> Environment_()
    {
        if (environment == null)
        {
            var options = new CoreWebView2EnvironmentOptions
            {
                // One renderer and no background services keep the browser's memory small.
                AdditionalBrowserArguments = "--renderer-process-limit=1 --disable-background-networking --disable-sync --disable-features=Translate,msEdgeShopping,msEdgeRewards"
            };
            environment = CoreWebView2Environment.CreateAsync(null, UserData, options);
        }
        return environment;
    }

    /// <summary>Starts the browser for a view, maps the app's virtual host names and locks the page down.</summary>
    public static async Task InitAsync(WebView2 view)
    {
        CoreWebView2Environment env;
        try
        {
            env = await Environment_();
        }
        catch (Exception)
        {
            environment = null;   // let the next window try again
            throw;
        }
        await view.EnsureCoreWebView2Async(env);
        CoreWebView2 core = view.CoreWebView2;
        Directory.CreateDirectory(CaptureDir);
        core.SetVirtualHostNameToFolderMapping("app.pixmark", WebDir, CoreWebView2HostResourceAccessKind.Allow);
        core.SetVirtualHostNameToFolderMapping("cap.pixmark", CaptureDir, CoreWebView2HostResourceAccessKind.Allow);

        CoreWebView2Settings s = core.Settings;
        s.AreDefaultContextMenusEnabled = false;
        s.AreDevToolsEnabled = false;
        s.AreBrowserAcceleratorKeysEnabled = false;
        s.IsStatusBarEnabled = false;
        s.IsZoomControlEnabled = false;
        s.IsBuiltInErrorPageEnabled = false;
        s.IsPasswordAutosaveEnabled = false;
        s.IsGeneralAutofillEnabled = false;
        s.IsSwipeNavigationEnabled = false;

        // Nothing but the app's own pages may load, and nothing may open a new window.
        core.NavigationStarting += (object? sender, CoreWebView2NavigationStartingEventArgs e) =>
        {
            if (!e.Uri.StartsWith("https://app.pixmark/", StringComparison.Ordinal)) e.Cancel = true;
        };
        core.NewWindowRequested += (object? sender, CoreWebView2NewWindowRequestedEventArgs e) => { e.Handled = true; };
        core.PermissionRequested += (object? sender, CoreWebView2PermissionRequestedEventArgs e) =>
        {
            e.State = CoreWebView2PermissionState.Deny;
        };
    }

    public static void Post(WebView2 view, object message)
    {
        if (view.CoreWebView2 == null) return;
        view.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(message, Store.Json));
    }

    public static string Str(JsonElement root, string name)
    {
        JsonElement v;
        if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String)
            return v.GetString() ?? "";
        return "";
    }

    public static bool Flag(JsonElement root, string name)
    {
        JsonElement v;
        if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty(name, out v))
            return v.ValueKind == JsonValueKind.True;
        return false;
    }
}
