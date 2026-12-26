using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CaptureGeometryTests
{
    private static readonly CaptureMetrics Document = new(1200, 5000);

    [Fact]
    public void DragKeepsItsSizeAndAddsThePagesScrollOnlyToTheDocumentClip()
    {
        var selection = CaptureRect.Between(310, 220, 10, 20);
        var plan = CaptureGeometry.Plan(CaptureKind.Area, selection, Document with { ScrollY = 800 }, 1, 2)!.Value;
        Assert.Equal(new CaptureRect(10, 20, 300, 200), plan.View);
        Assert.Equal(new CaptureRect(10, 820, 300, 200), plan.Document);
        Assert.Equal(300, plan.OutputWidth);
        Assert.False(plan.Cropped);
    }

    [Fact]
    public void PageZoomMakesEachCssPixelBigger()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Element, new(100, 40, 200, 80), Document, 1.5, 2)!.Value;
        Assert.Equal(new CaptureRect(150, 60, 300, 120), plan.View);
        Assert.Equal(1, plan.ClipScale);
    }

    [Fact]
    public void PinchMovesAndScalesTheVisualViewport()
    {
        var metrics = Document with { OffsetX = 50, OffsetY = 40, Scale = 2 };
        var selection = new CaptureRect(60, 50, 100, 100);
        var plan = CaptureGeometry.Plan(CaptureKind.Area, selection, metrics, 1, 1)!.Value;
        Assert.Equal(new CaptureRect(20, 20, 200, 200), plan.View);
        Assert.Equal(selection, metrics.FromView(plan.View, 1));
        Assert.Equal(2, plan.ClipScale);
    }

    [Fact]
    public void AnElementIsCutToTheDocument()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Element, new(-20, -400, 1300, 700),
            Document with { ScrollY = 100 }, 1, 2)!.Value;
        Assert.Equal(new CaptureRect(0, -100, 1200, 400), plan.View);
        Assert.Equal(new CaptureRect(0, 0, 1200, 400), plan.Document);
    }

    [Fact]
    public void WholePageStartsAtTheTopDespiteScroll()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Page, default, new(1200, 3000, ScrollY: 1234), 1, 2)!.Value;
        Assert.Equal(new CaptureRect(0, -1234, 1200, 3000), plan.View);
        Assert.Equal(new CaptureRect(0, 0, 1200, 3000), plan.Document);
        Assert.False(plan.Cropped);
    }

    [Fact]
    public void WholePageKeepsItsOwnSizeDespitePinch()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Page, default, new(1000, 2000, Scale: 2), 1, 2)!.Value;
        Assert.Equal(new CaptureRect(0, 0, 2000, 4000), plan.View);
        Assert.Equal(1000, plan.OutputWidth);
        Assert.Equal(2000, plan.OutputHeight);
        Assert.Equal(1, plan.ClipScale);
    }

    [Fact]
    public void EndlessPagesKeepOnlyTheTop()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Page, default, new(800, 100_000), 1, 1)!.Value;
        Assert.Equal(CaptureGeometry.Tallest, plan.View.Height);
        Assert.Equal(CaptureGeometry.Tallest, plan.Document.Height);
        Assert.True(plan.Cropped);
    }

    [Fact]
    public void OverBudgetImagesStayWithinThePixelLimit()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Page, default, new(2000, 20_000), 1, 2)!.Value;
        Assert.InRange(plan.OutputWidth * plan.OutputHeight * 4, .99 * CaptureGeometry.PixelBudget, CaptureGeometry.PixelBudget);
        Assert.True(plan.ClipScale < 1);
    }

    [Fact]
    public void WholePageClipsItsHeightBeforeReducingTheScreenScale()
    {
        var plan = CaptureGeometry.Plan(CaptureKind.Page, default, new(4000, 55_000), 1, 2)!.Value;
        Assert.True(plan.Cropped);
        Assert.Equal(30_000, plan.Document.Height);
        Assert.InRange(plan.OutputWidth * plan.OutputHeight * 4, .99 * CaptureGeometry.PixelBudget, CaptureGeometry.PixelBudget);
        Assert.Equal(7.5, plan.OutputHeight / plan.OutputWidth, 6);
    }

    [Fact]
    public void EmptyDocumentFallsBackToTheReportedArea()
    {
        var area = new CaptureRect(20, 200, 300, 240);
        var plan = CaptureGeometry.Plan(CaptureKind.Area, area, new(0, 0), 1, 1)!.Value;
        Assert.Equal(area, plan.Document);
        Assert.Equal(area, plan.View);
    }

    [Fact]
    public void NoCaptureOfAnEmptyOrInvalidArea()
    {
        Assert.Null(CaptureGeometry.Plan(CaptureKind.Page, default, default, 1, 2));
        Assert.Null(CaptureGeometry.Plan(CaptureKind.Element, new(5, 5, 1, 40), Document, 1, 2));
        Assert.Null(CaptureGeometry.Plan(CaptureKind.Area, new(0, -900, 100, 100), Document, 1, 2));
        Assert.Null(CaptureGeometry.Plan(CaptureKind.Area, new(double.NaN, 0, 40, 40), Document, 1, 2));
        Assert.Null(CaptureGeometry.Plan(CaptureKind.Page, default, Document, 0, 2));
        Assert.Null(CaptureGeometry.Plan((CaptureKind)42, default, Document, 1, 2));
    }

    [Fact]
    public void FileNameUsesOnlyLocalTime()
    {
        var date = DateTimeOffset.FromUnixTimeSeconds(1_795_000_000);
        Assert.Equal("Capture 2026-11-18 at 11.06.40.png", CaptureGeometry.FileName(date));
        Assert.Equal("Capture 2026-11-18 at 12.06.40.png", CaptureGeometry.FileName(date.ToOffset(TimeSpan.FromHours(1))));
    }

    [Fact]
    public async Task CopyOnlyNeverConsultsAFileOrDirectory()
    {
        Assert.Null(await CaptureGeometry.Save([1, 2, 3], "\0", DateTimeOffset.UtcNow, copyOnly: true));
    }

    [Fact]
    public void CaptureIsEnabledAndCopyOnlyIsOptIn()
    {
        var prefs = new Preferences();
        Assert.True(prefs.CapturesPages);
        Assert.False(prefs.CopiesCapturesOnly);
        prefs.CopiesCapturesOnly = true;
        prefs.CapturesPages = false;
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.True(restored.CopiesCapturesOnly);
        Assert.False(restored.CapturesPages);
    }
}
