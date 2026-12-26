// Generated from Sources/Search/Find.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FindState : ObservableObject
{
    public string needle = "";

    public bool matchCase = false;

    public bool wholeWords = false;

    public bool missed = false;

    public long focus = 0;

    public PageFind.Result? result;
}

internal struct FindBar : View
{
    public Browser browser;

    public double? availableWidth = null;

    public Action<CGRect>? onPillFrame = null;

    private FindState seeking;

    public FindBar(Browser browser)
    {
        this.browser = browser;
        seeking = browser.seeking;
    }

    private bool focused;

    private bool narrow
    {
        get
        {
            return (availableWidth.map((__swiftArg1_0) => (__swiftArg1_0 < 290)) ?? false);
        }
    }

    private double fieldWidth
    {
        get
        {
            if (!((availableWidth is { } __swiftOptional2)))
            {
                return 150;
            }
            return Math.Max(40, Math.Min(160, (__swiftOptional2 - ((narrow ? 80 : 130)))));
        }
    }

    private void focus()
    {
        focused = true;
        DispatchQueue.main.async(() => { if ((!focused)) {     focused = true; } });
    }
}
