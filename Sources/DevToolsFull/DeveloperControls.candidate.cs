// Generated from Sources/DevToolsFull/DeveloperControls.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperCheckboxStyle : ToggleStyle
{
    public View makeBody(Configuration configuration)
    {
        return new Box(configuration: configuration);
    }

    private record struct Box(ToggleStyleConfiguration configuration) : View
    {
        public ToggleStyleConfiguration configuration { get; init; } = configuration;
    }
}

internal struct DeveloperSettingsHeading : View
{
    public readonly string title;

    public DeveloperSettingsHeading(string title)
    {
        this.title = title;
    }
}

internal struct DeveloperSettingsNote : View
{
    public readonly string text;

    public DeveloperSettingsNote(string text)
    {
        this.text = text;
    }
}

private struct DeveloperToolbarRowKey : EnvironmentKey
{
    public static readonly bool defaultValue = false;
}
