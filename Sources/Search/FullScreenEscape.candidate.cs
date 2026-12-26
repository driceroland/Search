// Generated from Sources/Search/FullScreenEscape.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FullScreenEscape
{
    public static readonly TimeInterval within = 2;

    public bool showing = false;

    private TimeInterval deadline = 0;

    private List<NSObjectProtocol> windowWatch = new List<NSObjectProtocol> {  };

    private DispatchWorkItem? expiry;

    private NSKeyValueObservation? leaving;

    private AnyCancellable? immersion;

    private ReminderPanel? panel;

    private bool fading = false;

    private long fades = 0;

    private bool keepsKeyUp = false;

    private bool heldKept = false;

    private Any? keyUps;

    private (NSEvent @event, bool passes)? decided;

    private NSEvent? handed;

    public void handOver(NSEvent @event)
    {
        handed = @event;
    }

    public bool cameBack(NSEvent @event)
    {
        if (!((handed is { } __swiftOptional1) && PageView.same(__swiftOptional1, @event)))
        {
            return false;
        }
        this.handed = null;
        Self.log.notice("Escape the page didn't use, kept from AppKit in the window's full screen");
        return true;
    }

    private void disarm()
    {
        Self.log.notice("Escape wait over at once");
        expiry?.cancel();
        expiry = null;
        window = null;
        page = null;
        deadline = 0;
        showing = false;
        keepsKeyUp = false;
        end();
    }

    private void end()
    {
        fading = false;
        leaving = null;
        immersion = null;
        unwatchWindow();
        if ((panel is { } __swiftOptional8))
        {
            takeAway(__swiftOptional8);
        }
    }

    private void takeAway(ReminderPanel panel)
    {
        panel.parent?.removeChildWindow(panel);
        panel.orderOut(null);
        panel.alphaValue = 0;
    }
}

private sealed class ReminderPanel : NSPanel
{
    public static readonly double fromTop = 44;
}

private struct ReminderView : View
{
    public static readonly string words = "Press Esc again to exit full screen";
}
