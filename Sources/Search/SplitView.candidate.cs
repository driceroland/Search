// Generated from Sources/Search/SplitView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SplitStage(double corner = 0, bool squareTop = false, Tab.ID? immersed = null) : View
{
    public Browser browser;

    public SwipeSide aheadDrawn;

    private Dictionary<Tab.ID, CGRect> frames = new Dictionary<Tab.ID, CGRect> {  };

    private Tab.ID? hovered;

    private Tab.ID? onControls;

    public static CGRect? frame(Tab.ID @for, Dictionary<Tab.ID, CGRect> @in, long shown)
    {
        return (@in[@for] ?? ((((shown == 1) && (@in.count == 1)) ? @in.values.first : null)));
    }
}

internal record struct SplitDropHint(double width, double height = 0, HashSet<TabDrag.Side>? sides = null) : View
{
    public double width { get; init; } = width;
    private bool has(TabDrag.Side side)
    {
        return (sides?.contains(side) ?? true);
    }
}

internal record struct BlankField(Tab.ID tab) : View
{
    public Tab.ID tab { get; init; } = tab;
    public Browser browser;
}

private record struct PaneLayers(bool paired, double width, bool hovered = false, double corner = 0, bool squareTop = false) : View
{
    public bool paired { get; init; } = paired;
    public double width { get; init; } = width;
    public Browser browser;

    public Tab tab;

    private bool focused
    {
        get
        {
            return (browser.activeID == tab.id);
        }
    }
}

internal record struct SplitDropPreview(TabDrag.Preview preview, List<Tab> tabs, TabSplit? split = null, TabSplit? carried = null) : View
{
    public TabDrag.Preview preview { get; init; } = preview;
    public List<Tab> tabs { get; init; } = tabs;
    private string carriedTitle
    {
        get
        {
            var label = (tabs.first((__swiftArg6_0) => (__swiftArg6_0.id == preview.sourceID))?.label ?? "");
            return (label.isEmpty ? "New Tab" : label);
        }
    }
}

private record struct OpenTabsUntilTyped(Browser browser, Tab blank) : View
{
    public Browser browser { get; init; } = browser;
    public Tab blank { get; init; } = blank;
    public FieldState typing;
}

private record struct OpenTabs(Tab blank) : View
{
    public Tab blank { get; init; } = blank;
    public Browser browser;

    private double below
    {
        get
        {
            if (!((browser.activeID == blank.id)))
            {
                return 0;
            }
            var grid = HomeGrid.height(browser);
            return ((grid > 0) ? (grid + 20) : 0);
        }
    }
}

private record struct OpenTabRow(Action bring) : View
{
    public Action bring { get; init; } = bring;
    public Tab tab;

    private bool hovering = false;
}

private record struct PaneQuestionCard(Tab tab, PaneQuestion question, double width) : View
{
    public Tab tab { get; init; } = tab;
    public PaneQuestion question { get; init; } = question;
    public double width { get; init; } = width;
    public Browser browser;

    private string text = "";

    private bool ready = false;

    private void answer(bool ok)
    {
        browser.answer(question, ok: ok, text: (prompting ? text : null));
    }
}
