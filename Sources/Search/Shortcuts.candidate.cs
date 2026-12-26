// Generated from Sources/Search/Shortcuts.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct KeyCombo
{
    public string key;

    public bool command = false;

    public bool shift = false;

    public bool option = false;

    public bool control = false;

    public KeyCombo(string key, bool command = true, bool shift = false, bool option = false, bool control = false)
    {
        var plus = ((key == "=") || (key == "+"));
        this.key = (plus ? "+" : key.lowercased());
        this.shift = (plus ? false : shift);
        this.command = command;
        this.option = option;
        this.control = control;
    }

    private static readonly Dictionary<ushort, string> names = new Dictionary<ushort, string> { [123] = "left", [124] = "right", [125] = "down", [126] = "up", [36] = "return", [76] = "return", [51] = "delete", [117] = "delete", [49] = "space", [48] = "tab", [53] = "escape", [122] = "f1", [120] = "f2", [99] = "f3", [118] = "f4", [96] = "f5", [97] = "f6", [98] = "f7", [100] = "f8", [101] = "f9", [109] = "f10", [103] = "f11", [111] = "f12" };

    private static readonly Dictionary<string, string> symbols = new Dictionary<string, string> { ["left"] = "←", ["right"] = "→", ["up"] = "↑", ["down"] = "↓", ["return"] = "↩", ["delete"] = "⌫", ["space"] = "Space", ["tab"] = "⇥", ["escape"] = "⎋" };

    public string display
    {
        get
        {
            return ((((((control ? "⌃" : "")) + ((option ? "⌥" : ""))) + ((shift ? "⇧" : ""))) + ((command ? "⌘" : ""))) + ((KeyCombo.symbols[key] ?? key.uppercased())));
        }
    }

    public static bool? recentSwitch(KeyCombo combo, KeyCombo? key)
    {
        if (!((key is { } __swiftOptional1)))
        {
            return null;
        }
        if ((combo == __swiftOptional1))
        {
            return false;
        }
        var unshifted = combo;
        unshifted.shift = false;
        return (((combo.shift && (!__swiftOptional1.shift)) && (unshifted == __swiftOptional1)) ? true : null);
    }

    private bool isFunctionKey
    {
        get
        {
            return (((key.count > 1) && key.hasPrefix("f")) && (checked((long)(key.dropFirst())) != null));
        }
    }

    public bool isUsable
    {
        get
        {
            return (((command || option) || control) || isFunctionKey);
        }
    }

    public bool movesCaret
    {
        get
        {
            var arrow = ((((key == "left") || (key == "right")) || (key == "up")) || (key == "down"));
            if (!(arrow && (!control)))
            {
                return false;
            }
            return (((command && (!option))) || ((option && (!command))));
        }
    }

    public static bool spacesOnCommand
    {
        get
        {
            return (Store.settings.@bool(forKey: "spaces") && Store.settings.@bool(forKey: Preferences.spacesOnCommandKey));
        }
    }

    public static bool holdsTabNumbers(NSEvent.ModifierFlags flags)
    {
        return holdsNumbers(tabNumberModifier, @in: flags);
    }

    public static bool holdsSpaceNumbers(NSEvent.ModifierFlags flags)
    {
        return holdsNumbers(spaceNumberModifier, @in: flags);
    }

    public static string tabNumbers
    {
        get
        {
            return (spacesOnCommand ? "⌃1–⌃9" : "⌘1–⌘9");
        }
    }

    public static bool isBrowserOnly(KeyCombo combo)
    {
        return new[] { new KeyCombo("w"), new KeyCombo("w", shift: true), new KeyCombo("w", option: true), new KeyCombo("t"), new KeyCombo("t", shift: true), new KeyCombo("n"), new KeyCombo("n", shift: true), new KeyCombo("space") }.contains(combo);
    }
}

internal struct Command
{
    public enum Section
    {
        app,
        @file,
        edit,
        view,
        tabs,
        spaces,
        profiles,
        bookmarks,
        history,
    }

    public static class SectionRawValues
    {
        public static string RawValue(Section value) => value switch
        {
            Section.app => "Search",
            Section.@file => "File",
            Section.edit => "Edit",
            Section.view => "View",
            Section.tabs => "Tabs",
            Section.spaces => "Spaces",
            Section.profiles => "Profiles",
            Section.bookmarks => "Bookmarks",
            Section.history => "History",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public readonly string id;

    public readonly string title;

    public readonly Section section;

    public readonly KeyCombo? baseKey;

    public readonly Action<Browser> run;

    public Command(string id, string title, Section section, KeyCombo? key, Action<Browser> run)
    {
        this.id = id;
        this.title = title;
        this.section = section;
        this.baseKey = key;
        this.run = run;
    }

    public static Command? named(string id)
    {
        return byID[id];
    }
}

internal sealed class ShortcutStore : ObservableObject
{
    private record struct Override(KeyCombo? key = null);

    private Dictionary<string, Override> changed;

    public bool recording = false;

    private Dictionary<string, Override> manifest = new Dictionary<string, Override> {  };

    private KeyCombo? defaultKey(string @for)
    {
        if (!(@for.hasPrefix("ext:")))
        {
            return Command.named(@for)?.defaultKey;
        }
        return manifest[@for]?.key.flatMap((__swiftArg3_0) => extensionKey(asking: __swiftArg3_0, @for: @for));
    }

    public KeyCombo? extensionKey(KeyCombo asking, string? @for = null)
    {
        if ((!keepsFromExtensions)(asking))
        {
            return asking;
        }
        if (!(asking.command && (!asking.control) && (asking.shift || asking.option)))
        {
            return null;
        }
        var control = asking;
        control.command = false;
        control.control = true;
        if (keepsFromExtensions(control))
        {
            return null;
        }
        if ((@for is { } __swiftOptional4))
        {
            if (changed.contains(where: (__swiftArg5_0) => (((__swiftArg5_0.key != __swiftOptional4) && __swiftArg5_0.key.hasPrefix("ext:")) && (__swiftArg5_0.value.key == control))))
            {
                return null;
            }
            if (manifest.contains(where: (__swiftArg6_0) => ((__swiftArg6_0.key != __swiftOptional4) && (((__swiftArg6_0.value.key == control) || (((__swiftArg6_0.value.key == asking) && (__swiftArg6_0.key < __swiftOptional4))))))))
            {
                return null;
            }
        }
        return control;
    }

    public bool isChanged(string id)
    {
        return (changed[id] != null);
    }

    public bool anyChanged
    {
        get
        {
            return (!changed.isEmpty);
        }
    }

    public bool keepsFromExtensions(KeyCombo combo)
    {
        return ((KeyCombo.isReserved(combo) || KeyCombo.isBrowserOnly(combo)) || Command.all.contains)((__swiftArg9_0) => (key(@for: __swiftArg9_0.id) == combo));
    }

    public void clear(string id)
    {
        set(null, @for: id);
    }

    private void set(KeyCombo? combo, string @for)
    {
        changed[@for] = ((combo == defaultKey(@for: @for)) ? null : new Override(key: combo));
        save();
        applyExtensions();
    }
}

private record struct ShortcutHelp(Func<ShortcutStore, string> text) : ViewModifier
{
    public Func<ShortcutStore, string> text { get; init; } = text;
    public View body(Content content)
    {
        return content.help(text(keys));
    }
}
