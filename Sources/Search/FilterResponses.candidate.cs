// Generated from Sources/Search/FilterResponses.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct FilterResponses
{
    public FilterResponses() { }

    private record struct Resource
    {
        public readonly string mime;

        public readonly string body;
    }

    private record struct Target(List<string> patterns, bool sensitive, Resource resource)
    {
        public List<string> patterns { get; init; } = patterns;
        public bool sensitive { get; init; } = sensitive;
        public Resource resource { get; init; } = resource;
    }

    private Dictionary<string, List<Target>> targets = new Dictionary<string, List<Target>> {  };

    private Dictionary<string, HashSet<string>> exceptions = new Dictionary<string, HashSet<string>> {  };

    public struct Builder
    {
        public Builder() { }

        private record struct Directive(HashSet<string> sites, Target target, string? block)
        {
            public HashSet<string> sites { get; init; } = sites;
            public Target target { get; init; } = target;
            public string? block { get; init; } = block;
        }

        private Dictionary<string, Directive> directives = new Dictionary<string, Directive> {  };

        private Dictionary<string, List<string>> conditionalRules = new Dictionary<string, List<string>> {  };

        private List<(Substring, FilterRules.Rule)> exceptions = new List<(Substring, FilterRules.Rule)> {  };

        private long siteCount = 0;

        public string block(string @for)
        {
            return (directives[@for]?.block ?? @for);
        }
    }

    private static bool matches(string domain, string host)
    {
        return ((host == domain) || host.hasSuffix(("." + domain)));
    }
}
