using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("spaces.spread")] public bool SpacesSpread { get; set; }
    [JsonPropertyName("spaces.spreadPages")] public bool SpacesSpreadPages { get; set; }
    [JsonIgnore] public bool ShowsSpacesSpread => UsesSpaces && SpacesSpread;
}

public enum SpreadPlace { Spaces, Bookmarks, Downloads, Settings, History, Archive }

public static class SpreadLayout
{
    public const double TrayWidth = 84;
    public const double PanelWidth = 200;
    public const double Gap = 10;

    public static double Width(int count, double least, double across, SpreadPlace place)
    {
        var pageWidth = place switch
        {
            SpreadPlace.Bookmarks or SpreadPlace.Archive => 460,
            SpreadPlace.Downloads => 420,
            SpreadPlace.Settings => 600,
            SpreadPlace.History => 480,
            _ => 0
        };
        var step = PanelWidth + Gap;
        var panels = Math.Max(0, count) * step;
        var whole = TrayWidth + (place == SpreadPlace.Spaces ? panels : Math.Max(panels, pageWidth + Gap));
        if (across <= 0) return Math.Max(least, whole);
        var most = Math.Max(0, across - Math.Max(320, Math.Round(across / 2, MidpointRounding.AwayFromZero)));
        if (whole <= most) return Math.Max(least, whole);
        if (place != SpreadPlace.Spaces) return Math.Max(least, most);
        var shown = Math.Max(1, Math.Floor((most - TrayWidth - PanelWidth / 2) / step));
        return Math.Max(least, Math.Min(TrayWidth + shown * step + PanelWidth / 2, most));
    }
}

public sealed partial class Browser
{
    // Predict the object ExchangeSharedPins will install without moving it or
    // creating a WebView. The destination's selected row is mapped by pin URL.
    public Tab? SharedTabInSpread(Workspace destination, string url)
    {
        var local = destination.Tabs.Find(tab => !tab.Private && tab.SharedPinUrl == url);
        if (!prefs.PinsSameTab || destination == Space) return local;
        var incoming = Session.Spaces.Where(space => space != destination && space.Profile == destination.Profile)
            .SelectMany(space => space.Tabs.Where(tab => !tab.Private && tab.SharedPinUrl == url)
                .Select(tab => (Space: space, Tab: tab)))
            .OrderByDescending(entry => entry.Space == Space).ThenByDescending(entry => entry.Tab.LastUsed)
            .FirstOrDefault();
        return incoming.Tab != null && (incoming.Space == Space || local == null || incoming.Tab.LastUsed > local.LastUsed)
            ? incoming.Tab : local;
    }

    public bool MoveSpaceInSpread(Workspace source, Workspace target)
    {
        var spaces = Session.Spaces;
        var index = spaces.IndexOf(target);
        if (!SpreadCanEdit(source) || source == target || index < 0 || source.Profile != target.Profile) return false;
        spaces.Remove(source);
        spaces.Insert(index, source);
        return true;
    }

    public TabGroup? NewGroupInSpread(Workspace space)
    {
        if (!SpreadCanEdit(space)) return null;
        var group = new TabGroup { Name = $"Group {space.Groups.Count(item => !item.PinFolder) + 1}" };
        space.Groups.Add(group);
        return group;
    }

    public bool CloseInSpread(Workspace space, Tab tab)
    {
        if (!SpreadCanEdit(space) || tab.IsPin || !space.Tabs.Contains(tab)) return false;
        if (space == Space) CloseOne(tab);
        else
        {
            if (!tab.Private && !Address.IsInternal(tab.Url)) RememberClosed(space, tab, space.Tabs.IndexOf(tab));
            RemoveSpreadTab(space, tab, preferSplit: true);
            Switcher.Forget(tab.Id);
        }
        RemoveEmptySpreadGroup(space, tab.GroupId);
        return true;
    }

    public bool MoveGroupInSpread(Workspace source, TabGroup group, Workspace target, TabGroup? onto)
    {
        if (!SpreadCanEdit(source) || !SpreadCanEdit(target) || group.PinFolder || !source.Groups.Contains(group)) return false;
        if (source == target)
        {
            if (onto is null || onto.PinFolder || onto == group || !source.Groups.Contains(onto)) return false;
            var position = source.Groups.IndexOf(onto);
            source.Groups.Remove(group);
            source.Groups.Insert(position, group);
            return true;
        }

        var members = source.Tabs.Where(tab => tab.GroupId == group.Id).ToArray();
        if (members.Any(tab => !CanMoveTabInSpread(source, tab, target)) || target.Groups.Any(item => item.Id == group.Id))
            return false;
        source.Groups.Remove(group);
        group.ParentId = null;
        target.Groups.Add(group);
        foreach (var tab in members)
        {
            RemoveSpreadTab(source, tab);
            InsertSpreadTab(target, tab, group, null);
        }
        return true;
    }

    public bool CanMoveTabInSpread(Workspace source, Tab tab, Workspace target) =>
        SpreadCanEdit(source) && SpreadCanEdit(target) && source.Tabs.Contains(tab) && !tab.IsPin &&
        (source == target || !tab.Private && !Address.IsInternal(tab.Url) && !target.Tabs.Any(item => item.Id == tab.Id));

    public bool MoveTabInSpread(Workspace source, Tab tab, Workspace target, TabGroup? group = null, Tab? onto = null)
    {
        if (!CanMoveTabInSpread(source, tab, target) || onto == tab || onto?.IsPin == true ||
            (onto != null && !target.Tabs.Contains(onto)) ||
            (group != null && (group.PinFolder || !target.Groups.Contains(group)))) return false;
        var oldGroup = tab.GroupId;
        if (source == target)
        {
            var split = source.Splits.Find(members => members.Contains(tab.Id));
            var moving = split is null ? [tab] : source.Tabs.Where(item => split.Contains(item.Id)).ToArray();
            if (moving.Any(item => item.IsPin) || (onto != null && moving.Contains(onto))) return false;
            var previousGroups = moving.Select(item => item.GroupId).Distinct().ToArray();
            var insertAfter = onto != null && oldGroup == group?.Id && source.Tabs.IndexOf(tab) < source.Tabs.IndexOf(onto);
            foreach (var item in moving) source.Tabs.Remove(item);
            var index = SpreadTabIndex(target, group, onto) + (insertAfter ? 1 : 0);
            foreach (var item in moving) item.GroupId = group?.Id;
            source.Tabs.InsertRange(index, moving);
            foreach (var previous in previousGroups) RemoveEmptySpreadGroup(source, previous);
        }
        else
        {
            RemoveSpreadTab(source, tab);
            InsertSpreadTab(target, tab, group, onto);
            RemoveEmptySpreadGroup(source, oldGroup);
        }
        if (group != null) group.Collapsed = false;
        return true;
    }

    private bool SpreadCanEdit(Workspace space) => !Session.PrivateWindow && Session.Spaces.Contains(space);

    private static void RemoveEmptySpreadGroup(Workspace space, Guid? id)
    {
        if (id.HasValue && !space.Tabs.Any(tab => tab.GroupId == id) && !space.Groups.Any(group => group.ParentId == id))
            space.Groups.RemoveAll(group => group.Id == id && !group.PinFolder);
    }

    private void RemoveSpreadTab(Workspace space, Tab tab, bool preferSplit = false)
    {
        var index = space.Tabs.IndexOf(tab);
        var split = space.Splits.Find(members => members.Contains(tab.Id));
        if (split != null)
        {
            split.Remove(tab.Id);
            space.SplitWidths.Remove(tab.Id);
            if (split.Count < 2)
            {
                space.Splits.Remove(split);
                foreach (var id in split) space.SplitWidths.Remove(id);
            }
        }
        space.Tabs.RemoveAt(index);
        if (space == Space) Selection.Remove(tab.Id);
        foreach (var item in space.Tabs.Where(item => item.OpenedFrom == tab.Id)) item.OpenedFrom = null;
        tab.OpenedFrom = null;
        if (space.ActiveId != tab.Id) return;
        var fallback = space.Tabs.Skip(index).FirstOrDefault(item => !item.IsPin && !item.PutDown) ??
            space.Tabs.Take(index).LastOrDefault(item => !item.IsPin && !item.PutDown) ?? space.Tabs.FirstOrDefault();
        space.ActiveId = preferSplit && split?.Count > 0 ? split[0] : fallback?.Id;
    }

    private static int SpreadTabIndex(Workspace space, TabGroup? group, Tab? onto)
    {
        if (onto != null) return space.Tabs.IndexOf(onto);
        if (group == null) return space.Tabs.Count;
        var last = space.Tabs.FindLastIndex(tab => !tab.IsPin && tab.GroupId == group.Id);
        if (last >= 0) return last + 1;
        return space.Tabs.FindLastIndex(tab => tab.IsPin) + 1;
    }

    private static void InsertSpreadTab(Workspace space, Tab tab, TabGroup? group, Tab? onto)
    {
        tab.GroupId = group?.Id;
        space.Tabs.Insert(SpreadTabIndex(space, group, onto), tab);
        space.ActiveId ??= tab.Id;
    }
}
