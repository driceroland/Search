// Generated from Tests/PageFindHarness.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Tests;

private sealed class PageFindHarness : NSObject, NSApplicationDelegate
{
    private record struct Spec(string query, bool matchCase, bool wholeWords)
    {
        public string query { get; init; } = query;
        public bool matchCase { get; init; } = matchCase;
        public bool wholeWords { get; init; } = wholeWords;
    }

    private WKWebView web;

    private NSWindow window;

    private ulong generation = 0;

    private Spec? spec;

    private long checks = 0;

    private long failures = 0;

    private async Task<PageFind.Result> update(string query, bool matchCase = false, bool wholeWords = false, bool centers = false, bool forward = true)
    {
        var nextSpec = new Spec(query: query, matchCase: matchCase, wholeWords: wholeWords);
        var fresh = (spec != nextSpec);
        if (fresh)
        {
            generation += 1;
            spec = nextSpec;
        }
        return await finder.update(on: web, query: query, matchCase: matchCase, wholeWords: wholeWords, centers: centers, steps: (fresh ? 0 : ((forward ? 1 : (-1)))), generation: generation);
    }

    private async Task<PageFind.Result> clear()
    {
        generation += 1;
        spec = null;
        return await finder.clear(on: web, generation: generation);
    }

    private void expect(PageFind.Result result, long count, long? index, string label)
    {
        check((((result.available && result.found) && (result.count == count)) && (result.index == index)), (label + $" (got {(describe(result))})"));
    }

    private string describe(PageFind.Result result)
    {
        return ($"count={((result.count.map(String.init) ?? "nil"))}, index={((result.index.map(String.init) ?? "nil"))}, " + $"found={(result.found)}, stale={(result.stale)}, available={(result.available)}");
    }

    private void check(bool condition, string label)
    {
        checks += 1;
        if (condition)
        {
            print($"PASS: {(label)}");
        }
        else
        {
            failures += 1;
            fputs($"FAIL: {(label)}\n", stderr);
        }
    }

    private void report(string message)
    {
        checks += 1;
        fputs($"FAIL: {(message)}\n", stderr);
    }

    private async Task<Any?> evaluate(string script)
    {
        return await withCheckedThrowingContinuation((continuation) => web.evaluateJavaScript(script, (value, error) => { if ((error is { } __swiftOptional6)) {     continuation.resume(throwing: __swiftOptional6); } else {     continuation.resume(returning: value); } }));
    }
}
