// Generated from Tests/SearchTests/LocalMarkdownPreviewTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LocalMarkdownPreviewTests
{
    private Uri temporaryFolder()
    {
        var folder = FileManager.@default.temporaryDirectory.appendingPathComponent(Guid.NewGuid().uuidString, isDirectory: true);
        FileManager.@default.createDirectory(at: folder, withIntermediateDirectories: true);
        addTeardownBlock(() => FileManager.@default.removeItem(at: folder));
        return folder;
    }

    [global::Xunit.Fact]
    public void testReadmeExampleKeepsReferenceDefinitionsInsideItsOuterFence()
    {
        var page = LocalPreviewDocument.render(text: "````markdown\n```swift\n[manual]: https://example.invalid/example\n```\n````\n\n[manual]: https://example.invalid/actual\nSee [manual].", url: new URL(fileURLWithPath: "/Notes.md"), fullWidth: false);
        global::Xunit.Assert.True(page.html.contains("[manual]: https://example.invalid/example"));
        global::Xunit.Assert.True(page.html.contains("href=\"https://example.invalid/actual\""));
    }

    [global::Xunit.Fact]
    public void testBroadAssetRootsAreSiblingOnlyEvenUnderAnotherSpelling()
    {
        var home = temporaryFolder();
        var project = home.appendingPathComponent("project", isDirectory: true);
        FileManager.@default.createDirectory(at: project, withIntermediateDirectories: true);
        var alias = home.appendingPathComponent("alias");
        FileManager.@default.createSymbolicLink(at: alias, withDestinationURL: home);
        var homeFD = open(home.path, (O_RDONLY | O_DIRECTORY));
        var projectFD = open(project.path, (O_RDONLY | O_DIRECTORY));
        try
        {
            global::Xunit.Assert.False(LocalAssetScope.allowsSubdirectories(fd: homeFD, folder: home, home: alias));
            global::Xunit.Assert.True(LocalAssetScope.allowsSubdirectories(fd: projectFD, folder: project, home: alias));
            foreach (var broad in new[] { "/", "/Users", "/Volumes", "/Volumes/FakeExternal" })
            {
                global::Xunit.Assert.False(LocalAssetScope.allowsSubdirectories(fd: projectFD, folder: new URL(fileURLWithPath: broad), home: alias));
            }
        }
        finally
        {
            close(homeFD);
            close(projectFD);
        }
    }
}
