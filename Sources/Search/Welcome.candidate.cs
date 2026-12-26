// Generated from Sources/Search/Welcome.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct WelcomePanel(long startPage, OptInForm.Phase optInStart, string optInEmail) : View
{
    public Browser browser;

    public Preferences prefs;

    private long page = 0;

    private bool forward = true;

    private ImportSource? source;

    private bool wantsPasswords = true;

    private bool wantsHistory = true;

    private bool wantsBookmarks = true;

    private bool bringing = false;

    private string? brought;

    private bool asked = false;

    private bool importsPasswords
    {
        get
        {
            return (((source ?? ImportSource.installed().first))?.importsPasswords ?? false);
        }
    }

    private bool began = false;

    private string? arcSaid;

    private long pages
    {
        get
        {
            return (offersEmail ? 5 : 4);
        }
    }

    private void finish()
    {
        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared);
        prefs.welcomed = true;
        withAnimation(Motion.settle, () => { browser.welcoming = false; });
    }

    private record struct Plate(double size) : View
    {
        public double size { get; init; } = size;
    }

    private struct Big : View
    {
        public readonly string title;

        public bool filled = false;

        public readonly Action act;

        private bool hovering = false;

        public Big(string title, bool filled = false, Action act)
        {
            this.title = title;
            this.filled = filled;
            this.act = act;
        }
    }

    private struct Choice : View
    {
        public readonly string title;

        public readonly string detail;

        public bool on;

        public bool plain = false;

        public Choice(string title, string detail, Binding<bool> on, bool plain = false)
        {
            this.title = title;
            this.detail = detail;
            _on = on;
            this.plain = plain;
        }
    }

    private record struct Way(string title, bool sidebar, Glyph glyph, bool chosen, Action pick) : View
    {
        public string title { get; init; } = title;
        public bool sidebar { get; init; } = sidebar;
        public Glyph glyph { get; init; } = glyph;
        public bool chosen { get; init; } = chosen;
        public Action pick { get; init; } = pick;
        private bool hovering = false;
    }

    private record struct Wear(Glyph glyph, long tab) : View
    {
        public Glyph glyph { get; init; } = glyph;
        public long tab { get; init; } = tab;
    }

    private struct Key : View
    {
        public readonly string keys;

        public readonly string what;

        public Key(string keys, string what)
        {
            this.keys = keys;
            this.what = what;
        }
    }
}
