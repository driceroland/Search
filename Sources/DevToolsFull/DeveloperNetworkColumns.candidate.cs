// Generated from Sources/DevToolsFull/DeveloperNetworkColumns.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperNetworkColumnMenu(List<string> seen, Action manageHeaders) : View
{
    public Action manageHeaders { get; init; } = manageHeaders;
    public DeveloperNetworkView.Options options;
}

internal struct DeveloperNetworkHeaderColumnsSheet : View
{
    public DeveloperNetworkHeaderColumnsSheet() { }

    public DeveloperNetworkView.Options options;

    private string draft = "";

    private bool focused;
}
