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
        var savedOffscreen = new LittleFrame(2000, 300, 640, 480);
        var relocated = BrowserWindow.LittlePlacement(area, savedOffscreen);
        Check(relocated.Width == 640 && relocated.Height == 480 && area.Contains(relocated),
            "An unavailable monitor falls back to the current work area and keeps the remembered size.");
        var smaller = new Rect(0, 0, 800, 600);
        var fitted = BrowserWindow.LittlePlacement(smaller, new LittleFrame(-1800, 0, 1200, 900));
        Check(smaller.Contains(fitted) && fitted.Width == 752 && fitted.Height == 552,
            "The remembered size is clamped to a smaller work area.");
        Check(BrowserWindow.LittlePlacement(area, new LittleFrame(100, 200, 540, 420)) == new Rect(100, 200, 540, 420),
            "An available position is restored.");
        var regular = window.Capture();
        var wasTopmost = window.Topmost;
        window.ToggleLittle();
        await Idle(window, token);
        var during = window.Capture();
        Check(window.Topmost && window.Width <= 520 && window.Height <= 400 &&
            during.Width == regular.Width && during.Height == regular.Height && during.Maximized == regular.Maximized &&
            during.Left == regular.Left && during.Top == regular.Top,
            "Quitting in Little mode saves the original regular browser frame.");
        window.Width = 485;
        window.Height = 365;
        window.ToggleLittle();
        await Idle(window, token);
        var restored = window.Capture();
        Check(window.Topmost == wasTopmost && restored.Width == regular.Width && restored.Height == regular.Height &&
            restored.Left == regular.Left && restored.Top == regular.Top && restored.Maximized == regular.Maximized,
            "Leaving Little mode restores the original position, size and state for the next launch.");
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
        preview.Height = Math.Max(preview.MinHeight, preview.Height - 30);
        await Idle(preview, token);
        var frame = prefs.LastLittleFrame ?? throw new InvalidOperationException("The Little window did not save its frame.");
        Check(Math.Abs(frame.Width - preview.ActualWidth) < 1 &&
            Math.Abs(frame.Height - preview.ActualHeight) < 1,
            "Resize is saved before the preview closes.");
        var storage = new Store(Path.Combine(app.DataPath, "little-frame-restart"));
        storage.Write("preferences", prefs);
        var reloaded = storage.Read("preferences", Preferences.FreshInstall);
        Check(reloaded.LastLittleFrame == frame, "The preview frame survives a preferences reload.");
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
        Check(Math.Abs(another.ActualWidth - frame.Width) < 1 && Math.Abs(another.ActualHeight - frame.Height) < 1,
            "A new preview has both remembered dimensions.");
        another.RunShortcut(Key.Escape, ModifierKeys.None);
        Check(another.IsClosed && window.Active == kept, "Escape puts a preview away.");
        prefs.OpenLinksInLittle = false;
        app.OpenExternal(origin + "/ordinary-tab");
        Check(window.Active != kept && window.Active!.Url == origin + "/ordinary-tab", "The tab setting opens in the regular window.");
        await WaitFor(window.GetPage(window.Active!), "/ordinary-tab", token);
    }
}
