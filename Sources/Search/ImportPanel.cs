using System.Text.Json;
using System.Text;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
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
        var bundle = await Task.Run(() => SpacesExport.Read(ImportFile.Read(path, SpacesExport.Limit)));
        if (closed) return null;
        if (CurrentProfile != profile) throw new InvalidDataException("The profile changed during import. Choose the file again.");
        return LandImport(() => ImportSidebars.SearchSpaces(bundle, browser.Session, app.OtherSpaces(this), app.Library,
            showSharedPins: true));
    }

    private ImportSidebars.SpacesResult LandImport(Func<ImportSidebars.SpacesResult> apply)
    {
        var before = browser.Space;
        var home = browser.Session.Spaces[0];
        var result = apply();
        if (result.Spaces > 0) Prefs.UsesSpaces = true;
        if (!browser.Session.Spaces.Contains(home))
        {
            foreach (var tab in home.Tabs)
            {
                RemoveDocument(tab);
                if (web.Remove(tab.Id, out var existing)) existing.Dispose();
                tab.Popups.Close();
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
            InitialDirectory = app.Fetches.FolderFor(this), AddExtension = true,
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

    internal void ImportSpaces(bool zen)
    {
        if (zen) ImportSidebar("Choose a Zen session, workspace file or places.sqlite",
            "Zen profile files|*.jsonlz4;*.baklz4;*.json;places.sqlite", path => new(ImportZen.ReadFile(path)));
        else ImportSidebar("Choose Arc's StorableSidebar.json", "Arc sidebar JSON|*.json", path => ImportArc.ReadFile(path));
    }

    internal void ImportArdia() => ImportSidebar("Choose Ardia's session.json", "Ardia session|*.json",
        path => ImportSidebars.Ardia(ImportFile.Read(path)));

    internal void ImportYab() => ImportSidebar("Choose Yab's spaces.json or session.json", "Yab spaces and session|*.json",
        path => ImportSidebars.Yab(path));

    internal void ImportDia() => ImportSidebar("Choose a Dia SQLite export", "Unencrypted Dia SQLite export|*.db;*.sqlite;*.sqlite3",
        ImportSidebars.Dia);

    internal async void ImportBrowserBookmarks()
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ImportBrowserBookmarks(); return; }
        var picker = new OpenFileDialog
        {
            Title = "Choose Chromium's Bookmarks file or Firefox or Zen's places.sqlite",
            Filter = "Browser bookmarks|Bookmarks;Bookmarks.bak;*.json;places.sqlite|All files|*.*"
        };
        if (picker.ShowDialog(this) != true) return;
        var path = picker.FileName;
        var owner = Library;
        try
        {
            var imported = await Task.Run(() => ImportFile.BrowserBookmarks(path));
            if (closed) return;
            if (owner != Library) throw new InvalidDataException("The selected profile changed during import. Choose the file again.");
            var count = ImportFile.MergeBookmarks(imported, owner.Bookmarks);
            if (count > 0) app.Dirty();
            DrawChrome();
            ShowLibrary(LibraryPage.Bookmarks);
            Status(count == 1 ? "Imported 1 bookmark." : $"Imported {count:N0} bookmarks.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or
            JsonException or ArgumentException or NotSupportedException)
        {
            if (!closed) Status(error.Message);
        }
    }

    private async void ImportSidebar(string title, string filter, Func<string, ImportSidebars.Sidebar> read)
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ImportSidebar(title, filter, read); return; }
        var picker = new OpenFileDialog { Title = title, Filter = filter };
        if (picker.ShowDialog(this) != true) return;
        try
        {
            var profile = CurrentProfile;
            var current = browser.Space;
            var path = picker.FileName;
            var sidebar = await Task.Run(() => read(path));
            if (closed) return;
            if (profile != CurrentProfile || current != browser.Space)
                throw new InvalidDataException("The selected space changed during import. Choose the file again.");
            if (sidebar.Spaces.Count == 0) { Status("No spaces were found in this file."); return; }
            var result = LandImport(() => ImportSidebars.BrowserSpaces(sidebar, browser.Session, app.OtherSpaces(this),
                app.Library, Prefs));
            Status(result.Spaces + result.Pins + result.Tabs == 0 ? "Those spaces and tabs were already here." :
                $"Imported {result.Spaces:N0} new spaces, {result.Pins:N0} pins and {result.Tabs:N0} tabs.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or
            JsonException or ArgumentException or NotSupportedException)
        {
            if (!closed) Status(error.Message);
        }
    }
}
