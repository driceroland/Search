// Generated from Sources/DevToolsFull/DeveloperMemoryStatistics.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperHeapCategory
{
    code,
    strings,
    arrays,
    typedArrays,
    system,
    dom,
    other,
}

internal static class DeveloperHeapCategoryRawValues
{
    public static string RawValue(DeveloperHeapCategory value) => value switch
    {
        DeveloperHeapCategory.code => "Code",
        DeveloperHeapCategory.strings => "Strings",
        DeveloperHeapCategory.arrays => "JS arrays",
        DeveloperHeapCategory.typedArrays => "Typed arrays",
        DeveloperHeapCategory.system => "System objects",
        DeveloperHeapCategory.dom => "DOM nodes",
        DeveloperHeapCategory.other => "Other JS objects",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperHeapStatistics(List<Bucket> buckets, long total)
{
    public List<Bucket> buckets { get; init; } = buckets;
    public long total { get; init; } = total;
    public record struct Bucket(DeveloperHeapCategory category, long count = 0, long size = 0)
    {
        public DeveloperHeapCategory category { get; init; } = category;
        public DeveloperHeapCategory id
        {
            get
            {
                return category;
            }
        }
    }
}
