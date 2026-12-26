using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFloatControls(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Floating controls use a disposable profile and a synthetic local movie.");
        var area = new FloatFrame(0, 0, 1440, 900);
        var frame = new FloatFrame(1000, 600, 440, 247.5);
        Check(frame.PointerHandle(20, 10) == FloatEdge.TopLeft && frame.PointerHandle(10, 20) == FloatEdge.TopLeft &&
            frame.PointerHandle(14, 14) == null && frame.PointerHandle(425, 14) == null &&
            frame.PointerHandle(421, 229) == FloatEdge.BottomRight && frame.PointerHandle(220, 241) == FloatEdge.Bottom &&
            frame.PointerHandle(5, 120) == FloatEdge.Left && frame.PointerHandle(220, 120) == null,
            "The resize cursor uses all eight edges and corners and leaves the top controls clear.");
        Check(frame.Docked(area, true).X == 1430 && frame.Docked(area, false).X == -430 &&
            frame.CanDock(area, true, [area, new FloatFrame(1440, 0, 1200, 500)]) &&
            !frame.CanDock(area, true, [area, new FloatFrame(1440, 0, 1200, 900)]),
            "Docking leaves ten DIPs on screen and stays out of an adjacent monitor.");
        var grown = frame.Magnify(1.25, 1110, 633, 1200);
        Check(grown == new FloatFrame(972.5, 591.75, 550, 309.375) &&
            frame.Magnify(12, 1110, 633, 800).Width == 800 &&
            frame.Magnify(.1, 1110, 633, 800).Width == 260,
            "Pinch keeps the picture under the pointer and respects the width limits.");
        var stretched = (frame with { X = 1100 }).Stretched(area);
        Check(stretched.X > 1000 && stretched.X < 1028 && stretched.Kept(area).X == 1000,
            "Dragging past the screen edge gives by less than 28 DIPs and settles inside the screen.");
        var moved = frame with { X = 1100 };
        Check(moved.Crosses(frame, area, [area, new FloatFrame(1440, 0, 1200, 900)]) &&
            !moved.Crosses(frame, area, [area, new FloatFrame(1500, 0, 1200, 900)]),
            "Dragging hands off across a connected screen edge.");

        var prefs = app.Prefs;
        var before = (prefs.Autoplay, prefs.FloatStyle, prefs.FloatMinimizes, prefs.FloatFrame);
        var video = new Tab { Url = origin + "/float-controls" };
        var other = new Tab { Url = origin + "/float-controls-return" };
        var space = new Workspace { Tabs = [video, other], ActiveId = video.Id };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        try
        {
            prefs.Autoplay = AutoplayChoice.All;
            prefs.FloatStyle = FloatStyle.Search;
            prefs.FloatMinimizes = true;
            prefs.FloatFrame = null;
            window.Show();
            var page = window.GetPage(video);
            await WaitFor(page, "/float-controls", token);
            Check(await page.Execute(LocalMovie) == "true", "The local canvas generated the video.");
            for (var attempt = 0; attempt < 120; attempt++)
            {
                if (await page.Execute("!testMovie.paused && testMovie.readyState>=2") == "true") break;
                await Task.Delay(25, token);
            }
            Check(await page.PictureInPicture().WaitAsync(token) && window.FloatingVideoWindow is FloatingVideo,
                "The explicit command opens the Search floating video window.");
            var panel = (FloatingVideo)window.FloatingVideoWindow!;
            await Idle(window, token);
            panel.UpdateLayout();
            var layer = (Grid)panel.Content;
            var elements = VisualChildren(panel).OfType<FrameworkElement>().ToArray();
            var chrome = elements.Single(element => element.Name == "FloatingVideoChrome");
            var scrim = (Border)elements.Single(element => element.Name == "FloatingVideoScrim");
            var progress = elements.Single(element => element.Name == "FloatingVideoProgress");
            Button ControlNamed(string name) => elements.OfType<Button>().Single(button => AutomationProperties.GetName(button) == name);
            bool Positioned(FrameworkElement element, double x, double y, double width, double height) =>
                element.TransformToAncestor(layer).Transform(new Point(0, 0)) == new Point(x, y) &&
                element.ActualWidth == width && element.ActualHeight == height;
            void Press(string title) => ControlNamed(title).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));

            var play = elements.OfType<Button>().Single(button => AutomationProperties.GetName(button) is "Play" or "Pause");
            Check(chrome.Opacity == 0 && !chrome.IsHitTestVisible && !scrim.IsHitTestVisible &&
                scrim.Background is LinearGradientBrush gradient && gradient.GradientStops.Select(stop => stop.Offset)
                    .SequenceEqual(new[] { 0, .28, .66, 1 }), "The idle player shows only the video, with a transparent centre in its hover scrim.");
            Check(Positioned(ControlNamed("Close floating video"), 14, 14, 30, 30) &&
                Positioned(ControlNamed("Minimize the floating video"), 52, 14, 30, 30) &&
                Positioned(ControlNamed("Back to tab"), layer.ActualWidth - 44, 14, 30, 30) &&
                Positioned(play, layer.ActualWidth / 2 - 25, layer.ActualHeight / 2 - 25, 50, 50) &&
                Positioned(ControlNamed("Back 15 seconds"), layer.ActualWidth / 2 - 79, layer.ActualHeight / 2 - 19, 38, 38) &&
                Positioned(ControlNamed("Forward 15 seconds"), layer.ActualWidth / 2 + 41, layer.ActualHeight / 2 - 19, 38, 38),
                "Controls match the release positions and sizes.");
            var skip = ControlNamed("Skip Ad");
            Check(play.Content is Image { Width: 17 } && ControlNamed("Back 15 seconds").Content is Image { Width: 15 } &&
                skip.Width == 78 && skip.Height == 28 && skip.Visibility == Visibility.Collapsed &&
                Positioned(progress, 0, layer.ActualHeight - 3, layer.ActualWidth, 3) && !progress.IsHitTestVisible,
                "Transport uses vector glyphs, a three-DIP progress line and keeps ad skipping hidden on the local site.");

            var heightBefore = panel.Height;
            var pixel = 1 / VisualTreeHelper.GetDpi(panel).DpiScaleY;
            Press("Minimize the floating video");
            Check(panel.Width == 220 && Math.Abs(panel.Height - heightBefore / 2) <= pixel && progress.Visibility == Visibility.Collapsed,
                "Tucking keeps the aspect ratio within a device pixel and hides the transport progress.");
            prefs.FloatMinimizes = false;
            for (var attempt = 0; attempt < 120 && panel.Width != 440; attempt++)
            {
                await window.RefreshMovie();
                if (panel.Width != 440) await Task.Delay(25, token);
            }
            Check(panel.Width == 440 && panel.Height == heightBefore && progress.Visibility == Visibility.Visible,
                "Turning off the preference restores a tucked window.");
            panel.Close();
            Check(window.FloatingVideoWindow == null && !page.InPicture && prefs.FloatFrame == null,
                "Closing the native window returns the original video and leaves the test frame out of preferences.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Autoplay, prefs.FloatStyle, prefs.FloatMinimizes, prefs.FloatFrame) = before;
        }
    }
}
