using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseQuitConfirmation(App app, BrowserWindow window, CancellationToken token)
    {
        Check(app.IsTest, "Quit confirmation runs only with a disposable profile.");
        var prefs = app.Prefs;
        var saved = prefs.ConfirmQuit;
        try
        {
            prefs.ConfirmQuit = false;
            Check(!new Preferences().ConfirmQuit && app.ShouldQuit(0, window), "Quit is silent by default.");
            await Answer(1, "A download is still in progress", "Cancel");
            await Answer(3, "3 downloads are still in progress", "Quit");
            prefs.ConfirmQuit = true;
            Check(System.Text.Json.JsonSerializer.Deserialize<Preferences>(
                System.Text.Json.JsonSerializer.Serialize(prefs))!.ConfirmQuit, "Quit confirmation persists.");
            await Answer(2, "2 downloads are still in progress", "Escape");
            await Answer(0, "Your windows and tabs will close.", "Quit", noOwner: true);
            await Answer(0, "Your windows and tabs will close.", "Cancel", trigger: () =>
                Check(window.RunShortcut(Key.Q, ModifierKeys.Control), "Ctrl+Q runs the quit command."));
            await Answer(0, "Your windows and tabs will close.", "Escape", trigger: () =>
            {
                using var tray = app.CreateTrayMenu();
                tray.Items.Cast<System.Windows.Forms.ToolStripItem>().Single(item => item.Text == "Exit Search").PerformClick();
            });
            Check(window.IsVisible && !app.IsExiting, "Cancel keeps Search running after both quit commands.");

            var sheet = new Window
            {
                Owner = window, ShowInTaskbar = false, Width = 400, Height = 200,
                WindowStartupLocation = WindowStartupLocation.Manual, Left = -20000, Top = -20000
            };
            var overSheet = app.Dispatcher.InvokeAsync(async () =>
            {
                try
                {
                    await Answer(0, "Your windows and tabs will close.", "Quit");
                    Check(sheet.IsVisible && sheet.Owner == window, "The original sheet stays attached after the question.");
                }
                finally { sheet.Close(); }
            }, DispatcherPriority.ApplicationIdle);
            sheet.ShowDialog();
            await overSheet.Task.Unwrap();
        }
        finally { prefs.ConfirmQuit = saved; }

        async Task Answer(int downloads, string expected, string action, bool noOwner = false, Action? trigger = null)
        {
            var owner = noOwner ? null : window;
            var handled = false;
            Exception? error = null;
            var reply = app.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, () =>
            {
                var dialog = app.Windows.Cast<Window>().SingleOrDefault(w => AutomationProperties.GetAutomationId(w) == "QuitConfirmation");
                if (dialog == null) return;
                try
                {
                    Check(dialog.Owner == owner && dialog.IsVisible && VisualChildren(dialog).OfType<TextBlock>()
                        .Any(label => label.Text.Contains(expected, StringComparison.Ordinal)), "Quit detail and window owner.");
                    Check(!app.ShouldQuit(0, owner), "A repeated quit cannot interrupt the current question.");
                    var buttons = VisualChildren(dialog).OfType<Button>().ToList();
                    var cancel = buttons.Single(button => AutomationProperties.GetName(button) == "Cancel");
                    var quit = buttons.Single(button => AutomationProperties.GetName(button) == "Quit");
                    Check(cancel.IsCancel && cancel.IsDefault && !quit.IsDefault && !quit.IsCancel,
                        "Cancel is the safe default and handles Escape.");
                    if (action == "Escape")
                        AccessKeyManager.ProcessKey(PresentationSource.FromVisual(dialog), "\u001b", false);
                    else
                        (action == "Quit" ? quit : cancel).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    handled = !dialog.IsVisible;
                }
                catch (Exception ex) { error = ex; }
                finally { if (dialog.IsVisible) dialog.Close(); }
            });
            var accepted = false;
            try
            {
                if (trigger is null) accepted = app.ShouldQuit(downloads, owner);
                else
                {
                    trigger();
                    // WebView2 accelerator commands are posted at Input priority.
                    await app.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.SystemIdle, token);
                }
            }
            finally { reply.Abort(); }
            if (error is not null) throw new InvalidOperationException("The quit dialog did not match the release.", error);
            Check(handled && accepted == (action == "Quit"), $"Quit dialog handles {action} with {downloads} downloads.");
        }
    }
}
