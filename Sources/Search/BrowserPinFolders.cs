namespace Search.Core;

public sealed partial class Browser
{
    public TabGroup? NewPinFolder(string name, Guid? parent = null)
    {
        if (!PinTree.CanMake(Space, parent)) return null;
        var folder = new TabGroup
        {
            Name = string.IsNullOrWhiteSpace(name) ? "New Folder" : name.Trim(),
            PinFolder = true, ParentId = parent
        };
        Space.Groups.Add(folder);
        if (Space.Groups.Find(group => group.Id == parent) is { } outer) outer.Collapsed = false;
        prefs.PinFolders = prefs.ListPins = true;
        return folder;
    }

    public bool MovePinFolder(TabGroup folder, Workspace target)
    {
        var source = Space;
        if (!folder.PinFolder || !source.Groups.Contains(folder) || target == source ||
            !Session.Spaces.Contains(target) || target.Profile != source.Profile) return false;
        var ids = PinTree.Subtree(source, folder.Id);
        var tabs = source.Tabs.Where(tab => tab.GroupId is Guid id && ids.Contains(id)).ToArray();
        if (target.Groups.Any(group => ids.Contains(group.Id)) ||
            tabs.Any(tab => !tab.Pinned || tab.Private || target.Tabs.Exists(item => item.Id == tab.Id) ||
                source.Splits.Any(split => split.Contains(tab.Id)))) return false;
        folder.ParentId = null;
        target.Groups.AddRange(source.Groups.Where(group => ids.Contains(group.Id)));
        source.Groups.RemoveAll(group => ids.Contains(group.Id));
        target.Tabs.InsertRange(target.Tabs.FindLastIndex(item => item.IsPin) + 1, tabs);
        foreach (var tab in tabs)
        {
            source.Tabs.Remove(tab);
            Selection.Remove(tab.Id);
        }
        if (source.Active is null)
        {
            if (source.Tabs.Where(item => !item.IsPin || !item.PutDown && !item.Waiting)
                .MaxBy(item => item.LastUsed) is { } next) Select(next);
            else Open();
        }
        return true;
    }

    public bool ShowInFoldedFolder(Tab tab, TabGroup folder, Func<Tab, bool> awake)
    {
        if (!tab.Pinned || !folder.PinFolder || !folder.Collapsed || tab.GroupId is not Guid id) return false;
        if (id == folder.Id) return tab == Active || prefs.PinFolderKeepsOpen && awake(tab);
        return tab == Active && PinTree.Ancestors(Space, id).Contains(folder.Id);
    }

    public IReadOnlyList<Tab> FolderPins(TabGroup folder)
    {
        var ids = PinTree.Subtree(Space, folder.Id);
        return Space.Tabs.Where(tab => tab.Pinned && tab.GroupId is Guid id && ids.Contains(id)).ToArray();
    }
}
