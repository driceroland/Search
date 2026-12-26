namespace Search.Windows;

internal sealed partial class App
{
    internal BrowserWindow OpenLittle(string url, string profile)
    {
        var tab = new Tab { Url = url };
        var space = new Workspace { Tabs = [tab], ActiveId = tab.Id, Profile = profile };
        var window = OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id }, show: false);
        window.PrepareLittle();
        return ShowFront(window);
    }

    internal IEnumerable<(BrowserWindow Window, Tab Tab)> VisibleTabs(string? profile = null, bool includeSmall = false)
    {
        foreach (var window in windows.AsEnumerable().Reverse().OrderByDescending(item => item == front))
        {
            if (window.IsClosed || window.PrivateWindow || window.WebsitePopup || window.LittlePreview && !includeSmall ||
                profile != null && window.CurrentProfile != profile) continue;
            foreach (var tab in window.CurrentTabs.Where(tab => !tab.Private && tab.Url != Address.Blank)
                .OrderByDescending(tab => tab.LastUsed))
                yield return (window, tab);
        }
    }

    internal bool GoToExistingPage(string url, string? profile = null, bool includeSmall = false)
    {
        foreach (var (window, tab) in VisibleTabs(profile, includeSmall))
        {
            if (tab.Url.TrimEnd('/') != url.TrimEnd('/')) continue;
            ShowFront(window);
            window.Select(tab);
            return true;
        }
        return false;
    }
}

internal sealed partial class BrowserWindow
{
    internal bool LittlePreview { get; private set; }
    internal IEnumerable<Tab> CurrentTabs => browser.Space.Tabs;

    internal static Rect LittlePlacement(Rect area, LittleFrame? prior)
    {
        if (prior is { Width: >= 420, Height: >= 320 } && double.IsFinite(prior.Left) && double.IsFinite(prior.Top) &&
            double.IsFinite(prior.Width) && double.IsFinite(prior.Height))
        {
            var kept = new Rect(prior.Left, prior.Top, prior.Width, prior.Height);
            if (area.Contains(kept)) return kept;
        }
        var width = Math.Max(0, Math.Min(900, area.Width - 48));
        var height = Math.Max(0, Math.Min(640, area.Height - 48));
        return new Rect(area.Right - 24 - width, area.Top + Math.Ceiling((area.Height - height) / 3), width, height);
    }

    internal void PrepareLittle()
    {
        little = LittlePreview = true;
        WindowStartupLocation = WindowStartupLocation.Manual;
        MinWidth = 420;
        MinHeight = 320;
        var placement = LittlePlacement(SystemParameters.WorkArea, Prefs.LastLittleFrame);
        Left = placement.Left;
        Top = placement.Top;
        Width = placement.Width;
        Height = placement.Height;
        Topmost = true;
        LocationChanged += (_, _) => SaveFrame();
        SizeChanged += (_, _) => SaveFrame();
        Closing += (_, _) => SaveFrame();

        void SaveFrame()
        {
            if (!IsLoaded || WindowState != WindowState.Normal || fullScreen || !LittlePreview ||
                !double.IsFinite(Left) || !double.IsFinite(Top) || ActualWidth < MinWidth || ActualHeight < MinHeight) return;
            Prefs.LastLittleFrame = new LittleFrame(Left, Top, ActualWidth, ActualHeight);
            app.Dirty();
        }
    }

    internal void KeepLittlePage()
    {
        if (!LittlePreview || Active is not { } current || !ConfirmDocuments()) return;
        if (ChosenLinkSpace is Guid selected && Uri.TryCreate(current.Url, UriKind.Absolute, out var link) &&
            link.Scheme is "http" or "https" && app.OpenChosenLink(link, selected, little: false))
        {
            CloseRequested();
            return;
        }
        var main = app.RegularWindow(CurrentProfile);
        if (!app.GoToExistingPage(current.Url, CurrentProfile))
            main.OpenTab(current.Url, current.Private);
        CloseRequested();
    }
}
