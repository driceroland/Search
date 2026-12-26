// Generated from Sources/DevToolsFull/DeveloperIssuesView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperIssuesView : View
{
    public readonly DeveloperToolsSession session;

    private DeveloperIssuesModel model;

    public DeveloperIssuesView(DeveloperToolsSession session)
    {
        this.session = session;
        model = DeveloperIssuesModel.model(@for: session);
    }

    private List<DeveloperIssueSection> sections
    {
        get
        {
            return DeveloperIssueRules.sections(model.groups, byKind: model.options.groupByKind, byCategory: model.options.groupByCategory);
        }
    }
}

private record struct DeveloperIssueSectionView(DeveloperIssueSection section, long depth) : View
{
    public DeveloperIssueSection section { get; init; } = section;
    public long depth { get; init; } = depth;
    public DeveloperIssuesModel model;

    private string key
    {
        get
        {
            return ("section:" + section.id);
        }
    }

    private bool open
    {
        get
        {
            return (!model.expanded.contains)(key);
        }
    }
}

private record struct DeveloperIssueRow(DeveloperIssueGroup group, long indent) : View
{
    public DeveloperIssueGroup group { get; init; } = group;
    public long indent { get; init; } = indent;
    public DeveloperIssuesModel model;

    private bool open
    {
        get
        {
            return model.expanded.contains(group.id);
        }
    }

    private double leading
    {
        get
        {
            return ((DeveloperToolsStyle.gutter + CGFloat)(indent) * 14);
        }
    }
}

private record struct DeveloperIssueResources(string groupID, DeveloperAffectedResource.Kind kind, List<DeveloperAffectedResource> items) : View
{
    public string groupID { get; init; } = groupID;
    public DeveloperAffectedResource.Kind kind { get; init; } = kind;
    public List<DeveloperAffectedResource> items { get; init; } = items;
    public DeveloperIssuesModel model;

    private string key
    {
        get
        {
            return ((groupID + "#") + kind.rawValue);
        }
    }

    private bool open
    {
        get
        {
            return (!model.expanded.contains)(key);
        }
    }

    private static readonly long shownLimit = 200;
}

private record struct DeveloperIssueResourceRow(DeveloperAffectedResource item) : View
{
    public DeveloperAffectedResource item { get; init; } = item;
    public DeveloperIssuesModel model;
}

internal record struct DeveloperIssuesCounter(bool compact = false, Action? action = null) : View
{
    public DeveloperIssuesModel model;

    public static string number(long count)
    {
        return ((count > 999) ? "999+" : $"{(count)}");
    }
}

internal struct DeveloperIssuesBadge : View
{
    private DeveloperIssuesModel model;

    private readonly bool labelled;

    public DeveloperIssuesBadge(DeveloperToolsSession session, bool labelled = false)
    {
        model = DeveloperIssuesModel.model(@for: session);
        this.labelled = labelled;
    }
}
