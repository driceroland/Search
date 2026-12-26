using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CaptivePortalTests
{
    [Theory]
    [InlineData(NavigationFailure.Timeout, true)]
    [InlineData(NavigationFailure.Certificate, true)]
    [InlineData(NavigationFailure.Refused, true)]
    [InlineData(NavigationFailure.ConnectionLost, true)]
    [InlineData(NavigationFailure.HostNotFound, true)]
    [InlineData(NavigationFailure.Other, false)]
    public void GatewayFailures(NavigationFailure failure, bool expected) =>
        Assert.Equal(expected, CaptivePortal.LooksLikeGateway(failure));

    [Theory]
    [InlineData("google.com", true)]
    [InlineData("Gemini.com", true)]
    [InlineData("router", false)]
    [InlineData("printer.local", false)]
    [InlineData("nas.home.arpa.", false)]
    [InlineData("192.168.1.1", false)]
    [InlineData("2606:4700:4700::1111", false)]
    [InlineData("localhost", false)]
    public void OnlyPublicNamesAreAskedAbout(string host, bool expected) =>
        Assert.Equal(expected, CaptivePortal.MayBeIntercepted(host));

    [Fact]
    public void TheLoginHostKeepsItsOwnCertificateHandling()
    {
        Assert.True(CaptivePortal.IsPortalHost("WWW.MSFTCONNECTTEST.COM."));
        Assert.False(CaptivePortal.MayBeIntercepted(CaptivePortal.LoginPage.IdnHost));
    }

    [Fact]
    public void DismissalLastsUntilConnectivityOrTheNetworkChanges()
    {
        var portal = new CaptivePortal();
        portal.Apply(PortalConnectivity.Constrained, "first");
        Assert.False(portal.IsBehindPortal);
        portal.SetEnabled(true);
        portal.Apply(PortalConnectivity.Local, "first");
        Assert.Null(portal.PortalUrl);
        portal.Apply(PortalConnectivity.Constrained, "first");
        Assert.Equal(CaptivePortal.LoginPage, portal.PortalUrl);
        portal.Dismiss();
        portal.Apply(PortalConnectivity.Unknown);
        portal.Apply(PortalConnectivity.Constrained, "first");
        Assert.True(portal.IsBehindPortal);
        Assert.Null(portal.PortalUrl);

        portal.Apply(PortalConnectivity.Constrained, "second");
        Assert.Equal(CaptivePortal.LoginPage, portal.PortalUrl);
        portal.Dismiss();
        portal.Apply(PortalConnectivity.Internet, "second");
        Assert.False(portal.IsBehindPortal);
        portal.Apply(PortalConnectivity.Constrained, "second");
        Assert.Equal(CaptivePortal.LoginPage, portal.PortalUrl);
        portal.Apply(PortalConnectivity.Offline);
        Assert.Null(portal.PortalUrl);

        portal.Apply(PortalConnectivity.Constrained, "second");
        portal.SetEnabled(false);
        Assert.False(portal.IsBehindPortal);
        Assert.Null(portal.PortalUrl);
    }
}
