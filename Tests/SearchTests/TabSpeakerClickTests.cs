namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabSpeaker(BrowserWindow window, TabPage background, CancellationToken token)
    {
        var selected = window.Active;
        var tab = background.Tab;
        Check(selected != tab, "The speaker fixture is in the background.");
        var layoutBefore = window.Prefs.Layout;
        try
        {
            foreach (var layout in new[] { TabLayout.Sidebar, TabLayout.AcrossTop })
            {
                window.Prefs.Layout = layout;
                window.RefreshPreferences();
                await Idle(window, token);
                // The Swift fixture also supplies the playing state. The WebView2 mute control is real.
                tab.PlayingAudio = true;
                await Idle(window, token);
                Invoke(window, "Mute tab " + tab.Label);
                await Idle(window, token);
                Check(tab.Muted && background.Core!.IsMuted && window.Active == selected,
                    "The speaker mutes its page and leaves the active tab alone.");
                tab.PlayingAudio = false;
                Invoke(window, "Unmute tab " + tab.Label);
                await Idle(window, token);
                Check(!tab.Muted && !background.Core!.IsMuted && window.Active == selected,
                    "A quiet muted page can still be unmuted from the speaker.");
            }
        }
        finally
        {
            window.Prefs.Layout = layoutBefore;
            window.RefreshPreferences();
        }
    }
}
