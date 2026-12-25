using System.Reflection;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static class IconSource
{
    private static Stream Resource(string asset) =>
        Assembly.GetExecutingAssembly().GetManifestResourceStream("Search.Windows.Assets." + asset)
        ?? throw new InvalidOperationException("Missing Search asset " + asset);

    internal static string Text(string name)
    {
        using var stream = Resource(name);
        using var reader = new StreamReader(stream);
        return reader.ReadToEnd();
    }

    internal static System.Drawing.Icon Tray()
    {
        using var stream = Resource("Search.ico");
        using var icon = new System.Drawing.Icon(stream);
        return (System.Drawing.Icon)icon.Clone();
    }

    internal static ImageSource Window()
    {
        using var stream = Resource("Search.ico");
        return BitmapDecoder.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad).Frames[3];
    }
}
