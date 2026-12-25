using System.Buffers.Binary;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Search.Core;

// CRX3 container and signing format from Chromium and Search v1.0.30's Crx.swift.
public sealed partial class ChromeExtensionPackage
{
    public const int MaximumDownloadSize = 64 * 1024 * 1024;
    private const long MaximumUnpackedSize = 256 * 1024 * 1024;
    private readonly ReadOnlyMemory<byte> zip;
    private readonly ReadOnlyMemory<byte> key;

    public string Id { get; }

    private ChromeExtensionPackage(string id, ReadOnlyMemory<byte> zip, ReadOnlyMemory<byte> key)
    {
        Id = id;
        this.zip = zip;
        this.key = key;
    }

    public static string? StoreId(string address)
    {
        var value = address.Trim();
        if (ExtensionId().IsMatch(value)) return value;
        if (!Uri.TryCreate(value, UriKind.Absolute, out var url) || url.Scheme != "https" ||
            !url.IsDefaultPort || url.UserInfo.Length != 0)
            return null;
        var prefix = url.IdnHost switch
        {
            "chromewebstore.google.com" => "/detail/",
            "chrome.google.com" => "/webstore/detail/",
            _ => ""
        };
        if (prefix.Length == 0 || !url.AbsolutePath.StartsWith(prefix, StringComparison.Ordinal)) return null;
        var pieces = url.AbsolutePath[prefix.Length..].TrimEnd('/').Split('/');
        return pieces.Length is 1 or 2 && ExtensionId().IsMatch(pieces[^1]) ? pieces[^1] : null;
    }

    public static ChromeExtensionPackage Verify(byte[] container, string id)
    {
        if (!ExtensionId().IsMatch(id)) throw new ArgumentException("Invalid extension ID.", nameof(id));
        if (container.Length < 12 || container.Length > MaximumDownloadSize ||
            !container.AsSpan(0, 4).SequenceEqual("Cr24"u8) ||
            BinaryPrimitives.ReadUInt32LittleEndian(container.AsSpan(4, 4)) != 3)
            throw InvalidPackage();
        var headerSize = BinaryPrimitives.ReadUInt32LittleEndian(container.AsSpan(8, 4));
        if (headerSize > 1024 * 1024 || headerSize >= container.Length - 12) throw InvalidPackage();
        var header = ParseFields(container.AsMemory(12, (int)headerSize));
        var payload = container.AsMemory(12 + (int)headerSize);
        var signed = RequiredField(header, 10000);
        var signedId = RequiredField(ParseFields(signed), 1);
        if (signedId.Length != 16 || IdFromBytes(signedId.Span) != id) throw InvalidPackage();

        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        hash.AppendData("CRX3 SignedData\0"u8);
        Span<byte> length = stackalloc byte[4];
        BinaryPrimitives.WriteInt32LittleEndian(length, signed.Length);
        hash.AppendData(length);
        hash.AppendData(signed.Span);
        hash.AppendData(payload.Span);
        var digest = hash.GetHashAndReset();

        foreach (var proof in header.Where(field => field.Number is 2 or 3))
        {
            var fields = ParseFields(proof.Value);
            var publicKey = RequiredField(fields, 1);
            var signature = RequiredField(fields, 2);
            if (IdFromBytes(SHA256.HashData(publicKey.Span).AsSpan(0, 16)) != id) continue;
            if (VerifyProof(proof.Number, publicKey.Span, signature.Span, digest))
                return new ChromeExtensionPackage(id, payload, publicKey);
        }
        throw InvalidPackage();
    }

    public string Unpack(string root)
    {
        var directory = Path.GetFullPath(root);
        Directory.CreateDirectory(directory);
        var destination = Path.Combine(directory, Id + "-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(destination);
        try
        {
            using var input = new MemoryStream(zip.ToArray(), writable: false);
            using var archive = new ZipArchive(input, ZipArchiveMode.Read);
            if (archive.Entries.Count > 10_000) throw InvalidPackage();
            long unpacked = 0;
            var buffer = new byte[64 * 1024];
            foreach (var entry in archive.Entries)
            {
                var name = entry.FullName;
                var directoryEntry = name.EndsWith('/');
                var parts = name.TrimEnd('/').Split('/');
                var mode = (entry.ExternalAttributes >> 16) & 0xF000;
                if (parts.Any(InvalidFileName) || mode is not (0 or 0x8000 or 0x4000) ||
                    (!directoryEntry && mode == 0x4000) || entry.Length > MaximumUnpackedSize - unpacked)
                    throw InvalidPackage();
                var path = Path.GetFullPath(Path.Combine(destination, Path.Combine(parts)));
                if (!path.StartsWith(destination + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                    throw InvalidPackage();
                if (directoryEntry) { Directory.CreateDirectory(path); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                using var source = entry.Open();
                using var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
                int count;
                while ((count = source.Read(buffer)) != 0)
                {
                    unpacked += count;
                    if (unpacked > MaximumUnpackedSize) throw InvalidPackage();
                    output.Write(buffer, 0, count);
                }
            }

            var manifestPath = Path.Combine(destination, "manifest.json");
            var manifestFile = new FileInfo(manifestPath);
            if (!manifestFile.Exists || manifestFile.Length > 1024 * 1024) throw InvalidPackage();
            var manifest = JsonNode.Parse(File.ReadAllText(manifestPath)) as JsonObject ?? throw InvalidPackage();
            if (manifest.ContainsKey("theme")) throw new InvalidDataException("Use Themes in Search settings to change the browser's appearance.");
            manifest["key"] = Convert.ToBase64String(key.Span);
            File.WriteAllText(manifestPath, manifest.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
            return destination;
        }
        catch
        {
            RemoveInstall(directory, destination);
            throw;
        }
    }

    public static void RemoveInstall(string root, string folder)
    {
        var normalizedRoot = Path.GetFullPath(root);
        var path = Path.GetFullPath(folder);
        if (!string.Equals(Path.GetDirectoryName(path), normalizedRoot, StringComparison.OrdinalIgnoreCase) ||
            !ExtractedName().IsMatch(Path.GetFileName(path)) || !Directory.Exists(path) ||
            File.GetAttributes(path).HasFlag(FileAttributes.ReparsePoint))
            return;
        try { Directory.Delete(path, recursive: true); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static bool VerifyProof(int proof, ReadOnlySpan<byte> key, ReadOnlySpan<byte> signature, byte[] digest)
    {
        try
        {
            if (proof == 2)
            {
                using var rsa = RSA.Create();
                rsa.ImportSubjectPublicKeyInfo(key, out var read);
                return read == key.Length && rsa.VerifyHash(digest, signature, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
            }
            using var ecdsa = ECDsa.Create();
            ecdsa.ImportSubjectPublicKeyInfo(key, out var consumed);
            return consumed == key.Length && ecdsa.VerifyHash(digest, signature, DSASignatureFormat.Rfc3279DerSequence);
        }
        catch (CryptographicException) { return false; }
    }

    private static bool InvalidFileName(string name) =>
        name.Length == 0 || name.Length > 255 || name.EndsWith(' ') || name.EndsWith('.') ||
        name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
        name.Any(c => c is '\\' or ':' or '<' or '>' or '"' or '|' or '?' or '*' || char.IsControl(c)) ||
        ReservedDevice().IsMatch(name.Split('.', 2)[0].TrimEnd());

    private static string IdFromBytes(ReadOnlySpan<byte> bytes)
    {
        Span<char> letters = stackalloc char[32];
        for (var index = 0; index < 16; index++)
        {
            letters[index * 2] = (char)('a' + (bytes[index] >> 4));
            letters[index * 2 + 1] = (char)('a' + (bytes[index] & 15));
        }
        return new string(letters);
    }

    private readonly record struct Field(int Number, ReadOnlyMemory<byte> Value);

    private static List<Field> ParseFields(ReadOnlyMemory<byte> data)
    {
        var fields = new List<Field>();
        var position = 0;
        var bytes = data.Span;
        while (position < bytes.Length)
        {
            var tag = ReadVarint(bytes, ref position);
            var field = (int)(tag >> 3);
            if (field == 0 || (tag & 7) != 2 || fields.Count >= 128)
                throw InvalidPackage();
            var size = ReadVarint(bytes, ref position);
            if (size > bytes.Length - position) throw InvalidPackage();
            fields.Add(new(field, data.Slice(position, (int)size)));
            position += (int)size;
        }
        return fields;
    }

    private static uint ReadVarint(ReadOnlySpan<byte> bytes, ref int position)
    {
        uint result = 0;
        for (var shift = 0; shift <= 28 && position < bytes.Length; shift += 7)
        {
            var next = bytes[position++];
            if (shift == 28 && next > 15) break;
            result |= (uint)(next & 127) << shift;
            if (next < 128) return result;
        }
        throw InvalidPackage();
    }

    private static ReadOnlyMemory<byte> RequiredField(IEnumerable<Field> fields, int tag)
    {
        var matches = fields.Where(field => field.Number == tag).Take(2).ToArray();
        return matches.Length == 1 && matches[0].Value.Length > 0 ? matches[0].Value : throw InvalidPackage();
    }

    private static InvalidDataException InvalidPackage() =>
        new("The Chrome extension package is invalid or its signature does not match the requested ID.");

    [GeneratedRegex(@"^[a-p]{32}\z", RegexOptions.CultureInvariant)]
    private static partial Regex ExtensionId();

    [GeneratedRegex(@"^[a-p]{32}-[a-f0-9]{32}\z", RegexOptions.CultureInvariant)]
    private static partial Regex ExtractedName();

    [GeneratedRegex(@"^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex ReservedDevice();
}
