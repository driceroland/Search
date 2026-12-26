// Generated from Sources/Search/LinkChooser.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class LinkChooser
{
    public record struct Row(Guid space, string name, string symbol, Color? tint, string profile, long? digit)
    {
        public Guid space { get; init; } = space;
        public string name { get; init; } = name;
        public string symbol { get; init; } = symbol;
        public Color? tint { get; init; } = tint;
        public string profile { get; init; } = profile;
        public long? digit { get; init; } = digit;
    }

    public static List<Row> rows(List<(Guid id, string name)> profiles, Func<Guid, List<Space>> spaces)
    {
        var all = profiles.flatMap((profile) => spaces(profile.id).map((__swiftArg1_0) => (space: __swiftArg1_0, profile: profile.name)));
        return all.enumerated().map((index, entry) => new Row(space: entry.space.id, name: entry.space.name, symbol: entry.space.symbol, tint: entry.space.tint, profile: entry.profile, digit: ((index < 10) ? (((index + 1)) % 10) : null)));
    }

    private static readonly List<ushort> rowKeys = new List<ushort> { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29 };

    private static readonly List<ushort> keypadKeys = new List<ushort> { 83, 84, 85, 86, 87, 88, 89, 91, 92, 82 };

    public static long? digit(ushort keyCode)
    {
        return ((rowKeys.firstIndex(of: keyCode) ?? keypadKeys.firstIndex(of: keyCode))).map((__swiftArg2_0) => (((__swiftArg2_0 + 1)) % 10));
    }

    public static Row? row(long forDigit, List<Row> @in)
    {
        return @in.first((__swiftArg3_0) => (__swiftArg3_0.digit == forDigit));
    }

    public record struct Choice
    {
        public readonly string site;

        public readonly Guid space;

        public Choice(string site, Guid space)
        {
            this.site = site;
            this.space = space;
        }
    }

    private static readonly long memorySize = 200;

    public static List<Choice> remembered(List<Choice> list, string site, Guid space)
    {
        return new Array(((new[] { new Choice(site: site, space: space) } + list.filter)((__swiftArg4_0) => (__swiftArg4_0.site != site))).prefix(memorySize));
    }

    public static long preselected(string? site, List<Row> rows, List<Choice> memory, Guid? front)
    {
        var last = memory.first((__swiftArg5_0) => (__swiftArg5_0.site == site))?.space;
        return ((rows.firstIndex((__swiftArg6_0) => (__swiftArg6_0.space == last)) ?? rows.firstIndex)((__swiftArg7_0) => (__swiftArg7_0.space == front)) ?? 0);
    }

    public static List<Choice> pruned(List<Choice> list, HashSet<Guid> known)
    {
        return list.filter((__swiftArg8_0) => known.contains(__swiftArg8_0.space));
    }

    public static List<Choice> cleared(List<Choice> list, HashSet<Guid> spaces)
    {
        return list.filter((__swiftArg9_0) => (!spaces.contains)(__swiftArg9_0.space));
    }

    public static string title(string? sender)
    {
        return (sender.map((__swiftArg10_0) => $"Open a link from {(__swiftArg10_0)}") ?? "Open a link");
    }

    public struct Queue
    {
        public Queue() { }

        private List<(Uri url, string? sender, pid_t? pid)> waiting = new List<(Uri url, string? sender, pid_t? pid)> {  };

        public (Uri url, string? sender, pid_t? pid)? current
        {
            get
            {
                return waiting.first;
            }
        }

        public long behind
        {
            get
            {
                return Math.Max((waiting.count - 1), 0);
            }
        }

        public void add(Uri url, string? sender, pid_t? pid = null)
        {
            waiting.append((url, sender, pid));
        }

        public void finishCurrent()
        {
            if ((!waiting.isEmpty))
            {
                waiting.removeFirst();
            }
        }
    }
}
