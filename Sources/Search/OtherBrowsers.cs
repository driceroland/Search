using System.ComponentModel;
using System.Diagnostics;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal static class OtherBrowsers
{
    internal sealed record Destination(string Name, string Executable);

    internal static Uri? AddressFor(string? address, bool enabled, bool persistent)
    {
        if (!enabled || !persistent || !Uri.TryCreate(address, UriKind.Absolute, out var url) ||
            url.Scheme is not ("http" or "https") || url.Host.Length == 0 || url.UserInfo.Length != 0 ||
            address!.Any(char.IsControl)) return null;
        return url;
    }

    internal static IReadOnlyList<Destination> Choices(IEnumerable<Destination> destinations) =>
        destinations.Where(item => !string.IsNullOrWhiteSpace(item.Name) &&
                !string.Equals(Path.GetFileName(item.Executable), "Search.exe", StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(item.Executable, Environment.ProcessPath, StringComparison.OrdinalIgnoreCase))
            .DistinctBy(item => item.Executable, StringComparer.OrdinalIgnoreCase)
            .OrderBy(item => item.Name, StringComparer.CurrentCultureIgnoreCase).ToArray();

    // Enumerate browser registrations, not every application associated with a
    // particular site. Never run a shell command or substitute the page URL
    // into the registry command template.
    internal static IReadOnlyList<Destination> Installed()
    {
        var found = new List<Destination>();
        foreach (var hive in new[] { RegistryHive.CurrentUser, RegistryHive.LocalMachine })
        foreach (var view in new[] { RegistryView.Registry64, RegistryView.Registry32 })
        {
            try
            {
                using var root = RegistryKey.OpenBaseKey(hive, view);
                using var clients = root.OpenSubKey(@"Software\Clients\StartMenuInternet");
                if (clients == null) continue;
                foreach (var id in clients.GetSubKeyNames())
                {
                    using var client = clients.OpenSubKey(id);
                    using var schemes = client?.OpenSubKey(@"Capabilities\URLAssociations");
                    if (schemes?.GetValue("https") is not string || schemes.GetValue("http") is not string) continue;
                    using var open = client?.OpenSubKey(@"shell\open\command");
                    if (open?.GetValue(null) is not string command || Executable(command) is not { } executable ||
                        !File.Exists(executable)) continue;
                    var name = client?.GetValue(null) as string;
                    if (string.IsNullOrWhiteSpace(name) || name.StartsWith('@')) name = Path.GetFileNameWithoutExtension(executable);
                    found.Add(new(name, executable));
                }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Security.SecurityException)
            {
                // A managed installation may restrict one of the registry views.
            }
        }
        return Choices(found);
    }

    internal static string? Executable(string command)
    {
        var value = command.Trim();
        if (value.StartsWith('"'))
        {
            var end = value.IndexOf('"', 1);
            if (end < 2) return null;
            value = value[1..end];
        }
        if (value.Length < 7 || !char.IsAsciiLetter(value[0]) || value[1] != ':' || value[2] != '\\' ||
            !value.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || value.Contains('"')) return null;
        return value;
    }

    internal static ProcessStartInfo Request(Destination app, Uri address) =>
        new(app.Executable) { UseShellExecute = false, ArgumentList = { address.AbsoluteUri } };
}

internal sealed partial class BrowserWindow
{
    internal IReadOnlyList<OtherBrowsers.Destination>? TestBrowsers { get; set; }
    internal ProcessStartInfo? TestBrowserRequest { get; private set; }

    private IReadOnlyList<OtherBrowsers.Destination> Browsers() =>
        app.IsTest ? TestBrowsers ?? [] : OtherBrowsers.Installed();

    private Uri? ExternalAddress(Tab? tab, string? url) => OtherBrowsers.AddressFor(url,
        Prefs.OffersOtherBrowsers, !closed && !PrivateWindow && !Transient && tab is { Private: false });

    private void HandOff(OtherBrowsers.Destination target, Uri address)
    {
        var request = OtherBrowsers.Request(target, address);
        if (app.IsTest) { TestBrowserRequest = request; return; }
        try { Process.Start(request)?.Dispose(); }
        catch (Exception ex) when (ex is Win32Exception or InvalidOperationException or IOException)
        {
            Status("Couldn’t open " + target.Name + ".");
        }
    }

    private void AddBrowserMenu(ContextMenu menu, Tab? tab, Func<string?> currentUrl, int at)
    {
        // Bookmark menus can outlive a tab or a setting change. Resolve the
        // source and the list only when the user actually opens the menu.
        MenuItem? group = null;
        menu.Opened += (_, _) =>
        {
            if (group != null) menu.Items.Remove(group);
            var source = tab ?? Active;
            if (ExternalAddress(source, currentUrl()) is not { } address) return;
            var choices = Browsers();
            if (choices.Count == 0) return;
            group = new MenuItem { Header = "Open in Another Browser" };
            foreach (var target in choices)
            {
                var item = new MenuItem { Header = target.Name };
                item.Click += (_, _) =>
                {
                    if ((tab ?? Active) == source && browser.Space.Tabs.Contains(source!) &&
                        ExternalAddress(source, currentUrl())?.AbsoluteUri == address.AbsoluteUri)
                        HandOff(target, address);
                };
                group.Items.Add(item);
            }
            menu.Items.Insert(Math.Min(at, menu.Items.Count), group);
        };
    }

    internal void AddAddressMenu(TabPage page, CoreWebView2 core, CoreWebView2ContextMenuRequestedEventArgs args)
    {
        var target = args.ContextMenuTarget;
        if (target.IsEditable || page.Profile != CurrentProfile || page.IsDisposed) return;
        var original = page.Tab.Url;
        bool Current() => !closed && !page.IsDisposed && page.Profile == CurrentProfile &&
            page.Tab.Url == original && (page == peek || browser.Space.Panes.Contains(page.Tab.Id));

        var items = args.MenuItems;
        if (target.HasLinkUri && ExternalAddress(page.Tab, target.LinkUri) is { } link && !core.Profile.IsInPrivateModeEnabled)
        {
            var choices = Browsers();
            if (choices.Count > 0)
            {
                var group = core.Environment.CreateContextMenuItem("Open Link in Another Browser", null,
                    CoreWebView2ContextMenuItemKind.Submenu);
                foreach (var choice in choices)
                {
                    var item = core.Environment.CreateContextMenuItem(choice.Name, null, CoreWebView2ContextMenuItemKind.Command);
                    item.CustomItemSelected += (_, _) => Dispatcher.BeginInvoke(() =>
                    {
                        if (Current() && ExternalAddress(page.Tab, link.AbsoluteUri) != null) HandOff(choice, link);
                    });
                    group.Children.Add(item);
                }
                var open = TabPage.PageMenuIndex(items, "openLinkInNewWindow");
                items.Insert(open < 0 ? 0 : open + 1, group);
            }
        }
        if (!Prefs.GoToSelection || !target.HasSelection || SelectedAddress.Url(target.SelectionText) is not { } selected)
            return;
        var index = TabPage.PageMenuIndex(items, "searchWeb");
        if (index < 0)
        {
            index = TabPage.PageMenuIndex(items, target.HasLinkUri ? "copyLink" : "copy");
            if (index < 0) return;
            index++;
            if (index < items.Count && items[index].Label == "Copy Clean Link") index++;
        }
        var command = core.Environment.CreateContextMenuItem(SelectedAddress.Title(selected).Replace("&", "&&"),
            null, CoreWebView2ContextMenuItemKind.Command);
        command.CustomItemSelected += (_, _) => Dispatcher.BeginInvoke(() =>
        {
            if (!Current() || !Prefs.GoToSelection) return;
            if (page == peek) OpenTab(selected.AbsoluteUri, isPrivate: page.Tab.Private);
            else OpenPageLink(page.Tab, selected, foreground: true, controlClick: false);
        });
        items.Insert(index, command);
    }
}
