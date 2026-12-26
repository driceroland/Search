using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("autocorrect")]
    public bool Autocorrect { get; set; } = true;
}
