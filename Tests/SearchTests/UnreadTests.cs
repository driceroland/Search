using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class UnreadTests
{
    [Theory]
    [InlineData("(3) WhatsApp", "3")]
    [InlineData("(12) Messenger", "12")]
    [InlineData("(12+) Telegram", "12+")]
    [InlineData("( 4 ) Discord", "4")]
    [InlineData("  (7) X", "7")]
    [InlineData("(150) Facebook", "99+")]
    [InlineData("(00012) Mail", "12")]
    [InlineData("(99+)", "99+")]
    public void ReadsOnlyFrontCounts(string title, string expected) => Assert.Equal(expected, Unread.Count(title));

    [Theory]
    [InlineData("WhatsApp")]
    [InlineData("(0) WhatsApp")]
    [InlineData("Dune (2021) - IMDb")]
    [InlineData("(beta) Notes")]
    [InlineData("()")]
    [InlineData("(3")]
    [InlineData("(123456) x")]
    [InlineData("(١٢) Arabic digits")]
    [InlineData("Inbox (3) - Gmail")]
    [InlineData("")]
    [InlineData(null)]
    public void RejectsUnrelatedNumbers(string? title) => Assert.Null(Unread.Count(title));
}
