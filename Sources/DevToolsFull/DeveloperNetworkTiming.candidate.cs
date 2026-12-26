// Generated from Sources/DevToolsFull/DeveloperNetworkTiming.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperRequestKind
{
    fetch,
    document,
    stylesheet,
    script,
    font,
    image,
    media,
    manifest,
    socket,
    wasm,
    other,
}

internal static class DeveloperRequestKindRawValues
{
    public static string RawValue(DeveloperRequestKind value) => value switch
    {
        DeveloperRequestKind.fetch => "Fetch/XHR",
        DeveloperRequestKind.document => "Doc",
        DeveloperRequestKind.stylesheet => "CSS",
        DeveloperRequestKind.script => "JS",
        DeveloperRequestKind.font => "Font",
        DeveloperRequestKind.image => "Img",
        DeveloperRequestKind.media => "Media",
        DeveloperRequestKind.manifest => "Manifest",
        DeveloperRequestKind.socket => "Socket",
        DeveloperRequestKind.wasm => "Wasm",
        DeveloperRequestKind.other => "Other",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal struct DeveloperNetworkTiming
{
    public enum Phase
    {
        beforeSend,
        waiting,
        receiving,
        total,
    }

    public static class PhaseRawValues
    {
        public static string RawValue(Phase value) => value switch
        {
            Phase.beforeSend => "Before sending",
            Phase.waiting => "Waiting for response",
            Phase.receiving => "Receiving response",
            Phase.total => "Recorded time",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public record struct Segment(Phase phase, double start, double end)
    {
        public Phase phase { get; init; } = phase;
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public double milliseconds
        {
            get
            {
                return (((end - start)) * 1_000);
            }
        }
    }

    public readonly double origin;

    public readonly double span;

    public DeveloperNetworkTiming(double origin, double span)
    {
        this.origin = origin;
        this.span = Math.Max(0.000_001, span);
    }

    public double end
    {
        get
        {
            return (origin + span);
        }
    }

    public DeveloperNetworkTiming zoomed(ClosedRange<double>? to)
    {
        if (!((to is { } __swiftOptional2)))
        {
            return this;
        }
        return new DeveloperNetworkTiming(origin: __swiftOptional2.lowerBound, span: (__swiftOptional2.upperBound - __swiftOptional2.lowerBound));
    }

    public double time(double at)
    {
        return ((origin + Double)(Math.Min(1, Math.Max(0, at))) * span);
    }

    public double fraction(double time)
    {
        if (!(time.isFinite))
        {
            return 0;
        }
        return checked((double)(Math.Min(1, Math.Max(0, (((time - origin)) / span)))));
    }
}
