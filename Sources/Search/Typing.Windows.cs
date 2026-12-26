using System.Runtime.InteropServices;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class App
{
    private readonly List<WeakReference<WebTyping>> webTyping = [];

    internal Task AttachWebTyping(CoreWebView2 core)
    {
        var target = new WebTyping(core, () => Prefs.Autocorrect);
        webTyping.RemoveAll(reference => !reference.TryGetTarget(out _));
        webTyping.Add(new(target));
        return target.ApplyPreference();
    }

    internal Task ApplyWebTypingPreference()
    {
        var updates = new List<Task>();
        webTyping.RemoveAll(reference =>
        {
            if (!reference.TryGetTarget(out var target)) return true;
            updates.Add(target.ApplyPreference());
            return false;
        });
        return Task.WhenAll(updates);
    }
}

internal static class Typing
{
    internal const string WindowsSettingsUri = "ms-settings:typing";
}

internal sealed class WebTyping
{
    private readonly CoreWebView2 core;
    private readonly Func<bool> allowsAutocorrect;
    private readonly SemaphoreSlim updates = new(1, 1);
    private readonly HashSet<CoreWebView2Frame> frames = [];
    private string? registration;
    private bool installed;
    private bool applied = true;

    internal WebTyping(CoreWebView2 core, Func<bool> allowsAutocorrect)
    {
        this.core = core;
        this.allowsAutocorrect = allowsAutocorrect;
        core.FrameCreated += FrameCreated;
        core.NavigationCompleted += (_, args) =>
        {
            if (installed && args.IsSuccess) _ = UpdateDocuments(allowsAutocorrect());
        };
    }

    internal async Task ApplyPreference()
    {
        await updates.WaitAsync();
        try
        {
            var allow = allowsAutocorrect();
            if (allow == applied) return;
            if (!allow && registration is null)
            {
                registration = await core.AddScriptToExecuteOnDocumentCreatedAsync(Suppress);
                installed = true;
            }
            if (allow && registration is { } id)
            {
                core.RemoveScriptToExecuteOnDocumentCreated(id);
                registration = null;
            }
            await UpdateDocuments(allow);
            applied = allow;
        }
        catch (Exception error) when (Unavailable(error)) { } // The view closed or its renderer changed.
        finally { updates.Release(); }
    }

    private Task UpdateDocuments(bool allow) =>
        Task.WhenAll(frames.ToArray().Select(frame => Execute(frame.ExecuteScriptAsync, allow))
            .Append(Execute(core.ExecuteScriptAsync, allow)));

    private void FrameCreated(object? sender, CoreWebView2FrameCreatedEventArgs args)
    {
        var frame = args.Frame;
        frames.Add(frame);
        frame.FrameCreated += FrameCreated;
        frame.Destroyed += (_, _) => frames.Remove(frame);
        frame.DOMContentLoaded += (_, _) =>
        {
            if (installed) _ = Execute(frame.ExecuteScriptAsync, allowsAutocorrect());
        };
    }

    private static async Task Execute(Func<string, Task<string>> run, bool allow)
    {
        try { await run(allow ? Restore : Suppress); }
        catch (Exception error) when (Unavailable(error)) { } // The frame may have navigated or closed.
    }

    private static bool Unavailable(Exception error) =>
        error is COMException or InvalidOperationException or ArgumentException or TaskCanceledException;

    private const string Restore = "globalThis[Symbol.for('Search.pageAutocorrect')]?.()";

    // Chromium and Windows own the correction. This script changes only the HTML
    // autocorrect hint and restores the site's own attributes when Search allows it.
    private const string Suppress = """
        (() => {
            const key = Symbol.for('Search.pageAutocorrect');
            if (globalThis[key] || document.contentType !== 'text/html' ||
                !('autocorrect' in HTMLElement.prototype)) return;

            const attribute = 'autocorrect';
            const fields = 'input, textarea, [contenteditable]';
            const original = new Map();
            const watchedRoots = new WeakSet();

            function visit(node, handle) {
                function element(candidate) {
                    if (candidate.matches(fields)) handle(candidate);
                    if (candidate.shadowRoot) observe(candidate.shadowRoot);
                }
                if (node instanceof Element) element(node);
                node.querySelectorAll?.('*').forEach(element);
            }

            function editable(field) {
                if (field instanceof HTMLInputElement)
                    return ['text', 'search', 'tel'].includes(field.type);
                return field instanceof HTMLTextAreaElement || field instanceof HTMLElement &&
                    ['', 'true', 'plaintext-only'].includes(field.getAttribute('contenteditable')?.toLowerCase());
            }

            function restore(field) {
                if (!original.has(field)) return;
                const hint = original.get(field);
                original.delete(field);
                if (field.getAttribute(attribute) !== 'off') return;
                if (hint === null) field.removeAttribute(attribute);
                else if (hint !== 'off') field.setAttribute(attribute, hint);
            }

            function suppress(field) {
                if (!field.isConnected || !editable(field)) {
                    restore(field);
                    return;
                }
                const hint = field.getAttribute(attribute);
                if (hint === 'off') return;
                original.set(field, hint);
                field.setAttribute(attribute, 'off');
            }

            function changed(records) {
                const affected = new Set();
                let removedElement = false;
                for (const change of records) {
                    if (change.type === 'attributes') {
                        const field = change.target;
                        // Our writes always replace an attribute other than 'off'. If the
                        // site writes 'off' while suppressed, keep that choice on restore.
                        if (change.attributeName === attribute && change.oldValue === 'off' &&
                            original.has(field) && field.getAttribute(attribute) === 'off')
                            original.set(field, 'off');
                        if (original.has(field) || field.matches(fields)) affected.add(field);
                    } else {
                        for (const node of change.addedNodes) visit(node, field => affected.add(field));
                        for (const node of change.removedNodes) removedElement ||= node instanceof Element;
                    }
                }
                if (removedElement) {
                    for (const field of original.keys()) if (!field.isConnected) restore(field);
                }
                for (const field of affected) suppress(field);
            }

            const observer = new MutationObserver(changed);
            function observe(root) {
                if (watchedRoots.has(root)) return;
                watchedRoots.add(root);
                observer.observe(root, {subtree: true, childList: true, attributeOldValue: true,
                    attributeFilter: [attribute, 'contenteditable', 'type']});
                visit(root, suppress);
            }

            // A site can attach a shadow root to a host already in the document.
            function focused(event) {
                const root = event.composedPath()[0].getRootNode();
                if (root instanceof ShadowRoot) observe(root);
            }

            observe(document);
            document.addEventListener('focusin', focused, true);

            globalThis[key] = () => {
                changed(observer.takeRecords());
                observer.disconnect();
                document.removeEventListener('focusin', focused, true);
                for (const field of original.keys()) restore(field);
                delete globalThis[key];
            };
        })()
        """;
}
