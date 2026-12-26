// Generated from Sources/Search/ImportRecord.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ImportRecord(DateTimeOffset date, long bookmarks, long places, long passwords, List<Guid> bookmarkIDs, long? spaces, long? pinned);

internal static class ImportRecords
{
    private static readonly string key = "import.records";

    public static ImportRecord? of(string name)
    {
        return all[name];
    }

    public static void note(string name, List<Guid> bookmarks = new List<Guid> {  }, long bookmarks = 0, long places = 0, long passwords = 0, long spaces = 0, long pinned = 0)
    {
        var records = all;
        var @record = (records[name] ?? new ImportRecord(date: DateTimeOffset.UtcNow));
        @record.date = DateTimeOffset.UtcNow;
        @record.bookmarks += bookmarks;
        @record.places += places;
        @record.passwords += passwords;
        @record.bookmarkIDs += bookmarks;
        if ((spaces > 0))
        {
            @record.spaces = (((@record.spaces ?? 0)) + spaces);
        }
        if ((pinned > 0))
        {
            @record.pinned = (((@record.pinned ?? 0)) + pinned);
        }
        records[name] = @record;
        all = records;
    }
}
