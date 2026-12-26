// Generated from Sources/Search/LocalMarkdownView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class LocalMarkdown
{
    public static bool accepts(Uri url, bool enabled)
    {
        return (((enabled && url.isFileURL) && new[] { "", "localhost" }.contains((url.host?.lowercased() ?? ""))) && new[] { "md", "markdown" }.contains(url.pathExtension.lowercased()));
    }
}

partial class Tab
{
    public bool reviewMarkdownChanges()
    {
        return Self.reviewMarkdownChanges(@in: new[] { this });
    }
}

partial class Browser
{
    public List<Tab> tabsWithMarkdownDrafts
    {
        get
        {
            return ((tabs + parkedTabs)).filter((__swiftArg3_0) => (__swiftArg3_0.markdown?.isDirty == true));
        }
    }
}

internal struct MarkdownEditMenu : View
{
    public MarkdownDocument document;
}

internal record struct LocalMarkdownView(Tab tab) : View
{
    public Tab tab { get; init; } = tab;
    public MarkdownDocument document;
}

internal sealed class MarkdownEditor : NSObject, NSTextViewDelegate
{
    private readonly MarkdownDocument document;

    public UndoManager? undoManager(NSTextView @for)
    {
        return history;
    }
}

private record struct MarkdownSource(Tab tab, MarkdownDocument document) : NSViewRepresentable
{
    public Tab tab { get; init; } = tab;
    public MarkdownDocument document { get; init; } = document;
    public void updateNSView(NSScrollView view, Context context)
    {
    }
}
