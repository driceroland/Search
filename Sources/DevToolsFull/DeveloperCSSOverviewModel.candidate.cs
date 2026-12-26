// Generated from Sources/DevToolsFull/DeveloperCSSOverviewModel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperCSSOverviewModel : ObservableObject
{
    public DeveloperCSSOverview.Report? report;

    public bool capturing = false;

    public string? problem;

    public Uri? capturedAddress;

    private static readonly string objectGroup = "search-css-overview";

    private string? holder;

    private string? holderTarget;

    private Task<void, Never>? hoverTask;

    public static DeveloperCSSOverviewModel model(DeveloperToolsSession @for)
    {
        return DeveloperSessionModels.model(@for: @for, make: DeveloperCSSOverviewModel.init);
    }

    private DeveloperCSSOverviewModel(DeveloperToolsSession session)
    {
        this.session = session;
    }

    public bool stale
    {
        get
        {
            return ((report != null) && (session?.address != capturedAddress));
        }
    }

    public void clear()
    {
        release();
        report = null;
        problem = null;
        capturedAddress = null;
    }
}

internal struct DeveloperCSSOverviewError : LocalizedError
{
    public readonly string message;

    public DeveloperCSSOverviewError(string message)
    {
        this.message = message;
    }

    public string? errorDescription
    {
        get
        {
            return message;
        }
    }
}
