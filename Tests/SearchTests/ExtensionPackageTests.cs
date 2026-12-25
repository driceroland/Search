using System.Buffers.Binary;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ExtensionPackageTests
{
    private const string Id = "abcdefghijklmnopabcdefghijklmnop";

    [Theory]
    [InlineData(Id)]
    [InlineData("https://chromewebstore.google.com/detail/example/" + Id + "?hl=en")]
    [InlineData("https://chrome.google.com/webstore/detail/" + Id)]
    public void RecognizesStoreListings(string url) => Assert.Equal(Id, ChromeExtensionPackage.StoreId(url));

    [Theory]
    [InlineData("https://example.test/detail/" + Id)]
    [InlineData("https://chromewebstore.google.com/search/" + Id)]
    [InlineData("https://chromewebstore.google.com:444/detail/" + Id)]
    [InlineData("http://chromewebstore.google.com/detail/" + Id)]
    public void RequiresAnActualStoreDetailPage(string url) => Assert.Null(ChromeExtensionPackage.StoreId(url));

    [Fact]
    public void LoadsAValidCrx3AndKeepsItsExtensionIdentity()
    {
        using var key = RSA.Create(2048);
        var publicKey = key.ExportSubjectPublicKeyInfo();
        var idBytes = SHA256.HashData(publicKey)[..16];
        var id = string.Concat(idBytes.SelectMany(value => new[] { (char)('a' + (value >> 4)), (char)('a' + (value & 15)) }));

        using var zip = new MemoryStream();
        using (var files = new ZipArchive(zip, ZipArchiveMode.Create, leaveOpen: true))
        using (var manifest = new StreamWriter(files.CreateEntry("manifest.json").Open()))
            manifest.Write("""{"manifest_version":3,"name":"Search Extension Fixture","version":"1"}""");
        var signed = Field(1, idBytes);
        var payload = zip.ToArray();
        var message = Join("CRX3 SignedData\0"u8.ToArray(), LittleEndian(signed.Length), signed, payload);
        var signature = key.SignData(message, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        var header = Join(Field(2, Join(Field(1, publicKey), Field(2, signature))), Field(10000, signed));
        var container = Join("Cr24"u8.ToArray(), LittleEndian(3), LittleEndian(header.Length), header, payload);

        var package = ChromeExtensionPackage.Verify(container, id);
        var path = Path.Combine(Path.GetTempPath(), "search-extension-test-" + Guid.NewGuid().ToString("N"));
        var folder = package.Unpack(path);
        try
        {
            using var manifest = JsonDocument.Parse(File.ReadAllText(Path.Combine(folder, "manifest.json")));
            Assert.Equal(Convert.ToBase64String(publicKey), manifest.RootElement.GetProperty("key").GetString());
        }
        finally
        {
            ChromeExtensionPackage.RemoveInstall(path, folder);
            Directory.Delete(path);
        }

        Assert.Throws<InvalidDataException>(() => ChromeExtensionPackage.Verify(container, Id));
        container[^1] ^= 1;
        Assert.Throws<InvalidDataException>(() => ChromeExtensionPackage.Verify(container, id));
    }

    private static byte[] Field(uint field, byte[] payload) => Join(Varint((field << 3) | 2), Varint((uint)payload.Length), payload);

    private static byte[] Varint(uint value)
    {
        var bytes = new List<byte>();
        while (value >= 128)
        {
            bytes.Add((byte)((value & 127) | 128));
            value >>= 7;
        }
        bytes.Add((byte)value);
        return bytes.ToArray();
    }

    private static byte[] LittleEndian(int value)
    {
        var bytes = new byte[4];
        BinaryPrimitives.WriteInt32LittleEndian(bytes, value);
        return bytes;
    }

    private static byte[] Join(params byte[][] arrays) => arrays.SelectMany(array => array).ToArray();
}
