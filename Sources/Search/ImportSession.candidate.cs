// Generated from Sources/Search/ImportSession.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SessionImport
{
    public static readonly long limit = 300;

    public record struct Token(ulong high, ulong low);

    public record struct Tab(Uri url, string title, bool pinned, Token? group = null, string? space = null);

    public record struct Group(string title, bool collapsed);

    public record struct Snapshot(List<List<Tab>> windows, Dictionary<Token, Group> groups, long found, Dictionary<string, string> spaceNames)
    {
        public long tabs
        {
            get
            {
                return windows.reduce(0, (__swiftArg1_0, __swiftArg1_1) => (__swiftArg1_0 + __swiftArg1_1.count));
            }
        }

        public bool spacesUnnamed
        {
            get
            {
                return windows.joined().contains((__swiftArg2_0) => (__swiftArg2_0.space.map((__swiftArg3_0) => (spaceNames[__swiftArg3_0] == null)) ?? false));
            }
        }
    }

    public struct Cursor
    {
        public readonly Data data;

        public Data.Index at;

        public Cursor(Data data)
        {
            this.data = data;
            at = data.startIndex;
        }

        public long left
        {
            get
            {
                return (data.endIndex - at);
            }
        }

        public void skip(long count)
        {
            at += Math.Min(Math.Max(count, 0), left);
        }

        public byte? u8()
        {
            return bytes(1)?.first;
        }

        public ushort? u16()
        {
            return bytes(2).map((__swiftArg5_0) => (checked((ushort)(__swiftArg5_0[0])) | (checked((ushort)(__swiftArg5_0[1])) << 8)));
        }

        public int? i32()
        {
            return bytes(4).map((__swiftArg6_0) => new Int32(bitPattern: (((checked((uint)(__swiftArg6_0[0])) | (checked((uint)(__swiftArg6_0[1])) << 8)) | (checked((uint)(__swiftArg6_0[2])) << 16)) | (checked((uint)(__swiftArg6_0[3])) << 24))));
        }

        public ulong? u64()
        {
            return bytes(8).map((__swiftArg7_0, __swiftArg7_1) => __swiftArg7_0.enumerated().reduce(0, (__swiftArg8_0, __swiftArg8_1) => (__swiftArg8_0 | (checked((ulong)(__swiftArg8_1.element)) << ((8 * UInt64)(__swiftArg8_1.offset))))));
        }
    }
}
