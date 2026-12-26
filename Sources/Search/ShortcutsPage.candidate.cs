// Generated from Sources/Search/ShortcutsPage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct ShortcutsPage : View
{
    public ShortcutsPage() { }

    public Browser browser;

    public ShortcutStore store;

    public Preferences prefs;

    private string hunt = "";

    private bool hunting;

    private string numbersNote
    {
        get
        {
            if ((prefs.usesSpaces && prefs.spacesOnCommand))
            {
                return "The ninth is the last. ⌘1–⌘9 switch spaces: Settings › Spaces & Pins";
            }
            return (prefs.usesSpaces ? "The ninth is the last. To switch spaces with them instead: Settings › Spaces & Pins" : "The ninth is the last. With spaces on, they can switch spaces instead");
        }
    }
}

private record struct FixedKey(string text) : View
{
    public string text { get; init; } = text;
}

private record struct KeyBox(Browser browser, string id) : View
{
    public Browser browser { get; init; } = browser;
    public string id { get; init; } = id;
    public ShortcutStore store;

    private bool listening = false;

    private Any? monitor;

    private string? note;

    private bool hovering = false;

    private KeyCombo? taking;

    private void stop()
    {
        if ((monitor is { } __swiftOptional1))
        {
            NSEvent.removeMonitor(__swiftOptional1);
        }
        monitor = null;
        listening = false;
        note = null;
        taking = null;
        store.recording = false;
    }
}
