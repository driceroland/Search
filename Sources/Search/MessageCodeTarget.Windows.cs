using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private const string MessageCodeWorld = "Search Message Codes";
    private static readonly TimeSpan MessageCodeTimeout = TimeSpan.FromSeconds(1);
    private readonly Dictionary<int, string> messageCodeContexts = [];
    private ulong? messageCodeNavigation;
    private long messageCodeMenu;
    private bool messageCodeCertificateError;
    private bool messageCodeSecurePage;
    private Func<string?>? messageCodeClipboardForTest;

    private async Task InstallMessageCodesAsync(CoreWebView2 core)
    {
        if (Tab.Private || IsPeek || popup) return;
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextCreated").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var context = json.RootElement.GetProperty("context");
            if (context.GetProperty("name").GetString() == MessageCodeWorld &&
                context.TryGetProperty("uniqueId", out var unique) && unique.GetString() is { Length: > 0 } id)
                messageCodeContexts[context.GetProperty("id").GetInt32()] = id;
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextDestroyed").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var id = json.RootElement.GetProperty("executionContextId").GetInt32();
            if (messageCodeContexts.TryGetValue(id, out var saved) &&
                (!json.RootElement.TryGetProperty("executionContextUniqueId", out var unique) || unique.GetString() == saved))
                messageCodeContexts.Remove(id);
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextsCleared").DevToolsProtocolEventReceived += (_, _) =>
            messageCodeContexts.Clear();
        core.GetDevToolsProtocolEventReceiver("Security.visibleSecurityStateChanged").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var state = json.RootElement.GetProperty("visibleSecurityState");
            var level = state.GetProperty("securityState").GetString();
            // Locally intercepted test documents have an HTTPS URL without a real TLS connection.
            messageCodeSecurePage = state.GetProperty("securityStateIssueIds").GetArrayLength() == 0 &&
                (level == "secure" || level == "neutral" && app.IsTest && Source?.IsLoopback == true);
            if (!messageCodeSecurePage) messageCodeMenu++;
        };
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Security.enable", "{}");
            if (disposed) return;
            await core.CallDevToolsProtocolMethodAsync("Runtime.enable", "{}");
            if (disposed) return;
            await core.CallDevToolsProtocolMethodAsync("Page.addScriptToEvaluateOnNewDocument",
                JsonSerializer.Serialize(new { worldName = MessageCodeWorld, source = MessageCodeFields }));
            if (disposed) return;
            core.NavigationStarting += (_, args) =>
            {
                if (!args.IsRedirected) messageCodeCertificateError = false;
                messageCodeNavigation = null;
                messageCodeSecurePage = false;
                messageCodeMenu++;
            };
            core.SourceChanged += (_, args) =>
            {
                if (args.IsNewDocument) messageCodeNavigation = null;
                messageCodeMenu++;
            };
            core.NavigationCompleted += (_, args) =>
            {
                // WebView2 reports the TLS interstitial as a failed navigation.
                if (args.NavigationId == currentNavigationId)
                    messageCodeNavigation = args.IsSuccess && !messageCodeCertificateError ? args.NavigationId : null;
            };
            core.ServerCertificateErrorDetected += (_, _) =>
            {
                messageCodeCertificateError = true;
                messageCodeNavigation = null;
                messageCodeMenu++;
            };
            control.IsVisibleChanged += (_, _) => messageCodeMenu++;
            core.ContextMenuRequested += (_, args) => AddMessageCodeMenu(core, args);
        }
        catch (Exception error) when (MessageCodeUnavailable(error)) { }
    }

    private async void AddMessageCodeMenu(CoreWebView2 core, CoreWebView2ContextMenuRequestedEventArgs args)
    {
        var menu = ++messageCodeMenu;
        if (!app.Prefs.OffersMessageCodes || args.Handled) return;
        try
        {
            var target = args.ContextMenuTarget;
            if (!target.IsEditable || target.PageUri != core.Source || target.FrameUri != target.PageUri) return;

            // Some WebView2 versions leave the main-frame flag false for an edit in the
            // main document. Require the isolated top-frame gesture to hit the native point.
            var dpi = VisualTreeHelper.GetDpi(control);
            var location = args.Location;
            var point = target.IsRequestedForMainFrame ? null : new
            {
                x = location.X / (dpi.DpiScaleX * control.ZoomFactor),
                y = location.Y / (dpi.DpiScaleY * control.ZoomFactor)
            };

            using var deferral = args.GetDeferral();
            if (await RequestMessageCodeCommand(core, menu, ReadMessageCodeClipboard, point) is not { } select || args.Handled)
                return;

            var entry = core.Environment.CreateContextMenuItem(MessageCodeTarget.MenuLabel, null,
                CoreWebView2ContextMenuItemKind.Command);
            // Return from WebView2's menu callback before calling into WebView2 again.
            entry.CustomItemSelected += (_, _) => owner.Dispatcher.BeginInvoke(async () => { await select(); });
            args.MenuItems.Insert(0, entry);
        }
        catch (Exception error) when (MessageCodeUnavailable(error)) { }
    }

    private string? ReadMessageCodeClipboard() => app.IsTest ? messageCodeClipboardForTest?.Invoke() :
        System.Windows.Clipboard.GetText(TextDataFormat.UnicodeText);

    private async Task<Func<Task<bool>>?> RequestMessageCodeCommand(CoreWebView2 core, long menu, Func<string?> readClipboard, object? point)
    {
        var window = owner;
        var tab = Tab;
        var navigation = currentNavigationId;
        var address = Source;
        var href = core.Source;
        if (!StillHere()) return null;
        var token = Guid.NewGuid().ToString("N");
        if (await ProbeMessageCode(core, token, href, point).WaitAsync(MessageCodeTimeout) is not { } context || !StillHere())
            return null;

        return Select;

        async Task<bool> Select()
        {
            if (!StillHere()) return false;
            var selection = ++messageCodeMenu;
            // A stale native menu must not even read the clipboard.
            try
            {
                if (!await MessageCodeResult(core, context, "prepare", token) || !StillHere(selection)) return false;
                var code = MessageCodeTarget.ReadCode(readClipboard());
                if (!StillHere(selection)) return false;
                if (code is null)
                {
                    window.Status("Copy a verification code and try again.");
                    return false;
                }
                return await MessageCodeResult(core, context, "fill", token, code);
            }
            catch (Exception error) when (MessageCodeUnavailable(error)) { return false; }
        }

        bool StillHere(long? selection = null) => !disposed && visible && control.IsVisible && !Loading &&
            !IsPeek && !popup && !window.IsClosed && window.IsActive && window.IsVisible && !window.Transient &&
            owner == window && Tab == tab && window.Active == tab && app.GlobalField == null &&
            MessageCodeTarget.CanOffer(app.Prefs.OffersMessageCodes, tab.Private || window.PrivateWindow, mainFrame: true, address) &&
            (selection ?? menu) == messageCodeMenu && navigation == currentNavigationId &&
            navigation == messageCodeNavigation && messageCodeSecurePage && Core == core && core.Source == href;
    }

    private async Task<string?> ProbeMessageCode(CoreWebView2 core, string token, string href, object? point)
    {
        using var tree = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
        var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
        using var world = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
            JsonSerializer.Serialize(new { frameId, worldName = MessageCodeWorld })));
        if (!world.RootElement.TryGetProperty("executionContextId", out var id) ||
            !messageCodeContexts.TryGetValue(id.GetInt32(), out var context)) return null;
        return await MessageCodeResult(core, context, "offer", token, href, point) ? context : null;
    }

    private static async Task<bool> MessageCodeResult(CoreWebView2 core, string context, string command, params object?[] values)
    {
        // A system-unique context ID cannot be reused by a replacement document or renderer.
        using var reply = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Runtime.callFunctionOn",
            JsonSerializer.Serialize(new
            {
                uniqueContextId = context,
                functionDeclaration = $"function (...args) {{ return globalThis.searchMessageCodes?.{command}(...args) === true; }}",
                arguments = values.Select(value => new { value }).ToArray(),
                returnByValue = true,
                silent = true
            })).WaitAsync(MessageCodeTimeout));
        return !reply.RootElement.TryGetProperty("exceptionDetails", out _) &&
            reply.RootElement.TryGetProperty("result", out var result) && result.TryGetProperty("value", out var value) &&
            value.ValueKind == JsonValueKind.True;
    }

    private static bool MessageCodeUnavailable(Exception error) =>
        error is InvalidOperationException or ArgumentException or ExternalException or JsonException or KeyNotFoundException or TimeoutException;

    private const string MessageCodeFields = """
        (() => {
          if (window !== window.top || location.protocol !== 'https:' || !isSecureContext) return;

          const value = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
          let gesture, offer;

          function clear() { gesture = offer = null; }
          window.addEventListener('contextmenu', event => {
            if (!event.isTrusted) return;
            clear();
            const box = event.target;
            if (eligible(box)) gesture = { box: new WeakRef(box), href: location.href, at: performance.now(),
              x: event.clientX, y: event.clientY };
          }, true);
          window.addEventListener('pointerdown', clear, true);
          window.addEventListener('keydown', clear, true);
          window.addEventListener('focusin', clear, true);
          window.addEventListener('focusout', clear, true);
          window.addEventListener('pagehide', clear, true);
          document.addEventListener('visibilitychange', () => { if (document.hidden) clear(); }, true);

          function eligible(box) {
            if (!(box instanceof HTMLInputElement) || box !== document.activeElement ||
                !document.hasFocus() || document.hidden || !box.isConnected || box.getRootNode() !== document ||
                !/^(?:text|tel|password)$/.test(box.type) || box.matches(':disabled') || box.readOnly ||
                box.hasAttribute('is') || box.closest('[inert], [aria-hidden="true"], [aria-disabled="true"], [aria-readonly="true"]') ||
                !/^(?:section-\S+\s+)?one-time-code$/i.test((box.getAttribute('autocomplete') ?? '').trim()) ||
                value.get.call(box) !== '' || box.minLength > 8 || (box.maxLength >= 0 && box.maxLength < 4) ||
                !box.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
            const bounds = box.getBoundingClientRect();
            return bounds.width >= 4 && bounds.height >= 4 &&
              document.elementFromPoint(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2) === box;
          }

          function current(token) {
            if (!offer || offer.token !== token || offer.href !== location.href || performance.now() - offer.at > 30000)
              return null;
            const box = offer.box.deref();
            return eligible(box) ? box : null;
          }

          globalThis.searchMessageCodes = Object.freeze({
            offer(token, href, point) {
              const picked = gesture;
              clear();
              if (!picked || picked.href !== href || href !== location.href || performance.now() - picked.at > 1500) return false;
              const box = picked.box.deref();
              if (!eligible(box) || (point && (Math.abs(point.x - picked.x) > 3 || Math.abs(point.y - picked.y) > 3 ||
                  document.elementFromPoint(point.x, point.y) !== box))) return false;
              offer = { ...picked, token };
              return true;
            },
            prepare(token) {
              if (!current(token)) { clear(); return false; }
              offer.prepared = performance.now();
              return true;
            },
            fill(token, code) {
              const box = current(token);
              const prepared = offer?.prepared;
              clear();
              if (!box || prepared === undefined || performance.now() - prepared > 1000 || !/^[0-9]{4,8}$/.test(code) ||
                  box.minLength > code.length || (box.maxLength >= 0 && box.maxLength < code.length)) return false;
              if (box.pattern) {
                const probe = document.createElement('input');
                probe.type = box.type;
                probe.pattern = box.pattern;
                value.set.call(probe, code);
                if (probe.validity.patternMismatch) return false;
              }
              // Some OTP fields submit on input or change. Leave submission to the user.
              value.set.call(box, code);
              return true;
            }
          });
        })();
        """;
}
