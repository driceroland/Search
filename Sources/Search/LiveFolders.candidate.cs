// Generated from Sources/Search/LiveFolders.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class LiveFolders
{
    public static readonly TimeInterval every = (30 * 60);

    private static Timer? timer;

    public static bool isFetching(Guid id)
    {
        return fetching.contains(id);
    }

    public static void forget(Guid id)
    {
        failed.remove(id);
    }
}

partial class Browser
{
    public void openFeedItem(FeedItem item)
    {
        open(item.link, foreground: true, from: active, loose: true);
    }
}

internal static class Feed
{
    public record struct Read(string title, Uri feed, List<FeedItem> items);

    public static readonly long maxBytes = 2_000_000;
}

private sealed class FeedReader : NSObject, XMLParserDelegate
{
    public readonly Uri @base;

    public bool isFeed = false;

    public string? title;

    public List<FeedItem> items = new List<FeedItem> {  };

    private List<string> path = new List<string> {  };

    private bool inPost = false;

    private string? postTitle;

    private bool postHTML = false;

    private string? postLink;

    private string? postGuid;

    private bool guidIsLink = true;

    private (string name, long depth)? gathering;

    private string text = "";

    private bool titleHTML = false;

    public FeedReader(Uri @base)
    {
        this.@base = @base;
    }

    private static string local(string name)
    {
        return (name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased());
    }

    public void parser(XMLParser parser, string foundCharacters)
    {
        if ((gathering != null))
        {
            text += foundCharacters;
        }
    }
}
