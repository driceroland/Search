using System.Globalization;
using System.Text.RegularExpressions;

namespace Search.Core;

public sealed record Download(string Name, string Url, string Path, string Status, DateTimeOffset At = default)
{
    [System.Text.Json.Serialization.JsonIgnore(Condition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingDefault)]
    public bool IsScreenshot { get; init; }
}

// Request data lives with the live transfer only. Never store request bodies, credentials
// or headers in Downloads, or replay a form submission as a second purchase.
public sealed record DownloadRequest(Uri Address, string Method)
{
    public static DownloadRequest? ForRetry(string? source, string? method, bool hasBody)
    {
        var verb = method?.ToUpperInvariant();
        return !hasBody && verb is "GET" or "HEAD" &&
            Uri.TryCreate(source, UriKind.Absolute, out var address) &&
            address.Scheme is "http" or "https" && address.UserInfo.Length == 0 ? new(address, verb) : null;
    }
}

public sealed class DownloadMeter
{
    private double lastProgress;
    private double sampleTime;
    private long sampleBytes;
    private long bytes;
    public double? BytesPerSecond { get; private set; }

    public void Reset(long received, double now)
    {
        lastProgress = sampleTime = now;
        bytes = sampleBytes = received;
        BytesPerSecond = null;
    }

    public void Update(long received, double now)
    {
        if (received < bytes || now < sampleTime) { Reset(received, now); return; }
        if (received == bytes) return;
        if (Stalled(now)) { Reset(received, now); return; }
        lastProgress = now;
        bytes = received;
        var span = now - sampleTime;
        if (span < .5) return;
        BytesPerSecond = (received - sampleBytes) / span;
        sampleTime = now;
        sampleBytes = received;
    }

    public bool Stalled(double now) => now - lastProgress >= 10;

    public string? Speed(double now)
    {
        if (Stalled(now) || BytesPerSecond is not { } rate) return null;
        var megabytes = rate >= 1_000_000;
        rate /= megabytes ? 1_000_000 : 1_000;
        return (rate < .1 ? "<" : "") + Math.Max(.1, rate).ToString("0.#", CultureInfo.CurrentCulture)
            + (megabytes ? " MB/s" : " KB/s");
    }

    public static double? Fraction(IEnumerable<(long Received, long? Total)> files)
    {
        double completed = 0, expected = 0;
        foreach (var (received, total) in files)
        {
            if (total is not > 0) return null;
            completed += Math.Clamp(received, 0, total.Value);
            expected += total.Value;
        }
        return expected > 0 ? Math.Round(completed / expected, 2, MidpointRounding.AwayFromZero) : null;
    }

    public static (double Peak, double Up, double Down) Pulse(bool reduced, bool light)
    {
        var duration = light ? .16 : .3;
        return (reduced ? 1 : 1.35, duration * .4, duration * .6);
    }
}

public static partial class Loot
{
    private const int ListLimit = 50;

    public static string AddressOf(string? source) =>
        Uri.TryCreate(source, UriKind.Absolute, out var address) && address.Scheme is "http" or "https"
            ? Address.WithoutCredentials(address).AbsoluteUri : "";

    public static void Add(List<Download> list, Download item)
    {
        list.RemoveAll(previous => previous.Path.Equals(item.Path, StringComparison.OrdinalIgnoreCase));
        list.Insert(0, item with { Url = AddressOf(item.Url) });
        if (list.Count > ListLimit) list.RemoveRange(ListLimit, list.Count - ListLimit);
    }

    public static void ForgetAddresses(List<Download> list, DateTimeOffset? since = null)
    {
        for (var index = 0; index < list.Count; index++)
            if (!since.HasValue || list[index].At >= since.Value)
                list[index] = list[index] with { Url = "" };
    }

    public static Download? Duplicate(string? source, IEnumerable<Download> active, IEnumerable<Download> completed,
        Func<string, bool>? exists = null)
    {
        var address = AddressOf(source);
        if (address.Length == 0) return null;
        exists ??= File.Exists;
        return active.FirstOrDefault(item => item.Status is not ("Failed" or "Interrupted" or "Canceled") &&
            AddressOf(item.Url) == address) ??
            completed.FirstOrDefault(item => item.Status == "Completed" && AddressOf(item.Url) == address && exists(item.Path));
    }

    public static string FileName(string suggested)
    {
        var leaf = suggested.Split('/', '\\')[^1];
        var clean = new string(leaf.Select(c => BadCharacter(c) ? '_' : c).ToArray()).Trim(' ', '.');
        if (clean.Length == 0) return "Download";
        if (DeviceName().IsMatch(clean.Split('.', 2)[0].TrimEnd())) clean = "_" + clean;
        return clean.Length > 190 ? clean[..190].TrimEnd(' ', '.') : clean;
    }

    public static string AvailablePath(string folder, string name, Func<string, bool>? reserved = null)
    {
        name = FileName(name);
        var extension = Path.GetExtension(name);
        var stem = Path.GetFileNameWithoutExtension(name);
        for (var attempt = 0; attempt < 10_000; attempt++)
        {
            var leaf = attempt == 0 ? name : string.Create(CultureInfo.InvariantCulture, $"{stem} ({attempt}){extension}");
            var path = Path.Combine(folder, leaf);
            if (!(reserved?.Invoke(path) ?? false) && !File.Exists(path) && !Directory.Exists(path) &&
                !File.Exists(path + ".crdownload"))
                return path;
        }
        throw new IOException("Search couldn't find an available name for this download.");
    }

    public static bool CanWriteTo(string folder)
    {
        try
        {
            Directory.CreateDirectory(folder);
            var probe = Path.Combine(folder, ".search-download-" + Guid.NewGuid().ToString("N") + ".tmp");
            using var stream = new FileStream(probe, FileMode.CreateNew, FileAccess.Write, FileShare.None, 1, FileOptions.DeleteOnClose);
            return true;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
        {
            return false;
        }
    }

    public static string Size(double bytes)
    {
        if (bytes < 1024) return $"{bytes:N0} B";
        if (bytes < 1024 * 1024) return $"{bytes / 1024:N1} KB";
        if (bytes < 1024 * 1024 * 1024) return $"{bytes / (1024 * 1024):N1} MB";
        return $"{bytes / (1024 * 1024 * 1024):N1} GB";
    }

    private static bool BadCharacter(char c) => char.IsControl(c) || "<>:\"|?*".Contains(c);

    [GeneratedRegex(@"^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex DeviceName();
}

public readonly record struct DownloadScope(string Profile, Guid? Space)
{
    public string Folder(Preferences prefs, string systemFolder)
    {
        if (Space is Guid id && prefs.SpaceDownloadFolders?.GetValueOrDefault(id) is { Length: > 0 } local)
            return local;
        if (prefs.ProfileDownloadFolders?.GetValueOrDefault(Profile) is { Length: > 0 } shared)
            return shared;
        return string.IsNullOrWhiteSpace(prefs.DownloadFolder) ? systemFolder : prefs.DownloadFolder;
    }

    // An answer to a write refusal replaces only the setting that failed.
    public bool ReplaceRefused(Preferences prefs, string systemFolder, string refused, string replacement)
    {
        if (!SameFolder(Folder(prefs, systemFolder), refused) || SameFolder(refused, replacement)) return false;
        if (Space is Guid id && prefs.SpaceDownloadFolders?.GetValueOrDefault(id) is { Length: > 0 })
            prefs.SpaceDownloadFolders[id] = replacement;
        else if (prefs.ProfileDownloadFolders?.GetValueOrDefault(Profile) is { Length: > 0 })
            prefs.ProfileDownloadFolders[Profile] = replacement;
        else prefs.DownloadFolder = replacement;
        return true;
    }

    internal static bool SameFolder(string a, string b) =>
        string.Equals(Path.TrimEndingDirectorySeparator(a), Path.TrimEndingDirectorySeparator(b),
            StringComparison.OrdinalIgnoreCase);
}

public sealed class DownloadFolders
{
    private readonly Dictionary<DownloadScope, (string Base, string Choice)> lastChosen = [];

    public string Initial(DownloadScope scope, bool isPrivate, bool remember, string fallback)
    {
        if (isPrivate || !remember || !lastChosen.TryGetValue(scope, out var prior)) return fallback;
        if (DownloadScope.SameFolder(prior.Base, fallback) && Directory.Exists(prior.Choice)) return prior.Choice;
        lastChosen.Remove(scope);
        return fallback;
    }

    public void Remember(DownloadScope scope, bool isPrivate, bool remember, string file, string fallback)
    {
        if (remember && !isPrivate && Path.GetDirectoryName(file) is { } folder)
            lastChosen[scope] = (fallback, folder);
    }

    public void Clear() => lastChosen.Clear();
    public void Forget(Guid space)
    {
        foreach (var key in lastChosen.Keys.Where(k => k.Space == space).ToArray()) lastChosen.Remove(key);
    }
}
