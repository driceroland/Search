// Generated from Sources/DevToolsShared/DevToolsDock.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsShared;

internal record struct DevToolsDock(Action close) : View
{
    public Action close { get; init; } = close;
    public DevToolsSession session;
}

internal struct LighthousePanel : View
{
    public LighthouseModel model;
}

private record struct ReportView(LighthouseReport report) : View
{
    public LighthouseReport report { get; init; } = report;
}

private record struct Gauge(string title, double? score, (long passed, long total) fraction) : View
{
    public string title { get; init; } = title;
    public double? score { get; init; } = score;
    public (long passed, long total) fraction { get; init; } = fraction;
}

private record struct CategoryView(LighthouseReport report, LighthouseCategory category) : View
{
    public LighthouseReport report { get; init; } = report;
    public LighthouseCategory category { get; init; } = category;
    private bool showsPassed = false;
}

private record struct AuditRow(LighthouseAudit audit) : View
{
    public LighthouseAudit audit { get; init; } = audit;
    private bool open = false;
}

internal struct RecorderPanel : View
{
    public RecorderModel recorder;
}
