using System.Text.Json.Serialization;

namespace Search.Core;

public enum AddressWidth { Small, Medium }

public sealed partial class Preferences
{
    [JsonPropertyName("address.pageColour"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool PageColourAddress { get; set; }
    [JsonIgnore] public bool TintsAddress => !ShowFullAddress || PageColourAddress;

    [JsonIgnore] public AddressWidth AddressWidth { get; set; }
    [JsonPropertyName("address.width")]
    public string AddressWidthName
    {
        get => AddressWidth == AddressWidth.Medium ? "medium" : "small";
        set => AddressWidth = value == "medium" ? AddressWidth.Medium : AddressWidth.Small;
    }
    [JsonIgnore] public double AddressLineWidth => AddressWidth == AddressWidth.Medium ? 340 : 220;
    [JsonIgnore] public bool Toolbar => Layout == TabLayout.Sidebar && AlwaysShowAddress && AddressAbovePage;

    public void ToggleToolbar()
    {
        if (Layout != TabLayout.Sidebar) return;
        if (Toolbar) AlwaysShowAddress = false;
        else AddressAbovePage = AlwaysShowAddress = true;
    }
}
