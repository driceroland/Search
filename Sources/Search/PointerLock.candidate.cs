// Generated from Sources/Search/PointerLock.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class PointerLock
{
    public static readonly TimeInterval shown = 3;

    public string answered = "";

    public long asked = 0;

    public bool showing = false;

    private PointerLockPanel? panel;

    private DispatchWorkItem? expiry;

    private void release()
    {
        page = null;
        hide();
    }

    private void hide()
    {
        expiry?.cancel();
        expiry = null;
        showing = false;
        if (!((panel is { } __swiftOptional1) && (__swiftOptional1.parent != null)))
        {
            return;
        }
        NSAnimationContext.runAnimationGroup((context) => { context.duration = (Motion.reduced ? 0 : 0.2); __swiftOptional1.animator().alphaValue = 0; }, completionHandler: () => MainActor.assumeIsolated(() => { if (!((!this.showing))) {     return; } __swiftOptional1.parent?.removeChildWindow(__swiftOptional1); __swiftOptional1.orderOut(null); }));
    }
}

private struct PointerLockHint : View
{
    public static readonly string words = "Press Esc to show your pointer";
}

partial class Browser
{
    public void askedForPointerLock(WKWebView webView, Action<bool> completionHandler)
    {
        PointerLock.shared.request(webView, @in: this, answer: completionHandler);
    }

    public void lostPointerLock(WKWebView webView)
    {
        PointerLock.shared.lost(webView);
    }
}
