using Microsoft.Win32;

namespace Search.Windows;

internal static class DefaultBrowser
{
    private const string ApplicationName = "Search Browser";
    private const string Protocol = "SearchBrowser.URL";
    private const string Document = "SearchBrowser.HTML";
    private const string RegisteredPath = @"Software\Clients\StartMenuInternet\SearchBrowser";

    internal static void OpenPicker()
    {
        var executable = Environment.ProcessPath ?? throw new InvalidOperationException("Search couldn't locate its executable.");
        if (!string.Equals(Path.GetFileName(executable), "Search.exe", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Launch Search.exe to register it as a browser.");

        using var key = Registry.CurrentUser.CreateSubKey(RegisteredPath);
        key.SetValue("", ApplicationName);
        using var capability = key.CreateSubKey("Capabilities");
        capability.SetValue("ApplicationName", ApplicationName);
        capability.SetValue("ApplicationDescription", "Search is a browser for Windows.");
        capability.SetValue("ApplicationIcon", $"\"{executable}\",0");
        using var urls = capability.CreateSubKey("URLAssociations");
        urls.SetValue("http", Protocol);
        urls.SetValue("https", Protocol);
        using var files = capability.CreateSubKey("FileAssociations");
        files.SetValue(".htm", Document);
        files.SetValue(".html", Document);
        WriteClass(Protocol, "Search URL", executable, isProtocol: true);
        WriteClass(Document, "Search HTML document", executable, isProtocol: false);

        using var registered = Registry.CurrentUser.CreateSubKey(@"Software\RegisteredApplications");
        registered.SetValue(ApplicationName, RegisteredPath + @"\Capabilities");
        App.OpenSystem("ms-settings:defaultapps?registeredAppUser=" + Uri.EscapeDataString(ApplicationName));
    }

    private static void WriteClass(string id, string label, string executable, bool isProtocol)
    {
        using var key = Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + id);
        key.SetValue("", label);
        if (isProtocol) key.SetValue("URL Protocol", "");
        using var icon = key.CreateSubKey("DefaultIcon");
        icon.SetValue("", $"\"{executable}\",0");
        using var command = key.CreateSubKey(@"shell\open\command");
        command.SetValue("", $"\"{executable}\" \"%1\"");
    }
}
