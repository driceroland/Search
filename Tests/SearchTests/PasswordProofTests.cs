using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PasswordProofTests
{
    [Theory]
    [InlineData("https://WORK.example:443/a", "https://work.example")]
    [InlineData("https://work.example:444/a", "https://work.example:444")]
    [InlineData("https://bücher.example/a", "https://xn--bcher-kva.example")]
    [InlineData("https://[::1]:444/a", "https://[::1]:444")]
    [InlineData("http://work.example/a", null)]
    [InlineData("file:///A:/example.html", null)]
    [InlineData("https://user@work.example/a", null)]
    public void ScopesLoginsToTheExactHttpsOriginAndProfile(string address, string? origin)
    {
        var uri = new Uri(address);
        Assert.Equal(origin, SavedLoginSite.For("Profile-A", uri, regular: true)?.Origin);
        Assert.Null(SavedLoginSite.For("Profile-A", uri, regular: false));
        if (origin != null)
            Assert.NotEqual(SavedLoginSite.For("Profile-A", uri, true), SavedLoginSite.For("Profile-B", uri, true));
    }

    [Fact]
    public async Task ReusesOnlySuccessfulProofForOneMinuteInTheSameWindow()
    {
        var fixture = new Fixture();
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
        fixture.Clock.Advance(59);
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
        Assert.Equal(1, fixture.Verifications);

        fixture.Clock.Advance(1);
        fixture.Grant = false;
        Assert.Equal(SavedLoginFillResult.VerificationFailed, await fixture.Fill());
        Assert.Equal(2, fixture.Verifications);
        Assert.Equal(2, fixture.Store.Reads);

        fixture.Grant = true;
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill(window: new object()));
        Assert.Equal(4, fixture.Verifications);
    }

    [Fact]
    public async Task LockSuspendAndDisablingDiscardPendingAndCachedProof()
    {
        var fixture = new Fixture();
        var inFlight = new TaskCompletionSource<bool>();
        var filling = fixture.Fill(verify: () => inFlight.Task);
        Assert.False(filling.IsCompleted);
        fixture.Proof.SetSessionAvailable(false);
        inFlight.SetResult(true);
        Assert.Equal(SavedLoginFillResult.SiteChanged, await filling);
        Assert.Equal(0, fixture.Store.Reads);
        Assert.Equal(SavedLoginFillResult.VerificationFailed, await fixture.Fill(requireProof: false));

        fixture.Proof.SetSessionAvailable(true);
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
        fixture.Proof.SetSessionAvailable(false);
        fixture.Proof.SetSessionAvailable(true);
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
        fixture.Proof.Invalidate();
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill(requireProof: false));
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
        Assert.Equal(3, fixture.Verifications);
    }

    [Fact]
    public async Task ChangingSiteDuringConsentOrStorageReadNeverFills()
    {
        var fixture = new Fixture();
        var inFlight = new TaskCompletionSource<bool>();
        var filling = fixture.Fill(verify: () => inFlight.Task);
        fixture.IsCurrent = false;
        inFlight.SetResult(true);
        Assert.Equal(SavedLoginFillResult.SiteChanged, await filling);
        Assert.Equal(0, fixture.Store.Reads);

        fixture.IsCurrent = true;
        fixture.Store.AfterRead = () => fixture.IsCurrent = false;
        Assert.Equal(SavedLoginFillResult.SiteChanged, await fixture.Fill());
        Assert.Equal(0, fixture.Fills);

        fixture.IsCurrent = true;
        Assert.Equal(SavedLoginFillResult.Unavailable, await fixture.Fill(
            site: SavedLoginSite.For("Profile-A", new Uri("https://other.example"), true)));
        Assert.Equal(1, fixture.Verifications);
    }

    [Fact]
    public async Task ASecondFillCannotReuseProofUntilVerificationCompletes()
    {
        var fixture = new Fixture();
        var pending = new TaskCompletionSource<bool>();
        var filling = fixture.Fill(verify: () => pending.Task);
        Assert.Equal(SavedLoginFillResult.VerificationFailed, await fixture.Fill());
        pending.SetResult(false);
        Assert.Equal(SavedLoginFillResult.VerificationFailed, await filling);
        Assert.Equal(0, fixture.Store.Reads);
        Assert.Equal(SavedLoginFillResult.Filled, await fixture.Fill());
    }

    private sealed class ManualTime : TimeProvider
    {
        private long ticks;
        public override long TimestampFrequency => TimeSpan.TicksPerSecond;
        public override long GetTimestamp() => ticks;
        internal void Advance(int seconds) => ticks += TimeSpan.FromSeconds(seconds).Ticks;
    }

    private sealed class MemoryStore : ISavedLoginStore
    {
        private readonly Dictionary<SavedLoginSite, SavedLogin> logins = [];
        internal int Reads;
        internal Action? AfterRead;
        public bool Contains(SavedLoginSite site) => logins.ContainsKey(site);
        public SavedLogin? Read(SavedLoginSite site)
        {
            Reads++;
            AfterRead?.Invoke();
            return logins.GetValueOrDefault(site);
        }
        public void Save(SavedLoginSite site, SavedLogin login) => logins[site] = login;
        public void Remove(SavedLoginSite site) => logins.Remove(site);
    }

    private sealed class Fixture
    {
        private static readonly SavedLoginSite Site = SavedLoginSite.For("Profile-A", new Uri("https://work.example"), true)!;
        private readonly object owner = new();
        internal readonly ManualTime Clock = new();
        internal readonly MemoryStore Store = new();
        internal readonly PasswordProof Proof;
        internal bool IsCurrent = true;
        internal bool Grant = true;
        internal int Verifications;
        internal int Fills;

        internal Fixture()
        {
            Proof = new(Clock);
            Store.Save(Site, new("synthetic-login", "synthetic-password"));
        }

        internal Task<SavedLoginFillResult> Fill(bool requireProof = true, object? window = null,
            SavedLoginSite? site = null, Func<Task<bool>>? verify = null) =>
            Proof.FillAsync(site ?? Site, window ?? owner, requireProof, () => IsCurrent, verify ?? Verify, Store, login =>
            {
                Assert.Equal("synthetic-password", login.Password);
                Fills++;
                return Task.FromResult(true);
            });

        private Task<bool> Verify()
        {
            Verifications++;
            return Task.FromResult(Grant);
        }
    }
}
