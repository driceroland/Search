// Generated from Tests/SearchTests/MarkdownDocumentTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class MarkdownDocumentTests
{
    private Uri directory()
    {
        var directory = FileManager.@default.temporaryDirectory.appendingPathComponent(Guid.NewGuid().uuidString);
        FileManager.@default.createDirectory(at: directory, withIntermediateDirectories: false);
        addTeardownBlock(() => FileManager.@default.removeItem(at: directory));
        return directory;
    }

    private Uri @file(string text = "base")
    {
        var url = directory().appendingPathComponent("notes #1.md");
        new Data(text.utf8).write(to: url);
        return url;
    }

    [global::Xunit.Fact]
    public void testEmptyAndBOMOnlyAndLeadingLiteralBOM()
    {
        foreach (var input in new[] { "", "﻿", "﻿﻿title" })
        {
            var url = @file(input);
            var document = new MarkdownDocument(url: url);
            global::Xunit.Assert.False(document.isDirty);
            document.text += ".";
            document.save();
            ((Action)(() => { var __swiftActual4 = new Data(contentsOf: url); var __swiftExpected4 = new Data(((input + ".")).utf8); global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        }
    }

    [global::Xunit.Fact]
    public void testDiscardRestoresLastSavedBytesInMemoryEvenAfterDeletion()
    {
        var url = @file("﻿é\r\n");
        var document = new MarkdownDocument(url: url);
        document.text += "saved";
        document.save();
        document.text = "discard this";
        FileManager.@default.removeItem(at: url);
        document.discardChanges();
        ((Action)(() => { var __swiftActual13 = new Array(document.text.utf8); var __swiftExpected13 = new Array("é\r\nsaved".utf8); global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        global::Xunit.Assert.False(document.isDirty);
        global::Xunit.Assert.False(FileManager.@default.fileExists(atPath: url.path));
    }

    [global::Xunit.Fact]
    public void testSaveChecksForConflictAfterAnAlreadyCoordinatedWriterFinishes()
    {
        var url = @file();
        var document = new MarkdownDocument(url: url);
        document.text = "my edit";
        assertSaveConflictsWithPendingWrite(at: url, () => document.save());
        global::Xunit.Assert.True(document.isDirty);
    }

    [global::Xunit.Fact]
    public void testSaveAsDoesNotOverwriteDestinationCreatedOrEditedWhileWaiting()
    {
        var source = @file();
        var document = new MarkdownDocument(url: source);
        document.text = "my draft";
        var destination = source.deletingLastPathComponent().appendingPathComponent("copy.md");
        foreach (var original in new[] { null, "old contents" })
        {
            if ((original is { } __swiftOptional16))
            {
                new Data(__swiftOptional16.utf8).write(to: destination);
            }
            assertSaveConflictsWithPendingWrite(at: destination, () => document.saveAs(to: destination));
            ((Action)(() => { var __swiftActual18 = document.url; var __swiftExpected18 = source; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
            global::Xunit.Assert.True(document.isDirty);
        }
    }
}
