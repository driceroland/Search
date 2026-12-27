using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.Windows.Shell;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseGlass(App app, string origin, CancellationToken token)
    {
        var p = app.Prefs;
        var before = (p.Look, p.Glass, p.GlassPages, p.GlassClear, p.GlassGrain, p.GlassStyle, p.Layout, p.Sidebar,
            p.HideSidebarUntilHover, p.SidebarOnRight, p.InstantMotion, p.PageCard, p.DarkenPages, p.DuskSites, p.CardsInFullScreen);
        p.Glass = p.GlassPages = p.DarkenPages = p.HideSidebarUntilHover = p.SidebarOnRight = false;
        p.Look = Look.Dark;
        p.Layout = TabLayout.Sidebar;
        p.Sidebar = SidebarState.Full;
        p.InstantMotion = p.PageCard = true;
        p.GlassStyle = GlassStyle.Frosted;
        p.GlassClear = .5;
        p.GlassGrain = .2;
        var window = app.OpenWindow(new WindowSession { Width = 960, Height = 620 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        try
        {
            window.Show();
            var page = window.GetPage(window.OpenTab(origin + "/dusk-light"));
            await WaitFor(page, "/dusk-light", token);
            await page.Execute("window.keptDocument = true");
            var view = page.FindView;
            var content = (Grid)window.Content;
            var card = VisualChildren(window).OfType<CardEdge>().Single(item => AutomationProperties.GetAutomationId(item) == "PageCard");
            bool Rule() => VisualChildren(window).OfType<Border>().Any(item => AutomationProperties.GetAutomationId(item) == "ColumnHairline");
            async Task Apply()
            {
                window.RefreshPreferences();
                await Idle(window, token);
                window.UpdateLayout();
            }
            byte[] Sidebar()
            {
                window.UpdateLayout();
                var image = new RenderTargetBitmap(100, (int)content.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                image.Render(content);
                var pixel = new byte[4];
                image.CopyPixels(new Int32Rect(43, (int)(content.ActualHeight * .65), 1, 1), pixel, 4, 0);
                return pixel;
            }

            await Apply();
            if (SystemParameters.HighContrast)
            {
                p.Glass = p.GlassPages = true;
                await Apply();
                Check(!window.GlassActive && !window.PagesOnGlass, "High contrast keeps the window opaque.");
                return;
            }
            Check(!Rule() && card.HasCard && Sidebar() is [16, 16, 16, 255], "The card rests on the dark frame.");
            p.PageCard = false;
            await Apply();
            Check(Rule() && !card.HasCard && Sidebar() is [25, 25, 25, 255],
                "Edge to edge switches to the page ground and draws one sidebar seam.");
            p.Glass = true;
            await Apply();
            if (!window.GlassActive)
            {
                Check(Rule() && Sidebar() is [25, 25, 25, 255], "Without desktop effects the solid layout is preserved.");
                Check(Environment.GetEnvironmentVariable("SEARCH_REQUIRE_GLASS") != "1", "Required desktop blur is available.");
                return;
            }

            var source = (HwndSource)PresentationSource.FromVisual(window);
            if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22621) &&
                DwmGetWindowAttribute(source.Handle, 38, out var material, sizeof(int)) == 0)
                Check(material == 3 && WindowChrome.GetWindowChrome(window)?.GlassFrameThickness ==
                    WindowChrome.GlassFrameCompleteThickness, "DWM paints desktop acrylic across the extended frame.");
            Check(!Rule() && !window.PagesOnGlass && Sidebar()[3] is > 0 and < 90 &&
                source.CompositionTarget?.BackgroundColor == Colors.Transparent &&
                view.DefaultBackgroundColor.A == 255, "Frosted glass clears the frame but leaves the site opaque.");
            p.GlassClear = 1;
            p.GlassGrain = 0;
            window.RefreshGlassAppearance();
            Check(Sidebar()[3] == 0, "Full transparency and zero grain leave only the system blur.");
            p.GlassClear = 0;
            window.RefreshGlassAppearance();
            Check(Sidebar()[3] is >= 78 and <= 80, "Full tint paints the space at 31 percent.");
            p.GlassGrain = 1;
            window.RefreshGlassAppearance();
            var grain = VisualChildren(window).OfType<Border>().Select(element => element.Background)
                .OfType<ImageBrush>().Single(brush => brush.TileMode == TileMode.Tile && brush.Viewport.Width == 64);
            Check(grain.Opacity == .113 && Sidebar()[3] > 80, "Grain is a separate layer over the tint.");
            p.PageCard = p.GlassPages = true;
            p.GlassStyle = GlassStyle.Liquid;
            await Apply();
            Check(window.PagesOnGlass && card.HasCard && card.Child?.Clip != null && view.DefaultBackgroundColor.A == 0,
                "Pages on glass clips the transparent WebView to the rounded card.");
            p.DarkenPages = true;
            p.DuskSites = new() { [new Uri(origin).Host] = true };
            await page.Execute("document.body.style.backgroundColor = 'white'");
            await Apply();
            async Task Paper(string value)
            {
                var limit = DateTime.UtcNow.AddSeconds(6);
                while (await page.Execute("getComputedStyle(document.documentElement).getPropertyValue('--office-dusk-paper').trim()") != "\"" + value + "\"")
                {
                    Check(DateTime.UtcNow < limit, "Dusk follows the glass preference on the same document. Expected " + value);
                    await Task.Delay(50, token);
                }
            }
            await Paper("0");
            p.GlassPages = false;
            await Apply();
            await Paper("1");
            Check(!window.PagesOnGlass && view.DefaultBackgroundColor.A == 255, "Turning off Pages restores the canvas.");
            p.GlassPages = true;
            p.Layout = TabLayout.AcrossTop;
            await Apply();
            Check(window.PagesOnGlass && !card.HasCard && !Rule(), "The tab strip shares the same glass.");
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            Check(!window.GlassActive && !window.PagesOnGlass && view.DefaultBackgroundColor.A == 255,
                "Full screen suspends the glass.");
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            Check(window.GlassActive && window.PagesOnGlass && view.DefaultBackgroundColor.A == 0,
                "Leaving full screen restores the glass.");
            p.Layout = TabLayout.Sidebar;
            p.CardsInFullScreen = false;
            await Apply();
            window.ExecuteCommand("split");
            await Idle(window, token);
            var pair = VisualChildren(window).OfType<CardEdge>().Where(item => item.Tag is Guid).ToArray();
            Check(pair.Length == 2 && pair.All(item => item.HasCard && item.GlassPage), "The two split panes have glass cards.");
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            Check(pair.All(item => !item.HasCard && !item.GlassPage && item.Child?.Clip == null),
                "Full screen squares and darkens both live panes.");
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            Check(pair.All(item => item.HasCard && item.GlassPage && item.Child?.Clip != null),
                "Exiting full screen restores both pane clips without replacing the controls.");
            p.Glass = false;
            await Apply();
            if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22621) &&
                DwmGetWindowAttribute(source.Handle, 38, out var restored, sizeof(int)) == 0)
                Check(restored == 1, "Turning Glass off removes the native backdrop.");
            Check(!window.GlassActive && !window.PagesOnGlass && view.DefaultBackgroundColor.A == 255 &&
                await page.Execute("window.keptDocument") == "true", "No change of material reloads the document.");
        }
        finally
        {
            window.CloseRequested();
            (p.Look, p.Glass, p.GlassPages, p.GlassClear, p.GlassGrain, p.GlassStyle, p.Layout, p.Sidebar,
                p.HideSidebarUntilHover, p.SidebarOnRight, p.InstantMotion, p.PageCard, p.DarkenPages, p.DuskSites, p.CardsInFullScreen) = before;
        }
    }
}
