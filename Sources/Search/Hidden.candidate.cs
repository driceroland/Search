// Generated from Sources/Search/Hidden.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct HiddenPanel : View
{
    public Browser browser;

    private Curtain curtain;

    public HiddenPanel(Browser browser)
    {
        this.browser = browser;
        this.curtain = browser.curtain;
    }

    public static bool leading(List<Veil> @for)
    {
        var sides = @for.compactMap((__swiftArg1_0) => __swiftArg1_0.note?.split(separator: " ").last);
        return (sides.filter((__swiftArg2_0) => (__swiftArg2_0 == "right")).count > sides.filter)((__swiftArg3_0) => (__swiftArg3_0 == "left")).count;
    }

    private record struct Row(Veil veil, Action peek, Action restore) : View
    {
        public Veil veil { get; init; } = veil;
        public Action peek { get; init; } = peek;
        public Action restore { get; init; } = restore;
        private bool hovering = false;
    }
}

internal struct HiddenPanelPlace : View
{
    public Browser browser;

    private bool opened;

    private CGSize drag = CGSize.zero;

    public record struct Spot(bool leading, CGSize offset);

    public HiddenPanelPlace(Browser browser)
    {
        this.browser = browser;
        _opened = new State(initialValue: HiddenPanel.leading(@for: browser.hereVeils));
    }
}
