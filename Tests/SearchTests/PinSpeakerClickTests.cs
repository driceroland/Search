namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePinSpeaker(BrowserWindow window, TabPage pin, CancellationToken token)
    {
        var listed = window.Prefs.ListPins;
        try
        {
            window.Prefs.ListPins = false;
            await ExerciseTabSpeaker(window, pin, token);
        }
        finally
        {
            window.Prefs.ListPins = listed;
            window.RefreshPreferences();
        }
    }
}
