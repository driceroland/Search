// Generated from Sources/Search/BrowserPinFolders.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public bool showsPinFolderRows
    {
        get
        {
            return ((prefs.showsPinFolders && (!pinFolders.isEmpty)) && (!hidesPins));
        }
    }

    public List<PinRowLine> pinRowLines()
    {
        return Browser.pinRowLines(listedPins, folders: pinFolders, showing: activeID, keepsOpen: prefs.folderKeepsOpen);
    }

    public void arrangePinFolders()
    {
        if (!(prefs.pinFolders))
        {
            return;
        }
        var row = Browser.arrangedPins(tabs, folders: pinFolders);
        rearrangeTabs(row);
    }

    private void savePinFolders(List<PinFolder> folders)
    {
        if (!((!privateWindow)))
        {
            return;
        }
        objectWillChange.send();
        PinFolders.set(spaceID, folders, from: this);
    }

    public bool takesFolder(Tab tab)
    {
        return (((((tab.pin != null) && tab.listed) && (!tab.everywhere)) && (!tab.shy)) && (pinnedPair(of: tab) == null));
    }

    public HashSet<Guid> pinFolderSubtree(Guid id)
    {
        return PinTree.subtree(id, @in: pinFolders).union(new[] { id });
    }

    public bool hasPins(Guid inFolder)
    {
        var subtree = pinFolderSubtree(inFolder);
        return tabs.contains((__swiftArg9_0) => ((__swiftArg9_0.pin != null) && (__swiftArg9_0.pinFolder.map(subtree.contains) == true)));
    }

    public void movePinFolder(Guid id, PinTree.FolderPlace to)
    {
        var folders = pinFolders;
        if (!(PinTree.canMove(id, into: to.parent, @in: folders)))
        {
            return;
        }
        var moved = PinTree.moving(id, to: to, @in: folders);
        if (!((moved != folders)))
        {
            return;
        }
        savePinFolders(moved);
        arrangePinFolders();
        writeSession(now: true);
    }

    public void movePin(Tab tab, Guid? into, Tab.ID? anchor = null, bool after = false)
    {
        movePins(new[] { tab }, into: into, anchor: anchor, after: after);
    }

    public void movePin(Tab tab, PinTree.Place to)
    {
        movePins(carried(with: tab), into: to.folder, anchor: to.anchor, after: to.after);
    }
}
