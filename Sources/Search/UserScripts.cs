using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("sites.scripts")] public bool UserScripts { get; set; }
}

public sealed record UserScriptPattern(string Raw, string? Scheme, string? Host, string Glob)
{
    public static UserScriptPattern? Match(string text)
    {
        text = text.Trim();
        var end = text.IndexOf("://", StringComparison.Ordinal);
        if (end < 1 || text.Contains('\r') || text.Contains('\n')) return null;
        var scheme = text[..end].ToLowerInvariant();
        if (scheme is not ("http" or "https" or "*")) return null;
        var start = end + 3;
        var slash = text.IndexOf('/', start);
        if (slash <= start) return null;
        var host = text[start..slash].ToLowerInvariant();
        if (host != "*")
        {
            var name = host.StartsWith("*.", StringComparison.Ordinal) ? host[2..] : host;
            if (name.Length == 0 || name[0] == '.' || name[^1] == '.' || name.Contains("..") ||
                name.Any(c => !char.IsAsciiLetterOrDigit(c) && c is not ('-' or '.'))) return null;
        }
        return new(text, scheme, host, text[slash..]);
    }

    public static UserScriptPattern? Exclude(string text)
    {
        text = text.Trim();
        if (text.Length == 0 || text.Contains('\r') || text.Contains('\n')) return null;
        if (Match(text) is { } standard) return standard;
        var glob = text;
        var end = text.IndexOf("://", StringComparison.Ordinal);
        if (end >= 0)
        {
            var slash = text.IndexOf('/', end + 3);
            glob = slash < 0 ? text.ToLowerInvariant() : text[..slash].ToLowerInvariant() + text[slash..];
        }
        return new(text, null, null, glob);
    }

    public static string UnescapingUnreserved(string path)
    {
        if (!path.Contains('%')) return path;
        var decoded = new StringBuilder(path.Length);
        for (var index = 0; index < path.Length; index++)
        {
            if (path[index] == '%' && Uri.IsHexEncoding(path, index))
            {
                var value = (char)(Uri.FromHex(path[index + 1]) * 16 + Uri.FromHex(path[index + 2]));
                if (char.IsAsciiLetterOrDigit(value) || value is '-' or '_' or '~')
                {
                    decoded.Append(value);
                    index += 2;
                    continue;
                }
            }
            decoded.Append(path[index]);
        }
        return decoded.ToString();
    }

    public static string? Normalized(Uri? url)
    {
        if (url is not { IsAbsoluteUri: true, Scheme: "http" or "https" } || url.Host.Length == 0) return null;
        var host = url.HostNameType == UriHostNameType.Dns ? url.IdnHost.ToLowerInvariant() : url.Host;
        var original = url.OriginalString.Split('#', 2)[0];
        var start = original.IndexOf('?');
        var query = start >= 0 && start + 1 < original.Length ? original[start..] : "";
        return $"{url.Scheme}://{host}{UnescapingUnreserved(url.AbsolutePath)}{query}";
    }

    internal string?[] Parts => [Scheme, Host, Glob];

    public bool Matches(string url)
    {
        if (Scheme == null) return Wildcard(Glob, url);
        var end = url.IndexOf("://", StringComparison.Ordinal);
        if (end < 0 || Scheme != "*" && url[..end] != Scheme) return false;
        var slash = url.IndexOf('/', end + 3);
        if (slash < 0) return false;
        var host = url[(end + 3)..slash];
        if (Host != "*" && Host != host &&
            !(Host!.StartsWith("*.", StringComparison.Ordinal) && (Host[2..] == host || host.EndsWith(Host[1..], StringComparison.Ordinal))))
            return false;
        return Wildcard(Glob, url[slash..]);
    }

    // Only '*' is special. Do not interpret regexes supplied by a script.
    private static bool Wildcard(string glob, string text)
    {
        int p = 0, at = 0, star = -1, mark = 0;
        while (at < text.Length)
        {
            if (p < glob.Length && glob[p] == '*') { star = p++; mark = at; }
            else if (p < glob.Length && glob[p] == text[at]) { p++; at++; }
            else if (star >= 0) { p = star + 1; at = ++mark; }
            else return false;
        }
        while (p < glob.Length && glob[p] == '*') p++;
        return p == glob.Length;
    }
}

public enum UserScriptTiming { DocumentStart, DocumentEnd, DocumentIdle }
public enum UserScriptWorld { Content, Page }

public sealed class UserScript
{
    public sealed class Header
    {
        public string? Name { get; internal set; }
        public string? Description { get; internal set; }
        public List<UserScriptPattern> Matches { get; } = [];
        public List<UserScriptPattern> Excludes { get; } = [];
        public UserScriptTiming RunAt { get; internal set; } = UserScriptTiming.DocumentEnd;
        public UserScriptWorld World { get; internal set; }
        public bool NoFrames { get; internal set; }
    }

    public string Id { get; }
    public string Name { get; }
    public Header Metadata { get; }
    public bool MainFrameOnly => Metadata.NoFrames ||
        Metadata.World == UserScriptWorld.Page && Metadata.RunAt != UserScriptTiming.DocumentStart;
    public string Wrapped { get; }

    public UserScript(string id, string source)
    {
        Id = id;
        Metadata = ParseHeader(source);
        Name = Metadata.Name ?? Path.GetFileNameWithoutExtension(id);
        Wrapped = Metadata.Matches.Count == 0 ? "" : Wrap(source);
    }

    public static Header ParseHeader(string source)
    {
        var header = new Header();
        var inside = false;
        using var lines = new StringReader(source.TrimStart('\uFEFF'));
        while (lines.ReadLine() is { } raw)
        {
            var line = raw.Trim();
            if (!inside) { inside = line == "// ==UserScript=="; continue; }
            if (line == "// ==/UserScript==") return header;
            if (!line.StartsWith("//", StringComparison.Ordinal)) continue;
            var metadata = line[2..].Trim();
            if (!metadata.StartsWith('@')) continue;
            var end = metadata.IndexOfAny([' ', '\t']);
            var key = (end < 0 ? metadata : metadata[..end]).ToLowerInvariant();
            var value = end < 0 ? "" : metadata[end..].Trim();
            switch (key)
            {
                case "@name" when value.Length > 0: header.Name = value; break;
                case "@description" when value.Length > 0: header.Description = value; break;
                case "@match":
                    if (UserScriptPattern.Match(value) is { } include) header.Matches.Add(include);
                    break;
                case "@exclude" or "@exclude-match":
                    var exclude = key == "@exclude" ? UserScriptPattern.Exclude(value) : UserScriptPattern.Match(value);
                    if (exclude == null) return new Header();
                    header.Excludes.Add(exclude);
                    break;
                case "@run-at":
                    header.RunAt = value.ToLowerInvariant() switch
                    {
                        "document-start" => UserScriptTiming.DocumentStart,
                        "document-end" => UserScriptTiming.DocumentEnd,
                        "document-idle" => UserScriptTiming.DocumentIdle,
                        _ => header.RunAt
                    };
                    break;
                case "@noframes": header.NoFrames = true; break;
                case "@inject-into":
                    header.World = value.ToLowerInvariant() switch
                    {
                        "page" => UserScriptWorld.Page,
                        "auto" or "content" => UserScriptWorld.Content,
                        _ => header.World
                    };
                    break;
            }
        }
        return new Header();
    }

    public bool Matches(Uri? url) => UserScriptPattern.Normalized(url) is { } text &&
        Metadata.Matches.Any(pattern => pattern.Matches(text)) && !Metadata.Excludes.Any(pattern => pattern.Matches(text));

    // Run the check at document creation, before the site's script can replace
    // built-ins. The file is a JSON string supplied to a separate function only
    // after a match. Its source cannot close or change the surrounding guard.
    private string Wrap(string source) => $$"""
        (() => {
          if ({{(MainFrameOnly ? "true" : "false")}} && window !== top) return;
          const include = {{JsonSerializer.Serialize(Metadata.Matches.Select(p => p.Parts))}};
          const exclude = {{JsonSerializer.Serialize(Metadata.Excludes.Select(p => p.Parts))}};
          const glob = (g, text) => {
            let p = 0, at = 0, star = -1, mark = 0;
            while (at < text.length) {
              if (g[p] === '*') { star = p++; mark = at; }
              else if (g[p] === text[at]) { p++; at++; }
              else if (star >= 0) { p = star + 1; at = ++mark; }
              else return false;
            }
            while (g[p] === '*') p++;
            return p === g.length;
          };
          const allowed = loc => {
            if (loc.protocol !== 'https:' && loc.protocol !== 'http:') return false;
            const host = loc.hostname.toLowerCase(), scheme = loc.protocol.slice(0, -1);
            if (!host) return false;
            const path = loc.pathname.replace(/%([a-fA-F0-9]{2})/g, (original, hex) => {
              const c = String.fromCharCode(parseInt(hex, 16));
              return /[0-9a-zA-Z_~-]/.test(c) ? c : original;
            }) + loc.search;
            const url = scheme + '://' + host + path;
            const match = ([s, h, g]) => {
              if (!s) return glob(g, url);
              if (s !== '*' && s !== scheme) return false;
              if (h !== '*' && h !== host &&
                  !(h.startsWith('*.') && (h.slice(2) === host || host.endsWith(h.slice(1))))) return false;
              return glob(g, path);
            };
            return include.some(match) && !exclude.some(match);
          };
          try {
            if (!allowed(location) || (window !== top && !allowed(top.location))) return;
          } catch { return; }
          let run;
          try { run = new Function({{JsonSerializer.Serialize(source)}}); }
          catch { return; }
          if ({{(Metadata.RunAt != UserScriptTiming.DocumentStart ? "true" : "false")}} && document.readyState === 'loading')
            document.addEventListener('DOMContentLoaded', () => run(), { once: true, capture: true });
          else run();
        })();
        """;
}

public sealed class UserScripts(string directory)
{
    public const int FileLimit = 100;
    public const int SizeLimit = 1_048_576;
    public sealed record SkippedFile(string Id, string Reason);
    public sealed record ScanResult(List<UserScript> Loaded, List<SkippedFile> Skipped);
    private int generation;

    public string Folder { get; } = Path.GetFullPath(directory);
    public bool On { get; private set; }
    public IReadOnlyList<UserScript> Loaded { get; private set; } = [];
    public IReadOnlyList<SkippedFile> Skipped { get; private set; } = [];
    public event Action? Changed;

    public async Task Reload(bool enabled)
    {
        var mine = Interlocked.Increment(ref generation);
        On = enabled;
        var result = enabled ? await Task.Run(() => Scan(Folder)) : new ScanResult([], []);
        if (mine != Volatile.Read(ref generation)) return;
        Loaded = result.Loaded;
        Skipped = result.Skipped;
        Changed?.Invoke();
    }

    public IEnumerable<UserScript> ScriptsFor(Uri? address, bool isPrivate = false) =>
        !On || isPrivate ? [] : Loaded.Where(script => script.Matches(address));

    public static ScanResult Scan(string directory)
    {
        var result = new ScanResult([], []);
        var root = new DirectoryInfo(directory);
        if (!root.Exists) return result;
        try
        {
            if (root.Attributes.HasFlag(FileAttributes.ReparsePoint) || root.FullName.StartsWith(@"\\", StringComparison.Ordinal))
            {
                result.Skipped.Add(new(root.Name, "Scripts must be a local folder, not a link"));
                return result;
            }
            var files = root.EnumerateFiles().Where(file =>
                file.Extension.Equals(".js", StringComparison.OrdinalIgnoreCase) && !file.Name.StartsWith('.') &&
                !file.Attributes.HasFlag(FileAttributes.Hidden)).OrderBy(file => file.Name, NaturalOrder.Instance).ToArray();
            foreach (var file in files.Take(FileLimit))
            {
                try
                {
                    if (file.Attributes.HasFlag(FileAttributes.ReparsePoint))
                    {
                        result.Skipped.Add(new(file.Name, "Links in the Scripts folder are not loaded"));
                        continue;
                    }
                    using var stream = file.OpenRead();
                    if (stream.Length > SizeLimit)
                    {
                        result.Skipped.Add(new(file.Name, "Larger than 1 MB"));
                        continue;
                    }
                    var bytes = new byte[checked((int)stream.Length)];
                    stream.ReadExactly(bytes);
                    var script = new UserScript(file.Name, new UTF8Encoding(false, true).GetString(bytes));
                    if (script.Metadata.Matches.Count == 0) result.Skipped.Add(new(file.Name, "No valid @match rule"));
                    else result.Loaded.Add(script);
                }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException or DecoderFallbackException)
                {
                    result.Skipped.Add(new(file.Name, "Couldn't read as UTF-8 text"));
                }
            }
            if (files.Length > FileLimit)
            {
                var extra = files.Length - FileLimit;
                result.Skipped.Add(new($"{extra} more file{(extra == 1 ? "" : "s")}", $"Only the first {FileLimit} scripts are read"));
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            result.Skipped.Add(new(root.Name, "Couldn't read the Scripts folder"));
        }
        return result;
    }

    private sealed class NaturalOrder : IComparer<string>
    {
        internal static readonly NaturalOrder Instance = new();
        public int Compare(string? left, string? right)
        {
            if (left == null || right == null) return StringComparer.Ordinal.Compare(left, right);
            var i = 0;
            var j = 0;
            while (i < left.Length && j < right.Length)
            {
                if (char.IsAsciiDigit(left[i]) && char.IsAsciiDigit(right[j]))
                {
                    int a = i, b = j;
                    while (i < left.Length && char.IsAsciiDigit(left[i])) i++;
                    while (j < right.Length && char.IsAsciiDigit(right[j])) j++;
                    var n = (i - a).CompareTo(j - b);
                    if (n != 0) return n;
                    n = left.AsSpan(a, i - a).SequenceCompareTo(right.AsSpan(b, j - b));
                    if (n != 0) return n;
                }
                else
                {
                    var n = char.ToUpperInvariant(left[i++]).CompareTo(char.ToUpperInvariant(right[j++]));
                    if (n != 0) return n;
                }
            }
            return left.Length.CompareTo(right.Length);
        }
    }
}
