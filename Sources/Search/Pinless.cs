using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("tabs.outPinless")]
    public bool TabsOutPinless { get; set; }
}

public sealed partial class WindowSession
{
    [JsonPropertyName("pinless"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool Pinless { get; set; }
}

public sealed partial class Browser
{
    public bool HidesPins => !Session.PrivateWindow && Session.Pinless;
    public bool Hides(Tab tab) => HidesPins && tab.IsPin;
    public bool OffersPinless => !Session.PrivateWindow && (prefs.TabsOutPinless || HidesPins);
    public string PinlessTitle => HidesPins ? "Show Pins in This Window" : "Hide Pins in This Window";
    public IEnumerable<Tab> DrawnTabs => Space.Tabs.Where(tab => !Hides(tab));

    public void TogglePinless()
    {
        if (!OffersPinless) return;
        Session.Pinless = !Session.Pinless;
        Selection.Clear();
        LeaveHiddenPin();
    }

    // The pinned pages still belong to their space and keep their live controllers.
    public void LeaveHiddenPin()
    {
        if (Active is not { } current || !Hides(current)) return;
        if (DrawnTabs.MaxBy(tab => tab.LastUsed) is { } recent) Select(recent);
        else Open();
    }

    public WindowSession NewWindowRecord(Tab moving, bool regular)
    {
        var row = new Workspace
        {
            Id = Space.Id, Name = Space.Name, Profile = Space.Profile, Color = Space.Color, SeparateSignIns = Space.SeparateSignIns,
            Icon = Space.Icon, Gradient = Space.Gradient, Strength = Space.Strength,
            Tabs = [moving], ActiveId = moving.Id
        };
        return new WindowSession
        {
            MovingTab = true, PrivateWindow = Session.PrivateWindow,
            Pinless = regular && !Session.PrivateWindow && prefs.TabsOutPinless,
            Spaces = [row], SpaceId = row.Id
        };
    }
}
