// Generated from Sources/Search/ThemesPage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct ThemesPage : View
{
    public Preferences prefs;

    private HomeTheme.Family family;

    private double width = 0;

    public ThemesPage(Preferences prefs)
    {
        this.prefs = prefs;
        _family = new State(initialValue: prefs.homeTheme.family);
    }

    private View preview(HomeTheme theme, HomeTuning? tuning = null)
    {
        return new HomeBackground(theme: theme, tuning: (tuning ?? prefs.homeTuning), image: prefs.homeThemeImage, thumbnail: true);
    }
}

private record struct ThemeSlider(string title, double value, ClosedRange<double> range, string unit, bool showsTitle, Action<double> commit) : View
{
    public string title { get; init; } = title;
    public double value { get; init; } = value;
    public ClosedRange<double> range { get; init; } = range;
    public string unit { get; init; } = unit;
    public Action<double> commit { get; init; } = commit;
    private double? held;
}
