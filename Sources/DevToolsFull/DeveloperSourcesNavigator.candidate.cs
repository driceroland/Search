// Generated from Sources/DevToolsFull/DeveloperSourcesNavigator.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct SourceTreeNode(string id, string name, Kind kind, List<SourceTreeNode> children)
{
}

internal static class SourceTree
{
    private sealed class Folder
    {
        public Dictionary<string, Folder> folders = new Dictionary<string, Folder> {  };

        public List<SourceResource> files = new List<SourceResource> {  };
    }

    public static readonly string workerPrefix = "w:";

    public enum Key
    {
        up,
        down,
        left,
        right,
    }

    public static List<(SourceTreeNode node, long depth)> rows(List<SourceTreeNode> nodes, HashSet<string> collapsed, long depth = 0)
    {
        List<(SourceTreeNode, long)> rows = new List<(SourceTreeNode, long)> {  };
        foreach (var node in nodes)
        {
            rows.append((node, depth));
            if ((!node.isFile) && (!collapsed.contains)(node.id))
            {
                rows += this.rows(node.children, collapsed: collapsed, depth: (depth + 1));
            }
        }
        return rows;
    }
}

internal sealed class DeveloperSnippets : ObservableObject
{
    public record struct Snippet(string name, string text)
    {
        public string id
        {
            get
            {
                return name;
            }
        }
    }

    private static readonly string key = "DeveloperToolsSnippets";

    private readonly UserDefaults defaults;

    public List<Snippet> snippets;

    public Snippet? snippet(string named)
    {
        return snippets.first((__swiftArg14_0) => (__swiftArg14_0.name == named));
    }

    public Snippet create()
    {
        long number = 1;
        while ((snippet(named: $"Script snippet #{(number)}") != null))
        {
            number += 1;
        }
        var snippet = new Snippet(name: $"Script snippet #{(number)}", text: "");
        snippets.append(snippet);
        save();
        return snippet;
    }

    public void remove(string name)
    {
        snippets.removeAll((__swiftArg16_0) => (__swiftArg16_0.name == name));
        save();
    }
}

internal record struct DeveloperIgnoreListMenuItems(string url) : View
{
    public string url { get; init; } = url;
    public DeveloperDebugger debugger;
}

internal enum SourcesNavigatorTab
{
    page,
    workspace,
    contentScripts,
    snippets,
    overrides,
}

internal static class SourcesNavigatorTabRawValues
{
    public static string RawValue(SourcesNavigatorTab value) => value switch
    {
        SourcesNavigatorTab.page => "Page",
        SourcesNavigatorTab.workspace => "Workspace",
        SourcesNavigatorTab.contentScripts => "Content scripts",
        SourcesNavigatorTab.snippets => "Snippets",
        SourcesNavigatorTab.overrides => "Overrides",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperSourcesNavigator(string filter) : View
{
    public string filter { get; init; } = filter;
    public DeveloperToolsSession session;

    private bool autoReveal = true;

    private string? selection;

    private bool treeFocused;

    private long revealSerial = 0;

    private string? renaming;

    private string newName = "";

    private bool nameFocused;

    private bool groupByAuthored = false;

    private bool javaScriptSourceMaps = true;

    private bool cssSourceMaps = true;

    private bool sourceMapsOn
    {
        get
        {
            return (javaScriptSourceMaps || cssSourceMaps);
        }
    }

    private bool matches(string text)
    {
        return (filter.isEmpty || text.localizedCaseInsensitiveContains(filter));
    }

    private bool isOpen(DeveloperSnippets.Snippet snippet)
    {
        return ((session.sourceResource?.type == "Snippet") && (session.sourceResource?.url == ("snippet:///" + snippet.name)));
    }

    private void startRenaming(string name)
    {
        newName = name;
        renaming = name;
        DispatchQueue.main.async(() => { nameFocused = true; });
    }
}
