namespace Search.Core;

public enum NavigationFailure
{
    Other,
    Refused,
    Timeout,
    ConnectionLost,
    HostNotFound,
    Certificate,
    TLSProtocol
}

public static class HTTPSGuess
{
    public static bool WasGuessed(string input, Uri destination)
    {
        if (!destination.IsAbsoluteUri || destination.Scheme != "https") return false;
        input = input.Trim();
        return !input.Contains("://", StringComparison.Ordinal) &&
            Address.TryNavigate(input, out var address) && address == destination;
    }

    public static Uri? Fallback(Uri? failing, Uri guess, NavigationFailure failure)
    {
        if (failure is not (NavigationFailure.Refused or NavigationFailure.TLSProtocol) ||
            failing is not { IsAbsoluteUri: true, Scheme: "https" } ||
            !guess.IsAbsoluteUri || guess.Scheme != "https" ||
            failing.UserInfo.Length != 0 || guess.UserInfo.Length != 0 ||
            !string.Equals(failing.IdnHost, guess.IdnHost, StringComparison.OrdinalIgnoreCase) || failing.Port != guess.Port)
            return null;
        return new UriBuilder(failing) { Scheme = "http", Port = failing.IsDefaultPort ? -1 : failing.Port }.Uri;
    }
}
