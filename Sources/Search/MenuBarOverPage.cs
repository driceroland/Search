using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("window.menuBarOver")]
    public bool MenuBarOverPage { get; set; }

    public double FullScreenMenuBarInset(double revealedHeight) =>
        MenuBarOverPage || LightsInFullScreen ? 0 : revealedHeight;
}
