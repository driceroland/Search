using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TypingTests
{
    [Fact]
    public void AutocorrectDefaultsToTheSiteAndWindowsBehavior()
    {
        Assert.True(Preferences.FreshInstall().Autocorrect);
        Assert.True(JsonSerializer.Deserialize<Preferences>("{}")!.Autocorrect);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void AutocorrectPersistsWithoutAnAppOverrideForWindowsSuggestions(bool allow)
    {
        var saved = JsonSerializer.SerializeToElement(new Preferences { Autocorrect = allow });
        Assert.Equal(allow, saved.GetProperty("autocorrect").GetBoolean());
        Assert.Equal(allow, saved.Deserialize<Preferences>()!.Autocorrect);
        Assert.False(saved.TryGetProperty("inlinePredictions", out _));
    }
}
