namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseWebTyping(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("Web typing tests require a loopback test profile.");

        var saved = app.Prefs.Autocorrect;
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
        try
        {
            await SetAutocorrect(true);
            var page = window.GetPage(window.OpenTab(origin + "/typing"));
            await WaitFor(page, "/typing", token);
            Check(await page.Execute("'autocorrect' in HTMLElement.prototype") == "true",
                "The smoke runtime needs WebView2 support for the autocorrect hint.");

            await page.Execute("""
                document.body.innerHTML = `
                  <form autocorrect="on">
                    <input id="implicit" spellcheck="false" autocomplete="off" value="test text">
                    <input id="sensitive" type="password">
                    <input id="url" type="url">
                    <textarea id="explicit" autocorrect="ON"></textarea>
                    <textarea id="authorOff" autocorrect="off"></textarea>
                    <div id="editor" contenteditable="plaintext-only">Editable</div>
                    <div id="static" contenteditable="false">Uneditable</div>
                  </form><div id="shadow"></div><iframe srcdoc="<textarea id='area'></textarea>"></iframe>`;
                document.getElementById('shadow').attachShadow({mode: 'open'}).innerHTML = '<textarea></textarea>';
                globalThis.typingHint = id => document.getElementById(id).getAttribute('autocorrect');
                globalThis.frameArea = () => document.querySelector('iframe').contentDocument?.getElementById('area');
                globalThis.shadowArea = () => document.getElementById('shadow').shadowRoot.querySelector('textarea');
                """);
            await WaitForDocumentCheck(page, "Boolean(frameArea())", "The local child document should be ready.", token);
            Check(await page.Execute("typingHint('implicit') === null && typingHint('explicit') === 'ON' && frameArea().autocorrect === true") == "true",
                "Allowing autocorrect keeps the page's original HTML hints.");

            await SetAutocorrect(false);
            await page.Execute("shadowArea().focus()");
            await WaitForDocumentCheck(page, """
                ['implicit', 'explicit', 'authorOff', 'editor'].every(id => typingHint(id) === 'off') &&
                ['implicit', 'explicit', 'authorOff', 'editor'].every(id => !document.getElementById(id).autocorrect) &&
                ['sensitive', 'url', 'static'].every(id => typingHint(id) === null) &&
                frameArea().autocorrect === false && shadowArea().autocorrect === false
                """, "Turning autocorrect off updates eligible fields, a loaded iframe and a focused shadow editor.", token);

            await page.Execute("""
                document.getElementById('explicit').setAttribute('autocorrect', 'off');
                globalThis.detachedTypingEditor = document.getElementById('editor');
                detachedTypingEditor.remove();
                document.body.insertAdjacentHTML('beforeend', '<textarea id="dynamic"></textarea>');
                """);
            await WaitForDocumentCheck(page, "typingHint('dynamic') === 'off' && !detachedTypingEditor.hasAttribute('autocorrect')",
                "New fields get the preference and detached fields recover their original hint.", token);

            await SetAutocorrect(true);
            await WaitForDocumentCheck(page, """
                typingHint('implicit') === null && typingHint('explicit') === 'off' &&
                typingHint('authorOff') === 'off' && typingHint('dynamic') === null &&
                frameArea().autocorrect === true && shadowArea().autocorrect === true &&
                document.getElementById('implicit').getAttribute('spellcheck') === 'false' &&
                document.getElementById('implicit').getAttribute('autocomplete') === 'off' &&
                document.getElementById('implicit').value === 'test text'
                """, "Allowing autocorrect restores page hints and keeps the existing document and field contents.", token);

            await SetAutocorrect(false);
            page.Navigate(new Uri(origin + "/typing-next"));
            await WaitFor(page, "/typing-next", token);
            await page.Execute("document.body.insertAdjacentHTML('beforeend', '<textarea id=next></textarea>')");
            await WaitForDocumentCheck(page, "document.getElementById('next').autocorrect === false",
                "The preference also applies to newly navigated documents.", token);
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.Prefs.Autocorrect = saved;
            await app.ApplyWebTypingPreference();
        }

        Task SetAutocorrect(bool allow)
        {
            app.Prefs.Autocorrect = allow;
            return app.ApplyWebTypingPreference().WaitAsync(token);
        }
    }
}
