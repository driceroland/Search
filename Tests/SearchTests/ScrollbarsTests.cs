using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ScrollbarsTests
{
    [Fact]
    public void FreshAndExistingProfilesUseDefaultScrollbars()
    {
        Assert.False(Preferences.FreshInstall().ScrollbarsFade);
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.ScrollbarsFade);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void PreferenceSurvivesPersistence(bool fade)
    {
        var prefs = new Preferences { ScrollbarsFade = fade };
        var stored = JsonSerializer.SerializeToElement(prefs);
        Assert.Equal(fade, stored.GetProperty(Scrollbars.PreferenceKey).GetBoolean());
        Assert.Equal(fade, stored.Deserialize<Preferences>()!.ScrollbarsFade);
    }
}
