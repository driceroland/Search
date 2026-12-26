using System.Buffers.Binary;
using System.Text;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ImportSidebarTests
{
    [Fact]
    public void ArcImportsFavoritesAndNestedPinnedFoldersInItsProfile()
    {
        const string input = """
            {"sidebar":{"containers":[{"spaces":[{"title":"Work","customInfo":{"iconType":{"icon":"bulb"}},"profile":{"custom":{"_0":{"directoryBasename":"Profile 1"}}},
            "newContainerIDs":[{"pinned":{}},"parent"]}],"topAppsContainerIDs":[{"custom":{"_0":{"directoryBasename":"Profile 1"}}},"top"],
            "items":[{"id":"parent","childrenIds":["folder"]},{"id":"folder","title":"Work folder","data":{"list":{}},"childrenIds":["nested"]},
            {"id":"nested","title":"Nested","data":{"list":{}},"childrenIds":["page"]},
            {"id":"page","title":"Custom","data":{"tab":{"savedTitle":"Page","savedURL":"https://user:password@example.test/pin"}}},
            {"id":"top","childrenIds":["fav"]},{"id":"fav","data":{"tab":{"savedTitle":"Favorite","savedURL":"https://favorite.test/"}}}]}]}}
            """;
        var workspace = Assert.Single(ImportArc.Read(Encoding.UTF8.GetBytes(input)));
        Assert.Equal("Work", workspace.Name);
        Assert.Equal("lightbulb", workspace.Icon);
        Assert.StartsWith("Profile-", workspace.Profile);
        Assert.Equal(2, workspace.Tabs.Count);
        Assert.False(workspace.Tabs[0].PinnedAsRow);
        var pin = workspace.Tabs[1];
        Assert.True(pin.PinnedAsRow);
        Assert.Equal("Custom", pin.Name);
        Assert.Equal("https://example.test/pin", pin.Url);
        var inner = Assert.Single(workspace.Groups, group => group.Id == pin.GroupId);
        Assert.Equal("Nested", inner.Name);
        Assert.Equal("Work folder", Assert.Single(workspace.Groups, group => group.Id == inner.ParentId).Name);
    }

    [Fact]
    public void ZenReadsCompressedSessionWithItsSpacesPinsAndOpenTabs()
    {
        const string json = """
            {"spaces":[{"uuid":"s","name":"Work","icon":"chrome://browser/skin/zen-icons/selectable/game-controller.svg","theme":{"gradientColors":[{"isPrimary":true,"c":[11,22,33]},{"c":"#778899"}]}}],
            "folders":[{"id":"f","name":"Pinned folder"}],
            "tabs":[{"zenWorkspace":"s","pinned":true,"groupId":"f","entries":[{"url":"https://current.test/"}],
            "_zenPinnedInitialState":{"entry":{"url":"https://pin.test/","title":"Pin"}}},
            {"zenWorkspace":"s","index":1,"entries":[{"url":"https://regular.test/","title":"Normal"},{"url":"https://previous.test/"}]},
            {"zenEssential":true,"entries":[{"url":"https://essential.test/"}]},
            {"zenIsGlance":true,"entries":[{"url":"https://peek.test/"}]}]}
            """;
        var workspace = Assert.Single(ImportZen.Read(MozillaLiterals(json)));
        Assert.Equal("gamecontroller", workspace.Icon);
        Assert.Equal("#0B1621, #778899", workspace.Color);
        Assert.Collection(workspace.Tabs,
            tab => { Assert.True(tab.Pinned); Assert.False(tab.PinnedAsRow); Assert.Equal("https://essential.test/", tab.Url); },
            tab => { Assert.True(tab.PinnedAsRow); Assert.Equal("https://pin.test/", tab.Url); },
            tab => { Assert.False(tab.Pinned); Assert.Equal("https://regular.test/", tab.Url); });
        Assert.Equal("Pinned folder", Assert.Single(workspace.Groups).Name);
    }

    [Theory]
    [InlineData("✈️", "Work", "airplane")]
    [InlineData("🎓", "Home", "graduationcap")]
    [InlineData(null, "La maison", "house")]
    [InlineData(null, "Travail des clients", "briefcase")]
    [InlineData(null, "AI research", "sparkles")]
    [InlineData(null, "Coding and design", "paintpalette")]
    public void EmojiAndLocalizedSpaceNamesUseReleaseIcons(string? emoji, string name, string expected) =>
        Assert.Equal(expected, ImportArc.Symbol(emoji, name));

    private static byte[] MozillaLiterals(string json)
    {
        var content = Encoding.UTF8.GetBytes(json);
        using var output = new MemoryStream();
        output.Write("mozLz40\0"u8);
        Span<byte> size = stackalloc byte[4];
        BinaryPrimitives.WriteInt32LittleEndian(size, content.Length);
        output.Write(size);
        output.WriteByte(0xf0);
        var left = content.Length - 15;
        while (left >= 255)
        {
            output.WriteByte(255);
            left -= 255;
        }
        output.WriteByte((byte)left);
        output.Write(content);
        return output.ToArray();
    }
}
