using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarksAfterHistoryTests
{
    [Fact]
    public void BookmarksLeadUnlessAskedOtherwise()
    {
        var library = new Library();
        library.Record(new Tab { Title = "Inbox - Mail", Url = "https://mail.example.com/inbox" });
        library.Bookmarks.Add(new("Mailing list archive", "https://mailing-list.example.org/archive"));
        Assert.False(new Preferences().BookmarksAfterHistory);
        Assert.Equal("Mailing list archive", library.Offers("mail").First().Label);
        var offers = library.Offers("mail", afterHistory: true).ToArray();
        Assert.Equal("mail.example.com", new Uri(offers[0].Url).Host);
        Assert.Equal(["mail.example.com", "Inbox - Mail", "Mailing list archive"], offers.Select(item => item.Label));
    }

    [Fact]
    public void TopThreeReserveRoomForHistoryAndDeduplicatePagesUsingTheBookmarkTitle()
    {
        var library = new Library();
        foreach (var name in new[] { "red", "green", "blue" })
            library.Bookmarks.Add(new("Mail " + name, $"https://mail.example.com/{name}"));
        library.Record(new Tab { Title = "Older", Url = "https://mail.example.com/older" });
        library.Record(new Tab { Title = "Inbox", Url = "https://mail.example.com/inbox" });
        Assert.Equal(["Mail red", "Mail green", "mail.example.com"], library.Offers("mail").Select(item => item.Label));
        Assert.Equal(["mail.example.com", "Inbox", "Mail red"], library.Offers("mail", true).Select(item => item.Label));
        library.Record(new Tab { Title = "Server title", Url = "https://mail.example.com/blue/#fragment" });
        Assert.Equal(["mail.example.com", "Mail blue", "Mail red"], library.Offers("mail", true).Select(item => item.Label));
    }
}
