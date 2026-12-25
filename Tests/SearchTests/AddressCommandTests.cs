using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AddressCommandTests
{
    [Theory]
    [InlineData("  Preferences ", "preferences")]
    [InlineData("private TAB", "private")]
    [InlineData("open blank tab", "blankTab")]
    [InlineData("settings for gmail", null)]
    [InlineData("sett", null)]
    [InlineData("downlaods", null)]
    public void OnlyWholeAliasesRunOnReturn(string typed, string? id) =>
        Assert.Equal(id, AddressCommands.Exact(typed)?.Id);

    [Theory]
    [InlineData("down", "download")]
    [InlineData("dwn", "download")]
    [InlineData("downlaods", "download")]
    [InlineData("do", null)]
    [InlineData("downloads", null)]
    [InlineData("downloads.example.com", null)]
    public void SuggestionsDoNotRunPartialTermsOrTreatAddressesAsCommands(string typed, string? id) =>
        Assert.Equal(id, AddressCommands.Near(typed)?.Id);

    [Fact]
    public void MenuAndSettingsMatchesUseWordPrefixesInEitherOrder()
    {
        Assert.True(AddressCommands.MatchesMenuTitle("el hide", "Hide an element"));
        Assert.True(AddressCommands.MatchesMenuTitle("appear", "Appearance Settings"));
        Assert.False(AddressCommands.MatchesMenuTitle("appear.example", "Appearance Settings"));
    }
}
