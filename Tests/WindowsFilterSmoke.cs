using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFilters(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        app.Prefs.UsesCustomFilters = true;
        app.Prefs.Shield = true;
        app.Prefs.CustomFilters = """
            127.0.0.1##.custom-slot
            /my-blocked-endpoint$xhr,domain=127.0.0.1
            @@/my-blocked-endpoint/allowed$xhr
            /filter-json$xhr,redirect=noopjson,domain=127.0.0.1
            """;
        await app.Filters.Update(app.Prefs).WaitAsync(token);
        var page = window.GetPage(window.OpenTab(origin + "/custom-filter"));
        await WaitFor(page, "/custom-filter", token);
        await page.Execute("document.body.insertAdjacentHTML('beforeend', '<div class=custom-slot>Test</div>')");
        const string hidden = "getComputedStyle(document.querySelector('.custom-slot')).display==='none'";
        await Expect(hidden, "Custom CSS hides matching elements.");
        await page.Execute("""
            Promise.all([fetch('/my-blocked-endpoint'),fetch('/my-blocked-endpoint/allowed'),fetch('/filter-json')])
                .then(async ([block, allow, json]) => {
                    window.filterResult = [block.status,allow.status,json.status,await json.text(),json.headers.get('Content-Type')];
                });
            """);
        await Expect("!!window.filterResult", "Custom network filters return web responses.");
        var result = await page.Execute("window.filterResult");
        Check(result == """[403,200,200,"{}","application/json"]""", "Blocked, allowed and local JSON requests returned " + result);
        await page.Execute("""
            (async () => {
              const results = [];
              for (const method of ['GET','POST','HEAD','PUT','DELETE']) {
                const r = await fetch('/filter-json', {method});
                results.push(r.status + ':' + await r.text());
              }
              for (const method of ['GET','POST','PUT']) {
                const result = await new Promise(resolve => {
                  const xhr = new XMLHttpRequest();
                  xhr.open(method, '/filter-json');
                  xhr.responseType = 'json';
                  xhr.onload = () => resolve(xhr.status + ':' + JSON.stringify(xhr.response));
                  xhr.onerror = () => resolve('failed');
                  xhr.send();
                });
                results.push(result);
              }
              window.methodResults = results;
            })();
            """);
        await Expect("!!window.methodResults", "Local replacements work with both Fetch and XMLHttpRequest.");
        var methods = await page.Execute("window.methodResults");
        Check(methods == """["200:{}","200:{}","200:","200:{}","200:{}","200:{}","200:{}","200:{}"]""",
            "Expected JSON for Fetch and XMLHttpRequest methods and an empty HEAD response. Received " + methods);
        app.Prefs.PausedShieldSites.Add("127.0.0.1");
        await page.ApplyCustomFilters();
        await Expect("!(" + hidden + ")", "Pausing Shield restores hidden elements.");
        await page.Execute("fetch('/my-blocked-endpoint?new').then(r=>window.pauseResult=r.status)");
        await Expect("window.pauseResult===200", "Pausing Shield stops network blocking.");
        app.Prefs.PausedShieldSites.Clear();
        await page.ApplyCustomFilters();
        await Expect(hidden, "Unpausing Shield restores filters.");
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
        search.Text = "My filters";
        await WaitForSettingsSearch(window, settings, search.Text, token);
        await Idle(window, token);
        var editor = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "My filters");
        Check(editor.Text.Contains("custom-slot") && editor.AcceptsReturn, "The filter editor shows saved rules.");
        editor.Text = "127.0.0.1##.edited-slot";
        VisualChildren(settings).OfType<Button>().Single(button => AutomationProperties.GetName(button) == "Save my filters")
            .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        await Idle(window, token);
        while (app.Filters.Busy) await Task.Delay(20, token);
        await page.Execute("document.body.insertAdjacentHTML('beforeend', '<div class=edited-slot>New rule</div>')");
        const string edited = "getComputedStyle(document.querySelector('.edited-slot')).display==='none'";
        await Expect("!(" + hidden + ") && " + edited, "Saving replaces the rules on open pages.");
        var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box => AutomationProperties.GetName(box) == "Use my own filters");
        toggle.IsChecked = false;
        toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Check(!app.Prefs.UsesCustomFilters, "Privacy settings turn off the saved filters.");
        await Expect("!(" + edited + ")", "Disabling custom filters removes the current sheet.");
        search.Clear();
        await Expect("!(" + hidden + ")", "Disabling custom filters removes only their sheet.");

        async Task Expect(string expression, string description)
        {
            for (var n = 0; n < 60; n++)
            {
                if (await page.Execute(expression) == "true") return;
                await Task.Delay(35, token);
            }
            throw new InvalidOperationException(description);
        }
    }
}
