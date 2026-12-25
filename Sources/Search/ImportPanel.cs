using System.Text.Json;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal async void ImportSpaces(bool zen)
    {
        var picker = new OpenFileDialog
        {
            Title = zen ? "Choose a Zen session file" : "Choose Arc's StorableSidebar.json",
            Filter = zen ? "Zen session files|*.jsonlz4;*.baklz4;*.json" : "Arc sidebar JSON|*.json"
        };
        if (picker.ShowDialog(this) != true) return;
        try
        {
            var spaces = await Task.Run<IReadOnlyList<Workspace>>(() =>
            {
                using var input = new FileStream(picker.FileName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
                if (input.Length > ImportArc.MaximumInput)
                    throw new InvalidDataException("This browser import file is larger than 32 MB.");
                var bytes = new byte[input.Length];
                input.ReadExactly(bytes);
                return zen ? ImportZen.Read(bytes) : ImportArc.Read(bytes);
            });
            if (closed) return;
            if (spaces.Count == 0) { Status("No spaces were found in this file."); return; }
            foreach (var space in spaces)
            {
                var blank = new Tab();
                space.Tabs.Add(blank);
                space.ActiveId = blank.Id;
                browser.Session.Spaces.Add(space);
            }
            ChangeSpace(spaces[0]);
            Status($"Imported {spaces.Count} {(spaces.Count == 1 ? "space" : "spaces")}.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            if (!closed) Status(error.Message);
        }
    }
}
