// Generated from Sources/Search/MarkdownDocument.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class MarkdownDocument : ObservableObject
{
    public Uri url;

    public sealed class Draft : Sendable
    {
        public readonly string text;

        public Draft(string text)
        {
            this.text = text;
        }
    }

    public Draft draft;

    public bool isDirty = false;

    public bool isEditing = false;

    public bool fullWidth = false;

    private Revision revision;

    private string savedText;

    private readonly long bomLength;

    private readonly string? returnEnding;

    public struct Loaded
    {
        private readonly Uri url;

        private readonly Revision revision;

        private readonly long bomLength;

        private readonly string text;

        private readonly string? returnEnding;
    }

    public MarkdownDocument(Loaded loaded)
    {
        url = loaded.url;
        revision = loaded.revision;
        bomLength = loaded.bomLength;
        draft = new Draft(loaded.text);
        savedText = loaded.text;
        returnEnding = loaded.returnEnding;
    }

    public void save()
    {
        persist(to: url, savingAs: false);
    }

    public void discardChanges()
    {
        text = savedText;
    }

    public void saveAs(Uri? to)
    {
        if (!((to is { } __swiftOptional1)))
        {
            return;
        }
        Self.checkLocal(__swiftOptional1, allowMissing: true);
        if ((__swiftOptional1.standardizedFileURL == url.standardizedFileURL))
        {
            save();
        }
        else
        {
            persist(to: __swiftOptional1, savingAs: true);
        }
    }

    private record struct Identity
    {
        public readonly dev_t device;

        public readonly ino_t inode;

        public Identity(stat info)
        {
            device = info.st_dev;
            inode = info.st_ino;
        }
    }

    private record struct Revision
    {
        public readonly Identity identity;

        public readonly Data bytes;
    }
}
