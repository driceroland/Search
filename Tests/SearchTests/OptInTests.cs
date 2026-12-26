using System.Net;
using System.Runtime.InteropServices;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class OptInTests : IDisposable
{
    private readonly Store store = new(Path.Combine(Path.GetTempPath(), "search-opt-in-" + Guid.NewGuid().ToString("N")));

    [Fact]
    public void OfferedUntilAnEmailIsGiven()
    {
        Assert.True(OptIn.Offered(store));
        Assert.False(OptIn.Joined(store));
        Assert.False(OptIn.AskedBeta(store));
    }

    [Fact]
    public void CardOffersTheIPhoneBlockOncePerPerson()
    {
        Assert.True(OptIn.CardOffers(store));
        OptIn.MarkShown(store);
        Assert.False(OptIn.CardOffers(store));
        Assert.True(OptIn.Offered(store));
        Assert.False(OptIn.Joined(store));
    }

    [Fact]
    public void CardLeavesTheBlockOutAfterAnyNoOrAsk()
    {
        Assert.False(OptIn.CardOffers(store, betaDismissed: true));
        OptIn.Remember(store, OptIn.List.IPhoneBeta);
        Assert.False(OptIn.CardOffers(store));

        var newsOnly = new Store(Path.Combine(store.DirectoryPath, "news-only"));
        OptIn.Remember(newsOnly, OptIn.List.News);
        Assert.False(OptIn.CardOffers(newsOnly));
    }

    [Theory]
    [InlineData("1.0.17", true)]
    [InlineData("1.0.18", false)]
    [InlineData("1.0.24", false)]
    [InlineData(null, true)]
    public void CardSeenBeforeTheFixCountsAsShown(string? previousRelease, bool offers)
    {
        var progress = new WhatsNew.Progress(previousRelease);
        Assert.True(progress.AtLaunch("9.9.9", firstRun: false, updateNote: true).ShowNote);
        OptIn.MarkLegacyCardSeen(store, progress.SeenVersion);
        Assert.Equal(offers, OptIn.CardOffers(new Store(store.DirectoryPath)));
    }

    [Fact]
    public void ShowingTheOfferSuppressesFutureCardsAcrossStoreInstances()
    {
        OptIn.MarkShown(store);
        var reopened = new Store(store.DirectoryPath);
        OptIn.MarkShown(reopened);
        Assert.False(OptIn.CardOffers(reopened));
        Assert.Equal(new[] { OptIn.ShownKey }, StoredFlags().Select(property => property.Name));
    }

    [Fact]
    public void GivenHidesItOnLaterCards()
    {
        OptIn.Remember(store, OptIn.List.News);
        Assert.True(OptIn.Joined(store));
        Assert.False(OptIn.AskedBeta(store));
        Assert.False(OptIn.Offered(store));
    }

    [Fact]
    public void TickedBetaRemembersBoth()
    {
        OptIn.Remember(store, OptIn.List.NewsWithIPhoneBeta);
        Assert.True(OptIn.Joined(store));
        Assert.True(OptIn.AskedBeta(store));
    }

    [Fact]
    public void BetaAloneLeavesTheFormOffering()
    {
        OptIn.Remember(store, OptIn.List.IPhoneBeta);
        Assert.True(OptIn.AskedBeta(store));
        Assert.False(OptIn.Joined(store));
        Assert.True(OptIn.Offered(store));
    }

    [Fact]
    public void OnlyBooleansAreStored()
    {
        OptIn.Remember(store, OptIn.List.NewsWithIPhoneBeta);
        var flags = StoredFlags();
        Assert.Equal(new[] { OptIn.BetaKey, OptIn.JoinedKey }, flags.Select(property => property.Name).Order());
        Assert.All(flags, property => Assert.Equal(JsonValueKind.True, property.Value.ValueKind));
        Assert.Single(Directory.EnumerateFiles(store.DirectoryPath));
    }

    [Fact]
    public void SeparateSettingsViewsMergeTheFlags()
    {
        Parallel.Invoke(() => OptIn.Remember(store, OptIn.List.News),
            () => OptIn.Remember(new Store(store.DirectoryPath), OptIn.List.IPhoneBeta));
        Assert.True(OptIn.Joined(store));
        Assert.True(OptIn.AskedBeta(store));
    }

    [Fact]
    public async Task NewsBodyIsEmailSourceArchOnly()
    {
        using var request = OptIn.Request("test+a@example.com", OptIn.List.News, OptIn.Source.WhatsNew, Architecture.X64);
        Assert.Equal("https://searchbrowser.app/api/mac-list", request.RequestUri?.AbsoluteUri);
        Assert.Equal(HttpMethod.Post, request.Method);
        var body = await Body(request);
        Assert.Equal(new[] { "arch", "email", "source" }, Keys(body));
        Assert.Equal("test+a@example.com", body.GetProperty("email").GetString());
        Assert.Equal("app-whats-new", body.GetProperty("source").GetString());
        Assert.Equal("intel", body.GetProperty("arch").GetString());
    }

    [Fact]
    public async Task TickedBetaAddsOnlyTheTickAndAWindowsArm64BuildSendsArm64()
    {
        using var request = OptIn.Request("test+b@example.com", OptIn.List.NewsWithIPhoneBeta, OptIn.Source.Welcome, Architecture.Arm64);
        var body = await Body(request);
        Assert.Equal(new[] { "arch", "email", "ios_beta", "source" }, Keys(body));
        Assert.True(body.GetProperty("ios_beta").GetBoolean());
        Assert.Equal("app-welcome", body.GetProperty("source").GetString());
        Assert.Equal("arm64", body.GetProperty("arch").GetString());
    }

    [Fact]
    public async Task BetaAloneGoesToIOSBetaWithEmailAndSource()
    {
        using var request = OptIn.Request("test+c@example.com", OptIn.List.IPhoneBeta, OptIn.Source.Settings, Architecture.X64);
        Assert.Equal("https://searchbrowser.app/api/ios-beta", request.RequestUri?.AbsoluteUri);
        var body = await Body(request);
        Assert.Equal(new[] { "email", "source" }, Keys(body));
        Assert.Equal("test+c@example.com", body.GetProperty("email").GetString());
        Assert.Equal("app-settings", body.GetProperty("source").GetString());
    }

    [Fact]
    public void HeadersCarryNoVersionLanguageProfileOrCookies()
    {
        using var request = OptIn.Request("test+d@example.com", OptIn.List.News, OptIn.Source.Settings, Architecture.X64);
        Assert.Equal("Search", request.Headers.UserAgent.ToString());
        Assert.Equal("en", request.Headers.AcceptLanguage.ToString());
        Assert.Equal("application/json", request.Content?.Headers.ContentType?.ToString());
        Assert.False(request.Headers.Contains("Cookie"));
        Assert.Null(request.Headers.Authorization);
        Assert.True(request.Headers.CacheControl?.NoStore == true);
        using var transport = OptIn.CreateReleaseTransport();
        Assert.False(transport.UseCookies);
        Assert.False(transport.AllowAutoRedirect);
        Assert.Null(transport.ActivityHeadersPropagator);
        Assert.Null(transport.Credentials);
        Assert.Null(transport.DefaultProxyCredentials);
    }

    [Fact]
    public void SourcesFitTheSitesRule()
    {
        var sources = Enum.GetValues<OptIn.Source>().Select(OptIn.SourceValue).ToArray();
        Assert.Equal(new[] { "app-whats-new", "app-welcome", "app-settings", "app-about", "app-help", "app-newtab" }, sources);
        Assert.All(sources, value => Assert.Matches("^[a-z0-9/#._-]{1,64}$", value));
    }

    [Fact]
    public void EmailIsCheckedBeforeSending()
    {
        Assert.Equal("test+e@example.com", OptIn.Cleaned("  Test+E@Example.COM "));
        Assert.Null(OptIn.Cleaned("not an email"));
        Assert.Null(OptIn.Cleaned("a@b"));
        Assert.Null(OptIn.Cleaned(""));
        Assert.Null(OptIn.Cleaned(new string('a', 250) + "@example.com"));
    }

    [Fact]
    public async Task OneRequestPerPressWithTheBodyOnly()
    {
        var site = new Site();
        using var client = new OptIn.Client(site);
        Assert.Null(await client.Send("  Test+F@Example.com ", OptIn.List.NewsWithIPhoneBeta, OptIn.Source.WhatsNew));
        var seen = Assert.Single(site.Seen);
        Assert.Equal("https://searchbrowser.app/api/mac-list", seen.Url);
        Assert.Equal(new[] { "arch", "email", "ios_beta", "source" }, Keys(seen.Json));
        Assert.Equal("test+f@example.com", seen.Json.GetProperty("email").GetString());
        Assert.False(seen.HadCookies);
    }

    [Fact]
    public async Task FailuresAreNotRetried()
    {
        var site = new Site { Status = HttpStatusCode.InternalServerError };
        using var client = new OptIn.Client(site);
        Assert.Equal(OptIn.Failure.Unreachable, await Send());
        Assert.Single(site.Seen);
        site.Status = HttpStatusCode.BadRequest;
        Assert.Equal(OptIn.Failure.NotAnEmail, await Send());
        site.Status = HttpStatusCode.TooManyRequests;
        Assert.Equal(OptIn.Failure.TooMany, await Send());
        site.Status = HttpStatusCode.TemporaryRedirect;
        Assert.Equal(OptIn.Failure.Unreachable, await Send());
        Assert.Equal(4, site.Seen.Count);

        Task<OptIn.Failure?> Send() => client.Send("test+g@example.com", OptIn.List.News, OptIn.Source.WhatsNew);
    }

    [Fact]
    public async Task ABadAddressSendsNothing()
    {
        var site = new Site();
        using var client = new OptIn.Client(site);
        Assert.Equal(OptIn.Failure.NotAnEmail, await client.Send("nope", OptIn.List.News, OptIn.Source.WhatsNew));
        Assert.Empty(site.Seen);
    }

    [Fact]
    public async Task FailureLeavesNothingRemembered()
    {
        var site = new Site { Status = HttpStatusCode.ServiceUnavailable };
        using var client = new OptIn.Client(site);
        Assert.Equal(OptIn.Failure.Unreachable, await client.Send("test+h@example.com", OptIn.List.NewsWithIPhoneBeta, OptIn.Source.WhatsNew));
        Assert.True(OptIn.Offered(store));
        Assert.False(OptIn.AskedBeta(store));
        Assert.False(Directory.Exists(store.DirectoryPath));
    }

    private JsonProperty[] StoredFlags()
    {
        using var json = JsonDocument.Parse(File.ReadAllText(Path.Combine(store.DirectoryPath, "optin.json")));
        return json.RootElement.Clone().EnumerateObject().ToArray();
    }

    private static async Task<JsonElement> Body(HttpRequestMessage request)
    {
        using var json = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
        return json.RootElement.Clone();
    }

    private static IEnumerable<string> Keys(JsonElement body) => body.EnumerateObject().Select(property => property.Name).Order();

    public void Dispose()
    {
        if (Directory.Exists(store.DirectoryPath)) Directory.Delete(store.DirectoryPath, recursive: true);
    }

    private sealed class Site : HttpMessageHandler
    {
        internal HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
        internal List<(string Url, JsonElement Json, bool HadCookies)> Seen { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            Seen.Add((request.RequestUri!.AbsoluteUri, await Body(request), request.Headers.Contains("Cookie")));
            return new HttpResponseMessage(Status);
        }
    }
}
