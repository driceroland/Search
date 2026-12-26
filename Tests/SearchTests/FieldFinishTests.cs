using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FieldFinishTests
{
    [Fact]
    public void CompletingAWwwVisitKeepsTheOriginalDestination()
    {
        const string page = "https://www.tubefinish.example/";
        var ending = History.Completion("tubefin", [(page, false)]);
        Assert.Equal(new History.Ending("ish.example", page), ending);
        Assert.Null(History.Completion("tubefinish.example/other", [(page, false)]));
        Assert.Null(History.Completion("", [(page, false)]));
        Assert.Null(History.Completion("t", [(page, true)]));
        Assert.Null(History.Completion("t", [(page + "watch", false)]));
        Assert.Equal(page, History.Completion("t", [(page, false)])?.Url);
        Assert.Equal(page, History.Completion("tube", [("https://tubes.example/", true), (page, false)])?.Url);
    }

    [Theory]
    [InlineData("https://youtube.com/", "https://www.youtube.com/")]
    [InlineData("http://youtube.com/watch?v=abc#t=5", "https://www.youtube.com/watch?v=abc#t=5")]
    [InlineData("https://YOUTUBE.COM/feed/subscriptions", "https://www.youtube.com/feed/subscriptions")]
    [InlineData("http://0.0.0.0:8000/test", "http://localhost:8000/test")]
    [InlineData("https://youtube.com:8443/", "https://youtube.com:8443/")]
    [InlineData("https://music.youtube.com/", "https://music.youtube.com/")]
    [InlineData("https://m.youtube.com/", "https://m.youtube.com/")]
    [InlineData("https://studio.youtube.com/", "https://studio.youtube.com/")]
    [InlineData("https://accounts.youtube.com/", "https://accounts.youtube.com/")]
    [InlineData("https://example.com/", "https://example.com/")]
    public void OnlyTheApexAndDevelopmentListenerAreRewritten(string input, string expected) =>
        Assert.Equal(expected, Address.Reachable(new Uri(input)).AbsoluteUri);
}
