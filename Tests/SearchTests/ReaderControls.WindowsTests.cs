using System.Text;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseReaderControls(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Reader controls use the disposable loopback browser.");
        var prefs = app.Prefs;
        var before = (prefs.Look, prefs.ReaderLook, prefs.ReaderFollowsLook, prefs.ReaderFontSize,
            prefs.ReadsTwins, prefs.InstantMotion);
        prefs.Look = Look.Dark;
        prefs.ReaderLook = Look.System;
        prefs.ReaderFollowsLook = true;
        prefs.ReaderFontSize = Reader.DefaultSize;
        prefs.ReadsTwins = false;
        prefs.InstantMotion = true;
        var window = app.OpenWindow(new WindowSession { Width = 980, Height = 680 }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        TabPage? first = null;
        CoreWebView2? twinCore = null;
        var requests = new List<string>();
        try
        {
            var tab = window.OpenTab(origin + "/reader-controls");
            first = window.GetPage(tab);
            await WaitFor(first, "/reader-controls", token);
            await first.Execute("""
                (() => {
                  const article = document.querySelector('article');
                  window.readerControlsMarker = 42;
                  article.insertAdjacentHTML('beforeend', '<h2>A subheading</h2><pre><code>Reading sample</code></pre>' +
                    '<table><tbody><tr><td>' + 'W'.repeat(160) + '</td></tr></tbody></table>');
                })()
                """);
            Check(Pill(first) == null, "A normal page has no reading controls.");
            await first.ToggleReader().WaitAsync(token);
            var originalPill = Pill(first) ?? throw new InvalidOperationException("The article did not show reader controls.");
            await Idle(window, token);
            var buttons = Buttons(first);
            Check(buttons.Keys.SequenceEqual(["As the window is", "Light", "Dark", "Smaller text",
                "Reset reading text size", "Larger text", "Exit reading mode"]),
                "Keyboard traversal starts with the release appearance options and reaches typography and exit.");
            Check(AutomationProperties.GetItemStatus(buttons["As the window is"]) == "Selected",
                "The active appearance is exposed to accessibility clients.");
            var pillOrigin = originalPill.TranslatePoint(new Point(), first.View);
            var buttonCenter = buttons["Light"].TranslatePoint(new Point(12, 11), first.View);
            Check(Math.Abs(pillOrigin.Y - 14) < 1 &&
                Math.Abs(first.View.ActualWidth - pillOrigin.X - originalPill.ActualWidth - 14) < 1 &&
                originalPill.CornerRadius.TopLeft == 15 && originalPill.ActualHeight == 30,
                "The reader capsule has the release inset, corner radius and height.");
            Check(Within(first.View.InputHitTest(buttonCenter), buttons["Light"]) &&
                !Within(first.View.InputHitTest(new Point(pillOrigin.X - 3, buttonCenter.Y)), originalPill),
                "Native hit testing reaches the appearance button and leaves the adjacent page unobstructed.");
            Check(SystemParameters.HighContrast || !originalPill.IsMouseOver && originalPill.Opacity == .55,
                "The idle appearance capsule is faint on the off-screen test window.");
            await Expect(first, """
                r && !document.documentElement.hasAttribute('data-office-look') &&
                getComputedStyle(document.body).backgroundColor === 'rgb(28, 28, 28)' &&
                getComputedStyle(r.querySelector('h1')).fontSize === '30px' &&
                getComputedStyle(r.querySelector('h2')).fontSize === '20px' &&
                getComputedStyle(r.querySelector('code')).fontSize === '14px' &&
                r.querySelector('.office-wide').scrollWidth > r.querySelector('.office-wide').clientWidth &&
                document.documentElement.scrollWidth === document.documentElement.clientWidth
                """, "Window appearance, release typography and independently scrolling tables apply on open.");

            var larger = buttons["Larger text"];
            Press(larger);
            await Expect(first, """
                getComputedStyle(r).fontSize === '19px' &&
                parseFloat(getComputedStyle(r.querySelector('h1')).fontSize) > 30 &&
                parseFloat(getComputedStyle(r.querySelector('h2')).fontSize) > 20 &&
                parseFloat(getComputedStyle(r.querySelector('code')).fontSize) > 14 &&
                parseFloat(getComputedStyle(r.querySelector('table')).fontSize) > 15 &&
                window.readerControlsMarker === 42
                """, "Sizing grows body text, headings, code and tables in the same live document.");
            Check(ReferenceEquals(originalPill, Pill(first)) && ReferenceEquals(larger, Buttons(first)["Larger text"]),
                "An appearance refresh retains native control instances for keyboard focus.");

            prefs.ReaderFontSize = 31.5;
            first.RefreshReader();
            Press(larger);
            Check(!larger.IsEnabled && Buttons(first)["Smaller text"].IsEnabled,
                "Larger text clamps a fractional preference to the upper bound.");
            await Expect(first, "getComputedStyle(r).fontSize === '32px'", "The upper bound is applied to the article.");
            prefs.ReaderFontSize = Reader.MinSize;
            first.RefreshReader();
            Check(larger.IsEnabled && !Buttons(first)["Smaller text"].IsEnabled,
                "Smaller text is disabled at the lower bound.");
            Press(Buttons(first)["Reset reading text size"]);
            await Expect(first, "getComputedStyle(r).fontSize === '18px'", "Reset restores release text size.");

            prefs.Look = Look.Light;
            first.ApplyPreferences(refreshScript: false);
            await Expect(first, "getComputedStyle(document.body).backgroundColor === 'rgb(255, 255, 255)'",
                "As the window is follows a live window theme change.");
            Press(Buttons(first)["Dark"]);
            await Expect(first, "document.documentElement.dataset.officeLook === 'dark'",
                "The explicit dark article appearance overrides a light window.");
            prefs.ReaderFollowsLook = false;
            first.RefreshReader();
            await Expect(first, "document.documentElement.dataset.officeLook === 'light'",
                "Disabling appearance matching forces light.");
            Check(Buttons(first).Keys.SequenceEqual(["Smaller text", "Reset reading text size", "Larger text", "Exit reading mode"]),
                "The typography and exit controls stay available with appearance matching off.");
            prefs.ReaderFollowsLook = true;
            first.RefreshReader();
            Check(AutomationProperties.GetItemStatus(Buttons(first)["Dark"]) == "Selected",
                "Re-enabling appearance matching restores the saved selection.");

            var secondTab = window.OpenTab(origin + "/reader-controls-twin");
            var second = window.GetPage(secondTab);
            await WaitFor(second, "/reader-controls-twin", token);
            twinCore = second.Core!;
            twinCore.WebResourceRequested += Respond;
            await second.Execute("""
                (() => {
                  const alternate = document.createElement('link');
                  alternate.rel = 'alternate';
                  alternate.type = 'text/markdown';
                  alternate.href = '/reader-controls-empty.md';
                  document.head.append(alternate);
                })()
                """);
            prefs.ReadsTwins = true;
            await second.ToggleReader().WaitAsync(token);
            await Expect(second, """
                r?.querySelector('h1').textContent === 'The usable copy' &&
                document.documentElement.dataset.officeLook === 'dark' &&
                r.querySelector('table').parentElement.className === 'office-wide' &&
                !r.querySelector('.office-wide > .office-wide')
                """, "An empty named twin falls through to the same-origin guess, with one table wrapper.");
            Check(requests.SequenceEqual(["/reader-controls-empty.md", "/reader-controls-twin.md"]),
                "The named twin and guessed copy are requested once in order.");
            Press(Buttons(second)["Light"]);
            Press(Buttons(second)["Larger text"]);
            window.Select(tab, focus: false);
            await Expect(first, """
                document.documentElement.dataset.officeLook === 'light' &&
                getComputedStyle(r).fontSize === '19px' && window.readerControlsMarker === 42
                """, "A reader tab reapplies the latest look and size when it returns to view.");
            Check(ReferenceEquals(originalPill, Pill(first)) && AutomationProperties.GetItemStatus(Buttons(first)["Light"]) == "Selected",
                "The returning controls report that same choice.");

            Press(Buttons(first)["Exit reading mode"]);
            await Expect(first, "!r && !('readerControlsMarker' in window) && document.querySelector('article')",
                "Closing the reading view reloads the actual document.");
            Check(!first.Reading && Pill(first) == null, "The controls leave with the article.");
        }
        finally
        {
            if (twinCore != null) twinCore.WebResourceRequested -= Respond;
            (prefs.Look, prefs.ReaderLook, prefs.ReaderFollowsLook, prefs.ReaderFontSize,
                prefs.ReadsTwins, prefs.InstantMotion) = before;
            first?.ApplyPreferences(refreshScript: false);
            window.CloseRequested();
        }

        void Respond(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
        {
            var address = new Uri(args.Request.Uri);
            if (address.GetLeftPart(UriPartial.Authority) != origin ||
                address.AbsolutePath is not ("/reader-controls-empty.md" or "/reader-controls-twin.md")) return;
            requests.Add(address.AbsolutePath);
            var markdown = address.AbsolutePath == "/reader-controls-empty.md" ? "" :
                "# The usable copy\n\n| Result |\n| --- |\n| Local |";
            var bytes = Encoding.UTF8.GetBytes(markdown);
            args.Response = twinCore!.Environment.CreateWebResourceResponse(new MemoryStream(bytes, false),
                200, "OK", $"Content-Type: text/markdown; charset=utf-8\r\nContent-Length: {bytes.Length}\r\nCache-Control: no-store\r\n");
        }

        static Border? Pill(TabPage page) => VisualChildren(page.View).OfType<Border>().FirstOrDefault(candidate =>
            AutomationProperties.GetAutomationId(candidate) == "ReaderControls");

        static Dictionary<string, Button> Buttons(TabPage page) =>
            VisualChildren(Pill(page) ?? throw new InvalidOperationException("Missing reader controls"))
                .OfType<Button>().ToDictionary(AutomationProperties.GetName);

        static void Press(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));

        static bool Within(IInputElement? hit, DependencyObject parent)
        {
            for (var element = hit as Visual; element != null; element = VisualTreeHelper.GetParent(element) as Visual)
                if (element == parent) return true;
            return false;
        }

        async Task Expect(TabPage page, string expression, string message)
        {
            for (var attempt = 0; attempt < 50; attempt++)
            {
                if (await page.Execute("(() => {const r=document.getElementById('office-reader');return !!(" + expression + ")})()") == "true")
                    return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException(message + " Source " + page.Source);
        }
    }
}
