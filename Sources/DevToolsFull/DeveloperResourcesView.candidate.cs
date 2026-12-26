// Generated from Sources/DevToolsFull/DeveloperResourcesView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperResourcesView : View
{
    public readonly DeveloperToolsSession session;

    private DeveloperResourceLog log;

    private string filter = "";

    private long? selection;

    public DeveloperResourcesView(DeveloperToolsSession session)
    {
        this.session = session;
        log = session.sourceMaps.resourceLog;
    }

    private List<DeveloperResourceRecord> rows
    {
        get
        {
            return DeveloperResourceFilter.filter(log.list.records, query: filter);
        }
    }

    private static class Column
    {
        public static readonly double status = 64;

        public static readonly double initiator = 220;

        public static readonly double bytes = 84;

        public static readonly double error = 220;
    }
}
