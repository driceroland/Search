using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinPreviewTests
{
    [Theory]
    [InlineData("Inbox (3) - someone@example.com - Gmail", "mail.google.com", "3")]
    [InlineData("Boîte de réception (1 204) - someone@example.com - Gmail", "mail.google.com", "99+")]
    [InlineData("Inbox (1,204) - someone@example.com - Gmail", "mail.google.com", "99+")]
    [InlineData("Inbox (1\u202f204) – Inbox", "MAIL.GOOGLE.COM", "99+")]
    [InlineData("Inbox - someone@example.com - Gmail", "mail.google.com", null)]
    [InlineData("(12) WhatsApp", "web.whatsapp.com", "12")]
    [InlineData("(2) Mail - Someone - Outlook", "outlook.office.com", "2")]
    [InlineData("Dune (2021) - IMDb", "www.imdb.com", null)]
    [InlineData("Notes (3) - Docs", "docs.google.com", null)]
    [InlineData("Inbox - Meeting (2) - Gmail", "mail.google.com", null)]
    [InlineData("Inbox (3)", "mail.google.com.example", null)]
    public void MailboxCountsComeOnlyFromTheFirstTitleSegment(string title, string host, string? unread)
        => Assert.Equal(unread, Unread.Glance(title, host));

    [Fact]
    public void TabPreviewsDependOnPinPreviews()
    {
        var prefs = new Preferences();
        var loose = new Tab();
        var pin = new Tab { Pinned = true };
        Assert.True(prefs.PinPreviews);
        Assert.True(prefs.ShowPinCounts);
        Assert.False(prefs.TabPreviews);
        Assert.False(prefs.ScreenshotsInDownloads);
        Assert.True(prefs.Previews(pin));
        Assert.False(prefs.Previews(loose));
        prefs.TabPreviews = true;
        Assert.True(prefs.Previews(loose));
        prefs.PinPreviews = false;
        Assert.False(prefs.Previews(pin));
        Assert.False(prefs.Previews(loose));
    }
}
