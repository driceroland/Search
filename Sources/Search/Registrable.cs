using System.Globalization;
using System.Net;

namespace Search.Core;

public static class Registrable
{
    private static readonly Lazy<HashSet<string>> Rules = new(ReadRules);

    private static HashSet<string> ReadRules()
    {
        var rules = new HashSet<string>(StringComparer.Ordinal);
        using var data = typeof(Registrable).Assembly.GetManifestResourceStream("Search.Core.public_suffix_list.dat")!;
        using var reader = new StreamReader(data);
        var mapping = new IdnMapping();
        while (reader.ReadLine() is { } line)
        {
            if (line.Length == 0 || line.StartsWith("//", StringComparison.Ordinal)) continue;
            var prefix = line.StartsWith('!') ? "!" : line.StartsWith("*.", StringComparison.Ordinal) ? "*." : "";
            var suffix = line[prefix.Length..];
            try { rules.Add(prefix + mapping.GetAscii(suffix).ToLowerInvariant()); }
            catch (ArgumentException) { /* IDNA can reject names unsupported by this version of Windows. */ }
        }
        return rules;
    }

    public static bool PublicSuffix(string name)
    {
        var rules = Rules.Value;
        if (rules.Contains("!" + name)) return false;
        if (rules.Contains(name) || !name.Contains('.') && rules.Contains("*." + name)) return true;
        var dot = name.IndexOf('.');
        return dot >= 0 && rules.Contains("*." + name[(dot + 1)..]);
    }

    public static string Domain(string host, Func<string, bool>? isSuffix)
    {
        var name = host.ToLowerInvariant().Trim('.');
        if (isSuffix is null || !name.Contains('.') || name.Contains(':') ||
            IPAddress.TryParse(name, out _) || name.All(c => c == '.' || char.IsDigit(c)) || isSuffix(name)) return name;
        var suffix = name;
        while (suffix.IndexOf('.') is var dot && dot >= 0)
        {
            var next = suffix[(dot + 1)..];
            if (isSuffix(next)) return suffix;
            suffix = next;
        }
        return name;
    }

    public static bool SameSite(string one, string other, Func<string, bool>? isSuffix)
    {
        if (string.Equals(one, other, StringComparison.OrdinalIgnoreCase)) return true;
        var left = Domain(one, isSuffix);
        return left.Contains('.') && left == Domain(other, isSuffix);
    }
}
