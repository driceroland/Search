using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed record SyncEnrollment(string Folder, Guid Device, string? Owner = null);

/// <summary>Reads the agreed state and peer snapshots, and publishes only this enrollment's file.</summary>
public sealed class SyncFolder(string dataPath, SyncEnrollment enrollment)
{
    public const string Inside = "Search Sync";
    public const string AppScope = "app";
    public static readonly Guid Personal = new("00000000-0000-0000-0000-0000000000A1");
    public static readonly Guid PersonalHome = new("00000000-0000-0000-0000-000000000001");
    public static string ProfileScope(Guid profile) => "profile-" + SyncMerge.Id(profile);
    public string Folder { get; } = Path.TrimEndingDirectorySeparator(Path.GetFullPath(enrollment.Folder));
    public string Device { get; } = SyncMerge.Id(enrollment.Device);
    private string Root => Path.Combine(Folder, Inside);
    private string PrivateRoot => Path.Combine(dataPath, "folder-sync", Device);

    public sealed record Checkpoint(Dictionary<string, SyncEntry> Items, string? Published, string? Pending);

    public sealed record Reading(string Scope, Checkpoint? State, SyncFile? Own, string? Revision, IReadOnlyList<SyncFile> Peers)
    {
        public Dictionary<string, string> Agreed => State == null ? [] : SyncMerge.Live(State.Items);
    }

    public static SyncEnrollment Join(string folder, string dataPath)
    {
        if (string.IsNullOrWhiteSpace(folder) || !Path.IsPathFullyQualified(folder))
            throw new IOException("Choose an existing folder.");
        folder = ResolveFolder(folder);
        dataPath = ResolveFolder(dataPath, allowMissing: true);
        var root = Path.Combine(folder, Inside);
        if (Within(folder, dataPath) || Within(root, dataPath) || Within(dataPath, root))
            throw new IOException("Choose a folder outside Search's local data.");
        if (!DirectoryAt(folder, allowLink: true))
            throw new IOException("The chosen folder is unavailable.");
        DirectoryAt(root);
        var device = Guid.NewGuid();
        return new(folder, device, Owner(dataPath, device));

        static bool Within(string child, string parent)
        {
            var relative = Path.GetRelativePath(parent, child);
            return !Path.IsPathRooted(relative) && relative != ".." &&
                !relative.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal);
        }
    }

    public static bool IsLocalEnrollment(SyncEnrollment value, string dataPath) =>
        value.Owner == Owner(ResolveFolder(dataPath, allowMissing: true), value.Device);

    private static string Owner(string dataPath, Guid device) => Fingerprint(Encoding.UTF8.GetBytes(
        $"{device:N}\n{Environment.MachineName.ToUpperInvariant()}\n{dataPath.ToUpperInvariant()}"));

    private static string ResolveFolder(string path, bool allowMissing = false)
    {
        var full = Path.GetFullPath(path);
        var root = Path.GetPathRoot(full)!;
        var resolved = root;
        foreach (var part in full[root.Length..].Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries))
        {
            var next = new DirectoryInfo(Path.Combine(resolved, part));
            if (!next.Exists)
            {
                if (!allowMissing) throw new IOException("The chosen folder is unavailable.");
                resolved = next.FullName;
            }
            else
                resolved = next.ResolveLinkTarget(returnFinalTarget: true)?.FullName ?? next.FullName;
        }
        return Path.TrimEndingDirectorySeparator(resolved);
    }

    public void CheckWritable()
    {
        RequireFolder();
        EnsureDirectory(Root);
        var scope = Path.Combine(Root, AppScope);
        EnsureDirectory(scope);
        var probe = Stage(OwnPath(scope), []);
        File.Delete(probe);
    }

    private void RequireFolder()
    {
        if (!DirectoryAt(Folder, allowLink: true) || !string.Equals(Folder, ResolveFolder(Folder), StringComparison.OrdinalIgnoreCase))
            throw new IOException("The chosen folder is unavailable or points to a different location.");
    }

    private static void CheckScope(string scope)
    {
        if (scope != AppScope && !(scope.StartsWith("profile-", StringComparison.Ordinal) &&
            Guid.TryParseExact(scope[8..], "D", out _)))
            throw new ArgumentException("Invalid sync scope.", nameof(scope));
    }

    public Reading Read(string scope, CancellationToken token = default)
    {
        CheckScope(scope);
        token.ThrowIfCancellationRequested();
        RequireFolder();
        var statePath = Path.Combine(PrivateRoot, scope + ".json");
        var state = ReadState(statePath);
        var directory = Path.Combine(Root, scope);
        var peers = new List<SyncFile>();
        SyncFile? own = null;
        string? revision = null;
        if (DirectoryAt(Root) && DirectoryAt(directory))
        {
            var ownBytes = ReadBytes(OwnPath(directory));
            if (ownBytes != null)
            {
                revision = Fingerprint(ownBytes);
                own = SyncMerge.Decode(ownBytes, scope);
                if (own == null || !Device.Equals(own.Device, StringComparison.OrdinalIgnoreCase) ||
                    !Recognized(state, revision))
                    throw new IOException("This device's sync file was changed outside Search.");
            }
            foreach (var path in Directory.EnumerateFiles(directory, "*.json"))
            {
                token.ThrowIfCancellationRequested();
                if (!Guid.TryParseExact(Path.GetFileNameWithoutExtension(path), "D", out var peer) ||
                    peer == enrollment.Device) continue;
                try
                {
                    if (ReadBytes(path) is { } bytes && SyncMerge.Decode(bytes, scope) is { } file &&
                        Guid.TryParse(file.Device, out var declared) && peer == declared)
                        peers.Add(file);
                }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
            }
        }
        return new(scope, state, own, revision, peers);
    }

    // The local checkpoint is saved before replacing the shared file. Its two revisions
    // let the next pass recover if the process quits between those operations.
    public void Publish(Reading read, Dictionary<string, SyncEntry> merged, double now, CancellationToken token = default)
    {
        CheckScope(read.Scope);
        token.ThrowIfCancellationRequested();
        if (read.Own != null && SyncMerge.Same(read.Own.Items, merged) &&
            read.State is { } kept && SyncMerge.Same(kept.Items, merged)) return;
        var directory = Path.Combine(Root, read.Scope);
        var ownPath = OwnPath(directory);
        var bytes = SyncMerge.Encode(new(SyncMerge.Format, Device, null, read.Scope, now, merged));
        var next = Fingerprint(bytes);
        Directory.CreateDirectory(PrivateRoot);
        var statePath = Path.Combine(PrivateRoot, read.Scope + ".json");
        AtomicWrite(statePath, JsonSerializer.SerializeToUtf8Bytes(
            new Checkpoint(merged, read.Revision, next), SyncMerge.Json));
        token.ThrowIfCancellationRequested();
        RequireFolder();
        EnsureDirectory(Root);
        EnsureDirectory(directory);
        VerifyRevision(ownPath, read.Revision);
        var temporary = Stage(ownPath, bytes);
        try
        {
            token.ThrowIfCancellationRequested();
            VerifyRevision(ownPath, read.Revision);
            if (read.Revision == null) File.Move(temporary, ownPath);
            else File.Replace(temporary, ownPath, null);
        }
        finally { File.Delete(temporary); }
    }

    public void Leave()
    {
        var failed = false;
        try
        {
            RequireFolder();
            if (DirectoryAt(Root))
            {
                foreach (var directory in Directory.EnumerateDirectories(Root))
                {
                    var scope = Path.GetFileName(directory);
                    if (scope != AppScope && (!scope.StartsWith("profile-", StringComparison.Ordinal) ||
                        !Guid.TryParseExact(scope[8..], "D", out _))) continue;
                    try
                    {
                        if (!DirectoryAt(directory)) continue;
                        var path = OwnPath(directory);
                        if (ReadBytes(path) is not { } bytes) continue;
                        var revision = Fingerprint(bytes);
                        if (!Recognized(ReadState(Path.Combine(PrivateRoot, scope + ".json")), revision))
                        {
                            failed = true;
                            continue;
                        }
                        VerifyRevision(path, revision);
                        File.Delete(path);
                    }
                    catch (Exception error) when (error is IOException or UnauthorizedAccessException) { failed = true; }
                }
            }
        }
        finally
        {
            if (DirectoryAt(PrivateRoot))
            {
                foreach (var state in Directory.EnumerateFiles(PrivateRoot, "*.json"))
                    if (FileAt(state)) File.Delete(state);
                if (!Directory.EnumerateFileSystemEntries(PrivateRoot).Any()) Directory.Delete(PrivateRoot);
            }
        }
        if (failed) throw new IOException("Some of this device's copies could not be removed from the folder.");
    }

    private string OwnPath(string directory) => Path.Combine(directory, Device + ".json");

    private static string Fingerprint(byte[] bytes) => Convert.ToHexString(SHA256.HashData(bytes));

    private static bool Recognized(Checkpoint? state, string revision) =>
        state != null && (state.Published == revision || state.Pending == revision);

    private static void VerifyRevision(string path, string? expected)
    {
        var actual = ReadBytes(path);
        if ((actual == null ? null : Fingerprint(actual)) != expected)
            throw new IOException("This device's sync file changed during the sync.");
    }

    private static Checkpoint? ReadState(string path)
    {
        if (ReadBytes(path) is not { } bytes) return null;
        try
        {
            var state = JsonSerializer.Deserialize<Checkpoint>(bytes, SyncMerge.Json);
            if (state?.Items != null) return state with { Items = SyncMerge.ValidEntries(state.Items) };
        }
        catch (JsonException) { }
        throw new IOException("Search couldn't read this device's sync state.");
    }

    private static bool DirectoryAt(string path, bool allowLink = false) => At(path, directory: true, allowLink);
    private static bool FileAt(string path) => At(path, directory: false, allowLink: false);

    private static bool At(string path, bool directory, bool allowLink)
    {
        try
        {
            var attributes = File.GetAttributes(path);
            if (attributes.HasFlag(FileAttributes.Directory) != directory ||
                !allowLink && attributes.HasFlag(FileAttributes.ReparsePoint) &&
                (directory ? Directory.ResolveLinkTarget(path, false) : File.ResolveLinkTarget(path, false)) != null)
                throw new IOException("A Search Sync file or folder is in use by another item.");
            return true;
        }
        catch (FileNotFoundException) { return false; }
        catch (DirectoryNotFoundException) { return false; }
    }

    private static void EnsureDirectory(string path)
    {
        if (DirectoryAt(path)) return;
        Directory.CreateDirectory(path);
        DirectoryAt(path);
    }

    private static byte[]? ReadBytes(string path)
    {
        if (!FileAt(path)) return null;
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            var length = stream.Length;
            if (length >= SyncMerge.Limit) throw new IOException("A Search Sync file exceeds the size limit.");
            var bytes = new byte[(int)length];
            stream.ReadExactly(bytes);
            if (stream.ReadByte() != -1) throw new IOException("A Search Sync file changed while it was read.");
            return bytes;
        }
        catch (FileNotFoundException) { return null; }
        catch (DirectoryNotFoundException) { return null; }
    }

    private static string Stage(string path, byte[] bytes)
    {
        if (bytes.Length >= SyncMerge.Limit) throw new IOException("There is too much data to sync in this profile.");
        var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        var created = false;
        try
        {
            using var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None);
            created = true;
            file.Write(bytes);
            file.Flush(flushToDisk: true);
            return temporary;
        }
        catch
        {
            if (created) File.Delete(temporary);
            throw;
        }
    }

    private static void AtomicWrite(string path, byte[] bytes)
    {
        var temporary = Stage(path, bytes);
        try
        {
            if (FileAt(path)) File.Replace(temporary, path, null);
            else File.Move(temporary, path);
        }
        finally { File.Delete(temporary); }
    }
}

public static class SyncSettings
{
    private sealed record Setting(string Key, Func<Preferences, string?> Read, Func<Preferences, string, bool> Apply,
        Func<string, bool> Valid);

    private static readonly string[] EngineNames = ["google", "duckduckgo", "bing", "ecosia", "startpage", "kagi", "brave", "qwant"];
    private static readonly Setting[] Settings =
    [
        Choice("look", p => p.Look, (p, value) => p.Look = value, ("system", Look.System), ("light", Look.Light), ("dark", Look.Dark)),
        Choice("glyph", p => p.SiteIcons, (p, value) => p.SiteIcons = value, ("letters", false), ("icons", true)),
        Flag("search.suggest", p => p.SearchSuggestions, (p, value) => p.SearchSuggestions = value),
        Flag("spaces", p => p.UsesSpaces, (p, value) => p.UsesSpaces = value),
        Flag("pins.list", p => p.ListPins, (p, value) => p.ListPins = value),
        Choice("tabs.newPlace", p => p.NewTabPosition, (p, value) => p.NewTabPosition = value,
            ("end", NewTabPlacement.End), ("next", NewTabPlacement.BesideCurrent), ("top", NewTabPlacement.Top)),
        Flag("tabs.shortcuts", p => p.ShowsTabShortcuts, (p, value) => p.ShowsTabShortcuts = value),
        Flag("shield", p => p.Shield, (p, value) => p.Shield = value),
        Flag("privacy.clickIDs", p => p.StripTracking, (p, value) => p.StripTracking = value),
        Flag("privacy.gpc", p => p.GlobalPrivacyControl, (p, value) => p.GlobalPrivacyControl = value),
        Flag("bookmarks.bar", p => p.ShowBookmarksBar, (p, value) => p.ShowBookmarksBar = value),
        Flag("bookmarks.side", p => p.BookmarksInSidebar, (p, value) => p.BookmarksInSidebar = value),
        Flag("quit.confirm", p => p.ConfirmQuit, (p, value) => p.ConfirmQuit = value)
    ];

    private static Setting Flag(string name, Func<Preferences, bool> read, Action<Preferences, bool> write) =>
        new("set:" + name, p => SyncMerge.Text(read(p)), (p, text) =>
        {
            if (text is not ("true" or "false") || read(p) == (text == "true")) return false;
            write(p, text == "true");
            return true;
        }, text => text is "true" or "false");

    private static Setting Choice<T>(string name, Func<Preferences, T> read, Action<Preferences, T> write,
        params (string Name, T Value)[] choices) where T : struct =>
        new("set:" + name, p => choices.FirstOrDefault(choice => choice.Value.Equals(read(p))).Name is { } raw
            ? SyncMerge.Text(raw) : null, (p, text) =>
        {
            var raw = SyncMerge.Value<string>(text);
            foreach (var choice in choices)
            {
                if (choice.Name != raw || choice.Value.Equals(read(p))) continue;
                write(p, choice.Value);
                return true;
            }
            return false;
        }, text => choices.Any(choice => choice.Name == SyncMerge.Value<string>(text)));

    private sealed record SearchKeyword(Guid Id, [property: JsonRequired] string Keyword, [property: JsonRequired] string Template);

    public static Dictionary<string, string> Items(Preferences prefs, Library personal, IReadOnlyDictionary<string, string> agreed)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var setting in Settings)
            if ((setting.Read(prefs) ?? agreed.GetValueOrDefault(setting.Key)) is { } text) result[setting.Key] = text;
        const string closeAfter = "set:tabs.close.after";
        if (prefs.CloseAfterHours is >= 0 and <= 8760) result[closeAfter] = SyncMerge.Text(prefs.CloseAfterHours);
        else if (agreed.TryGetValue(closeAfter, out var previousHours)) result[closeAfter] = previousHours;
        var index = Array.FindIndex(SearchEngine.BuiltIn, engine => engine.Template == prefs.Engine?.Template);
        if (index >= 0)
        {
            result["set:search.engine"] = SyncMerge.Text(EngineNames[index]);
            // The Mac keeps its custom engine while using a built-in engine.
            foreach (var key in new[] { "set:search.custom", "set:search.customSuggest" })
                result[key] = agreed.GetValueOrDefault(key) ?? SyncMerge.Text("");
        }
        else if (prefs.Engine is { } custom && SafeTemplate(custom.Template))
        {
            result["set:search.engine"] = SyncMerge.Text("custom");
            result["set:search.custom"] = SyncMerge.Text(custom.Template);
            var suggest = custom.Suggestions;
            result["set:search.customSuggest"] = SyncMerge.Text(SafeSuggestion(suggest) ? suggest : "");
        }
        else
        {
            foreach (var key in new[] { "set:search.engine", "set:search.custom", "set:search.customSuggest" })
                if (agreed.TryGetValue(key, out var previous)) result[key] = previous;
        }
        var keywords = personal.SiteSearches.Where(pair => ValidKeyword(pair.Key, pair.Value))
            .OrderBy(pair => pair.Key, StringComparer.OrdinalIgnoreCase).ToArray();
        var held = Keywords(agreed.GetValueOrDefault("set:search.keywords"));
        result["set:search.keywords"] = held != null &&
            held.OrderBy(item => item.Keyword, StringComparer.OrdinalIgnoreCase).Select(item => (item.Keyword, item.Template))
                .SequenceEqual(keywords.Select(pair => (pair.Key, pair.Value)))
            ? agreed["set:search.keywords"]
            : SyncMerge.Text(keywords.Select(pair => new SearchKeyword(
                held?.FirstOrDefault(item => item.Keyword.Equals(pair.Key, StringComparison.OrdinalIgnoreCase))?.Id ??
                SyncItems.StableId("keyword:" + pair.Key.ToUpperInvariant()), pair.Key, pair.Value)).ToArray());
        return result;
    }

    public static bool Apply(IReadOnlyDictionary<string, string> live, Preferences prefs, Library personal)
    {
        var changed = false;
        foreach (var setting in Settings)
            if (live.TryGetValue(setting.Key, out var text)) changed |= setting.Apply(prefs, text);
        if (ReadHours(live.GetValueOrDefault("set:tabs.close.after")) is { } hours && prefs.CloseAfterHours != hours)
        {
            prefs.CloseAfterHours = hours;
            changed = true;
        }

        var engine = SyncMerge.Value<string>(live.GetValueOrDefault("set:search.engine"));
        var template = SyncMerge.Value<string>(live.GetValueOrDefault("set:search.custom"));
        var suggestion = SyncMerge.Value<string>(live.GetValueOrDefault("set:search.customSuggest"));
        var index = Array.IndexOf(EngineNames, engine);
        var next = index >= 0 ? SearchEngine.BuiltIn[index] :
            engine == "custom" && SafeTemplate(template) && SearchEngine.Custom(template!) is { } custom
                ? custom with { Suggestions = SafeSuggestion(suggestion) ? suggestion : null } : null;
        if (next != null && prefs.Engine != next)
        {
            prefs.Engine = next;
            changed = true;
        }

        if (Keywords(live.GetValueOrDefault("set:search.keywords")) is { } keywords)
        {
            var nextKeywords = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var (word, existing) in personal.SiteSearches)
                if (!ValidKeyword(word, existing)) nextKeywords[word] = existing;
            foreach (var keyword in keywords) nextKeywords[keyword.Keyword] = keyword.Template;
            if (nextKeywords.Count != personal.SiteSearches.Count ||
                nextKeywords.Any(pair => personal.SiteSearches.GetValueOrDefault(pair.Key) != pair.Value))
            {
                personal.SiteSearches = nextKeywords;
                changed = true;
            }
        }
        return changed;
    }

    internal static bool Understood(string key, string text)
    {
        var setting = Settings.FirstOrDefault(setting => setting.Key == key);
        if (setting != null) return setting.Valid(text);
        return key switch
        {
            "set:search.engine" => SyncMerge.Value<string>(text) is { } engine && (engine == "custom" || EngineNames.Contains(engine)),
            "set:search.custom" => SyncMerge.Value<string>(text) is { } template && (template.Length == 0 || SafeTemplate(template)),
            "set:search.customSuggest" => SyncMerge.Value<string>(text) is { } suggest && (suggest.Length == 0 || SafeSuggestion(suggest)),
            "set:search.keywords" => Keywords(text) != null,
            "set:tabs.close.after" => ReadHours(text) != null,
            _ => false
        };
    }

    private static int? ReadHours(string? text) => int.TryParse(text, out var value) && value >= 0 && value <= 8760 ? value : null;
    private static bool SafeTemplate(string? value) => value != null && Keyword.Accepts(value);
    private static bool SafeSuggestion(string? value) => SafeTemplate(value) && SearchEngine.Expand(value, "search")?.Scheme == "https";
    private static bool ValidKeyword(string? key, string? value) =>
        key is { Length: > 0 } && !key.Any(char.IsWhiteSpace) && SafeTemplate(value);
    private static SearchKeyword[]? Keywords(string? text) =>
        SyncMerge.Value<SearchKeyword[]>(text) is { } list && list.All(item => item != null && ValidKeyword(item.Keyword, item.Template))
            ? list : null;
}

public sealed partial class Library
{
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Guid? SyncHomeSpace { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Dictionary<string, Guid>? SyncBookmarkIds { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Dictionary<string, Guid>? SyncSharedPinIds { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public HashSet<Guid>? SyncRetainedSpaces { get; set; }

    internal void AdoptSyncBookmarks(IReadOnlyList<BookmarkNode> nodes) =>
        AdoptBookmarks(nodes, BookmarkImportSource, LastBookmarkFolder, ExpandedBookmarkFolders);

    private void MoveSyncBookmarkFolderIdentity(string oldPath, string? newPath)
    {
        if (SyncBookmarkIds is not { } ids) return;
        var moved = new List<(string Key, Guid Id)>();
        foreach (var (key, id) in ids.ToArray())
        {
            var start = key.StartsWith("f:", StringComparison.Ordinal) ? 2 : key.IndexOf('\n') + 1;
            var end = start == 2 ? key.Length : key.LastIndexOf('\n');
            if (start == 0 || end < start || !Within(key[start..end], oldPath)) continue;
            ids.Remove(key);
            if (newPath != null) moved.Add((key[..start] + newPath + key[(start + oldPath.Length)..], id));
        }
        foreach (var (key, id) in moved) ids[key] = id;
    }

    private void MoveSyncBookmarkIdentity(Bookmark before, Bookmark after)
    {
        if (SyncBookmarkIds is not { } ids || SyncItems.Web(before.Url) is not { } oldUrl ||
            SyncItems.Web(after.Url) is not { } newUrl || (before.Folder, oldUrl) == (after.Folder, newUrl))
            return;
        var oldPrefix = SyncItems.SiteIdentityPrefix(oldUrl, before.Folder);
        var newPrefix = SyncItems.SiteIdentityPrefix(newUrl, after.Folder);
        var oldSites = Bookmarks.Where(site => site.Folder == before.Folder && SyncItems.Web(site.Url) == oldUrl).ToList();
        var oldSlot = oldSites.FindIndex(site => ReferenceEquals(site, before));
        if (oldSlot < 0 || !ids.TryGetValue(Numbered(oldPrefix, oldSlot), out var moved)) return;
        var existing = Bookmarks.Where(site => site.Folder == after.Folder && SyncItems.Web(site.Url) == newUrl).ToList();
        var newSlot = before.Folder == after.Folder
            ? Bookmarks.TakeWhile(site => !ReferenceEquals(site, before))
                .Count(site => site.Folder == after.Folder && SyncItems.Web(site.Url) == newUrl)
            : existing.Count;
        for (var index = oldSlot; index < oldSites.Count; index++)
        {
            var key = Numbered(oldPrefix, index);
            if (ids.TryGetValue(Numbered(oldPrefix, index + 1), out var next)) ids[key] = next;
            else ids.Remove(key);
        }
        for (var index = existing.Count; index > newSlot; index--)
        {
            var key = Numbered(newPrefix, index);
            if (ids.TryGetValue(Numbered(newPrefix, index - 1), out var previous)) ids[key] = previous;
            else ids.Remove(key);
        }
        ids[Numbered(newPrefix, newSlot)] = moved;

        static string Numbered(string prefix, int offset) =>
            prefix + offset.ToString(System.Globalization.CultureInfo.InvariantCulture);
    }
}

public static class SyncItems
{
    private const string Shared = "shared";
    private const string Root = "root";
    private const string Separator = " / ";

    private sealed record SpaceItem([property: JsonRequired] string Name, [property: JsonRequired] int Colour,
        string? Icon = null, bool? SharesSignIns = null);
    private sealed record PinItem([property: JsonRequired] string Home, string? Letter = null, string? Name = null, bool? Listed = null);
    private sealed record FolderItem([property: JsonRequired] string Name, Guid? Parent = null,
        string? Feed = null, JsonElement? Color = null);
    private sealed record BookmarkItem([property: JsonRequired] string Title, string? Url = null);

    internal static Guid StableId(string text) => new(SHA256.HashData(Encoding.UTF8.GetBytes(text)).AsSpan(0, 16));
    private static string Key(string kind, Guid id) => kind + SyncMerge.Id(id);
    private static string PinKey(string owner, Guid id) => Key("pin:" + owner + ":", id);

    // A pin, bookmark or feed can carry an explicitly saved web address, including
    // its query. Only HTTP(S) addresses without embedded credentials leave Search.
    internal static string? Web(string? text) => Uri.TryCreate(text, UriKind.Absolute, out var address) &&
        address.Scheme is "http" or "https" && address.Host.Length > 0 && address.UserInfo.Length == 0
        ? address.AbsoluteUri : null;

    public static Guid WireSpace(Workspace space, string profile, Library library) =>
        profile == "Default" && space.Id == library.SyncHomeSpace ? SyncFolder.PersonalHome : space.Id;

    public static Dictionary<string, string> ProfileItems(IReadOnlyList<Workspace> spaces, string profile, Library library,
        IReadOnlyDictionary<string, string> agreed)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        var syncedSpaces = spaces.Where(space => library.SyncRetainedSpaces?.Contains(space.Id) != true)
            .DistinctBy(space => space.Id).ToArray();
        if (syncedSpaces.Length > 0)
            result["order:spaces"] = SyncMerge.OrderText(syncedSpaces.Select(space => WireSpace(space, profile, library)));
        foreach (var space in syncedSpaces)
        {
            var id = WireSpace(space, profile, library);
            var owner = SyncMerge.Id(id);
            var spaceKey = Key("space:", id);
            var held = SyncMerge.Value<SpaceItem>(agreed.GetValueOrDefault(spaceKey));
            result[spaceKey] = SyncMerge.Text(new SpaceItem(space.Name, SpacePalette.Index(space.Color), space.Icon, held?.SharesSignIns));
            if (space.Gradient is { Drawn.Length: >= 2 } gradient) result[Key("gradient:", id)] = SyncMerge.Text(gradient);
            if (space.Strength != SpaceStrength.Subtle) result[Key("strength:", id)] = SyncMerge.Text(space.Strength.ToString().ToLowerInvariant());
            if (space.Color.Length > 0 && SpacePalette.Index(space.Color) == 0 && OKLab.Parse(space.Color) != null)
                result[Key("wincolour:", id)] = SyncMerge.Text(space.Color);
            var pinIds = new List<Guid>();
            foreach (var pin in space.Tabs.Where(tab => tab.Pinned && !tab.Private && tab.SharedPinUrl == null).DistinctBy(tab => tab.Id))
            {
                if (Web(pin.PinHome ?? pin.Url) is not { } address) continue;
                pinIds.Add(pin.Id);
                var key = PinKey(owner, pin.Id);
                var old = SyncMerge.Value<PinItem>(agreed.GetValueOrDefault(key));
                result[key] = SyncMerge.Text(new PinItem(address, pin.PinLetter ?? old?.Letter ?? "", pin.Name, pin.PinnedAsRow));
                var titleKey = Key("title:pin:", pin.Id);
                var homeTitle = pin.PinTitle ?? (Web(pin.Url) == address ? pin.Title : null);
                result[titleKey] = agreed.GetValueOrDefault(titleKey) ?? SyncMerge.Text(homeTitle ?? address);
                var folderKey = Key("infolder:", pin.Id);
                if (pin.GroupId is Guid folder && space.Groups.Any(group => group.Id == folder && group.PinFolder))
                    result[folderKey] = SyncMerge.Text(SyncMerge.Id(folder));
                else if (agreed.TryGetValue(folderKey, out var waiting) && ReadId(waiting) is Guid deferred &&
                    !space.Groups.Any(group => group.Id == deferred))
                    result[folderKey] = waiting;
            }
            if (pinIds.Count > 0) result["order:pins:" + owner] = SyncMerge.OrderText(pinIds);

            var folders = space.Groups.Where(group => group.PinFolder).DistinctBy(group => group.Id).ToArray();
            if (folders.Length > 0) result["pinfolders:" + owner] = SyncMerge.OrderText(folders.Select(folder => folder.Id));
            foreach (var folder in folders)
            {
                var key = "pinfolder:" + owner + ":" + SyncMerge.Id(folder.Id);
                var old = SyncMerge.Value<FolderItem>(agreed.GetValueOrDefault(key));
                var parent = folder.ParentId ?? (old?.Parent is Guid missing && !folders.Any(item => item.Id == missing) ? missing : null);
                result[key] = SyncMerge.Text(new FolderItem(folder.Name, parent, Web(folder.FeedUrl),
                    folder.FolderColour is int color ? JsonSerializer.SerializeToElement(color) : null));
            }
        }

        var sharedIds = new List<Guid>();
        var sharedIdentity = new Dictionary<string, Guid>(StringComparer.Ordinal);
        foreach (var pin in library.SharedPins)
        {
            if (Web(pin.Url) is not { } address || sharedIdentity.ContainsKey(address)) continue;
            var id = library.SyncSharedPinIds?.GetValueOrDefault(address) ??
                FindPromotedPin(spaces, agreed, address) ?? StableId("shared:" + profile + ":" + address);
            sharedIdentity[address] = id;
            sharedIds.Add(id);
            var key = PinKey(Shared, id);
            var old = SyncMerge.Value<PinItem>(agreed.GetValueOrDefault(key));
            var titleKey = Key("title:pin:", id);
            result[key] = SyncMerge.Text(new PinItem(address, old?.Letter ?? "", pin.Title, pin.Listed));
            result[titleKey] = agreed.GetValueOrDefault(titleKey) ?? SyncMerge.Text(pin.Title);
        }
        if (sharedIds.Count > 0) result["order:pins:shared"] = SyncMerge.OrderText(sharedIds);
        library.SyncSharedPinIds = sharedIdentity.Count == 0 ? null : sharedIdentity;
        CaptureBookmarks(library, result);
        return result;
    }

    private static Guid? FindPromotedPin(IEnumerable<Workspace> spaces, IReadOnlyDictionary<string, string> agreed, string address)
    {
        foreach (var space in spaces)
            foreach (var tab in space.Tabs)
                if (!tab.Private && tab.SharedPinUrl == address &&
                    agreed.Keys.Any(key => key.StartsWith("pin:", StringComparison.Ordinal) &&
                        key.EndsWith(":" + SyncMerge.Id(tab.Id), StringComparison.Ordinal)))
                    return tab.Id;
        return null;
    }

    public static bool IsSpaceItem(string key) =>
        key.StartsWith("space:", StringComparison.Ordinal) || key.StartsWith("gradient:", StringComparison.Ordinal) ||
        key.StartsWith("strength:", StringComparison.Ordinal) || key.StartsWith("wincolour:", StringComparison.Ordinal) ||
        key.StartsWith("pinfolder:", StringComparison.Ordinal) || key.StartsWith("pinfolders:", StringComparison.Ordinal) ||
        key.StartsWith("infolder:", StringComparison.Ordinal) || key.StartsWith("title:pin:", StringComparison.Ordinal) || key == "order:spaces" ||
        key.StartsWith("pin:", StringComparison.Ordinal) && !key.StartsWith("pin:shared:", StringComparison.Ordinal) ||
        key.StartsWith("order:pins:", StringComparison.Ordinal) && key != "order:pins:shared";

    public static bool Understood(string key, string text)
    {
        var parts = key.Split(':');
        if (parts.Length == 0) return false;
        return parts[0] switch
        {
            "set" => SyncSettings.Understood(key, text),
            "space" => IdAt(parts, 1) && SyncMerge.Value<SpaceItem>(text)?.Name != null,
            "gradient" => IdAt(parts, 1) && Gradient(text) != null,
            "strength" => IdAt(parts, 1) && Strength(text) != null,
            "wincolour" => IdAt(parts, 1) && Solid(text) != null,
            "pin" => parts.Length == 3 && (IdAt(parts, 1) || parts[1] == Shared) && IdAt(parts, 2) && Pin(text) != null,
            "title" => parts.Length == 3 && parts[1] == "pin" && IdAt(parts, 2) && SyncMerge.Value<string>(text) != null,
            "infolder" => IdAt(parts, 1) && ReadId(text) != null,
            "pinfolder" => IdAt(parts, 1) && IdAt(parts, 2) && Folder(text) != null,
            "pinfolders" => IdAt(parts, 1) && Order(text),
            "bm" => IdAt(parts, 1) && ReadBookmark(text) != null,
            "kids" => (key == "kids:root" || IdAt(parts, 1)) && Order(text),
            "order" => (key == "order:spaces" || parts.Length == 3 && parts[1] == "pins" &&
                (parts[2] == Shared || IdAt(parts, 2))) && Order(text),
            _ => false
        };
    }

    private static bool IdAt(string[] parts, int index) => parts.Length > index && Guid.TryParseExact(parts[index], "D", out _);
    private static Guid? ReadId(string? text) => Guid.TryParseExact(SyncMerge.Value<string>(text), "D", out var id) ? id : null;
    private static bool Order(string? text) => SyncMerge.Value<string[]>(text) is { } ids &&
        ids.All(id => Guid.TryParseExact(id, "D", out _));
    private static PinItem? Pin(string? text) =>
        SyncMerge.Value<PinItem>(text) is { } pin && Web(pin.Home) is { } url ? pin with { Home = url } : null;
    private static FolderItem? Folder(string? text) =>
        SyncMerge.Value<FolderItem>(text) is { Name: not null } folder ? folder : null;
    private static BookmarkItem? ReadBookmark(string? text) =>
        SyncMerge.Value<BookmarkItem>(text) is { Title: not null } bookmark &&
        (bookmark.Url == null || Web(bookmark.Url) != null) ? bookmark : null;
    private static string? Solid(string? text) => SyncMerge.Value<string>(text) is { } color && OKLab.Parse(color) != null ? color : null;
    private static SpaceStrength? Strength(string? text) =>
        SyncMerge.Value<string>(text) is { } raw && Enum.TryParse<SpaceStrength>(raw, true, out var strength) &&
        Enum.IsDefined(strength) && raw.Equals(strength.ToString(), StringComparison.OrdinalIgnoreCase) ? strength : null;
    private static SpaceGradient? Gradient(string? text) =>
        SyncMerge.Value<SpaceGradient>(text) is { Colours: not null } gradient && gradient.Colours.All(value => value != null)
            ? SpaceGradient.From(gradient.Colours, gradient.Angle, gradient.Grain) : null;

    private static Dictionary<Guid, T> ById<T>(IReadOnlyDictionary<string, string> live, string prefix, Func<string, T?> read)
        where T : class
    {
        var result = new Dictionary<Guid, T>();
        foreach (var (key, text) in live)
            if (key.StartsWith(prefix, StringComparison.Ordinal) && Guid.TryParseExact(key[prefix.Length..], "D", out var id) &&
                read(text) is { } value) result.TryAdd(id, value);
        return result;
    }

    public static IReadOnlyList<Guid> SpaceOrder(IReadOnlyDictionary<string, string> live, IEnumerable<Guid> local)
    {
        var spaces = ById(live, "space:", SyncMerge.Value<SpaceItem>);
        return SyncMerge.Order(spaces.Where(pair => pair.Value.Name != null).Select(pair => pair.Key),
            live.GetValueOrDefault("order:spaces"), local);
    }

    public static bool ApplySpace(Workspace space, Guid id, IReadOnlyDictionary<string, string> live)
    {
        if (SyncMerge.Value<SpaceItem>(live.GetValueOrDefault(Key("space:", id))) is not { Name: not null } value) return false;
        var name = string.IsNullOrWhiteSpace(value.Name) ? "Space" : value.Name;
        var color = Solid(live.GetValueOrDefault(Key("wincolour:", id))) ?? SpacePalette.Colour(value.Colour);
        var gradientKey = Key("gradient:", id);
        var strengthKey = Key("strength:", id);
        var gradient = live.TryGetValue(gradientKey, out var gradientText) ? Gradient(gradientText) ?? space.Gradient : null;
        var strength = live.TryGetValue(strengthKey, out var strengthText) ? Strength(strengthText) ?? space.Strength : SpaceStrength.Subtle;
        var gradientChanged = SyncMerge.Text(space.Gradient) != SyncMerge.Text(gradient);
        var changed = space.Name != name || space.Color != color || space.Icon != value.Icon ||
            gradientChanged || space.Strength != strength;
        if (changed)
        {
            (space.Name, space.Color, space.Icon, space.Gradient, space.Strength) = (name, color, value.Icon, gradient, strength);
        }
        return changed;
    }

    public static bool ApplyPins(Workspace space, Guid id, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged, IReadOnlyDictionary<string, Guid>? priorShared = null,
        bool addMissing = true)
    {
        var owner = SyncMerge.Id(id);
        var prefix = "pin:" + owner + ":";
        var found = ById(live, prefix, Pin);
        var shared = ById(live, "pin:shared:", Pin);
        foreach (var key in shared.Keys) found.Remove(key);
        var folders = ById(live, "pinfolder:" + owner + ":", Folder);
        bool Deleted(string key) => merged.TryGetValue(key, out var entry) && entry.Value == null;
        var changed = false;
        var localFolders = space.Groups.Where(group => group.PinFolder).DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var order = SyncMerge.Order(folders.Keys.Where(key => addMissing || localFolders.ContainsKey(key)).Concat(localFolders.Keys.Where(key =>
            !Deleted("pinfolder:" + owner + ":" + SyncMerge.Id(key)))), live.GetValueOrDefault("pinfolders:" + owner), localFolders.Keys);
        var nextFolders = new List<TabGroup>();
        foreach (var folderId in order)
        {
            var existing = localFolders.GetValueOrDefault(folderId);
            if (!folders.TryGetValue(folderId, out var folder))
            {
                if (existing != null) nextFolders.Add(existing);
                continue;
            }
            var group = existing ?? new TabGroup { Id = folderId, PinFolder = true };
            if (existing == null && space.Groups.Any(item => !item.PinFolder && item.Id == folderId)) continue;
            var parent = folder.Parent is Guid parentId && folders.ContainsKey(parentId) ? parentId : (Guid?)null;
            var feed = folder.Feed == null ? null : Web(folder.Feed) ?? group.FeedUrl;
            var color = folder.Color is { ValueKind: JsonValueKind.Number } number && number.TryGetInt32(out var choice) ? choice : (int?)null;
            if ((group.Name, group.ParentId, group.FeedUrl, group.FolderColour) != (folder.Name, parent, feed, color))
            {
                if (group.FeedUrl != feed) group.Items = null;
                (group.Name, group.ParentId, group.FeedUrl, group.FolderColour) = (folder.Name, parent, feed, color);
                changed = true;
            }
            nextFolders.Add(group);
        }
        var groups = space.Groups.Where(group => !group.PinFolder).Concat(nextFolders).ToList();
        if (!groups.SequenceEqual(space.Groups))
        {
            space.Groups = groups;
            changed = true;
        }
        var localPins = space.Tabs.Where(tab => tab.Pinned && !tab.Private).DistinctBy(tab => tab.Id).ToDictionary(tab => tab.Id);
        foreach (var (pinId, tab) in localPins)
        {
            if (!Deleted(PinKey(owner, pinId)) && !shared.ContainsKey(pinId)) continue;
            tab.SetPin(false);
            if (shared.TryGetValue(pinId, out var promoted)) tab.SharedPinUrl = promoted.Home;
            changed = true;
        }
        foreach (var tab in space.Tabs.Where(tab => !tab.Private && tab.SharedPinUrl != null))
        {
            if (priorShared == null || !priorShared.TryGetValue(tab.SharedPinUrl!, out var sharedId) ||
                !Deleted(PinKey(Shared, sharedId))) continue;
            tab.SharedPinUrl = null;
            changed = true;
        }
        var pinOrder = SyncMerge.Order(found.Keys.Where(key => addMissing || localPins.ContainsKey(key)),
            live.GetValueOrDefault("order:pins:" + owner), localPins.Keys);
        var nextPins = new List<Tab>();
        foreach (var pinId in pinOrder)
        {
            var pin = found[pinId];
            var existing = localPins.GetValueOrDefault(pinId);
            if (existing == null && space.Tabs.Any(item => item.Id == pinId)) continue;
            var title = SyncMerge.Value<string>(live.GetValueOrDefault(Key("title:pin:", pinId)));
            var tab = existing ?? new Tab { Id = pinId, Url = pin.Home, Title = title ?? pin.Home,
                LastUsed = DateTimeOffset.MinValue };
            var folderKey = Key("infolder:", pinId);
            var folder = ReadId(live.GetValueOrDefault(folderKey));
            if (folder == null && live.ContainsKey(folderKey)) folder = tab.GroupId;
            if (folder is Guid target && !nextFolders.Any(group => group.Id == target && !group.IsLive)) folder = null;
            var pinTitle = tab.PinTitle ?? title ?? tab.Title ?? pin.Home;
            var letter = string.IsNullOrEmpty(pin.Letter) ? null : pin.Letter;
            if ((tab.Pinned, tab.PinHome, tab.PinLetter, tab.Name, tab.PinnedAsRow, tab.GroupId, tab.PinTitle) !=
                (true, pin.Home, letter, pin.Name, pin.Listed == true, folder, pinTitle))
            {
                (tab.Pinned, tab.PinHome, tab.PinLetter, tab.Name, tab.PinnedAsRow, tab.GroupId, tab.PinTitle) =
                    (true, pin.Home, letter, pin.Name, pin.Listed == true, folder, pinTitle);
                changed = true;
            }
            nextPins.Add(tab);
        }
        var syncedPins = nextPins.ToHashSet();
        var remainingPins = space.Tabs.Where(tab => tab.Pinned && !syncedPins.Contains(tab)).ToList();
        var tabs = nextPins.Concat(remainingPins).Concat(space.Tabs.Where(tab => !tab.Pinned)).ToList();
        if (!tabs.SequenceEqual(space.Tabs) && nextPins.Count > 0)
        {
            space.Tabs = tabs;
            changed = true;
        }
        if (changed) PinTree.Normalize(space);
        return changed;
    }

    public static bool ApplySharedPins(Library library, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged)
    {
        var found = ById(live, "pin:shared:", Pin);
        var existing = library.SyncSharedPinIds ?? new Dictionary<string, Guid>();
        var order = SyncMerge.Order(found.Keys, live.GetValueOrDefault("order:pins:shared"),
            library.SharedPins.Select(pin => existing.GetValueOrDefault(pin.Url)));
        var next = new List<SpacesExport.Pin>();
        var ids = new Dictionary<string, Guid>(StringComparer.Ordinal);
        foreach (var id in order)
        {
            var pin = found[id];
            if (!ids.TryAdd(pin.Home, id)) continue;
            var title = pin.Name ?? SyncMerge.Value<string>(live.GetValueOrDefault(Key("title:pin:", id))) ?? pin.Home;
            next.Add(new(title, pin.Home, pin.Listed == true));
        }
        foreach (var pin in library.SharedPins)
        {
            if (ids.ContainsKey(pin.Url)) continue;
            if (existing.TryGetValue(pin.Url, out var id))
            {
                if (merged.TryGetValue(PinKey(Shared, id), out var entry) && entry.Value == null) continue;
                ids[pin.Url] = id;
            }
            next.Add(pin);
        }
        library.SyncSharedPinIds = ids.Count == 0 ? null : ids;
        if (next.SequenceEqual(library.SharedPins)) return false;
        library.SharedPins = next;
        return true;
    }

    private static void CaptureBookmarks(Library library, Dictionary<string, string> result)
    {
        var next = new Dictionary<string, Guid>(StringComparer.Ordinal);
        var previous = library.SyncBookmarkIds ?? new Dictionary<string, Guid>();
        var assigned = new HashSet<Guid>();
        var byUrl = previous.Where(pair => pair.Key.StartsWith("s:", StringComparison.Ordinal))
            .ToLookup(pair => pair.Key.Split('\n')[0], pair => pair.Value, StringComparer.Ordinal);
        var exact = new HashSet<string>(StringComparer.Ordinal);
        Mark(library.BookmarkTree());
        var reserved = previous.Where(pair => exact.Contains(pair.Key)).Select(pair => pair.Value).ToHashSet();
        Walk(library.BookmarkTree(), Root);
        library.SyncBookmarkIds = next.Count == 0 ? null : next;

        void Mark(IReadOnlyList<BookmarkNode> nodes)
        {
            var offsets = new Dictionary<string, int>(StringComparer.Ordinal);
            foreach (var node in nodes)
            {
                if (node.IsFolder)
                {
                    exact.Add("f:" + node.Path);
                    Mark(node.Children);
                }
                else if (Web(node.Site!.Url) is { } url) exact.Add(SiteIdentity(url, node.Path, offsets));
            }
        }

        void Walk(IReadOnlyList<BookmarkNode> nodes, string parent)
        {
            var order = new List<Guid>();
            var offsets = new Dictionary<string, int>(StringComparer.Ordinal);
            foreach (var node in nodes)
            {
                var url = node.IsFolder ? null : Web(node.Site!.Url);
                if (!node.IsFolder && url == null) continue;
                var key = node.IsFolder ? "f:" + node.Path : SiteIdentity(url!, node.Path, offsets);
                if (!previous.TryGetValue(key, out var id) || assigned.Contains(id))
                {
                    id = url == null ? Guid.Empty : byUrl["s:" + url].FirstOrDefault(candidate =>
                        !reserved.Contains(candidate) && !assigned.Contains(candidate));
                    if (id == Guid.Empty) id = Guid.NewGuid();
                }
                assigned.Add(id);
                next[key] = id;
                order.Add(id);
                result[Key("bm:", id)] = SyncMerge.Text(new BookmarkItem(node.Site?.Title ?? node.Label, url));
                if (node.IsFolder) Walk(node.Children, SyncMerge.Id(id));
            }
            if (order.Count > 0) result["kids:" + parent] = SyncMerge.OrderText(order);
        }
    }

    private static string SiteIdentity(string url, string path, Dictionary<string, int> offsets)
    {
        var prefix = SiteIdentityPrefix(url, path);
        var offset = offsets.GetValueOrDefault(prefix);
        offsets[prefix] = offset + 1;
        return prefix + offset.ToString(System.Globalization.CultureInfo.InvariantCulture);
    }

    internal static string SiteIdentityPrefix(string url, string path) => "s:" + url + "\n" + path + "\n";

    public static bool ApplyBookmarks(Library library, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged)
    {
        var found = ById(live, "bm:", ReadBookmark);
        var previous = library.SyncBookmarkIds ?? new Dictionary<string, Guid>();
        var oldNodes = library.BookmarkTree();
        var fallbackOrders = new Dictionary<string, List<Guid>>(StringComparer.Ordinal);
        PreserveUnreadItems(oldNodes);
        var next = new Dictionary<string, Guid>(StringComparer.Ordinal);
        var placed = new HashSet<Guid>();
        var roots = Build(Root, "", 0);
        var rootOffsets = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var root in roots)
            if (root.Site?.Url is { } address) SiteIdentity(address, "", rootOffsets);
        var rootNames = roots.Where(node => node.IsFolder).Select(node => node.Path).ToHashSet(StringComparer.Ordinal);
        // A peer can replace the root order on first join. Restore omitted trees
        // from their roots before recovering cycles, regardless of GUID order.
        var nested = found.Where(pair => pair.Value.Url == null && !placed.Contains(pair.Key))
            .SelectMany(pair => Children(SyncMerge.Id(pair.Key))).ToHashSet();
        foreach (var id in found.Keys.OrderBy(nested.Contains).ThenBy(id => id))
            if (!placed.Contains(id)) roots.Add(Make(id, "", 0, rootNames, rootOffsets));
        PreserveLocalAddresses(oldNodes);
        library.SyncBookmarkIds = next.Count == 0 ? null : next;
        if (SameTree(oldNodes, roots)) return false;
        library.AdoptSyncBookmarks(roots);
        return true;

        void PreserveUnreadItems(IReadOnlyList<BookmarkNode> nodes, string parent = Root)
        {
            var offsets = new Dictionary<string, int>(StringComparer.Ordinal);
            var children = new List<Guid>();
            foreach (var node in nodes)
            {
                var address = node.IsFolder ? null : Web(node.Site!.Url);
                if (!node.IsFolder && address == null) continue;
                var key = node.IsFolder ? "f:" + node.Path : SiteIdentity(address!, node.Path, offsets);
                if (!previous.TryGetValue(key, out var id)) continue;
                if (!found.ContainsKey(id) && (!merged.TryGetValue(Key("bm:", id), out var item) || item.Value != null))
                    found[id] = new(node.Site?.Title ?? node.Label, address);
                if (found.ContainsKey(id)) children.Add(id);
                if (node.IsFolder) PreserveUnreadItems(node.Children, SyncMerge.Id(id));
            }
            fallbackOrders[parent] = children;
        }

        void PreserveLocalAddresses(IReadOnlyList<BookmarkNode> nodes)
        {
            var folders = roots.SelectMany(node => node.Descendants().Prepend(node))
                .Where(node => node.IsFolder).ToDictionary(node => node.Path);
            foreach (var node in nodes.SelectMany(node => node.Descendants().Prepend(node)))
                if (node.Site is { } local && Web(local.Url) == null)
                {
                    if (folders.TryGetValue(local.Folder, out var parent)) parent.Items.Add(node);
                    else roots.Add(node);
                }
        }

        IEnumerable<Guid> Children(string parent)
        {
            if (!live.TryGetValue("kids:" + parent, out var text)) return [];
            if (!Order(text)) return fallbackOrders.GetValueOrDefault(parent) ?? [];
            return (SyncMerge.Value<string[]>(text) ?? [])
                .Select(raw => Guid.TryParseExact(raw, "D", out var id) ? id : Guid.Empty);
        }

        List<BookmarkNode> Build(string parent, string path, int depth)
        {
            var children = new List<BookmarkNode>();
            if (depth >= 64) return children;
            var folders = new HashSet<string>(StringComparer.Ordinal);
            var offsets = new Dictionary<string, int>(StringComparer.Ordinal);
            foreach (var id in Children(parent))
                if (found.ContainsKey(id) && !placed.Contains(id))
                    children.Add(Make(id, path, depth, folders, offsets));
            return children;
        }

        BookmarkNode Make(Guid id, string parent, int depth, HashSet<string> folders, Dictionary<string, int> offsets)
        {
            placed.Add(id);
            var item = found[id];
            if (item.Url is { } url)
            {
                next[SiteIdentity(url, parent, offsets)] = id;
                return BookmarkNode.Page(new Bookmark(item.Title, url, parent));
            }
            var label = string.IsNullOrWhiteSpace(item.Title) ? "Folder" : item.Title;
            var leaf = label.Replace(Separator, " ∕ ", StringComparison.Ordinal);
            var candidate = parent.Length == 0 ? leaf : parent + Separator + leaf;
            var path = candidate;
            for (var suffix = 2; !folders.Add(path); suffix++) path = candidate + " (" + suffix + ")";
            next["f:" + path] = id;
            var node = new BookmarkNode(label, path);
            node.Items.AddRange(Build(SyncMerge.Id(id), path, depth + 1));
            return node;
        }
    }

    private static bool SameTree(IReadOnlyList<BookmarkNode> left, IReadOnlyList<BookmarkNode> right) =>
        left.Count == right.Count && left.Zip(right).All(pair => pair.First.Label == pair.Second.Label &&
            pair.First.Path == pair.Second.Path && pair.First.Site == pair.Second.Site &&
            SameTree(pair.First.Children, pair.Second.Children));
}
