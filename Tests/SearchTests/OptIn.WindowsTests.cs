using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task CheckOptInSettings(CancellationToken token)
    {
        var path = Path.Combine(Path.GetTempPath(), "search-opt-in-wpf-" + Guid.NewGuid().ToString("N"));
        var store = new Store(path);
        var site = new OptInSite();
        using var client = new OptIn.Client(site);
        var privacyPages = new List<Uri>();

        try
        {
            var news = new OptInSettingsField(store, betaOnly: false, client, privacyPages.Add);
            var beta = new OptInSettingsField(store, betaOnly: true, client, privacyPages.Add);
            var newsEmail = Controls<TextBox>(news).Single();
            var betaEmail = Controls<TextBox>(beta).Single();
            var join = Button(news, "Join");
            var ask = Button(beta, "Ask");
            Check(HasLine(news, "searchbrowser.app") && HasLine(news, "Resend") && HasLine(beta, "searchbrowser.app"),
                "Both opt-in rows say where the email goes before submission.");
            Check(!join.IsEnabled && !ask.IsEnabled && !join.IsDefault && !ask.IsDefault && site.Seen.Count == 0,
                "Opening the rows sends nothing and only a focused signup button can submit by keyboard.");
            var disabled = new OptInSettingsField(store, betaOnly: false, client: null, openPrivacy: null);
            Controls<TextBox>(disabled).Single().Text = "guard@example.com";
            Check(!Button(disabled, "Join").IsEnabled, "The opt-in form stays disabled without an installed transport.");
            Click(Button(news, "Privacy at searchbrowser.app"));
            Check(privacyPages.SequenceEqual([OptIn.Privacy]) && site.Seen.Count == 0, "Privacy opens only its own destination.");

            newsEmail.Text = "nope";
            Click(join);
            Check(HasLine(news, OptIn.FailureLine(OptIn.Failure.NotAnEmail)) && site.Seen.Count == 0,
                "An invalid address fails locally without a request.");
            newsEmail.Text = "  News@gnail.com ";
            Check(site.Seen.Count == 0, "Typing an address sends nothing.");
            Click(join);
            var suggestion = Button(news, "Use suggested email address");
            Check(Equals(suggestion.Content, "News@gmail.com") && site.Seen.Count == 0,
                "The first click on a likely typo offers a local correction.");
            Click(suggestion);
            Check(newsEmail.Text == "News@gmail.com" && site.Seen.Count == 0, "Choosing the correction only fills the field.");
            Click(join);
            Click(join);
            Check(!join.IsEnabled && !newsEmail.IsEnabled && site.Seen.Count == 1,
                "An in-flight Join disables the field and the button and ignores a second click.");
            site.Reply(HttpStatusCode.TooManyRequests);
            await Until(() => join.IsEnabled && HasLine(news, OptIn.FailureLine(OptIn.Failure.TooMany)), token);
            Check(site.Seen.Count == 1 && !Directory.Exists(path), "A failed Join leaves the disk untouched and waits for another click.");

            Click(join);
            site.Reply(HttpStatusCode.OK);
            await Until(() => HasLine(news, "Thanks, you're on the list."), token);
            Check(site.Seen.Count == 2 && OptIn.Joined(store) && !OptIn.AskedBeta(store) && newsEmail.Text.Length == 0,
                "Successful Join clears the address and remembers the news flag only.");

            betaEmail.Text = "Beta@example.com";
            Click(ask);
            site.Reply(HttpStatusCode.OK);
            await Until(() => HasLine(beta, "We'll email you when your iPhone beta spot opens."), token);
            Check(site.Seen.Count == 3 && OptIn.AskedBeta(store) && betaEmail.Text.Length == 0,
                "Successful Ask uses its own request and clears the address.");
            var newsRequest = site.Seen[0];
            Check(newsRequest.Url == "https://searchbrowser.app/api/mac-list" && newsRequest.Email == "news@gmail.com" &&
                  newsRequest.Keys.SequenceEqual(["arch", "email", "source"]), "The news row sends only the address, source and architecture.");
            var betaRequest = site.Seen[2];
            Check(betaRequest.Url == "https://searchbrowser.app/api/ios-beta" && betaRequest.Email == "beta@example.com" &&
                  betaRequest.Keys.SequenceEqual(["email", "source"]), "The beta row sends only the address and source.");
            Check(site.Seen.All(request => request.Source == "app-settings" && !request.Cookie), "Settings sends the fixed source with no cookies.");

            using var flags = JsonDocument.Parse(File.ReadAllText(Path.Combine(path, "optin.json")));
            Check(flags.RootElement.EnumerateObject().Select(flag => flag.Name).Order().SequenceEqual([OptIn.BetaKey, OptIn.JoinedKey]) &&
                flags.RootElement.EnumerateObject().All(flag => flag.Value.ValueKind == JsonValueKind.True) && Directory.GetFiles(path).Length == 1,
                "Both successful signups leave only two booleans on disk.");

            var reopenedNews = new OptInSettingsField(new Store(path), betaOnly: false, client, privacyPages.Add);
            var reopenedBeta = new OptInSettingsField(new Store(path), betaOnly: true, client, privacyPages.Add);
            Check(HasLine(reopenedNews, "You're on the list.") && HasLine(reopenedBeta, "You've asked for the beta.") &&
                !Controls<TextBox>(reopenedNews).Any() && !Controls<TextBox>(reopenedBeta).Any(), "Reopening Settings shows the saved choices.");
            Click(Button(reopenedNews, "Add another address"));
            Click(Button(reopenedBeta, "Ask for another address"));
            Check(Controls<TextBox>(reopenedNews).Single().Text.Length == 0 && Controls<TextBox>(reopenedBeta).Single().Text.Length == 0 &&
                site.Seen.Count == 3, "Adding another address opens empty forms and sends nothing.");

            foreach (var includeBeta in new[] { false, true })
            {
                var welcomeStore = new Store(Path.Combine(path, includeBeta ? "with-beta" : "news-only"));
                var welcome = new OptInSettingsField(welcomeStore, false, client, privacyPages.Add, welcome: true);
                var tick = Controls<CheckBox>(welcome).Single();
                Check(tick.IsChecked == true && Button(welcome, "Join").IsEnabled == false,
                    "The beta choice starts on and never submits the Welcome form by itself.");
                tick.IsChecked = includeBeta;
                Controls<TextBox>(welcome).Single().Text = "welcome@example.com";
                var before = site.Seen.Count;
                Click(Button(welcome, "Join"));
                Check(site.Seen.Count == before + 1 && site.Seen.Last().Source == "app-welcome" &&
                    site.Seen.Last().Keys.Contains("ios_beta") == includeBeta && !tick.IsEnabled,
                    "Welcome submits only the selected lists and locks the choice while sending.");
                site.Reply(HttpStatusCode.OK);
                await Until(() => OptIn.Joined(welcomeStore), token);
                Check(OptIn.AskedBeta(welcomeStore) == includeBeta, "Only the selected signup flags are remembered.");
            }
        }
        finally
        {
            if (Directory.Exists(path)) Directory.Delete(path, recursive: true);
        }

        static IEnumerable<T> Controls<T>(DependencyObject root) where T : DependencyObject
        {
            foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
            {
                if (child is T control) yield return control;
                foreach (var nested in Controls<T>(child)) yield return nested;
            }
        }

        static Button Button(DependencyObject root, string name) => Controls<Button>(root)
            .Single(button => AutomationProperties.GetName(button) == name);
        static bool HasLine(DependencyObject root, string text) => Controls<TextBlock>(root)
            .Any(line => line.Visibility == Visibility.Visible && line.Text.Contains(text, StringComparison.Ordinal));
        static void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Button.ClickEvent));

        static async Task Until(Func<bool> done, CancellationToken token)
        {
            for (var attempt = 0; attempt < 100; attempt++)
            {
                if (done()) return;
                await Task.Delay(10, token);
            }
            throw new InvalidOperationException("The opt-in row did not display the fake response.");
        }
    }

    private sealed class OptInSite : HttpMessageHandler
    {
        internal sealed record Request(string Url, string Email, string Source, string[] Keys, bool Cookie);

        internal List<Request> Seen { get; } = [];
        private TaskCompletionSource<HttpStatusCode>? next;

        internal void Reply(HttpStatusCode status)
        {
            var response = next ?? throw new InvalidOperationException("No opt-in request is waiting for a fake response.");
            next = null;
            response.SetResult(status);
        }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            if (next is not null) throw new InvalidOperationException("An opt-in request is already in flight.");
            var response = new TaskCompletionSource<HttpStatusCode>(TaskCreationOptions.RunContinuationsAsynchronously);
            next = response;
            using var json = JsonDocument.Parse(await request.Content!.ReadAsStringAsync(token));
            var body = json.RootElement;
            Seen.Add(new Request(request.RequestUri!.AbsoluteUri, body.GetProperty("email").GetString()!, body.GetProperty("source").GetString()!,
                body.EnumerateObject().Select(property => property.Name).Order().ToArray(), request.Headers.Contains("Cookie")));
            return new HttpResponseMessage(await response.Task.WaitAsync(token));
        }
    }
}
