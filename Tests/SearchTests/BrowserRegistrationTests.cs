using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BrowserRegistrationTests
{
    private const string Program = @"W:\Test Programs\Search\Search.exe";

    [Fact]
    public void BrowserPlanAdvertisesWebLinksAndDocumentsOnly()
    {
        var entries = BrowserRegistration.Plan(Program, includeMail: false);
        var associations = entries.Where(entry => entry.Key.EndsWith("Associations", StringComparison.Ordinal))
            .ToDictionary(entry => entry.Name, entry => entry.Value);
        Assert.Equal([".htm", ".html", "http", "https"], associations.Keys.Order(StringComparer.Ordinal));
        Assert.Equal(BrowserRegistration.Protocol, associations["http"]);
        Assert.Equal(BrowserRegistration.Document, associations[".html"]);
        Assert.DoesNotContain(entries, entry => entry.Key.Contains("UserChoice") || entry.Name == "mailto");
        Assert.All(entries, entry => Assert.StartsWith(@"Software\", entry.Key));
        var app = Assert.Single(entries, entry => entry.Key == @"Software\RegisteredApplications");
        Assert.Equal(BrowserRegistration.ApplicationName, app.Name);
        Assert.Contains(entries, e => e.Key == app.Value && e.Name == "ApplicationName");
        Assert.Equal("ms-settings:defaultapps?registeredAppUser=Search%20Browser", BrowserRegistration.SettingsUri);
    }

    [Fact]
    public void OnlyTheEmailActionAddsMailtoAndItNeverSetsTheDefaultDirectly()
    {
        var entries = BrowserRegistration.Plan(Program, includeMail: true);
        var protocol = Assert.Single(entries, entry => entry.Name == "mailto");
        Assert.Equal(BrowserRegistration.MailProtocol, protocol.Value);
        Assert.Contains(entries, e => e.Key == @"Software\Classes\" + protocol.Value && e.Name == "URL Protocol");
        var commands = entries.Where(e => e.Key.StartsWith(@"Software\Classes\", StringComparison.Ordinal) &&
            e.Key.EndsWith(@"\shell\open\command", StringComparison.Ordinal)).ToArray();
        Assert.Equal(3, commands.Length);
        Assert.All(commands, command => Assert.Equal($"\"{Program}\" --open-url \"%1\"", command.Value));
        Assert.DoesNotContain(entries, entry => entry.Key.Contains("UserChoice") || entry.Key == @"Software\Classes\mailto");
    }

    [Fact]
    public void ProtocolLaunchAcceptsOnlyOneSupportedTarget()
    {
        const string mail = "MAILTO:one@example.test,two@example.test?subject=Hello%20there";
        var flag = BrowserRegistration.LaunchSwitch;
        Assert.Equal(mail, BrowserRegistration.LaunchTarget([flag, mail]));
        Assert.Equal("https://example.test/", BrowserRegistration.LaunchTarget([flag, "https://example.test"]));
        Assert.Null(BrowserRegistration.LaunchTarget([flag, "javascript:alert(1)"]));
        Assert.Null(BrowserRegistration.LaunchTarget([flag, "--data-dir"]));
        Assert.Null(BrowserRegistration.LaunchTarget([flag, mail, "--smoke-test"]));
        Assert.Null(BrowserRegistration.LaunchTarget([flag, mail + "\r\n--data-dir"]));
        Assert.Null(BrowserRegistration.LaunchTarget(["--smoke-test", mail]));
        Assert.Null(BrowserRegistration.LaunchTarget([flag]));
    }

    [Fact]
    public void HandlerChecksRecogniseOtherSearchCopiesAndRequireBothWebSchemes()
    {
        Assert.True(BrowserRegistration.HandlesWeb("SearchBrowser.URL", "searchbrowser.url"));
        Assert.False(BrowserRegistration.HandlesWeb("SearchBrowser.URL", "AnotherWebApp"));
        Assert.True(BrowserRegistration.HandlesMail("SearchBrowser.Mailto", null));
        Assert.True(BrowserRegistration.HandlesMail("OtherId", @"W:\Other Build\Search.exe"));
        Assert.False(BrowserRegistration.HandlesMail("ExampleMail", @"W:\Other Build\Mail.exe"));
        Assert.False(BrowserRegistration.HandlesMail(null, null));
    }

    [Theory]
    [InlineData("Search.exe")]
    [InlineData(@"W:\runtime\dotnet.exe")]
    [InlineData("W:\\bad\"path\\Search.exe")]
    [InlineData(@"\\server\share\Search.exe")]
    public void NonAppOrNonLocalLaunchPathsCannotBeRegistered(string candidate) =>
        Assert.Throws<InvalidOperationException>(() => BrowserRegistration.Plan(candidate, includeMail: true));
}
