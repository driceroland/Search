namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void WriteFeedback()
    {
        var build = typeof(App).Assembly.GetName().Version ?? new Version(1, 0, 30, 0);
        var version = build.ToString(3);
        var draft = new MailDraft(["hello@searchbrowser.app"],
            subject: $"Search feedback — {version} ({build})",
            body: $"\n\n—\nSearch {version}, build {build}, Windows {Environment.OSVersion.Version}");
        app.DeliverEmail(draft.Mailto, this, null, userInitiated: true, external: true);
    }
}
