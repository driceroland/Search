using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseTranslate(App app, string origin, CancellationToken token)
    {
        var old = app.Prefs.TranslateTarget;
        var window = app.OpenWindow();
        try
        {
            app.Prefs.TranslateTarget = "en";
            var page = window.GetPage(window.OpenTab(origin + "/translate-fixture"));
            await WaitFor(page, "/translate-fixture", token);
            await Fixture(page);
            await WaitForDocumentCheck(page, "Boolean(document.querySelector('iframe').contentDocument?.querySelector('#frame'))",
                "The loopback translation frame should load.", token);
            var cross = await CrossOriginFrame(page, new Uri(origin).Port, token);
            var requests = new List<string>();
            page.TranslationTestEngine = (source, target, texts, _) =>
            {
                Check(source == "fr" && target == "en", "Translation gets the page language and saved target.");
                requests.AddRange(texts);
                return Task.FromResult(texts.Select(text => text.Replace("Bonjour", "Hello").Replace("le musée", "the museum")
                    .Replace("Texte", "Text")).ToArray());
            };
            window.ExecuteCommand("view.translate");
            await Mark(page, TranslationPhase.Done, token);
            Check(await page.Execute("""
                window.link === document.querySelector('#phrase a') && window.first === document.querySelector('#phrase').firstChild &&
                document.querySelector('#phrase').textContent === '  Hello the museum !  ' &&
                document.querySelector('#phrase a').getAttribute('href') === '#museum' &&
                document.querySelector('#photo').getAttribute('alt') === 'Hello' &&
                document.querySelector('#photo').getAttribute('aria-label') === 'Text alternatif' &&
                document.querySelector('#photo').getAttribute('title') === 'Text du titre' &&
                document.querySelector('#field').placeholder === 'Text du champ' &&
                document.querySelector('#field').value === 'Bonjour' &&
                document.querySelector('code').textContent === 'Bonjour' &&
                document.querySelector('[contenteditable]').textContent === 'Bonjour' &&
                document.querySelector('[translate="no"]').textContent === 'Bonjour' &&
                document.querySelector('.notranslate').textContent === 'Bonjour' &&
                document.querySelector('[lang="en"]').textContent === 'Hello already' &&
                document.querySelector('#host').shadowRoot.querySelector('span').textContent === 'Hello' &&
                document.querySelector('iframe').contentDocument.querySelector('#frame').textContent === 'Hello' &&
                window.Translator === window.siteTranslator
                """) == "true", "Translation keeps nodes and links, updates permitted attributes and reaches shadow DOM and frame text.");
            Check(requests.Count(value => value == "Bonjour") == 1, "A repeated string crosses the isolated translation boundary only once.");
            Check(await cross.ExecuteScriptAsync("document.querySelector('p').textContent") == "\"Hello\"",
                "Translation reaches the loopback iframe in a different renderer process.");

            await page.Execute("""
                document.querySelector('#photo').title = 'Le site a changé';
                document.body.insertAdjacentHTML('beforeend', '<p id="arrived">Bonjour</p>');
                """);
            await WaitForDocumentCheck(page, "document.querySelector('#arrived').textContent === 'Hello'",
                "New page text should be translated.", token);
            ClickTranslationAction(page, "Show Original");
            await Mark(page, null, token);
            Check(await page.Execute("""
                document.querySelector('#phrase').textContent === '  Bonjour le musée !  ' &&
                document.querySelector('#photo').getAttribute('alt') === 'Bonjour' &&
                document.querySelector('#photo').getAttribute('title') === 'Le site a changé' &&
                document.querySelector('#arrived').textContent === 'Bonjour' &&
                document.querySelector('#host').shadowRoot.querySelector('span').textContent === 'Bonjour' &&
                document.querySelector('iframe').contentDocument.querySelector('#frame').textContent === 'Bonjour'
                """) == "true", "Show Original restores exact text and preserves later site edits.");
            Check(await cross.ExecuteScriptAsync("document.querySelector('p').textContent") == "\"Bonjour\"",
                "Show Original restores the other-origin frame.");

            var entered = new TaskCompletionSource();
            var delayed = new TaskCompletionSource<string[]>();
            await page.Execute("for(let i = 0; i < 50; i++) document.body.insertAdjacentHTML('beforeend', `<p>Bonjour ${i}</p>`);");
            var batches = 0;
            page.TranslationTestEngine = (_, _, texts, _) =>
            {
                if (++batches == 1) return Task.FromResult(texts.Select(text => text.Replace("Bonjour", "Hello")).ToArray());
                entered.TrySetResult();
                return delayed.Task;
            };
            window.ExecuteCommand("view.translate");
            await entered.Task.WaitAsync(token);
            Check(page.TranslationStatus?.Action == "Stop Translation" &&
                await page.Execute("document.querySelector('#phrase').textContent.startsWith('  Hello')") == "true",
                "Translation applies the visible batch before it finishes the rest of the page.");
            ClickTranslationAction(page, "Stop Translation");
            await Mark(page, null, token);
            delayed.SetResult(["Late translation"]);
            await Idle(window, token);
            Check(await page.Execute("document.querySelector('#phrase').textContent === '  Bonjour le musée !  '") == "true",
                "Stopping leaves the original and a late model response is ignored.");

            entered = new TaskCompletionSource();
            delayed = new TaskCompletionSource<string[]>();
            page.TranslationTestEngine = (_, _, _, _) => { entered.TrySetResult(); return delayed.Task; };
            window.ExecuteCommand("view.translate");
            await entered.Task.WaitAsync(token);
            page.Navigate(new Uri(origin + "/translate-next"));
            await WaitFor(page, "/translate-next", token);
            await Mark(page, null, token);
            delayed.SetResult(["Late translation"]);
            await Idle(window, token);
            Check(await page.Execute("document.querySelector('h1').textContent") == "\"Local test page\"",
                "A run canceled by navigation cannot mark or alter the replacement document.");

            await Fixture(page);
            page.TranslationTestEngine = (_, _, _, _) => throw new TranslationFailure("The test's on-device model is unavailable.");
            window.ExecuteCommand("view.translate");
            await Mark(page, TranslationPhase.Failed, token);
            Check(page.TranslationStatus?.Heading == "The test's on-device model is unavailable." &&
                await page.Execute("document.querySelector('#phrase').textContent.startsWith('  Bonjour')") == "true",
                "An unavailable model reports its failure and leaves the page original.");

            await page.Execute("document.documentElement.lang = 'en'; document.title = 'English'; document.body.textContent = 'Already English';");
            window.ExecuteCommand("view.translate");
            await Mark(page, TranslationPhase.Failed, token);
            Check(page.TranslationStatus?.Heading == "This page is already in English.", "The target language is reported without invoking the model.");

            await Fixture(page);
            app.Prefs.TranslateTarget = "qaa";
            page.TranslationTestEngine = null;
            window.ExecuteCommand("view.translate");
            await Mark(page, TranslationPhase.Failed, token);
            Check(page.TranslationStatus?.Heading.Contains("unavailable", StringComparison.OrdinalIgnoreCase) == true &&
                await page.Execute("!window.siteTranslatorCalled && document.querySelector('#phrase').textContent.startsWith('  Bonjour')") == "true",
                "The actual runtime reports unavailable translation without consulting a page-defined Translator.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.Prefs.TranslateTarget = old;
        }

        static async Task Fixture(TabPage page)
        {
            await page.Execute("""
                document.documentElement.lang = 'fr-FR';
                document.title = 'Bonjour';
                document.body.innerHTML = `
                  <p id="phrase">  Bonjour <a href="#museum">le musée</a> !  </p>
                  <img id="photo" alt="Bonjour" title="Texte du titre" aria-label="Texte alternatif">
                  <input id="field" placeholder="Texte du champ" value="Bonjour">
                  <div><code>Bonjour</code></div>
                  <p contenteditable>Bonjour</p>
                  <p translate="no">Bonjour</p>
                  <p class="notranslate">Bonjour</p>
                  <p lang="en">Hello already</p>
                  <div id="host"></div>
                  <iframe srcdoc="&lt;html lang='fr'&gt;&lt;p id='frame'&gt;Bonjour&lt;/p&gt;&lt;/html&gt;"></iframe>`;
                document.querySelector('#host').attachShadow({mode:'open'}).innerHTML = '<span>Bonjour</span>';
                window.link = document.querySelector('#phrase a');
                window.first = document.querySelector('#phrase').firstChild;
                window.siteTranslator = {availability() { window.siteTranslatorCalled = true; return 'unavailable'; }};
                Object.defineProperty(window, 'Translator', {value: window.siteTranslator, configurable: true});
                """);
        }

        static void ClickTranslationAction(TabPage page, string label)
        {
            var button = VisualChildren(page.View).OfType<Button>().Single(control =>
                System.Windows.Automation.AutomationProperties.GetName(control) == label);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }

        static async Task<CoreWebView2Frame> CrossOriginFrame(TabPage page, int port, CancellationToken token)
        {
            var ready = new TaskCompletionSource<CoreWebView2Frame>();
            var core = page.Core!;
            EventHandler<CoreWebView2FrameCreatedEventArgs> created = (_, args) => ready.TrySetResult(args.Frame);
            core.FrameCreated += created;
            try
            {
                await page.Execute($"document.body.insertAdjacentHTML('beforeend', '<iframe src=\"http://localhost:{port}/translate-cross\"></iframe>');");
                var frame = await ready.Task.WaitAsync(token);
                for (var attempt = 0; attempt < 160; attempt++)
                {
                    if (await frame.ExecuteScriptAsync("location.hostname === 'localhost' && document.readyState === 'complete'") == "true")
                    {
                        await frame.ExecuteScriptAsync("document.documentElement.lang = 'fr'; document.body.innerHTML = '<p>Bonjour</p>';");
                        return frame;
                    }
                    await Task.Delay(35, token);
                }
                throw new InvalidOperationException("The other-origin loopback iframe did not load.");
            }
            finally { core.FrameCreated -= created; }
        }

        static async Task Mark(TabPage page, TranslationPhase? phase, CancellationToken stop)
        {
            for (var attempt = 0; attempt < 160; attempt++)
            {
                if (page.TranslationStatus?.Phase == phase) return;
                if (phase != TranslationPhase.Failed && page.TranslationStatus is { Phase: TranslationPhase.Failed } failed)
                    throw new InvalidOperationException(failed.Heading);
                await Task.Delay(35, stop);
            }
            throw new InvalidOperationException($"Expected translation phase {phase}, saw {page.TranslationStatus}.");
        }
    }
}
