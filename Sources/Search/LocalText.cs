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

    public void SaveAs(string destination, string edited)
    {
        destination = System.IO.Path.GetFullPath(destination);
        var same = destination.Equals(Path, OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal);
        var normalized = Normalize(edited);
        if (normalized.Contains('\0')) throw new InvalidDataException("The document contains a NUL character.");
        if (same && normalized == Text) return;
        var directory = System.IO.Path.GetDirectoryName(destination);
        if (directory == null || !ImportFile.Regular(directory, directory: true) ||
            OperatingSystem.IsWindows() && destination.AsSpan(2).Contains(':'))
            throw new IOException("Choose a local folder without directory links.");
        var expected = same ? original : File.Exists(destination) ? ReadRevision(destination) : null;
        var bytes = normalized == Text ? original.Bytes : Encode(normalized);
        var temp = System.IO.Path.Combine(directory,
            ".search-" + Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            FileKey key;
            using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                stream.Write(bytes);
                stream.Flush(flushToDisk: true);
                key = Identity(stream);
            }
            if (expected is null)
                File.Move(temp, destination, overwrite: false);
            else
            {
                var latest = ReadRevision(destination);
                if (latest.Key != expected.Key || !latest.Bytes.AsSpan().SequenceEqual(expected.Bytes))
                    throw new IOException("The file changed on disk. Use Save As to keep a separate copy.");
                File.Replace(temp, destination, destinationBackupFileName: null);
            }
            original = new(bytes, key);
            Path = destination;
            Text = normalized;
        }
        finally
        {
            if (File.Exists(temp))
                File.Delete(temp);
        }
    }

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
    private sealed record Revision(byte[] Bytes, FileKey Key);

    [DllImport("kernel32.dll")]
    private static extern bool GetFileInformationByHandleEx(SafeFileHandle file, int infoClass, out FileKey info, uint size);

    private static FileKey Identity(FileStream stream) => OperatingSystem.IsWindows() &&
        GetFileInformationByHandleEx(stream.SafeFileHandle, 18 /* FileIdInfo */, out var key, 24) ? key : default;

    private static Revision ReadRevision(string path)
    {
        if (!ImportFile.Regular(path)) throw new InvalidDataException("Choose a regular local text file.");
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        if (stream.Length > Limit) throw new InvalidDataException("This file is larger than 5 MiB.");
        var bytes = new byte[stream.Length];
        stream.ReadExactly(bytes);
        return new(bytes, Identity(stream));
    }
}
