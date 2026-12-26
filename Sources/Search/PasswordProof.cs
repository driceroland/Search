namespace Search.Core;

public sealed class SavedLogin
{
    public SavedLogin(string userName, string password)
    {
        UserName = userName;
        Password = password;
    }

    public string UserName { get; }
    public string Password { get; }

    public bool IsValid => UserName is { Length: <= 512 } && Password is { Length: > 0 and <= 4096 } &&
        UserName.IndexOfAny(['\0', '\r', '\n']) < 0 && Password.IndexOfAny(['\0', '\r', '\n']) < 0;
}

public sealed record SavedLoginSite
{
    private SavedLoginSite(string profile, string origin)
    {
        Profile = profile;
        Origin = origin;
    }

    public string Profile { get; }
    public string Origin { get; }

    public static SavedLoginSite? For(string profile, Uri? page, bool regular)
    {
        if (!regular || string.IsNullOrEmpty(profile) || page?.IsAbsoluteUri != true ||
            page.Scheme != Uri.UriSchemeHttps || page.UserInfo.Length != 0 ||
            page.HostNameType is not (UriHostNameType.Dns or UriHostNameType.IPv4 or UriHostNameType.IPv6))
            return null;

        var host = page.IdnHost.ToLowerInvariant();
        if (page.HostNameType == UriHostNameType.IPv6) host = "[" + host.Trim('[', ']') + "]";
        return new(profile, "https://" + host + (page.IsDefaultPort ? "" : ":" + page.Port));
    }
}

public interface ISavedLoginStore
{
    bool Contains(SavedLoginSite site);
    SavedLogin? Read(SavedLoginSite site);
    void Save(SavedLoginSite site, SavedLogin login);
    void Remove(SavedLoginSite site);
}

public enum SavedLoginFillResult
{
    Filled,
    Unavailable,
    VerificationFailed,
    SiteChanged,
    FieldsChanged
}

public sealed class PasswordProof
{
    public static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(1);
    private readonly object gate = new();
    private readonly TimeProvider clock;
    private object? verifiedWindow;
    private long verifiedAt;
    private long generation;
    private bool verifying;
    private bool sessionAvailable = true;

    public PasswordProof(TimeProvider? clock = null) => this.clock = clock ?? TimeProvider.System;

    public void Invalidate()
    {
        lock (gate) Clear();
    }

    public void SetSessionAvailable(bool available)
    {
        lock (gate)
        {
            sessionAvailable = available;
            Clear();
        }
    }

    private void Clear()
    {
        verifiedWindow = null;
        generation++;
    }

    public async Task<SavedLoginFillResult> FillAsync(SavedLoginSite site, object window, bool requireProof,
        Func<bool> isCurrent, Func<Task<bool>> verify, ISavedLoginStore store, Func<SavedLogin, Task<bool>> fill)
    {
        if (!isCurrent()) return SavedLoginFillResult.SiteChanged;
        if (!store.Contains(site)) return SavedLoginFillResult.Unavailable;

        long requestGeneration;
        bool requestProof;
        lock (gate)
        {
            if (!sessionAvailable || verifying) return SavedLoginFillResult.VerificationFailed;
            requestGeneration = generation;
            requestProof = requireProof && !Fresh(window);
            if (requestProof) verifying = true;
        }

        if (requestProof)
        {
            try
            {
                if (!await verify()) return SavedLoginFillResult.VerificationFailed;
                lock (gate)
                {
                    if (generation != requestGeneration || !isCurrent()) return SavedLoginFillResult.SiteChanged;
                    verifiedWindow = window;
                    verifiedAt = clock.GetTimestamp();
                }
            }
            finally
            {
                lock (gate) verifying = false;
            }
        }

        if (!isCurrent()) return SavedLoginFillResult.SiteChanged;
        if (store.Read(site) is not { IsValid: true } login) return SavedLoginFillResult.Unavailable;

        Task<bool> filling;
        lock (gate)
        {
            if (generation != requestGeneration || !sessionAvailable || !isCurrent())
                return SavedLoginFillResult.SiteChanged;
            if (requireProof && !Fresh(window)) return SavedLoginFillResult.VerificationFailed;
            filling = fill(login);
        }
        return await filling ? SavedLoginFillResult.Filled : SavedLoginFillResult.FieldsChanged;
    }

    private bool Fresh(object window) =>
        ReferenceEquals(verifiedWindow, window) && clock.GetElapsedTime(verifiedAt) < Lifetime;
}
