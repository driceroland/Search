// Generated from Sources/Search/UserScripts.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct UserScriptPattern
{
    public readonly string raw;

    public readonly string regexPattern;

    private readonly NSRegularExpression regex;

    private static bool validHost(string host)
    {
        if (!((!host.isEmpty) && (!host.hasPrefix)(".") && (!host.hasSuffix)(".") && (!host.contains)("..")))
        {
            return false;
        }
        return host.unicodeScalars.allSatisfy((scalar) => ((((((scalar >= "a") && (scalar <= "z"))) || (((scalar >= "0") && (scalar <= "9")))) || (scalar == "-")) || (scalar == ".")));
    }

    private static string escapeRegex(string literal)
    {
        return NSRegularExpression.escapedPattern(@for: literal);
    }
}

internal sealed class UserScript : Identifiable
{
    public enum RunAt
    {
        documentStart,
        documentEnd,
        documentIdle,
    }

    public static class RunAtRawValues
    {
        public static string RawValue(RunAt value) => value switch
        {
            RunAt.documentStart => "document-start",
            RunAt.documentEnd => "document-end",
            RunAt.documentIdle => "document-idle",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public enum World
    {
        content,
        page,
    }

    public static class WorldRawValues
    {
        public static string RawValue(World value) => value switch
        {
            World.content => "content",
            World.page => "page",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public record struct Header(string? name, string? description, List<UserScriptPattern> matches, List<UserScriptPattern> excludes, RunAt runAt, bool noFrames, World world);

    public readonly string id;

    public readonly Uri @file;

    public readonly string name;

    public readonly string? description;

    public readonly List<UserScriptPattern> matches;

    public readonly List<UserScriptPattern> excludes;

    public readonly RunAt runAt;

    public readonly bool noFrames;

    public readonly World world;

    public readonly string source;

    public readonly string wrapped;

    public readonly WKUserScript script;
}

internal sealed class UserScripts : ObservableObject
{
    public static Uri folder
    {
        get
        {
            return Store.folder.appendingPathComponent("Scripts", isDirectory: true);
        }
    }

    public record struct Skipped(string id, string reason)
    {
        public string id { get; init; } = id;
        public string reason { get; init; } = reason;
    }

    public bool on = false;

    public List<UserScript> loaded = new List<UserScript> {  };

    public List<Skipped> skipped = new List<Skipped> {  };

    public readonly Uri directory;

    public UserScripts(Uri folder)
    {
        this.directory = folder;
    }

    public record struct Found(string id, Uri @file, UserScript.Header header, string source)
    {
        public string id { get; init; } = id;
        public Uri @file { get; init; } = @file;
        public UserScript.Header header { get; init; } = header;
        public string source { get; init; } = source;
    }

    private long generation = 0;
}

internal struct UserScriptsControl : View
{
    public UserScriptsControl() { }

    public Preferences prefs;
}
