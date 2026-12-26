using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseLittleWindows(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var area = new Rect(0, 0, 1600, 960);
        var aside = BrowserWindow.LittlePlacement(area, null);
        Check(aside.Right == 1576 && aside.Width == 900 && aside.Height == 640 && aside.Top == 107,
            "The default preview is inset 24 pixels from the right and a third of the way down.");
        Check(BrowserWindow.LittlePlacement(area, new LittleFrame(2000, 300, 640, 480)) == aside,
            "An unavailable monitor falls back to the current work area.");
        Check(BrowserWindow.LittlePlacement(area, new LittleFrame(100, 200, 540, 420)) == new Rect(100, 200, 540, 420),
            "An available position is restored.");
        var normal = window.Active;
        var count = app.SavedWindows().Count;
        var url = origin + "/little-one";
        prefs.OpenLinksInLittle = true;
        prefs.LinksFindTabs = true;
        app.OpenExternal(url);
        var preview = app.Windows.OfType<BrowserWindow>().Single(item => item.LittlePreview);
        await WaitFor(preview.GetPage(preview.Active!), "/little-one", token);
        Check(preview.Topmost && window.Active == normal && app.SavedWindows().Count == count &&
            !app.SavedWindows().SelectMany(item => item.Spaces).SelectMany(space => space.Tabs).Any(tab => tab.Url == url),
            "A preview leaves the browser alone and stays out of session capture.");
        var keep = VisualChildren(preview).OfType<Button>().Single(item =>
            AutomationProperties.GetName(item) == "Open in Search (Ctrl+O)");
        Check(keep.Parent is StackPanel { Parent: CapsuleBorder rim, Clip: RectangleGeometry clip } actions &&
            clip.RadiusX == clip.RadiusY && clip.RadiusX == actions.ActualHeight / 2 &&
            HasCircularEnds(rim, (rim.ActualHeight - 1) / 2),
            "The Little window clips its Open in Search controls to the shared capsule.");
        app.OpenExternal(url);
        Check(app.Windows.OfType<BrowserWindow>().Count(item => item.LittlePreview) == 1, "The same small window can be reused.");
        preview.Width = Math.Max(preview.MinWidth, preview.Width - 40);
        await Idle(preview, token);
        Check(prefs.LastLittleFrame is { } saved && Math.Abs(saved.Width - preview.ActualWidth) < 1,
            "Resize is saved before the preview closes.");
        preview.RunShortcut(Key.O, ModifierKeys.Control);
        await Idle(window, token);
        Check(preview.IsClosed && window.Active?.Url == url, "Ctrl+O keeps the page as a regular tab and closes the preview.");
        var kept = window.Active!;
        await WaitFor(window.GetPage(kept), "/little-one", token);
        window.Select(normal!);
        app.OpenExternal(url);
        Check(window.Active == kept && !app.Windows.OfType<BrowserWindow>().Any(item => item.LittlePreview),
            "An existing regular tab wins when reuse is on.");
        prefs.LinksFindTabs = false;
        app.OpenExternal(url);
        var another = app.Windows.OfType<BrowserWindow>().Single(item => item.LittlePreview);
        await Idle(another, token);
        another.RunShortcut(Key.Escape, ModifierKeys.None);
        Check(another.IsClosed && window.Active == kept, "Escape puts a preview away.");
        prefs.OpenLinksInLittle = false;
        app.OpenExternal(origin + "/ordinary-tab");
        Check(window.Active != kept && window.Active!.Url == origin + "/ordinary-tab", "The tab setting opens in the regular window.");
        await WaitFor(window.GetPage(window.Active!), "/ordinary-tab", token);
    }
}
