// Generated from Sources/Search/InternationalDomain.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class InternationalDomain
{
    public static bool available
    {
        get
        {
            return (converter != null);
        }
    }

    public static bool canCheckDisplay
    {
        get
        {
            return (available && (SpoofAPI.system != null));
        }
    }

    public static string? ascii(string name)
    {
        return convert(name, toASCII: true);
    }

    private static string decode(List<CChar> buffer, int count)
    {
        return new String(decoding: buffer.prefix(checked((long)(count))).lazy.map((__swiftArg4_0) => new UInt8(bitPattern: __swiftArg4_0)), @as: UTF8.self);
    }

    private record struct SpoofAPI(OpaquePointer checker, Check check, Skeleton skeleton)
    {
        public OpaquePointer checker { get; init; } = checker;
        public Check check { get; init; } = check;
        public Skeleton skeleton { get; init; } = skeleton;
    }

    private static readonly HashSet<uint> lookalikeLetters = new[] { 0xF0, 0xFE, 0x131, 0x138, 0x13F, 0x140, 0x149, 0x17F };

    private static readonly HashSet<uint> strokes = new[] { 0x1175, 0x30FC, 0x30CE, 0x4E00, 0x4E28, 0x4E36, 0x30FD, 0x30FE };

    public static readonly bool available = false;

    public static readonly bool canCheckDisplay = false;

    public static string? ascii(string name)
    {
        return null;
    }

    public static string? displayed(string host)
    {
        return null;
    }
}
