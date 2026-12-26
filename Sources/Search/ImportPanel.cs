using System.Text.Json;
using System.Text;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private static byte[] ReadImportFile(string path, int limit)
    {
        using var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        if (input.Length > limit) throw new InvalidDataException("This browser import file is larger than 32 MiB.");
        var bytes = new byte[input.Length];
        input.ReadExactly(bytes);
        return bytes;
    }

    internal async void ImportSearchSpaces()
    {
        var picker = new OpenFileDialog { Title = "Import Search spaces", Filter = "Search spaces file|*.json" };
        if (picker.ShowDialog(this) != true) return;
        try
        {
            var result = await ImportSearchSpacesFrom(picker.FileName);
            if (result is null) return;
            static string Count(int n, string word) => n == 1 ? $"1 {word}" : $"{n:N0} {word}s";
            Status(result.Spaces + result.Pins + result.Tabs == 0 ? "Those spaces were all here already." :
                $"{Count(result.Spaces, "new space")}, {Count(result.Pins, "pin")}, {Count(result.Tabs, "tab")}.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            if (!closed) Status(error.Message);
        }
    }

    internal async Task<ImportSidebars.SpacesResult?> ImportSearchSpacesFrom(string path)
    {
        var profile = CurrentProfile;
        var bundle = await Task.Run(() => SpacesExport.Read(ReadImportFile(path, SpacesExport.Limit)));
        if (closed) return null;
        if (CurrentProfile != profile) throw new InvalidDataException("The profile changed during import. Choose the file again.");
        var before = browser.Space;
        var home = browser.Session.Spaces[0];
        var result = ImportSidebars.SearchSpaces(bundle, browser.Session, app.OtherSpaces(this), app.Library, showSharedPins: true);
        if (result.Spaces > 0) Prefs.UsesSpaces = true;
        if (!browser.Session.Spaces.Contains(home))
        {
            foreach (var tab in home.Tabs)
            {
                RemoveDocument(tab);
                if (web.Remove(tab.Id, out var existing)) existing.Dispose();
                blockedPopups.Remove(tab.Id);
            }
            app.Fetches.ForgetFolder(home.Id);
        }
        if (result.FirstSpace is { } first && browser.Session.Spaces.Contains(first) &&
            (result.Spaces > 0 || !browser.Session.Spaces.Contains(before)))
            ChangeSpace(first);
        else if (!browser.Session.Spaces.Contains(before))
            ChangeSpace(browser.Space);
        app.SpacesChanged();
        return result;
    }

    internal async void ExportSpaces()
    {
        var picker = new SaveFileDialog
        {
            Title = "Export spaces, pins, folders and open tabs", FileName = "Search Spaces",
            InitialDirectory = app.Fetches.DefaultFolder, AddExtension = true,
            Filter = "Bookmarks file for any browser|*.html|Search spaces file with colors and icons|*.json"
        };
        if (picker.ShowDialog(this) != true) return;
        try
        {
            var count = await ExportSpacesTo(picker.FileName);
            if (!closed) Status(count == 1 ? "1 space exported." : $"{count} spaces exported.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            if (!closed) Status("Couldn't save the spaces. " + error.Message);
        }
    }

    internal async Task<int> ExportSpacesTo(string path)
    {
        var bundle = app.GatherSpaces();
        await Task.Run(() =>
        {
            var data = Path.GetExtension(path).Equals(".json", StringComparison.OrdinalIgnoreCase)
                ? SpacesExport.Json(bundle) : Encoding.UTF8.GetBytes(SpacesExport.Html(bundle));
            var temp = Path.Combine(Path.GetDirectoryName(path)!, Path.GetRandomFileName());
            try
            {
                using (var output = File.Open(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    output.Write(data);
                File.Move(temp, path, overwrite: true);
            }
            finally { File.Delete(temp); }
        });
        return bundle.Profiles.Sum(profile => profile.Spaces.Count);
    }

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
                var bytes = ReadImportFile(picker.FileName, ImportArc.MaximumInput);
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
            Prefs.UsesSpaces = true;
            ChangeSpace(spaces[0]);
            Status($"Imported {spaces.Count} {(spaces.Count == 1 ? "space" : "spaces")}.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            if (!closed) Status(error.Message);
        }
    }
}
