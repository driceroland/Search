// Generated from Sources/DevToolsFull/DeveloperResources.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperResourceRecord(long id, string url, string initiator, Kind kind, Status status, long? bytes = null, string? error = null)
{
    public long id { get; init; } = id;
    public string url { get; init; } = url;
    public string initiator { get; init; } = initiator;
    public Kind kind { get; init; } = kind;
    public enum Status
    {
        pending,
        success,
        failure,
    }

    public static class StatusRawValues
    {
        public static string RawValue(Status value) => value switch
        {
            Status.pending => "pending",
            Status.success => "success",
            Status.failure => "failure",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public enum Kind
    {
        sourceMap,
        authored,
    }

    public static class KindRawValues
    {
        public static string RawValue(Kind value) => value switch
        {
            Kind.sourceMap => "Source map",
            Kind.authored => "Authored file",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static readonly long urlLimit = 2048;

    public string displayURL
    {
        get
        {
            return Self.display(url);
        }
    }
}

internal record struct DeveloperResourceList
{
    public DeveloperResourceList() { }

    public static readonly long limit = 2000;

    public List<DeveloperResourceRecord> records = new List<DeveloperResourceRecord> {  };

    private long nextID = 1;

    public void removeAll()
    {
        records.removeAll();
    }
}

internal sealed class DeveloperResourceLog : ObservableObject
{
    public long begin(string url, string initiator, DeveloperResourceRecord.Kind kind)
    {
        return list.begin(url: url, initiator: initiator, kind: kind);
    }

    public void finish(long id, long bytes)
    {
        list.finish(id, bytes: bytes);
    }

    public void fail(long id, string error, long? bytes = null)
    {
        list.fail(id, error: error, bytes: bytes);
    }

    public void removeAll()
    {
        list.removeAll();
    }
}
