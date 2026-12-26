using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CurtainTests : IDisposable
{
    private const string Host = "example.test";
    private readonly string folder = Path.Combine(Path.GetTempPath(), "curtain-" + Guid.NewGuid().ToString("N"));
    public void Dispose()
    {
        if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
    }

    [Fact]
    public void HidingShapesIsOptInAndRoundTrips()
    {
        Assert.False(new Preferences().HidingShapes);
        var store = new Store(folder);
        store.Write("prefs", new Preferences { HidingShapes = true });
        Assert.True(store.Read("prefs", () => new Preferences()).HidingShapes);
        Assert.Contains("\"hiding.shapes\": true", File.ReadAllText(Path.Combine(folder, "prefs.json")));
    }

    [Fact]
    public void SavesPerHostAndPreviewsWithoutRestoring()
    {
        var store = new Store(folder);
        var curtain = new Curtain(store);
        var card = new Veil("#card", "Card", "40×30 · top right", 123);
        var consent = new Veil("#consent", "Privacy", Date: 456);
        Assert.True(curtain.Hide(card, "www.Example.test"));
        Assert.False(curtain.Hide(card with { Label = "Other name" }, Host));
        Assert.True(curtain.Hide(consent, Host));
        Assert.True(curtain.Hide(card, "other.test"));
        Assert.Equal(card.Rule, curtain.Css(Host, without: consent.Selector));
        Assert.Equal(2, curtain.Veils(Host).Count);
        curtain.Write(store);
        Assert.False(curtain.Dirty);
        var restored = new Curtain(store);
        Assert.False(restored.Dirty);
        Assert.Equal([card, consent], restored.Veils(Host));
        Assert.Equal(consent, restored.Undo(Host));
        restored.Restore(Host);
        Assert.Empty(restored.Veils(Host));
        Assert.Null(restored.Undo(Host));
        restored.Write(store);
        Assert.Equal("other.test", Assert.Single(new Curtain(store).Sheets(new Library())).Key);
    }

    [Fact]
    public void TheLegacyFileKeepsItsSelectorsWhileNewShapesUseTheReleaseKeys()
    {
        Directory.CreateDirectory(folder);
        var path = Path.Combine(folder, "hidden.json");
        File.WriteAllText(path, """
            {"example.test":[{"selector":"#box","label":"Box","date":-1.5},
            {"selector":"#title","label":"Moved · News","date":42,"shape":{"dx":30,"dy":-4}}]}
            """);
        var store = new Store(folder);
        var curtain = new Curtain(store);
        Assert.Equal(-1.5, curtain.Veils(Host)[0].Date);
        Assert.Equal(new VeilShape(Dx: 30, Dy: -4), curtain.Veils(Host)[1].Shape);
        Assert.True(curtain.Shape(new Veil("#title", "News", Shape: new(Width: 120)), Host));
        curtain.Write(store);
        using var file = JsonDocument.Parse(File.ReadAllText(path));
        var entry = file.RootElement.GetProperty(Host)[1];
        Assert.Equal("Moved and resized · News", entry.GetProperty("label").GetString());
        Assert.Equal(120, entry.GetProperty("shape").GetProperty("width").GetDouble());
        Assert.Equal(30, entry.GetProperty("shape").GetProperty("dx").GetDouble());
        Assert.False(entry.TryGetProperty("Target", out _));
    }

    [Fact]
    public void MovingAndResizingMergeWithTheNewestChangeLast()
    {
        var curtain = new Curtain();
        var box = new Veil("#box", "Contents", Shape: new(Dx: 60, Dy: -30));
        var banner = new Veil("#consent", "Consent");
        Assert.True(curtain.Shape(box, Host));
        Assert.True(curtain.Hide(banner, Host));
        Assert.False(curtain.Hide(box with { Shape = null }, Host));
        Assert.False(curtain.Shape(banner with { Shape = box.Shape }, Host));
        Assert.True(curtain.Shape(box with { Shape = new(Width: 160) }, Host));
        Assert.True(curtain.Shape(box with { Shape = new(Height: 40) }, Host));
        Assert.Equal(2, curtain.Veils(Host).Count);
        var undone = curtain.Undo(Host);
        Assert.Equal("Moved and resized · Contents", undone?.Label);
        Assert.Equal(new VeilShape(160, 40, 60, -30), undone?.Shape);
        Assert.Equal(banner, Assert.Single(curtain.Veils(Host)));
    }

    [Fact]
    public void TheGuardFollowsTheReleaseIdentifierAndCannotEndItsCommentEarly()
    {
        var product = new Veil("div.card:nth-of-type(1)", "Books", Print: "div\n\nBooks", Family: "div.card");
        Assert.Equal("valtxg6", product.Key);
        Assert.Equal("[data-office-veiled~=\"valtxg6\"]", product.Target);
        Assert.EndsWith(Curtain.Rule(product.Target), product.Rule);
        var adverse = product with { Print = "div\n\n*/ #other { display:none } /*" };
        var rule = adverse.Rule;
        Assert.Equal(rule.IndexOf("*/\n", StringComparison.Ordinal), rule.IndexOf("*/", StringComparison.Ordinal));
        using var guard = JsonDocument.Parse(rule["/*office-guard ".Length..rule.IndexOf("*/", StringComparison.Ordinal)]);
        Assert.Equal(adverse.Print, guard.RootElement.GetProperty("p").GetString());
        Assert.Equal(product.Family, guard.RootElement.GetProperty("f").GetString());
    }

    [Fact]
    public void StrongRulesChangeOnlyTheDimensionsPicked()
    {
        Assert.Equal(":is(#banner):not(#office-veiled):not(#office-veiled):not(#office-veiled) { display: none !important; }",
            Curtain.Rule("#banner"));
        var moved = Curtain.ShapeRule("#box", new(Dy: -24.5));
        Assert.Contains("translate: 0px -25px !important;", moved);
        Assert.DoesNotContain("box-sizing", moved);
        var resized = Curtain.ShapeRule("#box", new(Width: 10.5));
        Assert.Contains("width: 11px !important; max-width: none !important; min-width: 0 !important; flex: none !important;", resized);
        Assert.DoesNotContain("height", resized);
        Assert.DoesNotContain("translate", resized);
    }

    [Fact]
    public void LegacyProfileSelectorsStayInTheirOwnProfile()
    {
        var one = new Library();
        var two = new Library();
        one.Sites["www.example.test"] = new SitePreferences { Hidden = ["#original"] };
        two.Sites[Host] = new SitePreferences { Hidden = ["#second"] };
        var curtain = new Curtain();
        curtain.Hide(new Veil("#new", "New"), Host);
        Assert.Contains("#original", curtain.Sheets(one)[Host]);
        Assert.DoesNotContain("#original", curtain.Sheets(two)[Host]);
        Assert.Equal("#new", curtain.Undo(Host, one)?.Selector);
        Assert.Equal("#original", curtain.Undo(Host, one)?.Selector);
        Assert.Empty(curtain.Sheets(one));
        Assert.Equal("#second", Assert.Single(curtain.Veils(Host, two)).Selector);
    }

    [Fact]
    public void RejectedSelectionsDoNotOverwriteHiddenData()
    {
        var curtain = new Curtain();
        Assert.False(curtain.Hide(new Veil("body{} .ad", "Malformed"), Host));
        Assert.False(curtain.Hide(new Veil("body/*", "Malformed"), Host));
        Assert.False(curtain.Shape(new Veil("#box", "Box", Shape: new(Width: double.NaN)), Host));
        Assert.False(curtain.Shape(new Veil("#box", "Box", Shape: new()), Host));
        Assert.False(curtain.Dirty);
        Assert.Empty(curtain.Veils(Host));
    }
}
