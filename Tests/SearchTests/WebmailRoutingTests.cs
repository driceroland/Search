namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseWebmail(App app, BrowserWindow window, CancellationToken token)
    {
        if (!app.IsTest) throw new InvalidOperationException("Mail routing tests require a test application.");
        const string link = "mailto:one@example.test,two@example.test?subject=Hello%20there&body=One%0D%0ATwo";
        var saved = app.Prefs.EmailLinks;
        var seen = new List<(MailRoute Route, Tab? Source)>();
        var prompts = 0;
        var allow = false;
        app.ConfirmMailForTest = _ => { prompts++; return allow; };
        app.DeliverMailForTest = (route, source) => seen.Add((route, source));
        try
        {
            app.Prefs.EmailLinks = Webmail.Gmail;
            var target = BrowserRegistration.LaunchTarget([BrowserRegistration.LaunchSwitch, link]);
            Check(target == link, "The registered email launch accepts one mailto URL.");
            Check(BrowserRegistration.LaunchTarget([BrowserRegistration.LaunchSwitch, link, "--smoke-test"]) == null,
                "A protocol launch cannot pass another startup option.");
            app.OpenExternal(target!);
            Check(seen.Count == 1 && seen[0].Source == null && seen[0].Route.Delivery == MailDelivery.Compose &&
                seen[0].Route.Target.Host == "mail.google.com" && seen[0].Route.Target.Query.Contains("su=Hello%20there"),
                "Mail from another application reaches the configured provider.");
            var privateSource = new Tab { Private = true, Url = "https://mail-link.example.test/" };
            window.FollowEmailLink(link, privateSource);
            Check(seen.Count == 2 && seen[^1].Source == privateSource && prompts == 0,
                "A clicked email link retains the source tab.");
            window.FollowEmailLink(link, privateSource, userInitiated: false);
            Check(prompts == 1 && seen.Count == 2, "Script requests require consent and can be declined.");
            allow = true;
            window.FollowEmailLink(link, privateSource, userInitiated: false);
            Check(prompts == 2 && seen.Count == 3, "Approving the script request delivers one draft.");
            app.Prefs.EmailLinks = Webmail.WindowsDefault;
            app.PickMailAppForTest = true;
            app.OpenExternal(link);
            Check(seen.Count == 4 && seen[^1].Route.Delivery == MailDelivery.PickApp,
                "No webmail with Search still the default asks for another app.");
            app.PickMailAppForTest = false;
            window.FollowEmailLink(new Uri("mailto:test@example.test"), isPrivate: false);
            Check(seen.Count == 5 && prompts == 3 && seen[^1].Route.Delivery == MailDelivery.SystemApp,
                "A local Markdown link goes through the same controlled hand-off.");
            window.ExecuteCommand("help.feedback");
            var draft = MailDraft.Parse(seen[^1].Route.Target.AbsoluteUri);
            Check(seen.Count == 6 && draft?.To.Single() == "hello@searchbrowser.app" &&
                draft.Subject.Contains("1.0.30") && draft.Body.Contains("Windows") && !draft.Body.Contains("example.test"),
                "The feedback command opens an addressed draft with Windows build details and no browsing data.");
            app.Prefs.EmailLinks = Webmail.Gmail;
            Check(window.RunShortcut(Key.F, ModifierKeys.Control | ModifierKeys.Shift), "Feedback is bound to Ctrl+Shift+F.");
            await Idle(window, token);
            Check(seen.Count == 7 && seen[^1].Route.Delivery == MailDelivery.Compose &&
                seen[^1].Route.Target.Host == "mail.google.com", "Ctrl+Shift+F respects the webmail choice.");
            await Idle(window, token);
        }
        finally
        {
            app.Prefs.EmailLinks = saved;
            app.PickMailAppForTest = false;
            app.DeliverMailForTest = null;
            app.ConfirmMailForTest = null;
        }
    }
}
