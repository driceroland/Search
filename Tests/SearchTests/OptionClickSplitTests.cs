namespace Search.Windows;

internal static partial class SmokeTest
{
    // Tests/option_click_split.py, with Alt and Ctrl as the Windows modifiers.
    private static async Task ExerciseAltClick(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.AltClickSplits, prefs.PeekLinks, prefs.PeekModifier);
        Check(!new Preferences().AltClickSplits && new Preferences().PeekModifier == LinkPeekKey.Shift,
            "The release defaults are Shift-click for a peek and no Alt-click splits.");
        prefs.AltClickSplits = false;
        prefs.PeekLinks = true;
        prefs.PeekModifier = LinkPeekKey.Shift;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var first = new Tab { Url = origin + "/initial" };
        var space = new Workspace { Tabs = [first], Profile = profile, ActiveId = first.Id };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });

        async Task Click(TabPage page, string path, int modifiers)
        {
            await Idle(window, token);
            await page.Execute($$"""
                (() => {
                  const link = document.createElement('a');
                  link.style.cssText = 'position:fixed;inset:0;display:block;z-index:10000';
                  link.href = '{{path}}';
                  link.textContent = 'Continue';
                  document.body.replaceChildren(link);
                })()
                """);
            foreach (var action in new[] { "mousePressed", "mouseReleased" })
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":22,"y":22,"button":"left","modifiers":{{modifiers}},"clickCount":1}""")
                    .WaitAsync(token);
        }
        async Task Expect(Func<bool> ready, string message)
        {
            for (var n = 0; n < 100 && !ready(); n++) await Task.Delay(30, token);
            Check(ready(), message);
        }
        try
        {
            var page = window.GetPage(first);
            await WaitFor(page, "/initial", token);
            await Click(page, "/followed", 1);
            await WaitFor(page, "/followed", token);
            Check(space.Tabs.Count == 1 && space.Splits.Count == 0, "Alt-click follows the page by default.");
            prefs.AltClickSplits = true;
            window.RefreshPreferences();
            await Click(page, "/beside", 1);
            await Expect(() => space.Splits.Count == 1 && window.Active?.Url == origin + "/beside",
                "Alt-click on an existing page opens a split and selects the linked page.");
            var other = window.Active!;
            Check(first.Url == origin + "/followed" && space.Tabs.Count == 2 &&
                space.Splits[0].SequenceEqual(new[] { first.Id, other.Id }) && window.HasLivePage(other),
                "A live split preserves the left page and opens exactly one new tab on its right.");
            await WaitFor(window.GetPage(other), "/beside", token);
            var third = window.OpenTab(origin + "/third");
            page = window.GetPage(third);
            await WaitFor(page, "/third", token);
            await Click(page, "/peeked", 9);
            await Expect(() => window.CopyText() == origin + "/peeked", "Alt+Shift-click still peeks.");
            Check(space.Splits.Count == 1 && space.Tabs.Count == 3, "The peek does not make another split.");
            window.ExecuteCommand("closeTab");
            await Click(page, "/behind", 3);
            await Expect(() => space.Tabs.Any(item => item.Url == origin + "/behind"), "Ctrl+Alt-click acts as Ctrl-click.");
            Check(space.Splits.Count == 1 && space.Tabs.Count == 4 && window.Active == third,
                "The background command leaves the existing split alone.");
            await Click(page, "/plain-peek", 8);
            await Expect(() => window.CopyText() == origin + "/plain-peek", "Shift remains the peek modifier.");
            window.ExecuteCommand("closeTab");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.AltClickSplits, prefs.PeekLinks, prefs.PeekModifier) = before;
            app.PreferencesChanged();
        }
    }
}
