using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    private TidyTitles? tidyTitles;

    internal TidyTitles TabTitles => tidyTitles ??= new(
        changed: tab =>
        {
            foreach (var window in windows.ToArray()) window.RefreshTidyTitle(tab);
        },
        sleeping: tab => !windows.Any(window => window.HasAwakeTitle(tab)),
        onOwner: action =>
        {
            if (!Dispatcher.CheckAccess()) return Dispatcher.InvokeAsync(action).Task;
            action();
            return Task.CompletedTask;
        });

    internal void RefreshTidyTitles()
    {
        if (Prefs.TidiesTitles == (tidyTitles?.Enabled == true)) return;
        TabTitles.Turned(Prefs.TidiesTitles, windows.SelectMany(window => window.TidyTitleTabs()).ToArray());
    }
}

internal sealed partial class BrowserWindow
{
    private readonly ConditionalWeakTable<Tab, Tab.Tidied> shownTitleGlints = new();
    private bool tidyTitleRefreshQueued;

    internal IEnumerable<Tab> TidyTitleTabs()
    {
        foreach (var tab in SpaceRows.SelectMany(space => space.Tabs))
        {
            tab.TidyTitlePopup = WebsitePopup;
            yield return tab;
        }
    }

    internal bool HasAwakeTitle(Tab tab) => browser.Space.Tabs.Contains(tab) && !tab.Waiting && !tab.PutDown &&
        web.GetValueOrDefault(tab.Id)?.Core is { IsSuspended: false };

    internal void TidyTitlesRefresh()
    {
        app.RefreshTidyTitles();
        if (!Prefs.TidiesTitles) return;
        foreach (var tab in TidyTitleTabs()) app.TabTitles.Saw(tab);
    }

    internal void TidyTitleSaw(Tab tab)
    {
        tab.TidyTitlePopup = WebsitePopup;
        if (Prefs.TidiesTitles) app.TabTitles.Saw(tab);
    }

    internal void TidyTitleClosed(Tab tab)
    {
        if (Prefs.TidiesTitles) app.TabTitles.Closed(tab);
    }

    internal void TidyTitlesClose()
    {
        if (!Prefs.TidiesTitles) return;
        foreach (var tab in TidyTitleTabs()) app.TabTitles.Closed(tab);
    }

    internal void RefreshTidyTitle(Tab tab)
    {
        if (closed || tidyTitleRefreshQueued || !browser.Space.Tabs.Contains(tab)) return;
        tidyTitleRefreshQueued = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
        {
            tidyTitleRefreshQueued = false;
            if (closed) return;
            if (nameEditor == null && address?.IsKeyboardFocusWithin != true && findBox?.IsKeyboardFocusWithin != true &&
                overlay.Visibility != Visibility.Visible) DrawChrome();
            UpdateTitle();
        });
    }

    internal void CopyMarkdownLink(Tab? tab = null)
    {
        tab ??= peek?.Tab ?? Active;
        if (tab is null || TidyTitles.MarkdownLink(tab) is not { } link) return;
        try
        {
            Clipboard.SetText(link);
            Status("Link copied");
        }
        catch (COMException) { Status("The clipboard is busy."); }
    }

    internal void ApplyTidyGlint(TextBlock label, Tab tab)
    {
        if (tab.Tidy is not { } tidy || tab.GlintTitle != label.Text || TidyTitles.Label(tab) != label.Text ||
            shownTitleGlints.TryGetValue(tab, out var shown) && ReferenceEquals(tidy, shown)) return;
        shownTitleGlints.AddOrUpdate(tab, tidy);
        if (Prefs.InstantMotion || !SystemParameters.ClientAreaAnimation ||
            label.Foreground is not SolidColorBrush foreground) return;

        var ink = foreground.Color;
        var shift = new TranslateTransform(-.75, 0);
        var sweep = new LinearGradientBrush(new GradientStopCollection
        {
            new(ink, 0),
            new(Color.FromRgb(255, 158, 10), .12),
            new(Color.FromRgb(255, 56, 94), .25),
            new(Color.FromRgb(191, 89, 242), .38),
            new(Color.FromRgb(10, 133, 255), .51),
            new(Color.FromRgb(99, 209, 255), .64),
            new(ink, .72)
        }, new Point(0, .5), new Point(1, .5)) { RelativeTransform = shift };
        label.SetCurrentValue(TextBlock.ForegroundProperty, sweep);
        var animation = new DoubleAnimation(-.75, 1, new Duration(TimeSpan.FromSeconds(.9)))
        {
            EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut }
        };
        animation.Completed += (_, _) =>
        {
            if (ReferenceEquals(label.Foreground, sweep))
                label.SetCurrentValue(TextBlock.ForegroundProperty, foreground);
        };
        shift.BeginAnimation(TranslateTransform.XProperty, animation);
    }
}
