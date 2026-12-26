using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LittleLinksDefaultTests
{
    [Fact]
    public void FreshInstallsUseSmallWindowsAndExistingProfilesKeepTabs()
    {
        Assert.True(Preferences.FreshInstall().OpenLinksInLittle);
        Assert.False(System.Text.Json.JsonSerializer.Deserialize<Preferences>("{}")!.OpenLinksInLittle);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void SavingPreferencesKeepsTheExplicitChoice(bool enabled)
    {
        var prefs = Preferences.FreshInstall();
        prefs.OpenLinksInLittle = enabled;
        var json = System.Text.Json.JsonSerializer.Serialize(prefs);
        Assert.Equal(enabled, System.Text.Json.JsonSerializer.Deserialize<Preferences>(json)!.OpenLinksInLittle);
    }
}
