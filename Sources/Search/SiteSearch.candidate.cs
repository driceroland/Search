// Generated from Sources/Search/SiteSearch.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SearchSite(string name, string host, string template, List<string> aliases)
{
    public string name { get; init; } = name;
    public string host { get; init; } = host;
    public string template { get; init; } = template;
    public string id
    {
        get
        {
            return host;
        }
    }

    public Uri? url(string @for)
    {
        return Engine.url(@for: @for, template: template);
    }
}

internal static class SiteSearch
{
    public static List<SearchSite> builtIn
    {
        get
        {
            return made;
        }
    }

    private static readonly List<SearchSite> made = () => new[] { new SearchSite(name: "Google", host: "google.com", template: "https://www.google.com/search?q=%s"), new SearchSite(name: "Reddit", host: "reddit.com", template: "https://www.reddit.com/search/?q=%s"), new SearchSite(name: "YouTube", host: "youtube.com", template: "https://www.youtube.com/results?search_query=%s", aliases: new[] { "yt" }), new SearchSite(name: "X", host: "x.com", template: "https://x.com/search?q=%s", aliases: new[] { "twitter" }), new SearchSite(name: "ChatGPT", host: "chatgpt.com", template: "https://chatgpt.com/?q=%s", aliases: new[] { "gpt", "openai" }), new SearchSite(name: "Claude", host: "claude.ai", template: "https://claude.ai/new?q=%s"), new SearchSite(name: "Perplexity", host: "perplexity.ai", template: "https://www.perplexity.ai/search?q=%s"), new SearchSite(name: "Wikipedia", host: "wikipedia.org", template: $"https://{(language)}.wikipedia.org/w/index.php?search=%s", aliases: new[] { "wiki" }), new SearchSite(name: "GitHub", host: "github.com", template: "https://github.com/search?q=%s", aliases: new[] { "gh" }), new SearchSite(name: "Stack Overflow", host: "stackoverflow.com", template: "https://stackoverflow.com/search?q=%s", aliases: new[] { "so" }), new SearchSite(name: "MDN", host: "developer.mozilla.org", template: "https://developer.mozilla.org/search?q=%s"), new SearchSite(name: "Amazon", host: amazon, template: $"https://www.{(amazon)}/s?k=%s"), new SearchSite(name: "Google Maps", host: "google.com/maps", template: "https://www.google.com/maps/search/%s", aliases: new[] { "maps" }), new SearchSite(name: "IMDb", host: "imdb.com", template: "https://www.imdb.com/find/?q=%s"), new SearchSite(name: "Spotify", host: "open.spotify.com", template: "https://open.spotify.com/search/%s"), new SearchSite(name: "Figma Community", host: "figma.com/community", template: "https://www.figma.com/community/search?resource_type=mixed&sort_by=relevancy&query=%s") }();

    private struct Shape
    {
        public readonly string host;

        public readonly long? port;

        public readonly string path;

        public readonly string? item;
    }

    private static Uri @file
    {
        get
        {
            return Store.@file("search-sites.json");
        }
    }

    private static List<SearchSite>? loaded;

    public static readonly long most = 40;

    public static readonly string lookup = "(function () {\n  var link = document.querySelector('link[rel~=\"search\"][type=\"application/opensearchdescription+xml\"][href]');\n  return link ? link.href : null;\n})();";
}

internal static class OpenSearch
{
    private sealed class Reader : NSObject, XMLParserDelegate
    {
        public string name = "";

        public string? template;

        private bool inName = false;

        public void parser(XMLParser parser, string foundCharacters)
        {
            if (inName)
            {
                name += foundCharacters;
            }
        }

        public void parser(XMLParser parser, string didEndElement, string? namespaceURI, string? qualifiedName)
        {
            var local = (didEndElement.split(separator: ":").last.map(String.init) ?? didEndElement);
            if ((local == "ShortName"))
            {
                inName = false;
            }
        }
    }
}

private sealed class SameSiteRedirects : NSObject, URLSessionTaskDelegate
{
    public readonly string host;

    public SameSiteRedirects(string host)
    {
        this.host = host;
    }

    public void urlSession(URLSession session, URLSessionTask task, HTTPURLResponse willPerformHTTPRedirection, URLRequest newRequest, Action<URLRequest?> completionHandler)
    {
        var next = newRequest.url;
        var allowed = (((next?.scheme == "https") && next.map)((url) => MainActor.assumeIsolated(() => SiteSearch.sameSite(url.absoluteString, host))) == true);
        completionHandler((allowed ? newRequest : null));
    }
}
