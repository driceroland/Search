using System.Text.Json.Serialization;

namespace Search.Core;

public enum TabLife { Never = 0, HalfDay = 12, Day = 24, Week = 168, Month = 720 }

public sealed partial class Tab
{
    private string? name;
    private bool pinned;
    private string? sharedPinUrl;
    private Guid? groupId;

    public string? Name
    {
        get => name;
        set { if (name != null && value == null) LetGo = DateTimeOffset.UtcNow; name = value; }
    }

    public bool Pinned
    {
        get => pinned;
        set { if (pinned && !value) LetGo = DateTimeOffset.UtcNow; pinned = value; }
    }

    public string? SharedPinUrl
    {
        get => sharedPinUrl;
        set { if (sharedPinUrl != null && value == null) LetGo = DateTimeOffset.UtcNow; sharedPinUrl = value; }
    }

    public Guid? GroupId
    {
        get => groupId;
        set { if (groupId != null && value == null) LetGo = DateTimeOffset.UtcNow; groupId = value; }
    }

    // Removing a name, group or pin restarts the close clock independently
    // of the ordering used by the tab switcher.
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTimeOffset? LetGo { get; set; }
    [JsonIgnore] public DateTimeOffset LeftSince => LetGo is { } time && time > LastLook ? time : LastLook;
}

public static class Closing
{
    public static bool Due(Tab tab, Preferences prefs, DateTimeOffset now) =>
        prefs.CloseAfterHours > 0 && !tab.Private && !tab.IsPin && tab.Name == null &&
        tab.GroupId == null && tab.Draft.Length == 0 && !tab.PlayingAudio && !prefs.KeepsAwake(tab) &&
        Archive.AddressOf(tab.Url) != null && now - tab.LeftSince >= TimeSpan.FromHours(Math.Min(720, prefs.CloseAfterHours));

    // A split is one unit. Taking it apart while its other member has a
    // draft, is visible, or was just used would be irreversible.
    public static IEnumerable<Tab[]> Candidates(Workspace space, Preferences prefs, DateTimeOffset now,
        Func<Tab, bool> available)
    {
        var due = space.Tabs.Where(tab => Due(tab, prefs, now) && available(tab)).ToDictionary(tab => tab.Id);
        var taken = new HashSet<Guid>();
        foreach (var tab in due.Values)
        {
            if (!taken.Add(tab.Id)) continue;
            var split = space.Splits.Find(group => group.Contains(tab.Id));
            if (split == null) { yield return [tab]; continue; }
            taken.UnionWith(split);
            if (split.All(due.ContainsKey)) yield return split.Select(id => due[id]).ToArray();
        }
    }

    public static bool StillTogether(Workspace space, Tab[] tabs)
    {
        if (tabs.Length == 0 || !tabs.All(space.Tabs.Contains)) return false;
        var split = space.Splits.Find(group => group.Contains(tabs[0].Id));
        return split == null ? tabs.Length == 1 : split.Count == tabs.Length && tabs.All(tab => split.Contains(tab.Id));
    }
}

public sealed partial class Browser
{
    public void Retire(Workspace space, Tab[] tabs)
    {
        if (!Session.Spaces.Contains(space) || !Search.Core.Closing.StillTogether(space, tabs)) return;
        if (space == Space)
        {
            CloseTogether(() =>
            {
                foreach (var tab in tabs.Reverse()) CloseOne(tab);
            }, tabs.Length == 1 ? TabCloseAction.Single : TabCloseAction.Selected, undo: false);
            return;
        }

        // Never put parked pages into this space's Ctrl+Shift+T stack.
        foreach (var tab in tabs)
        {
            space.Tabs.Remove(tab);
            Switcher.Forget(tab.Id);
            Selection.Remove(tab.Id);
        }
        space.Splits.RemoveAll(split => split.Any(id => tabs.Any(tab => tab.Id == id)));
        if (space.Active == null)
            space.ActiveId = (space.Tabs.FirstOrDefault(tab => !tab.IsPin) ?? space.Tabs.FirstOrDefault())?.Id;
    }
}
