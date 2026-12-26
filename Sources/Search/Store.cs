using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed class Store(string directory)
{
    public string DirectoryPath { get; } = Path.GetFullPath(directory);
    public string? ReadWarning { get; private set; }

    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public T Read<T>(string name, Func<T> fallback)
    {
        var path = Path.Combine(DirectoryPath, name + ".json");
        try
        {
            using var stream = File.OpenRead(path);
            return JsonSerializer.Deserialize<T>(stream, Options) ?? fallback();
        }
        catch (FileNotFoundException) { }
        catch (DirectoryNotFoundException) { }
        catch (JsonException)
        {
            ReadWarning = $"Search recovered from an unreadable {name} file.";
            try
            {
                using var stream = File.OpenRead(path + ".bak");
                return JsonSerializer.Deserialize<T>(stream, Options) ?? fallback();
            }
            catch (Exception error) when (error is JsonException or IOException) { }
        }

        return fallback();
    }

    public void Write<T>(string name, T value, bool keepBackup = true)
    {
        Directory.CreateDirectory(DirectoryPath);
        var path = Path.Combine(DirectoryPath, name + ".json");
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            using (var stream = File.Open(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                JsonSerializer.Serialize(stream, value, Options);
                stream.Flush(flushToDisk: true);
            }
            if (!keepBackup)
                File.Delete(path + ".bak");
            if (File.Exists(path))
                File.Replace(temp, path, keepBackup ? path + ".bak" : null);
            else
                File.Move(temp, path);
        }
        finally
        {
            if (File.Exists(temp))
                File.Delete(temp);
        }
    }
}
