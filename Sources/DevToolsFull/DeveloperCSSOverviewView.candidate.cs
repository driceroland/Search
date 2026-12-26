// Generated from Sources/DevToolsFull/DeveloperCSSOverviewView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperCSSOverviewView : View
{
    public readonly DeveloperToolsSession session;

    private DeveloperCSSOverviewModel model;

    private Detail? detail;

    public DeveloperCSSOverviewView(DeveloperToolsSession session)
    {
        this.session = session;
        model = DeveloperCSSOverviewModel.model(@for: session);
    }

    public enum Section
    {
        summary,
        colors,
        fonts,
        unused,
        media,
        contrast,
    }

    public static class SectionRawValues
    {
        public static string RawValue(Section value) => value switch
        {
            Section.summary => "Overview summary",
            Section.colors => "Colors",
            Section.fonts => "Font info",
            Section.unused => "Unused declarations",
            Section.media => "Media queries",
            Section.contrast => "Contrast issues",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public record struct Detail(string title, List<long> elements);
}

internal record struct DeveloperCSSSwatch(DeveloperCSSColor? color) : View
{
    public DeveloperCSSColor? color { get; init; } = color;
}

private record struct DeveloperCSSOverviewElements(DeveloperCSSOverview.Report report, DeveloperCSSOverviewView.Detail detail, Action close) : View
{
    public DeveloperCSSOverview.Report report { get; init; } = report;
    public DeveloperCSSOverviewView.Detail detail { get; init; } = detail;
    public Action close { get; init; } = close;
    public DeveloperCSSOverviewModel model;

    private long? hovered;

    private static readonly long shownLimit = 500;
}
