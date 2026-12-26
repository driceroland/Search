using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed record SignInSite(string Site, int CookieCount, IReadOnlyList<string> Places, bool Shared);

internal sealed partial class App
{
    // Choices belong only to this device. Exclude them from both folder sync
    // and space imports. Never put cookie values or snapshots in our store.
    private readonly Dictionary<string, HashSet<string>> sharedSites = new();
    internal readonly SemaphoreSlim SignInGate = new(1, 1);
    internal readonly Dictionary<(string Profile, string Site), (string Digest, HashSet<string> Stores)> SignInVersions = [];
    private DispatcherTimer? sharedSignInTimer;

    internal HashSet<string> SharedSites(string profile)
    {
        if (!sharedSites.TryGetValue(profile, out var sites))
        {
            sites = store.Read<string[]>("shared-signins-" + profile, () => [])
                .Where(site => !string.IsNullOrEmpty(site) && SharedSignIns.Site(site) == site)
                .ToHashSet(StringComparer.Ordinal);
            sharedSites.Add(profile, sites);
        }
        if (sites.Count > 0) StartSignInTimer();
        return sites;
    }

    internal void RememberSharedSites(string profile, HashSet<string> sites)
    {
        store.Write("shared-signins-" + profile, sites.Order(StringComparer.Ordinal).ToArray(), keepBackup: false);
        sharedSites[profile] = sites;
        if (sites.Count > 0) StartSignInTimer();
        else if (sharedSites.Values.All(s => s.Count == 0)) sharedSignInTimer?.Stop();
    }

    // WebView2 has no CookieChanged event. Sample only opted-in profiles with
    // separate, open stores. Serialize refresh, enable and unshare operations.
    private void StartSignInTimer()
    {
        if (sharedSignInTimer == null)
        {
            sharedSignInTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
            sharedSignInTimer.Tick += async (_, _) =>
            {
                if (exiting || !Prefs.UsesSpaces || SignInGate.CurrentCount == 0) return;
                foreach (var profile in sharedSites.Where(item => item.Value.Count > 0).Select(item => item.Key).ToArray())
                {
                    var window = windows.FirstOrDefault(w => !w.IsClosed && !w.PrivateWindow && !w.Transient &&
                        w.SpaceRows.Any(space => space.Profile == profile && space.SeparateSignIns));
                    if (window != null) await window.PrepareSharedSignInsAsync(profile, profile);
                }
            };
        }
        if (!sharedSignInTimer.IsEnabled) sharedSignInTimer.Start();
    }
}

internal sealed partial class BrowserWindow
{
    internal string CurrentSignInStore => browser.Space.SignInStore(CurrentProfile);

    private sealed record SignInJar(string Store, string[] Places, CoreWebView2CookieManager Manager,
        ILookup<string, CoreWebView2Cookie> Cookies);

    private bool MaySetSharedSignIns(string profile, string currentStore) =>
        !closed && !app.IsExiting && !PrivateWindow && !Transient && Active?.Private != true && Prefs.UsesSpaces &&
        CurrentProfile == profile && CurrentSignInStore == currentStore;

    private async Task<List<SignInJar>> SignInJars(string profile)
    {
        var result = new List<SignInJar>();
        var places = SpaceRows.Concat(app.OtherSpaces(this))
            .Where(s => s.Profile == profile).DistinctBy(s => s.Id).ToLookup(s => s.SignInStore(profile), s => s.Name);
        foreach (var key in places.Select(group => group.Key).Prepend(profile).Distinct())
        {
            if (closed || app.IsExiting) throw new InvalidOperationException();
            var view = await StoreProfileAsync(key);
            if (view.IsInPrivateModeEnabled || !view.ProfileName.Equals(key, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("The selected sign-in store changed.");
            var manager = view.CookieManager;
            var cookies = await manager.GetCookiesAsync(null);
            var bySite = cookies.Select(c => (Site: SharedSignIns.Site(c.Domain), Cookie: c))
                .Where(entry => entry.Site != null).ToLookup(entry => entry.Site!, entry => entry.Cookie, StringComparer.Ordinal);
            result.Add(new(key, places[key].ToArray(), manager, bySite));
        }
        return result;
    }

    internal async Task<IReadOnlyList<SignInSite>> SignInSitesAsync()
    {
        var profile = CurrentProfile;
        var current = CurrentSignInStore;
        if (!MaySetSharedSignIns(profile, current)) return [];
        await app.SignInGate.WaitAsync();
        try
        {
            var jars = await SignInJars(profile);
            if (!MaySetSharedSignIns(profile, current)) return [];
            var shared = app.SharedSites(profile);
            return jars.SelectMany(j => j.Cookies.Select(g => g.Key)).Concat(shared).Distinct()
                .Select(site => new SignInSite(site,
                    jars.SelectMany(j => j.Cookies[site]).Select(CookieKey).Distinct().Count(),
                    jars.Where(j => j.Cookies.Contains(site)).SelectMany(j => j.Places).Distinct().ToArray(),
                    shared.Contains(site)))
                .OrderByDescending(entry => entry.Shared).ThenBy(entry => entry.Site, StringComparer.Ordinal).ToArray();
        }
        finally { app.SignInGate.Release(); }
    }

    internal async Task<bool> SetSharedSignInAsync(string site, bool share)
    {
        var profile = CurrentProfile;
        var current = CurrentSignInStore;
        if (SharedSignIns.Site(site) != site || !MaySetSharedSignIns(profile, current)) return false;
        await app.SignInGate.WaitAsync();
        try
        {
            if (!MaySetSharedSignIns(profile, current)) return false;
            var chosen = new HashSet<string>(app.SharedSites(profile), StringComparer.Ordinal);
            if (chosen.Contains(site) == share) return true;
            if (share)
            {
                var jars = await SignInJars(profile);
                if (!MaySetSharedSignIns(profile, current) || !jars.Any(j => j.Cookies.Contains(site))) return false;
                await MatchSiteAsync(profile, site, jars, current, enabling: true);
                chosen.Add(site);
            }
            else chosen.Remove(site);
            app.RememberSharedSites(profile, chosen);
            if (!share) app.SignInVersions.Remove((profile, site));
            return true;
        }
        catch (Exception error) when (SignInFailure(error)) { return false; }
        finally { app.SignInGate.Release(); }
    }

    internal async Task PrepareSharedSignInsAsync(string profile, string runtime)
    {
        if (closed || PrivateWindow || Transient || !Prefs.UsesSpaces || app.IsExiting) return;
        try
        {
            if (app.SharedSites(profile).Count == 0) return;
            await app.SignInGate.WaitAsync();
            try
            {
                if (app.SharedSites(profile).Count == 0 || !SpaceRows.Concat(app.OtherSpaces(this))
                    .Any(s => s.Profile == profile && s.SeparateSignIns)) return;
                var jars = await SignInJars(profile);
                if (closed || !Prefs.UsesSpaces || app.IsExiting || !jars.Any(j => j.Store == runtime)) return;
                foreach (var site in app.SharedSites(profile)) await MatchSiteAsync(profile, site, jars, profile, enabling: false);
            }
            finally { app.SignInGate.Release(); }
        }
        catch (Exception error) when (SignInFailure(error))
        {
            // A controller may have closed during the read. Retry on the next
            // refresh without treating a failed read as a sign-out.
        }
    }

    private static bool SignInFailure(Exception error) => error is InvalidOperationException or ArgumentException or
        COMException or IOException or UnauthorizedAccessException or NotImplementedException or NotSupportedException;

    private static (string Domain, string Path, string Name) CookieKey(CoreWebView2Cookie cookie) =>
        (cookie.Domain, cookie.Path, cookie.Name);

    private async Task MatchSiteAsync(string profile, string site, List<SignInJar> jars, string preferred, bool enabling)
    {
        var previous = app.SignInVersions.GetValueOrDefault((profile, site));
        var snapshots = jars.ToDictionary(j => j.Store, j => Fingerprint(j.Cookies[site]));
        // A newly created space with no cookies has never signed out.
        var known = snapshots.Where(pair => enabling || pair.Key == profile ||
            previous.Stores?.Contains(pair.Key) == true).ToDictionary();
        var sourceKey = SharedSignIns.Source(known, profile, preferred, previous.Digest, enabling);
        var source = jars.First(j => j.Store == sourceKey);
        var version = snapshots[sourceKey];
        var confirmed = snapshots.Where(pair => pair.Value == version).Select(pair => pair.Key).ToHashSet();
        if (confirmed.Count < jars.Count)
        {
            // Let WebView2 keep ownership of attributes such as host-only,
            // HttpOnly, SameSite and expiry. No localStorage or other site data.
            var wanted = source.Cookies[site].ToDictionary(CookieKey);
            foreach (var target in jars.Where(j => snapshots[j.Store] != version))
            {
                foreach (var old in target.Cookies[site])
                    if (!wanted.ContainsKey(CookieKey(old)))
                        target.Manager.DeleteCookiesWithDomainAndPath(old.Name, old.Domain, old.Path);
                foreach (var item in wanted.Values) target.Manager.AddOrUpdateCookie(item);

                // Deletions can complete after the next GetCookiesAsync returns.
                // Never mistake an unconfirmed replica for a fresh sign-in.
                for (var attempt = 0; attempt < 6; attempt++)
                {
                    if (attempt > 0) await Task.Delay(10 << attempt);
                    if (closed || app.IsExiting) return;
                    var actual = await target.Manager.GetCookiesAsync(null);
                    if (Fingerprint(actual.Where(item => SharedSignIns.Site(item.Domain) == site)) != version) continue;
                    confirmed.Add(target.Store);
                    break;
                }
            }
        }
        app.SignInVersions[(profile, site)] = (version, confirmed);
    }

    private static string Fingerprint(IEnumerable<CoreWebView2Cookie> cookies)
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var any = false;
        foreach (var cookie in cookies.OrderBy(c => c.Domain, StringComparer.Ordinal)
                     .ThenBy(c => c.Path, StringComparer.Ordinal).ThenBy(c => c.Name, StringComparer.Ordinal))
        {
            any = true;
            Append(cookie.Domain);
            Append(cookie.Path);
            Append(cookie.Name);
            Append(cookie.Value);
            Append($"{cookie.IsHttpOnly}/{cookie.IsSecure}/{cookie.SameSite}/{(cookie.IsSession ? 0 : cookie.Expires.Ticks)}");
        }
        return any ? Convert.ToHexString(hash.GetHashAndReset()) : "";

        void Append(string field)
        {
            var bytes = Encoding.UTF8.GetBytes(field);
            hash.AppendData(BitConverter.GetBytes(bytes.Length));
            hash.AppendData(bytes);
            CryptographicOperations.ZeroMemory(bytes);
        }
    }
}
