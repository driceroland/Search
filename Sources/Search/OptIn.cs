using System.Globalization;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Search.Core;

public static class OptIn
{
    public enum Source { WhatsNew, Welcome, Settings, About, Help, NewTab }
    public enum List { News, NewsWithIPhoneBeta, IPhoneBeta }
    public enum Failure { NotAnEmail, TooMany, Unreachable }

    public const string JoinedKey = "optin.joined";
    public const string BetaKey = "optin.iphoneBeta";
    public const string ShownKey = "optin.shown";
    public const string ShownSince = "1.0.18";
    public static Uri Privacy { get; } = new("https://searchbrowser.app/privacy");

    private const string StoreName = "optin";
    private static readonly object FlagWrite = new();
    private static readonly Uri Api = new("https://searchbrowser.app/api/");
    private static readonly Regex EmailShape = new("""^[^\s@<>()\[\]\\,;:"]+@[^\s@<>()\[\]\\,;:"]+\.[a-z]{2,}$""",
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);

    public static bool Joined(Store store) => Flags(store).GetValueOrDefault(JoinedKey);
    public static bool AskedBeta(Store store) => Flags(store).GetValueOrDefault(BetaKey);
    public static bool Offered(Store store) => !Joined(store);

    public static bool CardOffers(Store store, bool betaDismissed = false)
    {
        if (betaDismissed) return false;
        var flags = Flags(store);
        return !flags.GetValueOrDefault(JoinedKey) && !flags.GetValueOrDefault(BetaKey) && !flags.GetValueOrDefault(ShownKey);
    }

    public static void MarkShown(Store store) => SetFlags(store, ShownKey);

    // Called with the previous version before the release card records the current one.
    public static void MarkLegacyCardSeen(Store store, string? seenVersion)
    {
        if (Version.TryParse(seenVersion, out var seen) && seen >= Version.Parse(ShownSince)) MarkShown(store);
    }

    public static void Remember(Store store, List list)
    {
        switch (list)
        {
            case List.News: SetFlags(store, JoinedKey); break;
            case List.NewsWithIPhoneBeta: SetFlags(store, JoinedKey, BetaKey); break;
            case List.IPhoneBeta: SetFlags(store, BetaKey); break;
            default: throw new ArgumentOutOfRangeException(nameof(list));
        }
    }

    private static Dictionary<string, bool> Flags(Store store)
    {
        lock (FlagWrite) return ReadFlags(store);
    }

    private static Dictionary<string, bool> ReadFlags(Store store) =>
        store.Read<Dictionary<string, bool>>(StoreName, () => new());

    private static void SetFlags(Store store, params string[] keys)
    {
        lock (FlagWrite)
        {
            var flags = ReadFlags(store);
            if (keys.All(key => flags.GetValueOrDefault(key))) return;
            foreach (var key in keys) flags[key] = true;
            store.Write(StoreName, flags, keepBackup: false);
        }
    }

    public static string? Cleaned(string email)
    {
        email = email.Trim().ToLowerInvariant();
        return new StringInfo(email).LengthInTextElements <= 254 && EmailShape.IsMatch(email) ? email : null;
    }

    public static string? SuggestEmail(string email, string? shownFor)
    {
        email = email.Trim();
        if (email == shownFor || Cleaned(email) is null) return null;
        var at = email.LastIndexOf('@');
        var domain = email[(at + 1)..].ToLowerInvariant();
        if (domain.StartsWith('.') || domain.EndsWith('.')) return null;
        return EmailTypo.Fix(domain) is { } correction ? email[..(at + 1)] + correction : null;
    }

    public static string SourceValue(Source source) => source switch
    {
        Source.WhatsNew => "app-whats-new",
        Source.Welcome => "app-welcome",
        Source.Settings => "app-settings",
        Source.About => "app-about",
        Source.Help => "app-help",
        Source.NewTab => "app-newtab",
        _ => throw new ArgumentOutOfRangeException(nameof(source))
    };

    public static string ArchitectureValue(Architecture architecture) => architecture switch
    {
        Architecture.X64 => "intel",
        Architecture.Arm64 => "arm64",
        _ => architecture.ToString().ToLowerInvariant()
    };

    public static HttpRequestMessage Request(string email, List list, Source source, Architecture architecture)
    {
        var path = list switch
        {
            List.News or List.NewsWithIPhoneBeta => "mac-list",
            List.IPhoneBeta => "ios-beta",
            _ => throw new ArgumentOutOfRangeException(nameof(list))
        };
        var body = new Dictionary<string, object> { ["email"] = email, ["source"] = SourceValue(source) };
        if (list != List.IPhoneBeta) body["arch"] = ArchitectureValue(architecture);
        if (list == List.NewsWithIPhoneBeta) body["ios_beta"] = true;

        var request = new HttpRequestMessage(HttpMethod.Post, new Uri(Api, path))
        {
            Content = new ByteArrayContent(JsonSerializer.SerializeToUtf8Bytes(body)),
            Version = HttpVersion.Version11,
            VersionPolicy = HttpVersionPolicy.RequestVersionExact
        };
        request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
        request.Headers.UserAgent.ParseAdd("Search");
        request.Headers.AcceptLanguage.ParseAdd("en");
        request.Headers.CacheControl = new CacheControlHeaderValue { NoCache = true, NoStore = true };
        request.Headers.ConnectionClose = true;
        return request;
    }

    public static SocketsHttpHandler CreateReleaseTransport() => new()
    {
        AllowAutoRedirect = false,
        UseCookies = false,
        ActivityHeadersPropagator = null,
        Credentials = null,
        DefaultProxyCredentials = null,
        ConnectTimeout = TimeSpan.FromSeconds(15)
    };

    public static string FailureLine(Failure failure) => failure switch
    {
        Failure.NotAnEmail => "That doesn't look like an email address.",
        Failure.TooMany => "Too many tries just now. Wait a few minutes.",
        Failure.Unreachable => "Couldn't reach searchbrowser.app. Try again in a moment.",
        _ => throw new ArgumentOutOfRangeException(nameof(failure))
    };

    public sealed class Client(HttpMessageHandler transport) : IDisposable
    {
        private readonly HttpClient http = new(transport) { Timeout = TimeSpan.FromSeconds(15) };

        public async Task<Failure?> Send(string email, List list, Source source)
        {
            if (Cleaned(email) is not { } address) return Failure.NotAnEmail;
            using var request = Request(address, list, source, RuntimeInformation.ProcessArchitecture);
            try
            {
                using var response = await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead).ConfigureAwait(false);
                return response.StatusCode switch
                {
                    HttpStatusCode.OK => null,
                    HttpStatusCode.BadRequest => Failure.NotAnEmail,
                    HttpStatusCode.TooManyRequests => Failure.TooMany,
                    _ => Failure.Unreachable
                };
            }
            catch (Exception error) when (error is HttpRequestException or OperationCanceledException)
            {
                return Failure.Unreachable;
            }
        }

        public void Dispose() => http.Dispose();
    }

    private static class EmailTypo
    {
        private static readonly string[] Providers =
        [
            "gmail.com", "icloud.com", "me.com", "mac.com", "outlook.com", "hotmail.com",
            "live.com", "yahoo.com", "proton.me", "protonmail.com", "pm.me", "fastmail.com",
            "hey.com", "aol.com", "gmx.com", "web.de", "qq.com", "163.com"
        ];
        private static readonly HashSet<string> OtherProviders =
        ["mail.com", "email.com", "ymail.com", "foxmail.com", "googlemail.com", "126.com", "msn.com", "gmx.de", "gmx.net"];
        private static readonly string[] Endings = ["com", "co", "net", "org", "io", "me", "app", "dev", "fr", "de", "uk"];
        private static readonly Dictionary<string, string> Slips = new()
        {
            ["gmail.con"] = "gmail.com", ["gmail.cin"] = "gmail.com", ["gnail.com"] = "gmail.com",
            ["gmial.com"] = "gmail.com", ["gmal.com"] = "gmail.com", ["gamil.com"] = "gmail.com",
            ["icloud.con"] = "icloud.com", ["iclod.com"] = "icloud.com", ["outlok.com"] = "outlook.com",
            ["hotmial.com"] = "hotmail.com", ["yaho.com"] = "yahoo.com"
        };

        internal static string? Fix(string domain)
        {
            if (Providers.Contains(domain) || OtherProviders.Contains(domain)) return null;
            if (Slips.TryGetValue(domain, out var correction)) return correction;

            string? closest = null;
            var best = int.MaxValue;
            foreach (var provider in Providers)
            {
                var reach = provider.Length >= 9 ? 2 : provider.Length >= 7 ? 1 : 0;
                if (Math.Abs(domain.Length - provider.Length) > reach) continue;
                var distance = Distance(domain, provider);
                if (distance > reach || distance >= best) continue;
                closest = provider;
                best = distance;
            }
            if (closest is not null) return closest;

            var dot = domain.LastIndexOf('.');
            var ending = domain[(dot + 1)..];
            if (ending.Length < 3 || Endings.Contains(ending)) return null;
            var better = ending is "col" or "cmo" or "vom" ? "com" :
                Endings.FirstOrDefault(candidate => candidate.Length >= 3 && Distance(ending, candidate) == 1);
            return better is null ? null : domain[..(dot + 1)] + better;
        }

        private static int Distance(string left, string right)
        {
            var distances = new int[left.Length + 1, right.Length + 1];
            for (var row = 1; row <= left.Length; row++) distances[row, 0] = row;
            for (var column = 1; column <= right.Length; column++) distances[0, column] = column;
            for (var row = 1; row <= left.Length; row++)
            {
                for (var column = 1; column <= right.Length; column++)
                {
                    var cost = left[row - 1] == right[column - 1] ? 0 : 1;
                    var distance = Math.Min(distances[row - 1, column] + 1, distances[row, column - 1] + 1);
                    distance = Math.Min(distance, distances[row - 1, column - 1] + cost);
                    if (row > 1 && column > 1 && left[row - 1] == right[column - 2] && left[row - 2] == right[column - 1])
                        distance = Math.Min(distance, distances[row - 2, column - 2] + 1);
                    distances[row, column] = distance;
                }
            }
            return distances[left.Length, right.Length];
        }
    }
}
