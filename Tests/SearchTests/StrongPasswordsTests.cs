using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class StrongPasswordsTests
{
    [Fact]
    public void ThePreferenceDefaultsOffAndRoundTripsUnderTheExistingKey()
    {
        Assert.False(Preferences.FreshInstall().GeneratesPasswords);
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.GeneratesPasswords);
        var preferences = JsonSerializer.Deserialize<Preferences>("""{"passwords.generate":true}""")!;
        Assert.True(preferences.GeneratesPasswords);
        using var exported = JsonDocument.Parse(JsonSerializer.Serialize(preferences));
        Assert.True(exported.RootElement.GetProperty(StrongPasswords.Key).GetBoolean());
    }

    [Theory]
    [InlineData(true, false, true, "https://signup.example.test/join", true)]
    [InlineData(true, false, true, "https://signup.example.test:8443/join", true)]
    [InlineData(false, false, true, "https://signup.example.test/join", false)]
    [InlineData(true, true, true, "https://signup.example.test/join", false)]
    [InlineData(true, false, false, "https://signup.example.test/join", false)]
    [InlineData(true, false, true, "http://signup.example.test/join", false)]
    [InlineData(true, false, true, "about:blank", false)]
    [InlineData(true, false, true, "/join", false)]
    [InlineData(true, false, true, "https://synthetic-user:synthetic-secret@signup.example.test/join", false)]
    [InlineData(true, false, true, null, false)]
    public void TheOfferRequiresAnEnabledRegularHttpsMainDocument(bool enabled, bool isPrivate, bool mainFrame,
        string? address, bool offered)
    {
        var page = address is null ? null : new Uri(address, UriKind.RelativeOrAbsolute);
        Assert.Equal(offered, StrongPasswords.CanOffer(enabled, isPrivate, mainFrame, page));
    }

    [Fact]
    public void GeneratedPasswordsAlwaysHaveAllFourCharacterClasses()
    {
        for (var index = 0; index < 64; index++)
        {
            var password = StrongPasswords.Generate();
            Assert.Equal(StrongPasswords.Length, password.Length);
            Assert.Contains(password, char.IsAsciiLetterLower);
            Assert.Contains(password, char.IsAsciiLetterUpper);
            Assert.Contains(password, char.IsAsciiDigit);
            Assert.Contains(password, character => "!#$%&*+-=?@^_".Contains(character));
            Assert.All(password, character => Assert.True(
                char.IsAsciiLetterOrDigit(character) || "!#$%&*+-=?@^_".Contains(character)));
        }
    }
}
