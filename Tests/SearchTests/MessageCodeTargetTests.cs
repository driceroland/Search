using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class MessageCodeTargetTests
{
    [Fact]
    public void ThePreferenceDefaultsOffAndRoundTrips()
    {
        Assert.False(Preferences.FreshInstall().OffersMessageCodes);
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.OffersMessageCodes);
        var preferences = JsonSerializer.Deserialize<Preferences>("""{"passwords.messages":true}""")!;
        Assert.True(preferences.OffersMessageCodes);
        Assert.True(JsonSerializer.SerializeToElement(preferences).GetProperty(MessageCodeTarget.Key).GetBoolean());
    }

    [Theory]
    [InlineData(true, false, true, "https://identity.example.test/verify", true)]
    [InlineData(true, false, true, "https://identity.example.test:8443/verify", true)]
    [InlineData(false, false, true, "https://identity.example.test/verify", false)]
    [InlineData(true, true, true, "https://identity.example.test/verify", false)]
    [InlineData(true, false, false, "https://identity.example.test/verify", false)]
    [InlineData(true, false, true, "http://identity.example.test/verify", false)]
    [InlineData(true, false, true, "https://user@identity.example.test/verify", false)]
    [InlineData(true, false, true, "about:blank", false)]
    [InlineData(true, false, true, "/verify", false)]
    [InlineData(true, false, true, null, false)]
    public void OnlyAnEnabledRegularHttpsMainDocumentCanOffer(bool enabled, bool isPrivate, bool mainFrame,
        string? address, bool offered)
    {
        var url = address is null ? null : new Uri(address, UriKind.RelativeOrAbsolute);
        Assert.Equal(offered, MessageCodeTarget.CanOffer(enabled, isPrivate, mainFrame, url));
    }

    [Theory]
    [InlineData(" 074239\r\n", "074239")]
    [InlineData("Your Example verification code is: 074239. Do not share it.", "074239")]
    [InlineData("074239 is your Example OTP. It expires in 10 minutes.", "074239")]
    [InlineData("Example: your sign-in code is 6704.", "6704")]
    [InlineData("Your one-time passcode: 01234567", "01234567")]
    [InlineData("SMS CODE \t: \t857291", "857291")]
    public void ExtractsOnlyAStandaloneSixDigitCodeOrAnExplicitVerificationCode(string text, string expected) =>
        Assert.Equal(expected, MessageCodeTarget.ReadCode(text));

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("2026")]
    [InlineData("20261226")]
    [InlineData("A74239")]
    [InlineData("０７４２３９")]
    [InlineData("Your order number is 074239.")]
    [InlineData("Example: your code is 074239.")]
    [InlineData("Use coupon code 074239.")]
    [InlineData("The postal code is 074239.")]
    [InlineData("Security code: 123")]
    [InlineData("Verification code: 074239 543987")]
    [InlineData("Verification code: 074239 or 174321 is your Example OTP")]
    [InlineData("Verification code: 074239.22")]
    [InlineData("074239.example is your verification code")]
    [InlineData("123.074239 is your verification code")]
    [InlineData("Verification code: 074239/2026")]
    [InlineData("Verification code: 074239-2217")]
    [InlineData("Verification code: 074239ext")]
    [InlineData("Verification code: 074239\u0000more")]
    [InlineData("Verification code: 074239. Details at https://example.test/")]
    [InlineData("Verification code: 074239\n@example.test #074239")]
    public void RejectsUnlabelledTextAmbiguousMessagesAndPartialNumbers(string? text) =>
        Assert.Null(MessageCodeTarget.ReadCode(text));

    [Fact]
    public void RejectsOversizedClipboardText() =>
        Assert.Null(MessageCodeTarget.ReadCode("074239".PadRight(800)));
}
