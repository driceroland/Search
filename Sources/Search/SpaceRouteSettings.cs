namespace Search.Windows;

internal sealed partial class App
{
    internal IEnumerable<Workspace> RouteChoices() =>
        windows.Where(item => !item.PrivateWindow && !item.LittlePreview && !item.IsClosed)
            .SelectMany(item => item.SpaceRows).DistinctBy(space => space.Id);

    internal bool RouteLink(Uri url, Tab? source = null, bool defer = false)
    {
        if (source?.Private == true || !Prefs.UsesSpaces || !Prefs.SendsLinksToSpaces) return false;
        var destination = SpaceRoutes.Destination(url, Prefs, RouteChoices(), outside: source == null);
        if (destination == null) return false;
        var regular = windows.Where(window => !window.PrivateWindow && !window.LittlePreview && !window.IsClosed);
        var origin = source == null ? null : regular.SelectMany(window => window.SpaceRows)
            .FirstOrDefault(space => space.Tabs.Contains(source));
        if (source != null && (origin == null || destination.Id == origin.Id)) return false;
        var choice = regular.OrderByDescending(window => window == front).ThenByDescending(window => window.IsActive)
            .SelectMany(window => window.SpaceRows.Select(space => (window, space)))
            .Where(item => item.space.Id == destination.Id)
            .OrderByDescending(item => item.space.Active == item.window.Active)
            .FirstOrDefault();
        if (choice.window == null) return false;
        if (defer) _ = Dispatcher.BeginInvoke(Open);
        else Open();
        return true;

        void Open()
        {
            if (choice.window.IsClosed || !choice.window.SpaceRows.Contains(choice.space)) return;
            var target = ShowFront(choice.window);
            if (choice.space.Active != target.Active || target.Active == null) target.ChangeSpace(choice.space);
            target.OpenTab(url.AbsoluteUri);
        }
    }
}

internal sealed partial class WpfSettings
{
    private void RoutingSettings(Func<string, bool> found)
    {
        var spaces = app.RouteChoices().ToList();
        string Name(Workspace space)
        {
            if (spaces.Select(item => item.Profile).Distinct().Count() == 1) return space.Name;
            var profile = app.Library(space.Profile).ProfileLabel ?? spaces.First(item => item.Profile == space.Profile).Name;
            return profile + " › " + space.Name;
        }
        if (found("Send links to a space air traffic control routing domain"))
        {
            Row("Send links to a space", Design.Button("Add site", "Add site routing rule", () =>
            {
                if (browser.AskText("Send a site and its subdomains to this space", "") is not { } raw) return;
                var current = spaces.FirstOrDefault(space => space.Tabs.Contains(browser.Active!));
                if (current == null || !SpaceRoutes.Set(Prefs, raw, current.Id))
                {
                    message.Text = "Enter a site such as example.com.";
                    return;
                }
                Changed();
                Render();
            }, "Tile"));
        }
        foreach (var route in Prefs.SpaceRoutes)
        {
            if (!found(route.Site + " send links to a space routing")) continue;
            var menu = spaces.Select<Workspace, (string, Action?)>(space => (Name(space), () =>
            {
                SpaceRoutes.Set(Prefs, route.Site, space.Id);
                Changed();
                Render();
            })).ToList();
            menu.Add(("", null));
            menu.Add(("Remove rule", () => { Prefs.SpaceRoutes.Remove(route); Changed(); Render(); }));
            var destination = spaces.Find(item => item.Id == route.Space);
            Row(route.Site, Picker("Route " + route.Site, destination == null ? "Unavailable space" : Name(destination), menu));
        }
        if (!found("Everything else from other apps default space routing")) return;
        var choices = spaces.Select<Workspace, (string, Action?)>(space =>
            (Name(space), () => SetOther(space.Id))).ToList();
        choices.Insert(0, ("Current space", () => SetOther(null)));
        var other = spaces.Find(space => space.Id == Prefs.SpaceForOtherLinks);
        Row("Everything else from other apps", Picker("Everything else from other apps",
            other == null ? "Current space" : Name(other), choices));

        void SetOther(Guid? value)
        {
            Prefs.SpaceForOtherLinks = value;
            Changed();
            Render();
        }
    }
}
