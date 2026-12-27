using System.Text;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExercisePasswordProof(App app, CancellationToken token)
    {
        Check(app.IsTest, "Password proof fixtures require Search's disposable test profile.");
        const string origin = "https://127.0.0.1:44997";
        const string other = "https://127.0.0.1:44998";
        const string clear = "Array.from(document.querySelectorAll('input')).every(box => box.value === '')";
        const string filled = "document.querySelector('#name').value === 'synthetic-login' && " +
            "document.querySelector('#password').value === 'synthetic-password' && window.inputEvents === 0";
        var saved = (app.Prefs.ProvePasswordFill, app.Prefs.PrivateTabsInSeparateWindow);
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Width = 900, Height = 680, SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var store = new PasswordFixtureStore();
        var proof = new PasswordProof();
        var prompts = 0;
        var grant = false;
        var nonGetRequests = 0;

        try
        {
            app.Prefs.ProvePasswordFill = true;
            var tab = window.Active!;
            var page = window.GetPage(tab);
            await page.StartAsync().WaitAsync(token);
            var core = page.Core!;
            Intercept(core);
            var site = SavedLoginSite.For(page.Profile, new Uri(origin), regular: true)!;
            store.Save(site, new("synthetic-login", "synthetic-password"));
            await Open(page, origin, "/sign-in");
            Check(await page.Execute("typeof searchSavedLogins === 'undefined'") == "true",
                "The isolated password fill command is invisible to page scripts.");
            Check(await Fill(page) == SavedLoginFillResult.VerificationFailed && prompts == 1 && store.Reads == 0 &&
                await page.Execute(clear) == "true", "Denied proof leaves fields empty and never opens the saved login.");

            grant = true;
            Check(await Fill(page) == SavedLoginFillResult.Filled && prompts == 2 &&
                await page.Execute(filled) == "true", "Successful proof fills only the synthetic login into the selected form.");
            await Open(page, origin, "/again");
            Check(await Fill(page) == SavedLoginFillResult.Filled && prompts == 2 && await page.Execute(filled) == "true",
                "A later user-selected fill can reuse proof in this window.");

            foreach (var path in new[] { "/get", "/foreign-action", "/submit-override", "/blank", "/read-only", "/unfocused", "/frame" })
            {
                await Open(page, origin, path);
                var rejected = await Fill(page);
                var empty = await page.Execute(clear) == "true";
                Check(rejected == SavedLoginFillResult.FieldsChanged && empty,
                    $"Search rejects {path} without filling fields (result {rejected}, empty {empty}).");
            }

            await Open(page, origin, "/occupied");
            var reads = store.Reads;
            Check(await Fill(page) == SavedLoginFillResult.FieldsChanged && store.Reads == reads &&
                await page.Execute("document.querySelector('#password').value === 'synthetic-existing'") == "true",
                "A nonempty password field is left alone without opening the saved login.");

            await Open(page, other, "/sign-in");
            Check(await Fill(page) == SavedLoginFillResult.Unavailable && await page.Execute(clear) == "true",
                "The same host on another port cannot receive a saved login.");
            await Open(page, "http://127.0.0.1:44997", "/insecure");
            Check(await Fill(page) == SavedLoginFillResult.SiteChanged, "An HTTP page cannot initiate a saved login fill.");

            proof.Invalidate();
            await Open(page, origin, "/pending");
            var startedProof = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var pendingProof = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            var pendingFill = page.FillSavedLoginForSmoke(proof, store, () =>
            {
                startedProof.TrySetResult();
                return pendingProof.Task;
            });
            await startedProof.Task.WaitAsync(token);
            await Open(page, origin, "/replaced");
            pendingProof.SetResult(true);
            Check(await pendingFill.WaitAsync(token) == SavedLoginFillResult.SiteChanged && await page.Execute(clear) == "true",
                "Navigating while consent is pending cancels the fill even at the same origin.");

            await Open(page, origin, "/changed-form");
            var result = await page.FillSavedLoginForSmoke(proof, store, async () =>
            {
                await page.Execute("const field = document.querySelector('#password'); field.replaceWith(field.cloneNode());");
                await page.Execute("document.querySelector('#password').focus()");
                return true;
            }).WaitAsync(token);
            Check(result == SavedLoginFillResult.FieldsChanged && await page.Execute(clear) == "true",
                "Successful verification cannot fill a replacement password element.");

            app.Prefs.ProvePasswordFill = false;
            await Open(page, origin, "/proof-off");
            Check(await Fill(page) == SavedLoginFillResult.Filled && prompts == 2 && await page.Execute(filled) == "true",
                "The explicit fill uses no verification prompt when proof is off.");

            app.Prefs.PrivateTabsInSeparateWindow = false;
            var privateTab = window.OpenTab(Address.Blank, isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await privatePage.StartAsync().WaitAsync(token);
            Intercept(privatePage.Core!);
            await Open(privatePage, origin, "/private");
            Check(await Fill(privatePage) == SavedLoginFillResult.SiteChanged, "Private tabs cannot use saved Search logins.");
            Check(nonGetRequests == 0, "Filling a Search login did not submit the fixture form.");
        }
        finally
        {
            window.CloseRequested();
            (app.Prefs.ProvePasswordFill, app.Prefs.PrivateTabsInSeparateWindow) = saved;
        }

        Task<SavedLoginFillResult> Fill(TabPage page) => page.FillSavedLoginForSmoke(proof, store, () =>
        {
            prompts++;
            return Task.FromResult(grant);
        }).WaitAsync(token);

        async Task Open(TabPage page, string host, string path)
        {
            if (page.Tab.Url == Address.Blank) window.Navigate(host + path);
            else page.Core!.Navigate(host + path);
            await WaitFor(page, path, token);
            // Let the page finish its queued WebView focus and layout work before focusing the test field.
            await Idle(window, token);
            await page.Execute(path switch
            {
                "/unfocused" => "document.querySelector('#name').focus()",
                "/frame" => "document.querySelector('iframe').contentDocument?.querySelector('#password')?.focus()",
                _ => "document.querySelector('#password')?.focus()"
            });
        }

        void Intercept(CoreWebView2 core)
        {
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                CoreWebView2WebResourceRequestSourceKinds.All);
            core.WebResourceRequested += (_, args) =>
            {
                var address = new Uri(args.Request.Uri);
                if (args.Request.Method != "GET") nonGetRequests++;
                var method = address.AbsolutePath == "/get" ? "get" : "post";
                var action = address.AbsolutePath == "/foreign-action" ? other + "/submit" : "/submit";
                var target = address.AbsolutePath == "/blank" ? "target='_blank'" : "";
                var readOnly = address.AbsolutePath == "/read-only" ? "readonly" : "";
                var existing = address.AbsolutePath == "/occupied" ? "value='synthetic-existing'" : "";
                var submitOverride = address.AbsolutePath == "/submit-override" ? "formaction='" + other + "/submit'" : "";
                var body = address.AbsolutePath == "/frame" ? "<iframe src='/nested'></iframe>" : $"""
                    <form method='{method}' action='{action}' {target}>
                    <input id='name' name='username' autocomplete='username'>
                    <input id='password' name='password' type='password' autocomplete='current-password' {readOnly} {existing}>
                    <button {submitOverride}>Sign in</button>
                    </form>
                    """;
                var html = "<!doctype html><meta charset='utf-8'>" + body +
                    "<script>window.inputEvents = 0; addEventListener('input', () => inputEvents++);</script>";
                var data = Encoding.UTF8.GetBytes(html);
                args.Response = core.Environment.CreateWebResourceResponse(new MemoryStream(data, writable: false),
                    200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n");
            };
        }
    }

    private sealed class PasswordFixtureStore : ISavedLoginStore
    {
        private readonly Dictionary<SavedLoginSite, SavedLogin> logins = [];
        internal int Reads;
        public bool Contains(SavedLoginSite site) => logins.ContainsKey(site);
        public SavedLogin? Read(SavedLoginSite site)
        {
            Reads++;
            return logins.GetValueOrDefault(site);
        }
        public void Save(SavedLoginSite site, SavedLogin login) => logins[site] = login;
        public void Remove(SavedLoginSite site) => logins.Remove(site);
    }
}
