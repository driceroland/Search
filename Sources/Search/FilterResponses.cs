namespace Search.Core;

public sealed record FilterResponse(string Mime, string Body)
{
    internal static FilterResponse? For(string name) => name switch
    {
        "noop.json" or "noopjson" => new("application/json", "{}"),
        "noop.txt" or "nooptext" => new("text/plain", ""),
        "noop.js" or "noopjs" or "abp-resource:blank-js" => new("application/javascript", ""),
        "noop.css" => new("text/css", ""),
        "noop.html" or "noopframe" => new("text/html", ""),
        _ => null
    };
}

public readonly record struct FilterDecision(bool Blocked, FilterResponse? Response = null);
