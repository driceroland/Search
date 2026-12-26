using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("developer.localAutomation")] public bool EnableLocalAutomation { get; set; }
}

public sealed class LocalAutomationPlan
{
    public const int MaxBytes = 16 * 1024;
    public const int MaxSteps = 40;
    public const int MaxWaitMilliseconds = 5_000;
    public const int MaxTotalWaitMilliseconds = 30_000;
    public const string Scheme = "search-test";

    public sealed record Fixture(string Name, string Url, string Title);

    private static readonly Fixture First = new("first", Scheme + "://fixtures/first", "First test page");
    private static readonly Fixture Second = new("second", Scheme + "://fixtures/second", "Second test page");

    public static Fixture? FixtureByName(string name) => name switch
    {
        "first" => First,
        "second" => Second,
        _ => null
    };

    public static Fixture? FixtureAt(string url) => url == First.Url ? First : url == Second.Url ? Second : null;

    public enum Operation { Open, AssertTitle, AssertUrl, Wait, Back, Forward }

    public sealed record Step(Operation Action, string Value = "", int Milliseconds = 0)
    {
        public string Description => Action switch
        {
            Operation.Open => $"Open fixture: {Value}",
            Operation.AssertTitle => $"Assert title: \"{Value}\"",
            Operation.AssertUrl => $"Assert URL: {Value}",
            Operation.Wait => $"Wait {Milliseconds} ms",
            Operation.Back => "Go back",
            Operation.Forward => "Go forward",
            _ => throw new InvalidOperationException()
        };
    }

    public IReadOnlyList<Step> Steps { get; }

    private LocalAutomationPlan(Step[] steps) => Steps = Array.AsReadOnly(steps);

    public static LocalAutomationPlan Parse(ReadOnlyMemory<byte> utf8)
    {
        if (utf8.Length > MaxBytes) throw new FormatException("The plan must be 16 KB or smaller.");
        if (utf8.Span.StartsWith(new byte[] { 0xEF, 0xBB, 0xBF })) utf8 = utf8[3..];

        JsonDocument document;
        try { document = JsonDocument.Parse(utf8, new JsonDocumentOptions { MaxDepth = 5 }); }
        catch (JsonException) { throw new FormatException("Choose a valid UTF-8 JSON plan."); }

        using (document)
        {
            var root = document.RootElement;
            if (!HasFields(root, 1) || !root.TryGetProperty("steps", out var steps) || steps.ValueKind != JsonValueKind.Array)
                throw new FormatException("The plan must be a JSON object containing only a steps array.");
            if (steps.GetArrayLength() is 0 or > MaxSteps)
                throw new FormatException($"The plan must have 1 to {MaxSteps} steps.");

            var parsed = new Step[steps.GetArrayLength()];
            var totalWait = 0;
            var index = 0;
            foreach (var item in steps.EnumerateArray())
            {
                var step = ParseStep(item, index + 1);
                totalWait += step.Milliseconds;
                parsed[index++] = step;
            }
            if (parsed[0].Action != Operation.Open) throw new FormatException("The first step must open a fixture.");
            if (totalWait > MaxTotalWaitMilliseconds)
                throw new FormatException($"The combined wait time must be {MaxTotalWaitMilliseconds} ms or less.");
            return new LocalAutomationPlan(parsed);
        }
    }

    private static Step ParseStep(JsonElement item, int number)
    {
        var op = item.ValueKind == JsonValueKind.Object ? ReadString(item, "op") : null;
        if (HasFields(item, 1))
        {
            if (op == "back") return new Step(Operation.Back);
            if (op == "forward") return new Step(Operation.Forward);
        }
        if (HasFields(item, 2))
        {
            if (op == "open" && ReadString(item, "fixture") is { } fixture && FixtureByName(fixture) is not null)
                return new Step(Operation.Open, fixture);
            if (op == "assertTitle" && ReadString(item, "title") is { Length: > 0 and <= 100 } title &&
                title.All(character => character is >= ' ' and <= '~'))
                return new Step(Operation.AssertTitle, title);
            if (op == "assertUrl" && ReadString(item, "url") is { } url && FixtureAt(url) is not null)
                return new Step(Operation.AssertUrl, url);
            if (op == "wait" && item.TryGetProperty("ms", out var time) && time.ValueKind == JsonValueKind.Number &&
                time.TryGetInt32(out var ms) && ms is >= 1 and <= MaxWaitMilliseconds)
                return new Step(Operation.Wait, Milliseconds: ms);
        }
        throw new FormatException($"Step {number} is invalid. Use open, assertTitle, assertUrl, wait, back or forward with its supported fields.");
    }

    private static bool HasFields(JsonElement item, int count) =>
        item.ValueKind == JsonValueKind.Object && item.EnumerateObject().Count() == count;

    private static string? ReadString(JsonElement item, string field)
    {
        if (!item.TryGetProperty(field, out var value) || value.ValueKind != JsonValueKind.String) return null;
        try { return value.GetString(); }
        catch (InvalidOperationException) { throw new FormatException("Choose a valid UTF-8 JSON plan."); }
    }
}
