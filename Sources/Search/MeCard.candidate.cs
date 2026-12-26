// Generated from Sources/Search/MeCard.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class MeCard
{
    public record struct Offer(string id, string title, string detail, Dictionary<string, string> fields)
    {
        public string id { get; init; } = id;
        public string title { get; init; } = title;
        public string detail { get; init; } = detail;
        public Dictionary<string, string> fields { get; init; } = fields;
    }

    private CNContact? card;

    private bool read = false;

    private Task<bool, Never>? reading;

    private NSObjectProtocol? watch;
}
