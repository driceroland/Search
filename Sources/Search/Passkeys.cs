namespace Search.Core;

public static class Passkeys
{
    // Windows handles passkey prompts in WebView2. Keep the release's page
    // check available to code deciding whether a frame belongs to the tab.
    public static bool IsPage(string scheme, string host, long port, Uri? page) =>
        FormRelay.SameOrigin(scheme, host, port, page);
}
