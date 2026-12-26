using System.Text;
using System.Text.RegularExpressions;

namespace Search.Core;

// WebView2 supplies a resource type and page for each request. Evaluate exceptions
// against the same request before returning a block or a fixed, local response.
public sealed class FilterRules
{
    private sealed record Scope(string[] Hosts, bool Exclude)
    {
        public bool Includes(string host) => Hosts.Any(site => MatchesHost(host, site)) != Exclude;
    }

    private sealed record Pattern(string Value, bool Sensitive, string? Domain, Regex? Expression)
    {
        public bool Matches(Uri uri)
        {
            if (Domain != null) return MatchesHost(uri.IdnHost, Domain);
            if (Expression == null) return uri.AbsoluteUri.Contains(Value, Sensitive ? StringComparison.Ordinal : StringComparison.OrdinalIgnoreCase);
            try { return Expression.IsMatch(uri.AbsoluteUri); }
            catch (RegexMatchTimeoutException) { return false; }
        }
    }

    private sealed record Rule(Pattern Pattern, bool Exception, string[] Types, bool? ThirdParty, Scope? Sites,
        FilterResponse? Response, bool Conditional)
    {
        public bool Covers(Rule other) => !Exception && !Conditional && Pattern.Value == other.Pattern.Value &&
            ThirdParty != true && (Types.Length == 0 || Types.Contains("xhr")) && (!Pattern.Sensitive || other.Pattern.Sensitive) &&
            (Sites == null || !Sites.Exclude && other.Sites!.Hosts.All(Sites.Includes));
    }

    private static readonly HashSet<string> ResourceTypes = new(StringComparer.Ordinal)
        { "script", "image", "stylesheet", "font", "media", "xhr", "subdocument", "popup", "websocket", "other", "ping" };
    private static readonly string[] Unsupported = ["#@#", "#?#", "#$#", "#%#", "#@?#", "#@$#", "#@%#"];
    private static readonly string[] UnsupportedSelectors = [":has-text(", ":contains(", ":matches-", ":upward(", ":xpath(",
        ":min-text-length(", ":watch-attr(", ":remove(", ":style(", ":nth-ancestor(", ":contains-", ":-abp-"];
    private static readonly Regex SimpleRegex = new(
        """^\^?(?:\\[\\./\[\]{}()*+?$^\-|][?+*]?|[^\[\]\\(){}|^$*+?][?+*]?|\[\^?[-A-Za-z0-9_.:/?=&%#@]+\][?+*]?)+\$?$""",
        RegexOptions.NonBacktracking);
    private readonly HashSet<string> blockedDomains = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> allowedDomains = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, List<Rule>> byHost = new(StringComparer.OrdinalIgnoreCase);
    private readonly List<Rule> general = [];
    private readonly List<(Pattern Pattern, string Scope)> pageExceptions = [];
    private readonly List<string> generic = [];
    private readonly List<(Scope Sites, string Selector)> specific = [];
    private int responseSites;
    public int Count { get; private set; }
    public int Skipped { get; private set; }

    public static FilterRules Convert(string text) => Compile([text]);

    public static FilterRules Compile(IEnumerable<string> inputs, CancellationToken token = default)
    {
        var result = new FilterRules();
        var pending = new List<Rule>();
        // The release reserves room for the same exceptions in all eight 150k lists.
        // WebView2 has one index, but imported lists should still report the same limits.
        var sources = inputs.ToArray();
        var limit = 149_999;
        foreach (var exceptions in new[] { true, false })
        {
            if (!exceptions) limit = result.Count + (150_000 - result.Count) * 8;
            foreach (var input in sources)
            {
                using var reader = new StringReader(input);
                while (reader.ReadLine() is { } raw)
                {
                    token.ThrowIfCancellationRequested();
                    var line = raw.Trim();
                    if (line.Length == 0 || line[0] == '!' || line.StartsWith("[adblock", StringComparison.OrdinalIgnoreCase)) continue;
                    var exception = line.StartsWith("@@", StringComparison.Ordinal);
                    if (exception != exceptions) continue;
                    if (line.Length > 8192 || Unsupported.Any(line.Contains) || result.Count >= limit &&
                        (exception || result.generic.Count % 1000 == 0 || !line.StartsWith("##", StringComparison.Ordinal)))
                    {
                        result.Skipped++;
                        continue;
                    }
                    var cosmetic = line.IndexOf("##", StringComparison.Ordinal);
                    if (cosmetic >= 0)
                    {
                        if (exception || !result.AddSelector(line[..cosmetic], line[(cosmetic + 2)..].Trim())) result.Skipped++;
                        continue;
                    }
                    var body = exception ? line[2..] : line;
                    if (body.StartsWith("||", StringComparison.Ordinal) && body.EndsWith('^') && ValidDomain(body[2..^1]))
                    {
                        (exception ? result.allowedDomains : result.blockedDomains).Add(body[2..^1]);
                        result.Count++;
                        continue;
                    }
                    if (!result.AddNetwork(body, exception, pending)) result.Skipped++;
                }
            }
        }
        foreach (var rule in pending)
        {
            var key = HostKey(rule.Pattern.Value);
            var options = key == null ? result.general : result.byHost.GetValueOrDefault(key);
            if (options?.Any(other => other.Covers(rule)) == true ||
                rule.Pattern.Domain is { } host && result.blockedDomains.Contains(host)) result.Index(rule);
            else result.Skipped++;
        }
        return result;
    }

    private static bool ValidDomain(string name) => name.Any(char.IsAsciiLetterOrDigit) && name[0] != '.' && name[^1] != '.' &&
        !name.Contains("..", StringComparison.Ordinal) && name.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_' or '.');

    private static bool MatchesHost(string host, string site) => host.Equals(site, StringComparison.OrdinalIgnoreCase) ||
        host.EndsWith("." + site, StringComparison.OrdinalIgnoreCase);

    private static Scope? Domains(string text, char delimiter)
    {
        var hosts = text.ToLowerInvariant().Split(delimiter);
        var exclude = text.StartsWith('~');
        for (var i = 0; i < hosts.Length; i++)
        {
            if (hosts[i].StartsWith('~') != exclude) return null;
            if (exclude) hosts[i] = hosts[i][1..];
            if (!ValidDomain(hosts[i])) return null;
        }
        return new(hosts, exclude);
    }

    private bool AddSelector(string sites, string selector)
    {
        if (selector.Length == 0 || selector.StartsWith("+js", StringComparison.OrdinalIgnoreCase) ||
            selector.StartsWith('^') || selector.StartsWith('@') || selector.IndexOfAny(['{', '}', ';']) != -1 ||
            UnsupportedSelectors.Any(part => selector.Contains(part, StringComparison.OrdinalIgnoreCase))) return false;
        if (sites.Length == 0)
        {
            if (generic.Count % 1000 == 0) Count++;
            generic.Add(selector);
        }
        else
        {
            if (Domains(sites, ',') is not { } scope) return false;
            specific.Add((scope, selector));
            Count++;
        }
        return true;
    }

    private bool AddNetwork(string line, bool exception, List<Rule> pending)
    {
        var sep = line.IndexOf('$', line.StartsWith('/') ? line.LastIndexOf('/') + 1 : 0);
        var text = sep >= 0 ? line[..sep] : line;
        var sensitive = false;
        bool? third = null;
        string? scope = null;
        Scope? sites = null;
        var types = new HashSet<string>();
        FilterResponse? response = null;
        var conditional = false;
        if (sep >= 0)
        foreach (var option in line[(sep + 1)..].ToLowerInvariant().Split(','))
        {
            switch (option)
            {
                case "important": break;
                case "match-case": sensitive = true; break;
                case "third-party" or "3p" or "~third-party" or "1p":
                    if (third != null) return false;
                    third = option is "third-party" or "3p";
                    break;
                case "document" or "elemhide" or "generichide":
                    if (!exception || scope != null) return false;
                    scope = option;
                    break;
                default:
                    if (option.StartsWith("domain=", StringComparison.Ordinal))
                    {
                        if (sites != null || (sites = Domains(option[7..], '|')) == null) return false;
                    }
                    else if (option.StartsWith("redirect=", StringComparison.Ordinal) || option.StartsWith("redirect-rule=", StringComparison.Ordinal))
                    {
                        if (response != null || (response = FilterResponse.For(option[(option.IndexOf('=') + 1)..])) == null) return false;
                        conditional = option.StartsWith("redirect-rule=", StringComparison.Ordinal);
                    }
                    else if (option == "xmlhttprequest") types.Add("xhr");
                    else if (ResourceTypes.Contains(option)) types.Add(option);
                    else return false;
                    break;
            }
        }
        if (MakePattern(text, sensitive) is not { } pattern) return false;
        if (scope != null)
        {
            if (types.Count != 0 || sites != null || third != null || response != null) return false;
            pageExceptions.Add((pattern, scope));
            Count++;
            return true;
        }
        if (response != null)
        {
            if (exception || line.Length > 1024 || types.Any(kind => kind != "xhr") || third == true || sites?.Exclude == true ||
                text.Count(c => c == '*') > 1 || text.StartsWith('/') && text.EndsWith('/')) return false;
            if (HostKey(text) is { } host && host.Contains('.'))
            {
                var narrowed = (sites?.Hosts ?? [host]).Select(site => MatchesHost(host, site) ? host :
                    MatchesHost(site, host) ? site : null).OfType<string>().Distinct().ToArray();
                if (narrowed.Length == 0) return false;
                sites = new(narrowed, false);
            }
            else if (sites == null || text.Length < 2 || !text.StartsWith('/') || text.Contains('*')) return false;
            responseSites += sites.Hosts.Length;
            if (responseSites > 256) return false;
            types.Add("xhr");
            third = false;
        }
        var rule = new Rule(pattern, exception, types.ToArray(), third, sites, response, conditional);
        if (conditional) pending.Add(rule);
        else { Index(rule); Count++; }
        return true;
    }

    private void Index(Rule rule)
    {
        if (HostKey(rule.Pattern.Value) is not { } host) { general.Add(rule); return; }
        if (!byHost.TryGetValue(host, out var rules)) byHost[host] = rules = [];
        rules.Add(rule);
    }

    private static string? HostKey(string text)
    {
        if (!text.StartsWith("||", StringComparison.Ordinal)) return null;
        var end = text.IndexOfAny(['/', '^', ':', '|'], 2);
        if (end < 0) return null;
        var host = text[2..end];
        return ValidDomain(host) ? host : null;
    }

    private static Pattern? MakePattern(string text, bool sensitive)
    {
        if (text.Length == 0 || text.Any(c => c is < ' ' or > '~')) return null;
        var raw = text.Length > 2 && text[0] == '/' && text[^1] == '/';
        if (!raw && text.IndexOfAny(['|', '*', '^']) < 0) return new(text, sensitive, null, null);
        string pattern;
        if (raw)
        {
            pattern = text[1..^1];
            if (pattern.Length > 512 || !SimpleRegex.IsMatch(pattern)) return null;
        }
        else
        {
            var body = text;
            var expression = new StringBuilder();
            var hostLength = 0;
            if (body.StartsWith("||", StringComparison.Ordinal))
            {
                body = body[2..];
                while (hostLength < body.Length && (char.IsAsciiLetterOrDigit(body[hostLength]) ||
                    body[hostLength] is '.' or '-' or '_' or '*')) hostLength++;
                var host = body[..hostLength];
                if (!ValidDomain(host.Replace('*', 'x')) || !host.Any(char.IsAsciiLetterOrDigit)) return null;
                if (!host.Contains('*') && body[hostLength..] == "^") return new(text, sensitive, host, null);
                expression.Append(@"^[a-z][a-z0-9+.\-]*://([^/?#@]+@)?([^/:?#@]+\.)?");
            }
            else if (body.StartsWith('|')) { body = body[1..]; expression.Append('^'); }
            var end = body.EndsWith('|');
            if (end) body = body[..^1];
            if (body.Contains('|') || !body.Any(c => c is not ('*' or '^'))) return null;
            for (var i = 0; i < body.Length; i++)
            {
                if (body[i] == '*')
                {
                    if (i == 0 || body[i - 1] != '*') expression.Append(i < hostLength ? @"[^/:?#@]*" : ".*");
                }
                else if (body[i] == '^') expression.Append(i == body.Length - 1 ? @"(?:[^A-Za-z0-9_.%\-]|$)" : @"[^A-Za-z0-9_.%\-]");
                else expression.Append(Regex.Escape(body[i].ToString()));
            }
            if (end) expression.Append('$');
            pattern = expression.ToString();
        }
        try
        {
            var options = RegexOptions.CultureInvariant | RegexOptions.NonBacktracking | (sensitive ? 0 : RegexOptions.IgnoreCase);
            var regex = new Regex(pattern, options, TimeSpan.FromMilliseconds(20));
            return regex.IsMatch("") ? null : new(text, sensitive, null, regex);
        }
        catch (Exception error) when (error is ArgumentException or NotSupportedException or RegexMatchTimeoutException) { return null; }
    }

    public IReadOnlyList<string> Selectors(Uri page)
    {
        var includeGeneric = true;
        foreach (var (test, scope) in pageExceptions)
        {
            if (!test.Matches(page)) continue;
            if (scope is "document" or "elemhide") return [];
            includeGeneric = false;
        }
        var selected = includeGeneric ? new List<string>(generic) : [];
        foreach (var (sites, selector) in specific)
            if (sites.Includes(page.IdnHost)) selected.Add(selector);
        return selected;
    }

    public FilterDecision Evaluate(Uri request, Uri page, string resource)
    {
        if (Count == 0 || pageExceptions.Any(entry => entry.Scope == "document" && entry.Pattern.Matches(page))) return default;
        var blocked = false;
        var sameOrigin = request.Scheme == page.Scheme && request.IdnHost == page.IdnHost && request.Port == page.Port;
        bool? third = null;
        FilterResponse? response = null;
        var conflict = false;
        var host = request.IdnHost;
        while (true)
        {
            if (allowedDomains.Contains(host)) return default;
            if (blockedDomains.Contains(host)) blocked = true;
            if (byHost.TryGetValue(host, out var rules) && Allows(rules)) return default;
            var next = host.IndexOf('.');
            if (next < 0) break;
            host = host[(next + 1)..];
        }
        if (Allows(general)) return default;
        return new(blocked, blocked && !conflict ? response : null);

        bool Allows(List<Rule> rules)
        {
            foreach (var rule in rules)
            {
                if (rule.Types.Length > 0 && !rule.Types.Contains(resource) ||
                    rule.Sites?.Includes(page.IdnHost) == false || !rule.Pattern.Matches(request)) continue;
                if (rule.ThirdParty is { } isThird &&
                    (third ??= !Registrable.SameSite(request.IdnHost, page.IdnHost, Registrable.PublicSuffix)) != isThird) continue;
                if (rule.Exception) return true;
                if (!rule.Conditional) blocked = true;
                if (!sameOrigin || rule.Response == null) continue;
                if (response != null && response != rule.Response) conflict = true;
                response = rule.Response;
            }
            return false;
        }
    }
}
