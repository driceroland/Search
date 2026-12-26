namespace Search.Windows;

internal sealed partial class TabPage
{
    // Edge already has middle-button scrolling. Cancel that default only on ordinary
    // page content, leaving links, editable fields, media and other controls alone.
    // The release script handles the badge, nested scroller, drag, velocity and stop gestures.
    private static readonly string MiddleButton = AutoScroll.Script.ReplaceLineEndings("\n")
        .Replace("window.__searchAutoScrollOff = false;", "", StringComparison.Ordinal)
        .Replace("if (window.__searchAutoScroll) return;", "", StringComparison.Ordinal)
        .Replace("window.__searchAutoScroll = true;", "stopMiddle = () => stop();", StringComparison.Ordinal)
        .Replace("if (e.button !== 1 || window.__searchAutoScrollOff) return;",
            "if (!e.isTrusted || e.defaultPrevented || e.button !== 1 || e.target.isContentEditable) return;",
            StringComparison.Ordinal)
        .Replace("    active = {", "    if (!input.autoScroll) return;\n    active = {", StringComparison.Ordinal);
}
