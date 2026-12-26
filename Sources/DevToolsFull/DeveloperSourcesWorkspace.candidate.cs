// Generated from Sources/DevToolsFull/DeveloperSourcesWorkspace.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperWorkspace : ObservableObject
{
    public record struct Folder(string origin, string path)
    {
        public string id
        {
            get
            {
                return ((origin + "\n") + path);
            }
        }

        public Uri url
        {
            get
            {
                return new URL(fileURLWithPath: path, isDirectory: true);
            }
        }
    }

    public record struct Mapping(Folder folder, string path)
    {
        public Folder folder { get; init; } = folder;
        public string path { get; init; } = path;
        public Uri @file
        {
            get
            {
                return folder.url.appendingPathComponent(path);
            }
        }
    }

    private static readonly string key = "DeveloperWorkspaceFolders";

    private static readonly string excludedKey = "DeveloperWorkspaceExcludedFolders";

    public static readonly string excludePatternKey = "DeveloperWorkspaceExcludePattern";

    public static readonly string defaultExcludePattern = "/node_modules/|/bower_components/|/\\.devtools|/\\.git/|/\\.sass-cache/|/\\.hg/|/\\.idea/|/\\.svn/|/\\.cache/|/\\.project/|/Thumbs.db$|/ehthumbs.db$|/Desktop.ini$|/\\$RECYCLE.BIN/";

    public static readonly long fileLimit = 50_000;

    private readonly UserDefaults defaults;

    public List<Folder> folders;

    private Dictionary<string, List<string>> files = new Dictionary<string, List<string>> {  };

    public long revision = 0;

    public Dictionary<string, List<string>> excluded;

    public string excludePattern;

    private Dictionary<string, Dictionary<string, List<string>>> byName = new Dictionary<string, Dictionary<string, List<string>>> {  };

    private Dictionary<string, Mapping?> matches = new Dictionary<string, Mapping?> {  };

    private Dictionary<string, string> texts = new Dictionary<string, string> {  };

    public bool isMapped(string url, string? page)
    {
        return (mapping(@for: url, page: page) != null);
    }

    public void dismissReloadNote(string url)
    {
        needsReload.remove(url);
    }

    public void add(Uri folder, string origin)
    {
        var item = new Folder(origin: origin, path: folder.standardizedFileURL.path);
        if (!((!folders.contains)(item)))
        {
            return;
        }
        folders.append(item);
        persist();
        scan(item);
        changed();
    }

    public void remove(Folder folder)
    {
        folders.removeAll((__swiftArg7_0) => (__swiftArg7_0 == folder));
        files[folder.id] = null;
        byName[folder.id] = null;
        if ((excluded.removeValue(forKey: folder.id) != null))
        {
            persistExcluded();
        }
        persist();
        changed();
    }

    public void rescan()
    {
        foreach (var folder in folders)
        {
            scan(folder);
        }
        changed();
    }

    public record struct MappedFile(SourceResource resource, string path)
    {
        public SourceResource resource { get; init; } = resource;
        public string path { get; init; } = path;
        public string id
        {
            get
            {
                return resource.id;
            }
        }
    }

    private void persistExcluded()
    {
        defaults.set(excluded, forKey: Self.excludedKey);
    }

    public static readonly string automaticFoldersKey = "DeveloperWorkspaceAutomaticFolders";

    public record struct AutomaticFolder(string origin, string root, string uuid)
    {
        public string origin { get; init; } = origin;
        public string root { get; init; } = root;
        public string uuid { get; init; } = uuid;
    }

    public record struct DevToolsJSON(string root, string uuid)
    {
        public string root { get; init; } = root;
        public string uuid { get; init; } = uuid;
    }

    public Dictionary<string, AutomaticFolder> automaticFolders = new Dictionary<string, AutomaticFolder> {  };

    public void connect(AutomaticFolder folder)
    {
        if (!(Self.folderExists(folder.root)))
        {
            return;
        }
        add(new URL(fileURLWithPath: folder.root, isDirectory: true), origin: folder.origin);
    }

    public void offer(AutomaticFolder folder)
    {
        automaticFolders[folder.origin] = folder;
    }

    public static string clean(string path)
    {
        return path.split(separator: "/").filter((__swiftArg12_0) => (((__swiftArg12_0 != ".") && (__swiftArg12_0 != "..")) && (!__swiftArg12_0.isEmpty))).joined(separator: "/");
    }

    public static bool isExcluded(string path, List<string> by)
    {
        return by.contains((__swiftArg13_0) => ((path == __swiftArg13_0) || path.hasPrefix((__swiftArg13_0 + "/"))));
    }

    public static bool isValidExcludePattern(string pattern)
    {
        return (pattern.isEmpty || (excludeExpression(pattern) != null));
    }

    public void setExcludePattern(string pattern)
    {
        if (!((pattern != excludePattern)))
        {
            return;
        }
        excludePattern = pattern;
        defaults.set(pattern, forKey: Self.excludePatternKey);
        rescan();
    }

    public static string newFileName(HashSet<string> existing)
    {
        if (!(existing.contains("NewFile")))
        {
            return "NewFile";
        }
        long number = 1;
        while (existing.contains($"NewFile{(number)}"))
        {
            number += 1;
        }
        return $"NewFile{(number)}";
    }

    public record struct Row(string path, string name, bool isFolder, long depth)
    {
        public string path { get; init; } = path;
        public string name { get; init; } = name;
        public bool isFolder { get; init; } = isFolder;
        public long depth { get; init; } = depth;
    }

    private sealed class Directory
    {
        public Dictionary<string, Directory> folders = new Dictionary<string, Directory> {  };

        public List<string> files = new List<string> {  };
    }
}

internal record struct DeveloperWorkspaceNavigator(string filter) : View
{
    public string filter { get; init; } = filter;
    public DeveloperToolsSession session;

    private Dictionary<string, HashSet<string>> expanded = new Dictionary<string, HashSet<string>> {  };

    private string? renaming;

    private string newName = "";

    private bool nameFocused;

    private PendingDelete? deleting;

    private bool automaticFoldersOn = true;

    private record struct PendingDelete(DeveloperWorkspace.Folder folder, string path, bool isFolder)
    {
        public DeveloperWorkspace.Folder folder { get; init; } = folder;
        public string path { get; init; } = path;
        public bool isFolder { get; init; } = isFolder;
    }

    private string? page
    {
        get
        {
            return session.address?.absoluteString;
        }
    }

    private string key(DeveloperWorkspace.Folder folder, string path)
    {
        return ((folder.id + "\n") + path);
    }
}

internal record struct DeveloperWorkspaceDot(string symbol, bool mapped = true) : View
{
    public string symbol { get; init; } = symbol;
}
