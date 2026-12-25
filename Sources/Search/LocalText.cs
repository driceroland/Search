using System.Text;

namespace Search.Core;

public sealed class LocalText
{
    private static readonly UTF8Encoding Utf8 = new(false, true);
    private readonly bool hasBom;
    private readonly string newLine;
    private byte[] original;

    public const int Limit = 5 * 1024 * 1024;
    public string Path { get; }
    public string Text { get; private set; }

    private LocalText(string path, byte[] bytes, string text, bool hasBom)
    {
        Path = path;
        original = bytes;
        Text = Normalize(text);
        this.hasBom = hasBom;
        newLine = text.Contains("\r\n", StringComparison.Ordinal) ? "\r\n" :
            text.Contains('\r') && !text.Contains('\n') ? "\r" : "\n";
    }

    public static LocalText Read(string path)
    {
        path = System.IO.Path.GetFullPath(path);
        var bytes = ReadBytes(path);
        var bom = bytes.AsSpan().StartsWith(Encoding.UTF8.Preamble);
        string text;
        try { text = Utf8.GetString(bytes.AsSpan(bom ? Encoding.UTF8.Preamble.Length : 0)); }
        catch (DecoderFallbackException error) { throw new InvalidDataException("This file is not UTF-8 text.", error); }
        if (text.Contains('\0')) throw new InvalidDataException("This file contains binary data.");
        return new LocalText(path, bytes, text, bom);
    }

    public void Save(string edited)
    {
        var normalized = Normalize(edited);
        if (normalized.Contains('\0')) throw new InvalidDataException("The document contains a NUL character.");
        if (normalized == Text) return;
        var payload = Utf8.GetBytes(normalized.Replace("\n", newLine, StringComparison.Ordinal));
        var bytes = hasBom ? [.. Encoding.UTF8.Preamble, .. payload] : payload;
        if (bytes.Length > Limit) throw new InvalidDataException("The edited file is larger than 5 MiB.");
        var temp = System.IO.Path.Combine(System.IO.Path.GetDirectoryName(Path)!,
            ".search-" + Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                stream.Write(bytes);
                stream.Flush(flushToDisk: true);
            }
            if (!ReadBytes(Path).AsSpan().SequenceEqual(original))
                throw new IOException("The file changed on disk. Reload it before saving.");
            File.Replace(temp, Path, destinationBackupFileName: null);
            original = bytes;
            Text = normalized;
        }
        finally
        {
            if (File.Exists(temp))
                File.Delete(temp);
        }
    }

    public static string Normalize(string text) => text.Replace("\r\n", "\n", StringComparison.Ordinal).Replace('\r', '\n');

    private static byte[] ReadBytes(string path)
    {
        var attributes = File.GetAttributes(path);
        if (attributes.HasFlag(FileAttributes.Directory) || attributes.HasFlag(FileAttributes.Device) ||
            attributes.HasFlag(FileAttributes.ReparsePoint))
            throw new InvalidDataException("Choose a regular text file.");
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        if (stream.Length > Limit) throw new InvalidDataException("This file is larger than 5 MiB.");
        var bytes = new byte[stream.Length];
        stream.ReadExactly(bytes);
        return bytes;
    }
}
