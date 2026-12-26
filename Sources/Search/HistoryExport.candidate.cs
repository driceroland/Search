// Generated from Sources/Search/HistoryExport.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class HistoryExport
{
    public static readonly string dataType = "history";

    public static readonly long version = 1;

    public record struct Document(Metadata metadata, List<Entry> history);

    public record struct Metadata(string dataType, long version)
    {
        public enum CodingKeys
        {
            dataType,
            version,
        }

        public static class CodingKeysRawValues
        {
            public static string RawValue(CodingKeys value) => value switch
            {
                CodingKeys.dataType => "data_type",
                CodingKeys.version => "version",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }
    }

    public record struct Entry(string url, string title, long visitsCount, long timeUsec)
    {
        public enum CodingKeys
        {
            url,
            title,
            visitsCount,
            timeUsec,
        }

        public static class CodingKeysRawValues
        {
            public static string RawValue(CodingKeys value) => value switch
            {
                CodingKeys.url => "url",
                CodingKeys.title => "title",
                CodingKeys.visitsCount => "visits_count",
                CodingKeys.timeUsec => "time_usec",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }
    }

    public static Data data(List<History> histories)
    {
        return encoded(entries(histories));
    }
}

partial class Browser
{
    public static string historyFileName(Profile profile, bool several)
    {
        return (several ? $"Search History ({(safeName(profile.name))}).json" : "Search History.json");
    }
}
