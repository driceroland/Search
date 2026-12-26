using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DeveloperLiteTests
{
    [Fact]
    public void PresetRotationUsesCssPixelsAndFitsWithoutUpscaling()
    {
        var preset = Assert.Single(LiteDevice.Presets, device => device.Name == "iPhone 16");
        var device = new LiteEmulation(Device: preset, Width: 50, Height: 50);
        Assert.Equal((393, 852), device.Viewport);
        Assert.Equal(3, device.EffectivePixelRatio);
        Assert.Equal(.5, device.Fit(500, 426));
        Assert.Equal(1, device.Fit(1000, 1000));
        Assert.Equal((852, 393), (device with { Landscape = true }).Viewport);
    }

    [Fact]
    public void ResponsiveDimensionsAndPixelRatioStayInRange()
    {
        var device = new LiteEmulation(Width: -10, Height: 10_000, PixelRatio: double.PositiveInfinity);
        Assert.Equal((50, 4096), device.Viewport);
        Assert.Equal(1, device.EffectivePixelRatio);
        Assert.Equal(4, (device with { PixelRatio = 9 }).EffectivePixelRatio);
        Assert.Equal(1, device.Fit(double.NaN, 900));
    }

    [Fact]
    public void SectionsScoreOnlyAvailableChecksAndRespectSelection()
    {
        using var sample = JsonDocument.Parse("""
            { "checks": { "html-lang": true, "image-alt": false, "input-label": null, "title": true }, "limited": true }
            """);
        var report = LiteLighthouse.Read(sample.RootElement, new HashSet<LiteAuditCategory> { LiteAuditCategory.Accessibility }, false);
        Assert.NotNull(report);
        Assert.True(report.ElementLimitReached);
        var section = Assert.Single(report.Sections);
        Assert.Equal(.5, section.Score);
        Assert.Equal(0, section.Checks.Single(check => check.Id == "image-alt").Score);
        Assert.Null(section.Checks.Single(check => check.Id == "input-label").Score);
        Assert.DoesNotContain(section.Checks, check => check.Id == "title");
    }

    [Fact]
    public void MetricScoresUseFormFactorAndRejectMalformedOrUnboundedValues()
    {
        using var sample = JsonDocument.Parse("""{ "checks": { "fcp": 3000, "lcp": "secret", "cls": -1, "dom": 1e100 } }""");
        var selection = new HashSet<LiteAuditCategory> { LiteAuditCategory.Performance, LiteAuditCategory.Seo };
        var mobile = LiteLighthouse.Read(sample.RootElement, selection, true)!;
        var desktop = LiteLighthouse.Read(sample.RootElement, selection, false)!;
        Assert.Equal(.5, mobile.Sections[0].Score!.Value, 5);
        Assert.True(desktop.Sections[0].Score < mobile.Sections[0].Score);
        Assert.All(mobile.Sections[0].Checks.Where(check => check.Id != "fcp"), check => Assert.Null(check.Score));
        Assert.Null(mobile.Sections[1].Score);
        Assert.DoesNotContain("secret", JsonSerializer.Serialize(mobile));
        Assert.Null(LiteLighthouse.Read(sample.RootElement.GetProperty("checks"), selection, false));
    }
}
