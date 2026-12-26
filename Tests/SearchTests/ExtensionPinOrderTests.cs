using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ExtensionPinOrderTests
{
    [Theory]
    [InlineData(28)]
    [InlineData(33)]
    public void ButtonsAndTilesDistinguishDragsFromClicks(int pitch)
    {
        var drag = new ExtensionPinDrag();
        string[] ids = ["a", "b", "c"];
        var pressed = new List<string>();
        var third = 2 * pitch + 13;
        drag.Begin(third, 13);
        for (var x = third - 4; x >= 6; x -= 4) Assert.True(drag.Travel(x, 13));
        if (drag.End()) ids = ExtensionPins.Moving(ids[2], 0, ids, ids);
        else pressed.Add(ids[2]);
        Assert.Equal(["c", "a", "b"], ids);
        Assert.Empty(pressed);

        var second = pitch + 13;
        drag.Begin(second, 13);
        Assert.False(drag.Travel(second + 3, 13));
        Assert.True(drag.Travel(second + 6, 13));
        Assert.True(drag.Travel(second + 9, 13));
        if (!drag.End()) pressed.Add(ids[1]);
        Assert.Empty(pressed);
        drag.Begin(13, 13);
        if (!drag.End()) pressed.Add(ids[0]);
        Assert.Equal(["c"], pressed);
        Assert.Equal(["c", "a", "b"], ids);
    }

    [Fact]
    public void DisabledPinsKeepTheirPlacesWhenTheProfileIsSaved()
    {
        var profile = new Library();
        foreach (var id in new[] { "a", "off", "b", "c" })
        {
            profile.ExtensionPages.Add(id, new ExtensionEntry(id, null, null, null) { Enabled = id != "off" });
            profile.PinExtension(id, true);
        }
        var all = profile.PinnedExtensionIds();
        var shown = all.Where(id => profile.ExtensionPages[id].Enabled).ToArray();
        profile.ExtensionPinOrder = ExtensionPins.Moving("c", 0, shown, all);
        var saved = System.Text.Json.JsonSerializer.Serialize(profile);
        var restored = System.Text.Json.JsonSerializer.Deserialize<Library>(saved)!;
        Assert.Equal(["c", "off", "a", "b"], restored.PinnedExtensionIds());
        restored.PinExtension("a", false);
        restored.PinExtension("a", true);
        Assert.Equal(["c", "off", "b", "a"], restored.PinnedExtensionIds());
        restored.ForgetExtension("off");
        Assert.Equal(["c", "b", "a"], restored.ExtensionPinOrder);
    }
}
