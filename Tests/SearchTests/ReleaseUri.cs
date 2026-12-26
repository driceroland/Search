namespace Search.Tests.Release;

internal static class ReleaseUri
{
    internal static Uri? Parse(string value) =>
        Uri.TryCreate(value, UriKind.Absolute, out var uri) ? uri : null;
}
