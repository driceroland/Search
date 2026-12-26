// Generated from Sources/Search/Keyword.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Keyword
{
    public readonly Guid id;

    public string keyword;

    public string template;

    public Keyword(Guid id = Guid.NewGuid(), string keyword = "", string template = "")
    {
        this.id = id;
        this.keyword = keyword;
        this.template = template;
    }

    public string name
    {
        get
        {
            return (Engine.bareHost(of: template) ?? template);
        }
    }

    private static readonly string mark = "SEARCHWORDSGOHERE";
}
