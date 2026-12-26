using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private const string StrongPasswordWorld = "Search Strong Passwords";
    private readonly Dictionary<int, string> strongPasswordContexts = [];
    private ulong? strongPasswordNavigation;
    private long strongPasswordMenu;

    private async Task InstallStrongPasswordMenu(CoreWebView2 core)
    {
        if (Tab.Private || IsPeek) return;
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextCreated").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var context = json.RootElement.GetProperty("context");
            if (context.GetProperty("name").GetString() == StrongPasswordWorld &&
                context.TryGetProperty("uniqueId", out var unique) && unique.GetString() is { Length: > 0 } id)
                strongPasswordContexts[context.GetProperty("id").GetInt32()] = id;
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextDestroyed").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var context = json.RootElement.GetProperty("executionContextId").GetInt32();
            if (strongPasswordContexts.TryGetValue(context, out var saved) &&
                (!json.RootElement.TryGetProperty("executionContextUniqueId", out var unique) || unique.GetString() == saved))
                strongPasswordContexts.Remove(context);
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextsCleared").DevToolsProtocolEventReceived += (_, _) =>
            strongPasswordContexts.Clear();
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Runtime.enable", "{}");
            if (disposed) return;
            await core.CallDevToolsProtocolMethodAsync("Page.addScriptToEvaluateOnNewDocument",
                JsonSerializer.Serialize(new { worldName = StrongPasswordWorld, source = StrongPasswordFields }));
            if (disposed) return;
            core.NavigationCompleted += (_, args) =>
            {
                if (args.NavigationId == currentNavigationId)
                    strongPasswordNavigation = args.IsSuccess ? args.NavigationId : null;
            };
            core.ContextMenuRequested += (_, args) => AddStrongPasswordMenu(core, args);
        }
        catch (Exception error) when (StrongPasswordUnavailable(error)) { }
    }

    private async void AddStrongPasswordMenu(CoreWebView2 core, CoreWebView2ContextMenuRequestedEventArgs args)
    {
        var menu = ++strongPasswordMenu;
        var window = owner;
        var tab = Tab;
        try
        {
            var target = args.ContextMenuTarget;
            if (args.Handled || !target.IsEditable) return;
            // WebView2 can report a main-document edit with matching URLs and a false main-frame flag.
            // The isolated world independently requires a trusted event in the top document.
            var targetsMainDocument = target.PageUri == core.Source && target.FrameUri == target.PageUri;

            using var deferral = args.GetDeferral();
            if (await RequestStrongPasswordCommand(core, menu, targetsMainDocument) is not { } use || args.Handled)
                return;

            var entry = core.Environment.CreateContextMenuItem(StrongPasswords.MenuLabel, null,
                CoreWebView2ContextMenuItemKind.Command);
            entry.CustomItemSelected += (_, _) =>
            {
                _ = window.Dispatcher.BeginInvoke(async () =>
                {
                    if (!await use() && !window.IsClosed && window.Active == tab)
                        window.Status("Check the password fields and the site's password rules.");
                });
            };
            args.MenuItems.Insert(0, entry);
        }
        catch (Exception error) when (StrongPasswordUnavailable(error) || error is TimeoutException) { }
    }

    private async Task<Func<Task<bool>>?> RequestStrongPasswordCommand(CoreWebView2 core, long menu, bool mainFrame)
    {
        var window = owner;
        var tab = Tab;
        var nav = currentNavigationId;
        var page = Source;
        if (!StillHere() || page is null) return null;
        var token = Guid.NewGuid().ToString("N");
        if (await ProbeStrongPassword(core, token, page.GetLeftPart(UriPartial.Authority))
                .WaitAsync(TimeSpan.FromSeconds(1)) is not { } context || !StillHere()) return null;

        return async () =>
        {
            if (!StillHere()) return false;
            strongPasswordMenu++;
            return await FillStrongPassword(core, context, token);
        };

        bool StillHere() => !disposed && visible && !IsPeek && !Loading && !window.IsClosed && window.IsVisible &&
            owner == window && Tab == tab && window.Active == tab &&
            StrongPasswords.CanOffer(app.Prefs.GeneratesPasswords, tab.Private || window.PrivateWindow, mainFrame, page) &&
            menu == strongPasswordMenu && nav == currentNavigationId &&
            nav == strongPasswordNavigation && Core == core && Source?.AbsoluteUri == page?.AbsoluteUri;
    }

    private async Task<string?> ProbeStrongPassword(CoreWebView2 core, string token, string origin)
    {
        using var tree = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
        var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
        using var world = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
            JsonSerializer.Serialize(new { frameId, worldName = StrongPasswordWorld })));
        if (!world.RootElement.TryGetProperty("executionContextId", out var id) ||
            !strongPasswordContexts.TryGetValue(id.GetInt32(), out var uniqueContextId)) return null;
        var expression = $"globalThis.searchStrongPasswords?.offer({JsonSerializer.Serialize(token)}, " +
            $"{JsonSerializer.Serialize(origin)}, {StrongPasswords.Length}) === true";
        return await StrongPasswordResult(core, "Runtime.evaluate", new { expression, uniqueContextId,
            returnByValue = true, silent = true }) ? uniqueContextId : null;
    }

    private static async Task<bool> FillStrongPassword(CoreWebView2 core, string uniqueContextId, string token)
    {
        try
        {
            // The context ID is system-unique across navigations and renderer processes.
            return await StrongPasswordResult(core, "Runtime.callFunctionOn", new
            {
                uniqueContextId,
                functionDeclaration = "function (token, password) { return globalThis.searchStrongPasswords?.fill(token, password) === true; }",
                arguments = new[] { new { value = token }, new { value = StrongPasswords.Generate() } },
                returnByValue = true,
                silent = true
            });
        }
        catch (Exception error) when (StrongPasswordUnavailable(error)) { return false; }
    }

    private static async Task<bool> StrongPasswordResult(CoreWebView2 core, string method, object parameters)
    {
        using var reply = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync(method, JsonSerializer.Serialize(parameters)));
        return !reply.RootElement.TryGetProperty("exceptionDetails", out _) &&
            reply.RootElement.TryGetProperty("result", out var result) && result.TryGetProperty("value", out var value) &&
            value.ValueKind == JsonValueKind.True;
    }

    private static bool StrongPasswordUnavailable(Exception error) =>
        error is InvalidOperationException or ArgumentException or COMException or JsonException or KeyNotFoundException;

    private const string StrongPasswordFields = """
        (() => {
          if (window !== window.top || location.protocol !== 'https:' || !isSecureContext) return;

          const formElements = Object.getOwnPropertyDescriptor(HTMLFormElement.prototype, 'elements').get;
          const setValue = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
          let gesture, offer;

          window.addEventListener('contextmenu', event => {
            if (!event.isTrusted) return;
            offer = null;
            const box = event.target;
            gesture = box instanceof HTMLInputElement ? { box: new WeakRef(box), when: performance.now() } : null;
          }, true);
          window.addEventListener('focusin', event => {
            if (offer && event.target !== offer.fields[0].deref()) offer = null;
          }, true);

          function autocomplete(box) {
            return (box.getAttribute('autocomplete') ?? '').trim().toLowerCase().replace(/^section-\S+\s+/, '');
          }

          function postHere(action, method) {
            if (method?.toLowerCase() !== 'post') return false;
            const url = action ? URL.parse(action, document.baseURI) : URL.parse(location.href);
            return url?.protocol === 'https:' && url.origin === location.origin && !url.username && !url.password;
          }

          function empty(box) {
            // Native constraint validation answers whether it is empty, without reading its value.
            if (box.required) return box.validity.valueMissing;
            box.required = true;
            try { return box.validity.valueMissing; }
            finally { box.required = false; }
          }

          function accepts(box, length) {
            const bounds = box.getBoundingClientRect();
            if (box.hasAttribute('is') || box.matches(':disabled, :autofill') || box.readOnly ||
                box.getRootNode() !== document || box.closest('[inert], [aria-hidden="true"]') ||
                !box.checkVisibility({ opacityProperty: true, visibilityProperty: true }) ||
                bounds.width < 4 || bounds.height < 4 || box.minLength > length ||
                (box.maxLength >= 0 && box.maxLength < length) || box.hasAttribute('passwordrules') ||
                /^(numeric|decimal|tel)$/i.test(box.inputMode)) return false;
            const hints = [box.id, box.name, box.placeholder, box.getAttribute('aria-label'),
              ...Array.from(box.labels, label => label.textContent)].join(' ')
              .replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase();
            return !/\b(?:(?:t|h)?otp|pin|passcode|(?:current|existing|old)[\s_-]+password|(?:sms|verification|security|authentication)[\s_-]*code|one[\s_-]*time)\b/.test(hints) && empty(box);
          }

          function matches(box, length) {
            if (!(box instanceof HTMLInputElement) || box !== document.activeElement ||
                box.type !== 'password' || autocomplete(box) !== 'new-password' || !box.form) return null;
            const form = box.form;
            const action = form.getAttribute('action');
            const method = form.getAttribute('method');
            if (!postHere(action, method)) return null;
            const controls = Array.from(formElements.call(form));
            const submits = controls.filter(control => control.type === 'submit').concat(
              Array.from(document.querySelectorAll('input[type="image"]')).filter(control => control.form === form));
            if (submits.some(button => !postHere(button.getAttribute('formaction') ?? action,
                button.getAttribute('formmethod') ?? method) ||
                /\b(?:log[\s_-]*in|sign[\s_-]*in)\b/i.test(button.textContent + ' ' + button.getAttribute('value')))) return null;
            const fields = controls.filter(control => control instanceof HTMLInputElement && control.type === 'password');
            if (controls.some(control => autocomplete(control) === 'new-password' && !fields.includes(control))) return null;
            if (fields[0] && autocomplete(fields[0]) === 'current-password') fields.shift();
            if (fields[0] !== box || fields.length > 2 ||
                !fields.every(field => autocomplete(field) === 'new-password' && accepts(field, length))) return null;
            return fields;
          }

          globalThis.searchStrongPasswords = Object.freeze({
            offer(token, origin, length) {
              const picked = gesture;
              gesture = offer = null;
              if (!picked || location.origin !== origin || performance.now() - picked.when > 1500) return false;
              const box = picked.box.deref();
              const fields = matches(box, length);
              if (!fields) return false;
              offer = { token, fields: fields.map(field => new WeakRef(field)), form: new WeakRef(box.form), href: location.href };
              return true;
            },
            fill(token, password) {
              const picked = offer;
              offer = null;
              if (!picked || picked.token !== token || picked.href !== location.href) return false;
              const box = picked.fields[0].deref();
              const fields = matches(box, password.length);
              if (!fields || box.form !== picked.form.deref() || fields.length !== picked.fields.length ||
                  fields.some((field, index) => field !== picked.fields[index].deref())) return false;

              const probe = document.createElement('input');
              probe.type = 'password';
              setValue.call(probe, password);
              for (const field of fields) {
                if (!field.pattern) continue;
                probe.pattern = field.pattern;
                if (probe.validity.patternMismatch) return false;
              }
              // Set both fields before dispatching events that might change the form.
              for (const field of fields) setValue.call(field, password);
              for (const field of fields) {
                field.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
                field.dispatchEvent(new Event('change', { bubbles: true }));
              }
              return true;
            }
          });
        })();
        """;
}
