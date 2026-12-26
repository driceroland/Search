// Generated from Sources/Search/ImportFile.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ImportFile
{
    public struct Progress
    {
        public readonly string message;

        public readonly long completed;

        public readonly long? total;

        public Progress(string message, long completed = 0, long? total = null)
        {
            this.message = message;
            this.completed = Math.Max(0, completed);
            this.total = total.map((__swiftArg1_0) => Math.Max(0, __swiftArg1_0));
        }
    }

    public record struct Found(List<Bookmark> bookmarks, List<Chromium.Place> places, List<string> passwords, bool fromSafari = false, long droppedBookmarks = 0)
    {
        public bool isEmpty
        {
            get
            {
                return ((bookmarks.isEmpty && places.isEmpty) && passwords.isEmpty);
            }
        }

        private bool safariHistory = false;
    }

    private sealed class ProgressCounter
    {
        public long value = 0;
    }

    private static bool isImportFile(Uri @file)
    {
        return new[] { "html", "htm", "csv", "json" }.contains(@file.pathExtension.lowercased());
    }
}
