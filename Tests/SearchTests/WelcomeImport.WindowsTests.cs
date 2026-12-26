using System.IO.Compression;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static void ExerciseWelcomeImportFixtures()
    {
        using var scratch = new WelcomeImportFixtures();
        var chrome = Directory.CreateDirectory(scratch.At("Local", "Google", "Chrome", "User Data", "Default"));
        var edge = Directory.CreateDirectory(scratch.At("Local", "Microsoft", "Edge", "User Data", "Profile 1"));
        var firefox = Directory.CreateDirectory(scratch.At("Roaming", "Mozilla", "Firefox", "Profiles", "fixture.default"));
        var chromiumBookmarks = Path.Combine(chrome.FullName, "Bookmarks");
        var chromiumHistory = Path.Combine(edge.FullName, "History");
        var geckoPlaces = Path.Combine(firefox.FullName, "places.sqlite");
        File.WriteAllText(chromiumBookmarks, """
            {"roots":{"bookmark_bar":{"children":[{"type":"folder","name":"Reading","children":[
            {"type":"url","name":"Example","url":"https://example.test/bookmark"}]}]}}}
            """);
        File.WriteAllText(chromiumHistory, "Invalid history fixture");
        File.WriteAllText(geckoPlaces, "Profile discovery fixture");

        var profiles = WelcomeImport.Profiles(scratch.At("Local"), scratch.At("Roaming"));
        Check(profiles.Count == 3 &&
            profiles.Single(p => p.Label.StartsWith("Chrome", StringComparison.Ordinal)) is { History: null } chromeProfile &&
            chromeProfile.Bookmarks == chromiumBookmarks &&
            profiles.Single(p => p.Label.StartsWith("Edge", StringComparison.Ordinal)) is { Bookmarks: null } edgeProfile &&
            edgeProfile.History == chromiumHistory &&
            profiles.Single(p => p.Label.StartsWith("Firefox", StringComparison.Ordinal)) is { } firefoxProfile &&
            firefoxProfile.Bookmarks == geckoPlaces && firefoxProfile.History == geckoPlaces,
            "Welcome discovers only the types of data each browser profile has.");

        var chromium = WelcomeImport.Read(chromiumBookmarks, chromiumHistory);
        Check(chromium.Bookmarks?.Single() is { Folder: "Reading", Url: "https://example.test/bookmark" } &&
            chromium.History == null && chromium.Errors.Count == 1,
            "Welcome keeps valid bookmarks when the selected history file is unreadable.");

        var html = scratch.At("bookmarks.html");
        File.WriteAllText(html, """
            <!DOCTYPE NETSCAPE-Bookmark-file-1><DL><p>
            <DT><A HREF="https://example.test/export">Example export</A></DL><p>
            """);
        var history = scratch.At("history.json");
        File.WriteAllBytes(history, HistoryExport.Data([new Visit("History fixture", "https://example.test/history",
            DateTimeOffset.FromUnixTimeSeconds(1_750_000_000))]));
        var exported = WelcomeImport.Read(html, history);
        Check(exported.Export?.Count == 1 && exported.History?.Single().Url == "https://example.test/history" &&
            exported.Errors.Count == 0, "Welcome reads exported HTML bookmarks and JSON history.");

        var archive = scratch.At("browser-data.zip");
        using (var zip = ZipFile.Open(archive, ZipArchiveMode.Create))
        {
            zip.CreateEntryFromFile(html, "Profile/bookmarks.html");
            zip.CreateEntryFromFile(history, "Profile/history.json");
        }
        var browserData = WelcomeImport.ReadFile(archive, WelcomeImport.FileKind.BrowserData);
        Check(browserData.Export?.Count == 1 && browserData.History?.Length == 1 && browserData.Errors.Count == 0,
            "The default file picker filter brings both bookmarks and history from one archive.");
        var onlyBookmarks = WelcomeImport.ReadFile(archive, WelcomeImport.FileKind.Bookmarks);
        Check(onlyBookmarks.Export?.Count == 1 && onlyBookmarks.History == null && onlyBookmarks.Errors.Count == 0,
            "Selecting the bookmarks filter imports just bookmarks from a mixed archive.");

        var historyOnlyArchive = scratch.At("history.zip");
        using (var zip = ZipFile.Open(historyOnlyArchive, ZipArchiveMode.Create))
            zip.CreateEntryFromFile(history, "history.json");
        var autoHistory = WelcomeImport.ReadFile(historyOnlyArchive, WelcomeImport.FileKind.BrowserData);
        Check(autoHistory.Export == null && autoHistory.History?.Length == 1 && autoHistory.Errors.Count == 0,
            "A history archive does not require bookmarks.");

        var bookmarksJson = scratch.At("bookmarks.json");
        File.Copy(chromiumBookmarks, bookmarksJson);
        var autoBookmarks = WelcomeImport.ReadFile(bookmarksJson, WelcomeImport.FileKind.BrowserData);
        Check(autoBookmarks.Bookmarks?.Count == 1 && autoBookmarks.History == null && autoBookmarks.Errors.Count == 0,
            "The combined filter recognizes a Chromium bookmark JSON by its contents.");
        var autoHistoryJson = WelcomeImport.ReadFile(history, WelcomeImport.FileKind.BrowserData);
        Check(autoHistoryJson.Bookmarks == null && autoHistoryJson.History?.Length == 1 && autoHistoryJson.Errors.Count == 0,
            "The combined filter recognizes a Search history JSON by its contents.");

        var unexpected = scratch.At("Login Data");
        var rejected = WelcomeImport.Read(unexpected, unexpected);
        Check(rejected.Bookmarks == null && rejected.History == null && rejected.Errors.Count == 2 &&
            rejected.Errors.All(error => error.Contains("Choose", StringComparison.Ordinal)),
            "Welcome rejects unrelated browser stores before trying to open them.");
        Check(WelcomeImport.ReadFile(unexpected, WelcomeImport.FileKind.BrowserData).Errors.Count == 1,
            "The combined filter rejects files outside the supported bookmark and history formats.");
    }

    private sealed class WelcomeImportFixtures : IDisposable
    {
        private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-welcome-import-");
        internal string At(params string[] parts) => Path.Combine([scratch.FullName, .. parts]);
        public void Dispose() => scratch.Delete(recursive: true);
    }
}
