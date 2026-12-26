using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace Search.Core;

public sealed class LocalText
{
    private static readonly UTF8Encoding Utf8 = new(false, true);
    private readonly bool hasBom;
    private readonly string? newLine;
    private Revision original;

    public const int Limit = 5 * 1024 * 1024;
    public string Path { get; private set; }
    public string Text { get; private set; }

    private LocalText(string path, Revision revision, string text, bool hasBom)
    {
        Path = path;
        original = revision;
        Text = Normalize(text);
        this.hasBom = hasBom;
        var remainder = text.Replace("\r\n", "");
        var crlf = text.Length != remainder.Length;
        var cr = remainder.Contains('\r');
        var lf = remainder.Contains('\n');
        newLine = crlf && (cr || lf) || cr && lf ? null : crlf ? "\r\n" : cr ? "\r" : "\n";
    }

    public static LocalText Read(string path)
    {
        path = System.IO.Path.GetFullPath(path);
        var revision = ReadRevision(path);
        var bytes = revision.Bytes;
        var bom = bytes.AsSpan().StartsWith(Encoding.UTF8.Preamble);
        string text;
        try { text = Utf8.GetString(bytes.AsSpan(bom ? Encoding.UTF8.Preamble.Length : 0)); }
        catch (DecoderFallbackException error) { throw new InvalidDataException("This file is not UTF-8 text.", error); }
        if (text.Contains('\0')) throw new InvalidDataException("This file contains binary data.");
        return new LocalText(path, revision, text, bom);
    }

    public void Save(string edited) => SaveAs(Path, edited);

    public void SaveAs(string destination, string edited) => SaveAs(destination, edited, _ => true);

    public bool SaveAs(string destination, string edited, Func<string, bool> confirmOverwrite)
    {
        destination = System.IO.Path.GetFullPath(destination);
        var normalized = Normalize(edited);
        if (normalized.Contains('\0')) throw new InvalidDataException("The document contains a NUL character.");
        var directory = System.IO.Path.GetDirectoryName(destination);
        if (directory == null || !ImportFile.Regular(directory, directory: true))
            throw new IOException("Choose a local folder without directory links.");

        var expected = ReadIfPresent(destination);
        var same = destination == Path || (OperatingSystem.IsWindows() && expected != null &&
            (expected.Key == default ? destination.Equals(Path, StringComparison.OrdinalIgnoreCase) :
                expected.Key == original.Key || expected.Key == KeyIfPresent(Path)));
        if (same)
        {
            if (expected is null) throw new InvalidDataException("The file is no longer on disk. Use Save As to keep a separate copy.");
            if (!original.Matches(expected)) throw Changed();
            if (normalized == Text)
            {
                Path = destination;
                return true;
            }
        }
        else if (expected != null && !confirmOverwrite(destination)) return false;

        var bytes = normalized == Text ? original.Bytes : Encode(normalized);
        var temp = System.IO.Path.Combine(directory,
            ".search-" + Guid.NewGuid().ToString("N") + ".tmp");
        var saved = expected != null && OperatingSystem.IsWindows()
            ? ReplaceWindows(temp, destination, expected, bytes)
            : Publish(temp, destination, expected, bytes);
        if (!saved.Matches(ReadIfPresent(destination))) throw Changed();
        original = saved;
        Path = destination;
        Text = normalized;
        return true;
    }

    private static Revision Publish(string temp, string destination, Revision? expected, byte[] bytes)
    {
        try
        {
            Revision saved;
            using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                saved = WriteRevision(stream, bytes);

            if (expected is null)
                File.Move(temp, destination, overwrite: false);
            else
            {
                if (!expected.Matches(ReadIfPresent(destination))) throw Changed();
                File.Replace(temp, destination, destinationBackupFileName: null);
            }
            return saved;
        }
        finally
        {
            try { File.Delete(temp); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
        }
    }

    private static Revision ReplaceWindows(string staged, string destination, Revision expected, byte[] bytes)
    {
        // Verify the file that the transaction actually moved. The public name keeps
        // its old file until commit, and closing an uncommitted transaction rolls back.
        using var transaction = CreateTransaction(0, 0, 0, 0, 0, 0, null);
        if (transaction.IsInvalid) throw TransactionError();
        var displaced = LongPath(staged + ".previous");
        staged = LongPath(staged);
        destination = LongPath(destination);
        if (!MoveFileTransactedW(destination, displaced, 0, 0, 0, transaction)) throw TransactionError();
        DateTime created;
        using (var prior = OpenTransacted(displaced, FileAccess.Read, FileMode.Open, transaction))
        {
            if (!expected.Matches(ReadRevision(prior))) throw Changed();
            created = File.GetCreationTimeUtc(prior.SafeFileHandle);
        }

        // Preserve the destination's security, attributes and alternate data streams.
        const uint failIfExists = 1;
        if (!CopyFileTransactedW(displaced, staged, 0, 0, 0, failIfExists, transaction)) throw TransactionError();
        Revision saved;
        using (var draft = OpenTransacted(staged, FileAccess.Write, FileMode.Truncate, transaction))
        {
            File.SetCreationTimeUtc(draft.SafeFileHandle, created);
            saved = WriteRevision(draft, bytes);
        }
        if (!MoveFileTransactedW(staged, destination, 0, 0, 0, transaction) ||
            !DeleteFileTransactedW(displaced, transaction) || !CommitTransaction(transaction)) throw TransactionError();
        return saved;
    }

    private static string LongPath(string path) => path.Length >= 260 ? @"\\?\" + path : path;

    private static FileStream OpenTransacted(string path, FileAccess access, FileMode mode, SafeFileHandle transaction)
    {
        const uint genericRead = 0x80000000;
        const uint genericWrite = 0x40000000;
        var handle = CreateFileTransactedW(path, access == FileAccess.Read ? genericRead : genericWrite,
            FileShare.ReadWrite | FileShare.Delete, 0, mode, 0, 0, transaction, 0, 0);
        if (!handle.IsInvalid) return new FileStream(handle, access);
        var error = TransactionError();
        handle.Dispose();
        throw error;
    }

    private static IOException TransactionError()
    {
        var error = new Win32Exception(Marshal.GetLastWin32Error());
        return new IOException($"Windows couldn’t safely replace this file. {error.Message} Use Save As to save to a new file.", error);
    }

    private static Revision WriteRevision(FileStream stream, byte[] bytes)
    {
        stream.Write(bytes);
        stream.Flush(flushToDisk: true);
        return new(bytes, Identity(stream));
    }

    private static IOException Changed() =>
        new("The file changed on disk. Use Save As to keep a separate copy.");

    public static string Normalize(string text) => text.Replace("\r\n", "\n", StringComparison.Ordinal).Replace('\r', '\n');

    private byte[] Encode(string normalized)
    {
        if (normalized.Length > Limit) throw new InvalidDataException("The edited file is larger than 5 MiB.");
        var disk = newLine == null ? KeepMixedEndings(normalized) : normalized.Replace("\n", newLine);
        var length = Utf8.GetByteCount(disk) + (hasBom ? Encoding.UTF8.Preamble.Length : 0);
        if (length > Limit) throw new InvalidDataException("The edited file is larger than 5 MiB.");
        var payload = Utf8.GetBytes(disk);
        return hasBom ? [.. Encoding.UTF8.Preamble, .. payload] : payload;
    }

    // WPF presents normalized lines. Preserve mixed separators on both sides of an edit.
    private string KeepMixedEndings(string normalized)
    {
        var originalText = Utf8.GetString(original.Bytes.AsSpan(hasBom ? Encoding.UTF8.Preamble.Length : 0));
        var prefix = Text.AsSpan().CommonPrefixLength(normalized);
        var suffix = 0;
        while (suffix < Math.Min(normalized.Length, Text.Length) - prefix && Text[^(suffix + 1)] == normalized[^(suffix + 1)]) suffix++;
        var start = Offset(prefix);
        var end = Offset(Text.Length - suffix);
        return string.Concat(originalText.AsSpan(0, start), normalized.AsSpan(prefix, normalized.Length - prefix - suffix),
            originalText.AsSpan(end));

        int Offset(int index)
        {
            var raw = 0;
            for (var i = 0; i < index; i++)
                if (originalText[raw++] == '\r' && raw < originalText.Length && originalText[raw] == '\n') raw++;
            return raw;
        }
    }

    // A replacement may carry exactly the same bytes as the original file.
    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct FileKey(ulong Volume, ulong Low, ulong High);
    private sealed record Revision(byte[] Bytes, FileKey Key)
    {
        internal bool Matches(Revision? other) =>
            other != null && Key == other.Key && Bytes.AsSpan().SequenceEqual(other.Bytes);
    }

    [DllImport("kernel32.dll")]
    private static extern bool GetFileInformationByHandleEx(SafeFileHandle file, int infoClass, out FileKey info, uint size);

    [DllImport("ktmw32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern SafeFileHandle CreateTransaction(nint security, nint unitOfWork, uint options,
        uint isolationLevel, uint isolationFlags, uint timeout, string? description);

    [DllImport("ktmw32.dll", SetLastError = true)]
    private static extern bool CommitTransaction(SafeFileHandle transaction);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern SafeFileHandle CreateFileTransactedW(string file, uint access, FileShare share,
        nint security, FileMode mode, uint attributes, nint template, SafeFileHandle transaction, nint miniVersion, nint reserved);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern bool CopyFileTransactedW(string from, string to, nint progress, nint data, nint cancel,
        uint flags, SafeFileHandle transaction);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern bool MoveFileTransactedW(string from, string to, nint progress, nint data, uint flags,
        SafeFileHandle transaction);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern bool DeleteFileTransactedW(string file, SafeFileHandle transaction);

    private static FileKey Identity(FileStream stream) => OperatingSystem.IsWindows() &&
        GetFileInformationByHandleEx(stream.SafeFileHandle, 18 /* FileIdInfo */, out var key, 24) ? key : default;

    private static Revision ReadRevision(string path)
    {
        using var stream = Open(path, FileShare.Read);
        return ReadRevision(stream);
    }

    private static Revision? ReadIfPresent(string path)
    {
        try { return ReadRevision(path); }
        catch (FileNotFoundException) { return null; }
    }

    private static FileKey? KeyIfPresent(string path)
    {
        try
        {
            using var stream = Open(path, FileShare.Read);
            return Identity(stream);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            // An inaccessible source still permits Save As to an independent file.
            return null;
        }
    }

    private static FileStream Open(string path, FileShare share)
    {
        // A missing file and a nonregular file have different save semantics.
        _ = File.GetAttributes(path);
        if (!ImportFile.Regular(path)) throw new InvalidDataException("Choose a regular local text file.");
        return new FileStream(path, FileMode.Open, FileAccess.Read, share);
    }

    private static Revision ReadRevision(FileStream stream)
    {
        var length = stream.Length;
        if (length > Limit) throw new InvalidDataException("This file is larger than 5 MiB.");
        var bytes = new byte[length];
        stream.ReadExactly(bytes);
        return new(bytes, Identity(stream));
    }
}
