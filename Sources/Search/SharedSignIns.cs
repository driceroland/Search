using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Workspace
{
    // Existing Windows spaces already use the profile store. Opting into an
    // independent store must never sign an existing space out on upgrade.
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool SeparateSignIns { get; set; }

    public string SignInStore(string logicalProfile)
    {
        if (!SeparateSignIns) return logicalProfile;
        var identity = Encoding.UTF8.GetBytes($"{logicalProfile}/{Id:N}");
        return "Space-" + Convert.ToHexString(SHA256.HashData(identity).AsSpan(0, 20));
    }

    public bool SharesStore(Workspace other) => Profile == other.Profile &&
        (!SeparateSignIns && !other.SeparateSignIns || SeparateSignIns && other.SeparateSignIns && Id == other.Id);
}

public static class SharedSignIns
{
    // Scope a choice to one registrable site, never a public suffix, an
    // arbitrary URL or a wildcard. Keep IDNs in their unambiguous ASCII form.
    public static string? Site(string domain)
    {
        var host = domain.TrimStart('.').ToLowerInvariant();
        if (host.Length is 0 or > 253 || host.EndsWith('.') || !host.Contains('.') ||
            Uri.CheckHostName(host) != UriHostNameType.Dns || !host.All(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '-') ||
            Registrable.PublicSuffix(host)) return null;
        return Registrable.Domain(host, Registrable.PublicSuffix);
    }

    // On first enable prefer the chosen space. On later visits a transition
    // to an empty jar is a sign-out, not a reason to resurrect an older login.
    public static string Source(IReadOnlyDictionary<string, string> snapshots, string primary, string preferred,
        string? last, bool enabling)
    {
        if (enabling)
        {
            if (snapshots.TryGetValue(preferred, out var here) && here.Length > 0) return preferred;
            return snapshots.FirstOrDefault(pair => pair.Value.Length > 0).Key ?? primary;
        }
        if (last == null || snapshots[primary] != last) return primary;
        return snapshots.FirstOrDefault(pair => pair.Value != last).Key ?? primary;
    }
}
