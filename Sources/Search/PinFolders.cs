namespace Search.Core;

public sealed partial class Browser
{
    public IReadOnlyList<Tab> FolderPages(Guid group)
    {
        if (!prefs.PinFolderPeek || Space.Groups.Find(item => item.Id == group) is not { Collapsed: true } folder ||
            folder.PinFolder && (!prefs.PinFolders || !prefs.ShowsPinRows)) return [];
        var visible = Space.Panes;
        return Space.Tabs.Where(tab => tab.GroupId == group && tab.Pinned == folder.PinFolder)
            .OrderByDescending(tab => visible.Contains(tab.Id) ? DateTimeOffset.MaxValue : tab.Looked ? tab.LastUsed : (DateTimeOffset?)null)
            .ToArray();
    }
}
