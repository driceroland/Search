namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void SharePin(Tab tab)
    {
        if (tab.Private || !browser.Space.Tabs.Contains(tab) ||
            ImportArc.Page(tab.PinHome ?? tab.Url) is not { } address)
        {
            Status("Only regular web pages can be pinned in every space.");
            return;
        }
        var home = address.AbsoluteUri;
        if (!Library.SharedPins.Any(pin => pin.Url == home))
            Library.SharedPins.Add(new(tab.Label, home));
        if (!browser.Space.Tabs.Any(other => other.SharedPinUrl == home))
        {
            tab.SetPin(false);
            tab.SharedPinUrl = home;
        }
        app.SpacesChanged();
    }

    internal void RemoveSharedPin(SpacesExport.Pin pin)
    {
        if (!Library.SharedPins.Remove(pin)) return;
        foreach (var space in SpaceRows.Concat(app.OtherSpaces(this)).Where(space => space.Profile == browser.Space.Profile))
        {
            foreach (var tab in space.Tabs.Where(tab => tab.SharedPinUrl == pin.Url).ToArray())
            {
                tab.SharedPinUrl = null;
                if (tab.LastUsed == DateTimeOffset.MinValue && space.ActiveId != tab.Id &&
                    !space.Splits.Any(split => split.Contains(tab.Id))) space.Tabs.Remove(tab);
            }
        }
        app.SpacesChanged();
    }

    internal void ShowSharedPins()
    {
        if (Library.SharedPins.Count == 0)
        {
            Status("Right-click a web tab and choose Pin in every space.");
            return;
        }
        var menu = Design.Menu(Library.SharedPins.Select<SpacesExport.Pin, (string, Action?)>(
            pin => ("Unpin " + pin.Title, () => RemoveSharedPin(pin))));
        Design.ShowMenu(settings ?? (FrameworkElement)sidebar, menu);
    }

    private Tab? SharedPage(SpacesExport.Pin pin) =>
        browser.Space.Tabs.Find(tab => !tab.Private && tab.SharedPinUrl == pin.Url);

    internal Tab OpenSharedPin(SpacesExport.Pin pin)
    {
        if (!Library.SharedPins.Contains(pin) || ImportArc.Page(pin.Url) is null)
            throw new ArgumentException("This pin is not in the current profile.", nameof(pin));
        if (SharedPage(pin) is { } existing)
        {
            Select(existing);
            return existing;
        }
        var tab = browser.Open(pin.Url);
        tab.Title = pin.Title;
        tab.SharedPinUrl = pin.Url;
        Draw();
        app.Dirty();
        return tab;
    }

    private Button SharedPinButton(SpacesExport.Pin pin)
    {
        var live = SharedPage(pin);
        var icon = MakeTabBadge(live ?? new Tab { Title = pin.Title, Url = pin.Url });
        var button = Design.Button(icon, pin.Title, () =>
        {
            if (Prefs.PinControlNewTab && Keyboard.Modifiers.HasFlag(Ctrl)) OpenTab(pin.Url);
            else OpenSharedPin(pin);
        }, live is not null && live == Active ? "Wash" : "Tile");
        button.Margin = new Thickness(1);
        button.Padding = new Thickness(4);
        button.Height = Prefs.RoomyTabs && !icons ? 38 : 32;
        if (!Prefs.ArcSidebar || top || icons) button.Width = icons ? 32 : Prefs.RoomyTabs ? 42 : 34;
        button.ContextMenu = Design.Menu([
            ("Open in new tab", () => OpenTab(pin.Url)),
            ("Rename pin", () =>
            {
                if (AskText("Rename pin", pin.Title) is not { Length: > 0 } name) return;
                var index = Library.SharedPins.IndexOf(pin);
                if (index < 0) return;
                Library.SharedPins[index] = pin with { Title = name };
                app.SpacesChanged();
            }),
            ("Unpin from every space", () => RemoveSharedPin(pin)),
            ("Close page", () => { if (SharedPage(pin) is { } page) CloseTab(page, single: true); })
        ]);
        return button;
    }

    private IEnumerable<Tab> LocalTabs()
    {
        var shared = Library.SharedPins.Select(pin => pin.Url).ToHashSet(StringComparer.Ordinal);
        return browser.Space.Tabs.Where(tab => tab.SharedPinUrl is null || !shared.Contains(tab.SharedPinUrl));
    }

    private bool SelectNumberedTab(int index)
    {
        var shared = Library.SharedPins.ElementAtOrDefault(index);
        var tab = shared is null
            ? LocalTabs().OrderByDescending(item => item.Pinned).ThenBy(item => item.PinnedAsRow)
                .ElementAtOrDefault(index - Library.SharedPins.Count)
            : SharedPage(shared);
        if (tab is not null && tab == Active && (tab.Pinned || shared is not null))
        {
            var previous = browser.Space.Tabs.Where(item => item != tab).MaxBy(item => item.LastUsed);
            if (previous is not null) Select(previous);
        }
        else if (shared is not null) OpenSharedPin(shared);
        else if (tab is not null) Select(tab);
        else return false;
        return true;
    }
}
