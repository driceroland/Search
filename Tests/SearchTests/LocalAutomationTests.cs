using System.Text;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LocalAutomationTests
{
    [Fact]
    public void OptInDefaultsOffAndRoundTrips()
    {
        Assert.False(Preferences.FreshInstall().EnableLocalAutomation);
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.EnableLocalAutomation);
        var saved = JsonSerializer.Serialize(new Preferences { EnableLocalAutomation = true });
        Assert.True(JsonSerializer.Deserialize<Preferences>(saved)!.EnableLocalAutomation);
        Assert.True(JsonDocument.Parse(saved).RootElement.GetProperty("developer.localAutomation").GetBoolean());
    }

    [Fact]
    public void ReadsEveryAllowedStepWithExactFixtureAddresses()
    {
        var plan = Parse("""
            {"steps":[
              {"op":"open","fixture":"first"},
              {"op":"assertTitle","title":"First test page"},
              {"op":"open","fixture":"second"},
              {"op":"wait","ms":200},
              {"op":"back"},
              {"op":"assertUrl","url":"search-test://fixtures/first"},
              {"op":"forward"},
              {"op":"assertUrl","url":"search-test://fixtures/second"}
            ]}
            """);
        Assert.Equal(8, plan.Steps.Count);
        Assert.Equal(200, plan.Steps[3].Milliseconds);
        Assert.Equal(LocalAutomationPlan.Operation.Back, plan.Steps[4].Action);
        Assert.Equal(LocalAutomationPlan.FixtureByName("second"), LocalAutomationPlan.FixtureAt(plan.Steps[^1].Value));
        Assert.Single(Parse("\uFEFF{\"steps\":[{\"op\":\"open\",\"fixture\":\"first\"}]}").Steps);
    }

    [Theory]
    [InlineData("""{"op":"open","fixture":"file:///W:/private"}""")]
    [InlineData("""{"op":"open","fixture":"first","tab":"active"}""")]
    [InlineData("""{"op":"open","url":"https://example.test/"}""")]
    [InlineData("""{"op":"open","fixture":"second","fixture":"first"}""")]
    [InlineData("""{"op":"script","source":"document.title"}""")]
    [InlineData("""{"op":"assertUrl","url":"search-test://fixtures/first?token=x"}""")]
    [InlineData("""{"op":"assertUrl","url":"search-test://fixtures/first#x"}""")]
    [InlineData("""{"op":"assertTitle","title":"\uD800"}""")]
    [InlineData("""{"op":"assertTitle","title":"Test\u202e"}""")]
    [InlineData("""{"op":"wait","ms":5001}""")]
    [InlineData("""{"op":"wait","ms":0}""")]
    [InlineData("""{"op":"wait","ms":3.5}""")]
    [InlineData("""{"op":"back","target":"last"}""")]
    public void RejectsUnsupportedAndAmbiguousSteps(string step)
    {
        var error = Assert.Throws<FormatException>(() =>
            Parse("{\"steps\":[{\"op\":\"open\",\"fixture\":\"first\"}," + step + "]}"));
        Assert.NotEmpty(error.Message);
    }

    [Fact]
    public void RejectsPlansOutsideResourceLimitsAndSchema()
    {
        Assert.Throws<FormatException>(() => Parse("""{"steps":[{"op":"back"}]}"""));
        Assert.Throws<FormatException>(() => Parse("""{"steps":[],"steps":[]}"""));
        Assert.Throws<FormatException>(() => Parse("[" + new string(' ', LocalAutomationPlan.MaxBytes) + "]"));
        const string open = """{"op":"open","fixture":"first"}""";
        const string wait = """{"op":"wait","ms":5000}""";
        Assert.Throws<FormatException>(() => Parse(Plan(Enumerable.Repeat(open, LocalAutomationPlan.MaxSteps + 1))));
        Assert.Throws<FormatException>(() => Parse(Plan(Enumerable.Repeat(wait, 7).Prepend(open))));
        Assert.Equal(7, Parse(Plan(Enumerable.Repeat(wait, 6).Prepend(open))).Steps.Count);

        static string Plan(IEnumerable<string> steps) => "{\"steps\":[" + string.Join(",", steps) + "]}";
    }

    private static LocalAutomationPlan Parse(string json) => LocalAutomationPlan.Parse(Encoding.UTF8.GetBytes(json));
}
