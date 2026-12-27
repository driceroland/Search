using System.Runtime.InteropServices;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class App
{
    private readonly List<WeakReference<WebScrollbars>> webScrollbars = [];

    private (bool Fade, bool Motion) appliedScrollbars;

    internal void InstallScrollbars()
    {
        appliedScrollbars = (Prefs.ScrollbarsFade, Design.MotionAllowed);
        ChromeScrollbars.Install(Resources, Prefs.ScrollbarsFade);
        SystemParameters.StaticPropertyChanged += ScrollbarSystemSettingsChanged;
        Exit += (_, _) => SystemParameters.StaticPropertyChanged -= ScrollbarSystemSettingsChanged;
    }

    private void ScrollbarSystemSettingsChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName == nameof(SystemParameters.HighContrast))
            ChromeScrollbars.UpdateTheme(Resources);
    }

    internal Task AttachScrollbars(CoreWebView2 core)
    {
        var target = new WebScrollbars(core, () => Prefs.ScrollbarsFade);
        webScrollbars.RemoveAll(reference => !reference.TryGetTarget(out _));
        webScrollbars.Add(new(target));
        return target.Apply();
    }

    internal Task ApplyScrollbarPreference()
    {
        appliedScrollbars = (Prefs.ScrollbarsFade, Design.MotionAllowed);
        ChromeScrollbars.SetFade(Resources, Prefs.ScrollbarsFade);
        var updates = new List<Task>();
        webScrollbars.RemoveAll(reference =>
        {
            if (!reference.TryGetTarget(out var target)) return true;
            updates.Add(target.Apply());
            return false;
        });
        return Task.WhenAll(updates);
    }
}

internal sealed class WebScrollbars
{
    private readonly CoreWebView2 core;
    private readonly Func<bool> enabled;
    private readonly SemaphoreSlim updates = new(1, 1);
    private readonly HashSet<CoreWebView2Frame> frames = [];
    private string? registration;
    private bool installed;
    private bool instant;

    internal WebScrollbars(CoreWebView2 core, Func<bool> enabled)
    {
        this.core = core;
        this.enabled = enabled;
        core.FrameCreated += FrameCreated;
        core.NavigationCompleted += (_, args) =>
        {
            if (installed && args.IsSuccess) _ = UpdateDocuments(enabled() ? Install : Remove);
        };
    }

    internal async Task Apply()
    {
        await updates.WaitAsync();
        try
        {
            var on = enabled();
            if (registration is { } id && (!on || instant != !Design.MotionAllowed))
            {
                core.RemoveScriptToExecuteOnDocumentCreated(id);
                registration = null;
            }
            if (on && registration is null)
            {
                instant = !Design.MotionAllowed;
                registration = await core.AddScriptToExecuteOnDocumentCreatedAsync(Install);
                installed = true;
            }
            if (!installed) return;
            await UpdateDocuments(on ? Install : Remove);
        }
        catch (Exception error) when (Unavailable(error)) { } // The view closed or its renderer changed.
        finally { updates.Release(); }
    }

    private Task UpdateDocuments(string script) =>
        Task.WhenAll(frames.ToArray().Select(frame => Execute(frame.ExecuteScriptAsync, script))
            .Append(Execute(core.ExecuteScriptAsync, script)));

    private void FrameCreated(object? sender, CoreWebView2FrameCreatedEventArgs args)
    {
        var frame = args.Frame;
        frames.Add(frame);
        frame.FrameCreated += FrameCreated;
        frame.Destroyed += (_, _) => frames.Remove(frame);
        frame.DOMContentLoaded += (_, _) =>
        {
            if (installed) _ = Execute(frame.ExecuteScriptAsync, enabled() ? Install : Remove);
        };
    }

    private static async Task Execute(Func<string, Task<string>> run, string script)
    {
        try { await run(script); }
        catch (Exception error) when (Unavailable(error)) { } // The frame may have navigated or closed.
    }

    private static bool Unavailable(Exception error) =>
        error is COMException or InvalidOperationException or ArgumentException or TaskCanceledException;

    private const string Remove = """
        globalThis[Symbol.for('Search.fadeScrollbars')]?.()
        """;

    // The overlay handles presentation and thumb dragging. Chromium still owns
    // scrolling, including wheel, touch, keyboard, anchoring and scroll events.
    // This document script receives no WebView message channel or host objects.
    private string Install => instant ? StaticThumbs : FadingThumbs;
    private static readonly string StaticThumbs = Script(true);
    private static readonly string FadingThumbs = Script(false);
    private static string Script(bool instant) => $$"""
        (() => {
            const key = Symbol.for('Search.fadeScrollbars');
            if (document.contentType !== 'text/html') return;
            const instant = {{(instant ? "true" : "false")}};
            if (globalThis[key]) { globalThis[key].instant = instant; return; }

            const lifetime = new AbortController();
            const sheet = new CSSStyleSheet();
            sheet.replaceSync('{{PageScripts.BrowserSheetMarker}} * { scrollbar-width: none !important; scrollbar-gutter: auto !important; }');
            document.adoptedStyleSheets.push(sheet);

            const host = document.createElement('div');
            host.setAttribute('data-search-scrollbars', '');
            host.setAttribute('aria-hidden', 'true');
            host.style.setProperty('all', 'initial', 'important');
            host.style.setProperty('display', 'contents', 'important');
            const shadow = host.attachShadow({mode: 'open'});
            const appearance = new CSSStyleSheet();
            appearance.replaceSync(`
                i {
                    position: fixed; box-sizing: border-box; z-index: 2147483647;
                    background: rgba(128, 128, 128, .7); border: none;
                    border-radius: 999px; touch-action: none; user-select: none;
                }
                @media (forced-colors: active) { i { background: CanvasText; } }
            `);
            shadow.adoptedStyleSheets.push(appearance);
            const active = new Map();
            const listen = {signal: lifetime.signal};
            const thickness = {{Scrollbars.Thickness}};
            let render = 0;

            function apply(thumb, x, y, width, height) {
                Object.assign(thumb.node.style, {
                    width: width + 'px', height: height + 'px',
                    left: x + 'px', top: y + 'px',
                    display: width > 0 && height > 0 ? '' : 'none'
                });
            }

            function bar(target, vertical, entry) {
                const node = document.createElement('i');
                node.dataset.axis = vertical ? 'vertical' : 'horizontal';
                const thumb = {node, travel: 0, range: 0, drag: null};
                const coordinate = event => vertical ? event.clientY : event.clientX;
                node.addEventListener('pointerdown', event => {
                    if (event.button !== 0 || !thumb.travel) return;
                    event.preventDefault();
                    node.setPointerCapture(event.pointerId);
                    thumb.drag = {pointer: event.pointerId, start: coordinate(event),
                        offset: vertical ? target.scrollTop : target.scrollLeft};
                    reveal(entry);
                });
                node.addEventListener('pointermove', event => {
                    const drag = thumb.drag;
                    if (!drag || drag.pointer !== event.pointerId || !thumb.travel) return;
                    const value = drag.offset + (coordinate(event) - drag.start) * thumb.range / thumb.travel;
                    target.scrollTo({[vertical ? 'top' : 'left']: value, behavior: 'instant'});
                });
                node.addEventListener('lostpointercapture', () => { thumb.drag = null; reveal(entry); });
                shadow.append(node);
                return thumb;
            }

            function position(target, entry) {
                const root = target === document.scrollingElement;
                if (!target.isConnected) { discard(target, entry); return; }
                const bounds = root ? {left: 0, top: 0} : target.getBoundingClientRect();
                const scaleX = root ? 1 : bounds.width / Math.max(1, target.offsetWidth);
                const scaleY = root ? 1 : bounds.height / Math.max(1, target.offsetHeight);
                const width = root ? innerWidth : target.clientWidth * scaleX;
                const height = root ? innerHeight : target.clientHeight * scaleY;
                const x = bounds.left + (root ? 0 : target.clientLeft * scaleX);
                const y = bounds.top + (root ? 0 : target.clientTop * scaleY);
                const style = getComputedStyle(target);
                const rtl = style.direction === 'rtl';
                const scrollable = (mode, range) => range > 0 &&
                    (mode === 'auto' || mode === 'scroll' || mode === 'overlay' || (root && mode === 'visible'));
                const rangeX = target.scrollWidth - (root ? innerWidth : target.clientWidth);
                const rangeY = target.scrollHeight - (root ? innerHeight : target.clientHeight);
                const showX = scrollable(style.overflowX, rangeX);
                const showY = scrollable(style.overflowY, rangeY);
                const visible = x < innerWidth && y < innerHeight && x + width > 0 && y + height > 0;
                update(entry.vertical, true, visible && showY, rangeY, target.scrollTop,
                    height - (showX ? thickness : 0), target.scrollHeight, height);
                update(entry.horizontal, false, visible && showX, rangeX, target.scrollLeft + (rtl ? rangeX : 0),
                    width - (showY ? thickness : 0), target.scrollWidth, width);

                function update(thumb, vertical, show, range, offset, track, extent, viewport) {
                    if (!show || track < thickness) { thumb.node.style.display = 'none'; return; }
                    const size = Math.min(track, Math.max({{Scrollbars.MinimumThumb}}, track * viewport / extent));
                    const travel = thumb.travel = track - size;
                    thumb.range = range;
                    const at = travel * Math.max(0, Math.min(1, offset / range));
                    if (vertical) {
                        apply(thumb, rtl ? x : x + width - thickness, y + at, thickness, size);
                    } else {
                        apply(thumb, x + at + (showY && rtl ? thickness : 0), y + height - thickness, size, thickness);
                    }
                }
            }

            function discard(target, entry) {
                stopFade(entry);
                entry.vertical.node.remove();
                entry.horizontal.node.remove();
                active.delete(target);
            }

            function stopFade(entry) {
                clearTimeout(entry.timer);
                entry.fade?.forEach(animation => {
                    animation.onfinish = null;
                    animation.cancel();
                });
                entry.fade = null;
            }

            function reveal(entry) {
                stopFade(entry);
                entry.timer = setTimeout(() => {
                    if (entry.vertical.drag || entry.horizontal.drag) return;
                    if (globalThis[key]?.instant) { discard(entry.target, entry); return; }
                    entry.fade = [entry.vertical, entry.horizontal].map(thumb =>
                        thumb.node.animate({opacity: [1, 0]}, {duration: {{Scrollbars.FadeMilliseconds}}, fill: 'forwards'}));
                    entry.fade[0].onfinish = () => discard(entry.target, entry);
                }, {{Scrollbars.IdleMilliseconds}});
            }

            function layout() {
                if (render) return;
                render = requestAnimationFrame(() => {
                    render = 0;
                    for (const [target, entry] of active) position(target, entry);
                });
            }

            function scrolled(event) {
                const target = event.target === document ? document.scrollingElement : event.target;
                if (!(target instanceof HTMLElement) || !document.documentElement) return;
                let entry = active.get(target);
                if (!entry) {
                    if (!host.isConnected) (document.fullscreenElement || document.documentElement).append(host);
                    entry = {target};
                    entry.vertical = bar(target, true, entry);
                    entry.horizontal = bar(target, false, entry);
                    active.set(target, entry);
                }
                reveal(entry);
                layout();
            }

            document.addEventListener('scroll', scrolled, {...listen, capture: true, passive: true});
            window.addEventListener('resize', layout, listen);
            document.addEventListener('fullscreenchange', () => {
                if (host.isConnected) (document.fullscreenElement || document.documentElement).append(host);
                layout();
            }, listen);
            globalThis[key] = () => {
                lifetime.abort();
                cancelAnimationFrame(render);
                for (const [target, entry] of active) discard(target, entry);
                host.remove();
                const index = document.adoptedStyleSheets.indexOf(sheet);
                if (index >= 0) document.adoptedStyleSheets.splice(index, 1);
                delete globalThis[key];
            };
            globalThis[key].instant = instant;
        })()
        """;
}
