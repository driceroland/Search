// Generated from Sources/DevToolsFull/DeveloperStorageValuePreview.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperStorageValuePreview
{
    public static string urlDecoded(string text)
    {
        if (!(text.contains("%")))
        {
            return text;
        }
        return (text.removingPercentEncoding ?? text);
    }
}

internal record struct DeveloperStorageValueDetails(DeveloperApplicationSection section, List<(string, string)> fields, long? valueIndex) : View
{
    public DeveloperApplicationSection section { get; init; } = section;
    public List<(string, string)> fields { get; init; } = fields;
    public long? valueIndex { get; init; } = valueIndex;
    private bool urlDecoded = false;

    private string shown(string text)
    {
        return ((urlDecoded && DeveloperStorageValuePreview.decodes(section)) ? DeveloperStorageValuePreview.urlDecoded(text) : text);
    }
}
