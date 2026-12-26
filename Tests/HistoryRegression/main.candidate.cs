// Generated from Tests/HistoryRegression/main.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.HistoryRegression;

private record struct LegacyVisit(string url, string key, string title, long count, DateTimeOffset last);

private static class Checks
{
    public static List<string> failures = new List<string> {  };

    public static void expect(Func<bool> condition, string message)
    {
        if (!((!condition)()))
        {
            return;
        }
        failures.append(message);
        fputs($"FAIL: {(message)}\n", stderr);
    }
}

private struct HistoryRegression
{
    public static void main()
    {
        testRecordAndTakeKeepCanonicalIdentityComponents();
        testOneLetterCompletesOnlyTheTopVisitedSite();
        testRetitleAndForgetUseIndependentIdentities();
        testLegacyLoadRebuildsIdentityFromStoredURL();
        testRootCreditsKeepOriginAndDirectRootCountsOnce();
        testSuggestionIdsAndSafeCaseInsensitiveCompletion();
        testCredentialsNeverReachTheFile();
        testLegacyCreditsMoveToTheOriginTheirPagesUsed();
        testCompletionFinishesWWWSitesWithoutTheirWWW();
        testTitlesPathsAndSlipsFillWhatTheAddressLeaves();
        testTitleChurnWaitsForTheNextWrite();
        testTrailingSlashIsOnePage();
        if (!(Checks.failures.isEmpty))
        {
            fputs($"{(Checks.failures.count)} History regression assertion(s) failed.\n", stderr);
            exit(1);
        }
        print("History URL identity regressions passed.");
    }
}

internal static class mainFile
{
    private static History loadedHistory()
    {
        var before = ChangePublisher.sent;
        var history = new History();
        var deadline = DateTimeOffset.UtcNow.addingTimeInterval(5);
        while ((ChangePublisher.sent == before) && (DateTimeOffset.UtcNow < deadline))
        {
            RunLoop.main.run(until: DateTimeOffset.UtcNow.addingTimeInterval(0.01));
        }
        return history;
    }
    private static List<History.Trace> traces(History history, string host)
    {
        return history.everything().filter((__swiftArg2_0) => (__swiftArg2_0.url.host()?.lowercased() == host.lowercased()));
    }
    private static void testRetitleAndForgetUseIndependentIdentities()
    {
        Store.use("retitle-forget");
        var history = new History();
        var insecure = url("http://titles.example.test:8080/A?Q=One");
        var secure = url("https://titles.example.test:8080/A?Q=One");
        history.@record(insecure, title: "Insecure title");
        history.@record(secure, title: "Secure title");
        history.retitle(insecure, "Retitled HTTP");
        var pages = traces(history, host: "titles.example.test").filter((__swiftArg3_0) => (__swiftArg3_0.url.path() == "/A"));
        var httpTrace = pages.first((__swiftArg4_0) => (__swiftArg4_0.url.scheme == "http"));
        var httpsTrace = pages.first((__swiftArg5_0) => (__swiftArg5_0.url.scheme == "https"));
        Checks.expect((pages.count == 2), "different schemes should remain separately retitleable");
        Checks.expect((httpTrace?.title == "Retitled HTTP"), "retitle should change only the matching scheme");
        Checks.expect((httpsTrace?.title == "Secure title"), "retitle should leave the other scheme unchanged");
        if ((httpTrace is { } __swiftOptional6))
        {
            history.forget(__swiftOptional6.key);
        }
        pages = traces(history, host: "titles.example.test").filter((__swiftArg7_0) => (__swiftArg7_0.url.path() == "/A"));
        Checks.expect(((pages.count == 1) && (pages.first?.url.scheme == "https")), "forget should remove only the selected identity");
    }
    private static void testRootCreditsKeepOriginAndDirectRootCountsOnce()
    {
        Store.use("root-origins");
        var history = new History();
        foreach (var address in new[] { "http://origin.example.test:8080/page", "https://origin.example.test:8080/page", "https://origin.example.test:9090/page" })
        {
            history.@record(url(address), title: "Page");
        }
        var roots = history.suggestions(@for: "ORIGIN.EXAMPLE.TEST", limit: 50).filter((__swiftArg8_0) => ((__swiftArg8_0.url.host()?.lowercased() == "origin.example.test") && (__swiftArg8_0.url.path() == "/")));
        var origins = new Set(roots.map((__swiftArg9_0) => $"{((__swiftArg9_0.url.scheme ?? ""))}:{((__swiftArg9_0.url.port ?? 0))}"));
        Checks.expect((origins == new[] { "http:8080", "https:8080", "https:9090" }), "root credits should preserve the visited scheme and port");
        Checks.expect((traces(history, host: "origin.example.test").count == 3), "synthetic root credits should not add rows to visible history");
        Store.use("direct-root");
        var direct = new History();
        direct.@record(url("https://home.example.test/"), title: "Home");
        var home = traces(direct, host: "home.example.test").filter((__swiftArg10_0) => (__swiftArg10_0.url.path() == "/"));
        Checks.expect(((home.count == 1) && (home.first?.count == 1)), "recording a homepage should credit its root only once");
        direct.@record(url("https://home.example.test/deep"), title: "Deep page");
        home = traces(direct, host: "home.example.test").filter((__swiftArg11_0) => (__swiftArg11_0.url.path() == "/"));
        Checks.expect((((home.count == 1) && (home.first?.count == 2)) && (home.first?.title == "Home")), "later deep-page credits should update the titled homepage once");
        Store.use("canonical-root");
        var canonical = new History();
        canonical.@record(url("HTTPS://Normalize.example.test"), title: "First form");
        canonical.@record(url("https://normalize.example.test/"), title: "Slash form");
        var normalizedHome = traces(canonical, host: "normalize.example.test").filter((__swiftArg12_0) => (__swiftArg12_0.url.path() == "/"));
        Checks.expect((((normalizedHome.count == 1) && (normalizedHome.first?.count == 2)) && (normalizedHome.first?.key == "https://normalize.example.test")), "scheme and host case plus an empty/root slash should normalize to one homepage identity");
    }
    private static void testCompletionFinishesWWWSitesWithoutTheirWWW()
    {
        Store.use("www-completion");
        var history = new History();
        history.@record(url("https://www.apple-test.example/iPhone"), title: "iPhone");
        var options = history.suggestions(@for: "apple-t", limit: 3);
        Checks.expect((history.completion(@for: "apple-t", among: options) == "est.example"), "a www site should complete from its name, as before");
        Checks.expect((history.completion(@for: "www.apple-t", among: options) == "est.example"), "typing the www should still complete");
        var page = options.filter((__swiftArg16_0) => (__swiftArg16_0.url.path() == "/iPhone"));
        Checks.expect((history.completion(@for: "apple-test.example/iP", among: page) == "hone"), "a www page should complete without its www");
        Checks.expect((history.completion(@for: "apple-test.example/ip", among: page) == null), "completion without the www must still keep the path's case");
        history.@record(url("http://www.plain-test.example/"), title: "Plain");
        var plain = history.suggestions(@for: "plain-t", limit: 3);
        Checks.expect((history.completion(@for: "plain-t", among: plain) == null), "dropping the www must not turn an http page into https");
    }
}
