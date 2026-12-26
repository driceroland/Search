namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseVeilingTabSwitch(BrowserWindow window, TabPage first, string origin, CancellationToken token)
    {
        await first.PickElement();
        Check(first.Picking, "The picker started.");
        var second = window.GetPage(window.OpenTab(origin + "/hide-other"));
        await WaitFor(second, "/hide-other", token);
        Check(!first.Picking, "Going to another tab puts the picker away.");
        await second.PickElement();
        Check(second.Picking && !first.CancelPicker() && second.Picking, "Only the picking tab ends the picking.");
        Check(second.CancelPicker() && !second.Picking, "The same tab ends the picking.");
        window.Select(first.Tab);
        await Idle(window, token);
        await WaitForDocumentCheck(first, "document.documentElement.style.cursor !== 'crosshair'",
            "The original page no longer swallows presses.", token);
    }
}
