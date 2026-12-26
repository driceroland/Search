using System.Globalization;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DownloadLifecycleRulesTests
{
    private const string Source = "https://files.example.test/archive.zip?v=2";

    [Theory]
    [InlineData("GET", "GET")]
    [InlineData("head", "HEAD")]
    public void RetryUsesAnObservedBodylessRequest(string method, string expected)
    {
        var request = DownloadRequest.ForRetry(Source, method, hasBody: false);
        Assert.NotNull(request);
        Assert.Equal(expected, request.Method);
        Assert.Equal(Source, request.Address.AbsoluteUri);
    }

    [Theory]
    [InlineData(Source, "GET", true)]
    [InlineData(Source, "HEAD", true)]
    [InlineData(Source, "POST", false)]
    [InlineData(Source, "PUT", true)]
    [InlineData(Source, null, false)]
    [InlineData("data:text/plain,abc", "GET", false)]
    [InlineData("blob:https://files.example.test/1234", "GET", false)]
    [InlineData("file:///W:/example/test.txt", "GET", false)]
    [InlineData("https://name:secret@example.test/a", "GET", false)]
    public void RetryNeverReplaysFormsUnknownMethodsOrOpaqueSources(string source, string? method, bool hasBody) =>
        Assert.Null(DownloadRequest.ForRetry(source, method, hasBody));

    [Fact]
    public void OnlyAnActiveOrPausedTransferCanBlockARepeat()
    {
        var original = new Download("archive.zip", Source, "archive.zip", "Completed");
        var paused = original with { Status = "Paused" };
        var failed = original with { Status = "Failed" };
        var canceled = original with { Status = "Canceled" };
        Assert.Same(paused, Loot.Duplicate(Source, [failed, canceled, paused], [original], _ => true));
        Assert.Same(original, Loot.Duplicate(Source, [failed, canceled], [original], _ => true));
        Assert.Null(Loot.Duplicate(Source, [failed, canceled, paused with { Url = "" }], [original], _ => false));
    }

    [Fact]
    public void ProgressIsWeightedByBytesAndUnknownTotalsStayIndeterminate()
    {
        Assert.Null(DownloadMeter.Fraction([]));
        Assert.Null(DownloadMeter.Fraction([(30, 60), (20, null)]));
        Assert.Null(DownloadMeter.Fraction([(30, 60), (20, 0)]));
        Assert.Equal(.1, DownloadMeter.Fraction([(100, 100), (0, 900)]));
        Assert.Equal(.33, DownloadMeter.Fraction([(1, 3)]));
        Assert.Equal(.13, DownloadMeter.Fraction([(1, 8)]));
        Assert.Equal(.5, DownloadMeter.Fraction([(-40, 100), (200, 100)]));
    }

    [Fact]
    public void HalfSecondSamplesStallsAndResumeDoNotCarryOldSpeed()
    {
        var meter = new DownloadMeter();
        meter.Reset(10_000, 20);
        meter.Update(11_000, 20.25);
        Assert.Null(meter.Speed(20.25));
        meter.Update(12_000, 20.5);
        Assert.Equal(4_000, meter.BytesPerSecond);
        Assert.Equal("4 KB/s", meter.Speed(20.5));
        meter.Update(12_000, 29);
        Assert.False(meter.Stalled(30.49));
        Assert.True(meter.Stalled(30.5));
        Assert.Null(meter.Speed(30.5));
        meter.Update(12_001, 30.75);
        Assert.False(meter.Stalled(30.75));
        Assert.Null(meter.Speed(30.75));
        meter.Reset(12_000, 31);
        Assert.Null(meter.Speed(31));
        meter.Update(1_012_000, 31.5);
        Assert.Equal("2 MB/s", meter.Speed(31.5));
        meter.Update(0, 32);
        Assert.Null(meter.Speed(32));
        Assert.False(meter.Stalled(32));
        meter.Update(1, 33);
        Assert.Equal("<" + .1.ToString("0.#", CultureInfo.CurrentCulture) + " KB/s", meter.Speed(33));
    }

    [Theory]
    [InlineData(false, false)]
    [InlineData(false, true)]
    [InlineData(true, false)]
    [InlineData(true, true)]
    public void DoorPulseRespectsReducedMotionWithoutZeroDuration(bool reduced, bool light)
    {
        var pulse = DownloadMeter.Pulse(reduced, light);
        Assert.Equal(reduced ? 1 : 1.35, pulse.Peak);
        Assert.True(pulse.Up > 0 && pulse.Down > 0);
        Assert.Equal(light ? .16 : .30, pulse.Up + pulse.Down, precision: 3);
    }

    [Fact]
    public void RetrySkipsPartialFilesExistingFilesAndOtherReservations()
    {
        var folder = Directory.CreateTempSubdirectory("search-transfer-").FullName;
        var partial = Path.Combine(folder, "archive.zip.crdownload");
        var other = Path.Combine(folder, "archive (1).zip");
        try
        {
            File.WriteAllText(partial, "partial");
            File.WriteAllText(other, "original");
            var reserved = Path.Combine(folder, "archive (2).zip");
            Assert.Equal(Path.Combine(folder, "archive (3).zip"), Loot.AvailablePath(folder, "archive.zip", path => path == reserved));
            Assert.Equal("partial", File.ReadAllText(partial));
            Assert.Equal("original", File.ReadAllText(other));
        }
        finally
        {
            File.Delete(partial);
            File.Delete(other);
            Directory.Delete(folder);
        }
    }
}
