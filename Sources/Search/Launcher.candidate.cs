// Generated from Sources/Search/Launcher.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct LauncherKey(KeyCombo combo, ushort code)
{
    public static bool allows(KeyCombo combo)
    {
        return ((!KeyCombo.isReserved)(combo) && (combo != new KeyCombo("space")));
    }
}

internal sealed class Launcher : NSObject, ObservableObject, NSWindowDelegate
{
    public bool up = false;

    public string typed = "";

    public List<Suggestion> offers = new List<Suggestion> {  };

    public string? ending;

    public long? picked;

    private bool pickedByTyping = false;

    public long refusals = 0;

    public long focusRequest = 0;

    public string? refusal;

    private string draft = "";

    private NSRunningApplication? previous;

    private LauncherPanel? panel;

    private Any? keys;

    private Any? clicks;

    private List<NSObjectProtocol> watching = new List<NSObjectProtocol> {  };

    private bool started = false;

    public static bool benchDriven
    {
        get
        {
            return (Store.testing && Shared.prefs.bench);
        }
    }

    public bool wants
    {
        get
        {
            var prefs = Shared.prefs;
            if (!(prefs.launcher && (prefs.launcherKey != null) && (!ShortcutStore.shared.recording)))
            {
                return false;
            }
            return (up || (!Self.standsAside)(active: NSApp.isActive, windowShowing: Self.windowShowing, little: (prefs.launcherLittle || prefs.launcherInSearch)));
        }
    }

    private void say(OSStatus status, LauncherKey @for)
    {
        if (HotKey.usedByMacOS(code: @for.code, modifiers: HotKey.modifiers(of: @for.combo)))
        {
            refusal = $"{(@for.combo.display)} is used by macOS";
        }
        else
        {
            refusal = ((status == noErr) ? null : $"macOS won’t give Search {(@for.combo.display)}");
        }
    }

    public void toggle()
    {
        (up ? dismiss() : show());
    }

    public enum Away
    {
        put,
        opened,
        elsewhere,
        searchCame,
    }

    public void show()
    {
        if (!(Shared.prefs.launcher && (!up)))
        {
            return;
        }
        target = (Browsers.front.flatMap((__swiftArg3_0) => (__swiftArg3_0.isPopup ? null : __swiftArg3_0)) ?? (Browsers.primary ?? SceneSlot.shared.browser));
        up = true;
        typed = draft;
        draft = "";
        guess();
        focusRequest += 1;
        watchKeys();
        if (!((!Self.benchDriven)))
        {
            return;
        }
        present();
    }

    private LauncherPanel makePanel()
    {
        var panel = new LauncherPanel(size: new NSSize(width: (Metrics.fieldWidth + (LauncherPanel.margin * 2)), height: 460), content: new NSHostingView(rootView: new LauncherView(launcher: this)));
        panel.@delegate = this;
        return panel;
    }

    public void type(string text)
    {
        typed = text;
        guess();
    }

    public string completed
    {
        get
        {
            if ((!pickedByTyping) && (picked is { } __swiftOptional4) && offers.indices.contains(__swiftOptional4))
            {
                return offers[__swiftOptional4].key;
            }
            return (typed + ((ending ?? "")));
        }
    }

    public void stopCompleting()
    {
        ending = null;
    }

    private void go(Tab.ID to, Browser @in)
    {
        Browsers.bringBack();
        @in.bringForward(to);
        Self.bringUp(@in);
    }

    private void comeForward()
    {
        Links.comeForward(lookedAt: true);
    }
}

internal sealed class LauncherPanel : NSPanel
{
    public static readonly double margin = 32;

    public static double? room
    {
        get
        {
            return area.map((__swiftArg12_0) => ((__swiftArg12_0.height * ((1 - drop))) - (margin * 2)));
        }
    }

    private static NSRect? area
    {
        get
        {
            var mouse = NSEvent.mouseLocation;
            return ((NSScreen.screens.first((__swiftArg13_0) => new NSMouseInRect(mouse, __swiftArg13_0.frame, false)) ?? NSScreen.main))?.visibleFrame;
        }
    }

    private static readonly double drop = 0.18;
}

private struct LauncherView : View
{
    public LauncherView() { }

    public Launcher launcher;

    private double shake = 0;

    private bool refused = false;
}

private struct LauncherField : NSViewRepresentable
{
    public Launcher launcher;

    public Coordinator makeCoordinator()
    {
        return new Coordinator(launcher: launcher);
    }

    public void updateNSView(NSTextField field, Context context)
    {
        var coordinator = context.coordinator;
        coordinator.launcher = launcher;
        var want = launcher.completed;
        if ((want != coordinator.synced))
        {
            coordinator.synced = want;
            field.stringValue = want;
            coordinator.select(from: launcher.typed.count, @in: field);
        }
        if ((coordinator.answered != launcher.focusRequest))
        {
            coordinator.answered = launcher.focusRequest;
            DispatchQueue.main.async(() => coordinator.focus(field));
        }
    }

    public sealed class Coordinator : NSObject, NSTextFieldDelegate
    {
        public Launcher launcher;

        public long answered = (-1);

        public string synced = "";

        private bool deleting = false;

        public Coordinator(Launcher launcher)
        {
            this.launcher = launcher;
        }
    }
}

internal struct LauncherKeyBox : View
{
    public LauncherKeyBox() { }

    public Preferences prefs;

    private bool listening = false;

    private Any? monitor;

    private string? note;

    private bool hovering = false;

    private string label
    {
        get
        {
            if ((note is { } __swiftOptional20))
            {
                return __swiftOptional20;
            }
            if (listening)
            {
                return "Type a shortcut";
            }
            return (prefs.launcherKey?.combo.display ?? "None");
        }
    }

    private void stop()
    {
        if ((monitor is { } __swiftOptional21))
        {
            NSEvent.removeMonitor(__swiftOptional21);
        }
        monitor = null;
        listening = false;
        note = null;
        ShortcutStore.shared.recording = false;
    }
}
