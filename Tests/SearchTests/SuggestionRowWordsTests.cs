using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SuggestionRowWordsTests
{
    [Theory]
    [InlineData("  Budget 2027 ", "docs.google.com/document/d/1abc/edit", "Budget 2027", "docs.google.com/document/d/1abc/edit")]
    [InlineData("Example", "www.example.com/a", "Example", "example.com/a")]
    [InlineData("", "example.com", "example.com", "")]
    [InlineData("  ", "example.com", "example.com", "")]
    [InlineData("Example.com", "example.com/", "example.com/", "")]
    [InlineData("A different title", "www2.example.com", "A different title", "www2.example.com")]
    public void PlacesLeadWithTheirTitles(string title, string key, string lead, string detail)
    {
        Assert.Equal((lead, detail), Omnibox.PlaceWords(title, key));
    }

    [Theory]
    [InlineData(1200, 900, 560, 395, 216)]
    [InlineData(400, 460, 372, 175, 110.4)]
    public void FloatingFieldUsesReleaseGeometry(double width, double height, double fieldWidth, double top, double high)
    {
        Assert.Equal(fieldWidth, Omnibox.Width(width));
        Assert.Equal(top, Omnibox.FieldTop(height, false));
        Assert.Equal(high, Omnibox.FieldTop(height, true), 8);
        Assert.Equal(8, Omnibox.SuggestionGap);
    }

    [Fact]
    public void WindowCenteringKeepsTheFieldClearOfTheSidebar()
    {
        Assert.True(Omnibox.ClearsColumn(1200, 306));
        Assert.False(Omnibox.ClearsColumn(1200, 307));
        Assert.False(Omnibox.ClearsColumn(500, 35));
        Assert.True(Omnibox.ClearsColumn(500, 0));
    }

    [Theory]
    [InlineData(1200, 240, 960, 560, -120)]
    [InlineData(1200, 0, 960, 560, 120)]
    [InlineData(1000, 240, 760, 560, 0)]
    [InlineData(1200, 240, 960, 700, 0)]
    public void BlankFieldOnlyCentresOnTheWindowWhenItStillFitsItsPane(
        double window, double paneLeft, double paneWidth, double fieldWidth, double offset)
    {
        Assert.Equal(offset, Omnibox.WindowCentreOffset(window, paneLeft, paneWidth, fieldWidth));
    }
}
