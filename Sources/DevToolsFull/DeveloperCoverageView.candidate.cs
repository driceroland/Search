// Generated from Sources/DevToolsFull/DeveloperCoverageView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperCoverageView : View
{
    public DeveloperCoverageView() { }

    public DeveloperToolsSession session;

    public DeveloperCoverage coverage;

    private string filterText = "";

    private DeveloperCoverageMath.Entry.ID? selection;

    private List<DeveloperCoverageMath.Entry> rows
    {
        get
        {
            return DeveloperCoverageMath.shown(coverage.entries, text: filterText, filter: filter);
        }
    }

    private static class Column
    {
        public static readonly double type = 44;

        public static readonly double total = 84;

        public static readonly double unused = 124;

        public static readonly double bar = 160;
    }
}
