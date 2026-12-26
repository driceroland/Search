using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TranslateTests
{
    [Fact]
    public void SentenceMarksPreserveInlineSpacing()
    {
        Assert.Equal("Visit [1]the museum [2]today.", TranslationBatch.Join(["Visit", "the museum", "today."], [false, true, true]));
        Assert.Equal("un[1]deux", TranslationBatch.Join(["un", "deux"], [false, false]));
        Assert.Equal("seul", TranslationBatch.Join(["seul"], [false]));
        Assert.Null(TranslationBatch.Join(["See note", "[3]", "below"], [false, true, true]));
        Assert.Null(TranslationBatch.Join(["Paris[12] is", "big"], [false, true]));
        Assert.Equal("Paris [a]", TranslationBatch.Join(["Paris [a]"], [false]));
    }

    [Fact]
    public void MarksReturnEachPieceAndAllowEmptyFixedSlots()
    {
        Assert.Equal(["Visitez", "le musée", "aujourd'hui."], Assert.IsType<string[]>(TranslationBatch.Split("Visitez [1]le musée [2]aujourd'hui.", 3)));
        Assert.Equal(["a", "", "c"], Assert.IsType<string[]>(TranslationBatch.Split("a[1][2]c", 3)));
        Assert.Equal(["seul"], Assert.IsType<string[]>(TranslationBatch.Split("seul", 1)));
    }

    [Theory]
    [InlineData("Visitez le musée [2]aujourd'hui.")]
    [InlineData("Visitez [2]le musée [1]aujourd'hui.")]
    [InlineData("Visitez [1]le [1]musée [2]aujourd'hui.")]
    [InlineData("[1]a[2]b[3]c")]
    public void BrokenMarksRequireFallback(string text) => Assert.Null(TranslationBatch.Split(text, 3));

    [Fact]
    public async Task JoinedBatchesCacheRepeatedTextAndKeepFixedParts()
    {
        var batch = new TranslationBatch();
        var calls = new List<string[]>();
        var unit = new TranslationUnit(1, ["Le", "Louvre", "est à", "Paris", "."],
            [false, true, true, true, false], [false, true, false, false, true]);
        var translated = await batch.Translate("fr", [unit, unit with { Id = 2 }], Translate, TestContextToken);
        Assert.Equal("Le Louvre est à Paris.", unit.Plain);
        Assert.Equal(["[fr→en] Le", "Louvre", "est à", "Paris", "."], translated[1]);
        Assert.Equal(translated[1], translated[2]);
        await batch.Translate("fr", [unit], Translate, TestContextToken);
        Assert.Equal(["Le [1]Louvre [2]est à [3]Paris[4]."], Assert.Single(calls));
        await batch.Translate("de", [unit], Translate, TestContextToken);
        Assert.Equal(2, calls.Count);

        Task<string[]> Translate(string[] texts, CancellationToken token)
        {
            calls.Add(texts);
            return Task.FromResult(texts.Select(text => "[fr→en] " + text.Replace("Louvre", "Museum")).ToArray());
        }
    }

    [Fact]
    public async Task LosingMarksTranslatesTheWritablePiecesIndividually()
    {
        var batch = new TranslationBatch();
        var calls = new List<string[]>();
        var unit = new TranslationUnit(1, ["Bonjour", "API", "Bonjour"], [false, true, true], [false, true, false]);
        var translated = await batch.Translate("fr", [unit], Translate, TestContextToken);
        Assert.Equal(["Hello", "API", "Hello"], translated[1]);
        Assert.Collection(calls, joined => Assert.Equal(["Bonjour [1]API [2]Bonjour"], joined),
            fallback => Assert.Equal(["Bonjour"], fallback));

        Task<string[]> Translate(string[] texts, CancellationToken token)
        {
            calls.Add(texts);
            return Task.FromResult(texts.Select(_ => "Hello").ToArray());
        }
    }

    [Fact]
    public async Task CancellationDiscardsResultsArrivingAfterStop()
    {
        var batch = new TranslationBatch();
        using var cancellation = new CancellationTokenSource();
        var model = new TaskCompletionSource<string[]>();
        var unit = new TranslationUnit(1, ["Bonjour"], [false], [false]);
        var run = batch.Translate("fr", [unit], (_, _) => model.Task, cancellation.Token);
        cancellation.Cancel();
        model.SetResult(["Late translation"]);
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => run);
        var retry = await batch.Translate("fr", [unit], (_, _) => Task.FromResult<string[]>(["Hello"]), TestContextToken);
        Assert.Equal(["Hello"], retry[1]);
    }

    [Fact]
    public void TargetUsesTheReleasePreferenceKeyAndSystemFallback()
    {
        var prefs = JsonSerializer.Deserialize<Preferences>("{\"translate.target\":\"fr-CA\"}")!;
        Assert.Equal("fr", TranslationLanguage.Target(prefs.TranslateTarget, "en-US"));
        Assert.Equal("fr-CA", JsonSerializer.SerializeToElement(prefs).GetProperty("translate.target").GetString());
        Assert.Equal("en", TranslationLanguage.Target("", "en-US"));
        Assert.Equal("en", TranslationLanguage.Target("und", ""));
        Assert.Equal("French", TranslationLanguage.Name("fr"));
        Assert.Equal("zh-Hant", TranslationLanguage.Code("zh-TW"));
        Assert.Equal("zh-Hans", TranslationLanguage.Code("zh-Hans-CN"));
        Assert.True(TranslationLanguage.Same("en-US", "en"));
        Assert.False(TranslationLanguage.Same("zh-Hans", "zh-Hant"));
        Assert.False(TranslationLanguage.Same("sr-Latn", "sr-Cyrl"));
    }

    private static CancellationToken TestContextToken => CancellationToken.None;
}
