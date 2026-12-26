// Generated from Sources/Search/AIAssist.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Assistant : ObservableObject, Identifiable
{
    public record struct Turn(string? question, string answer, bool done, string? failed, List<string> strays)
    {
        public string? question { get; init; } = question;
    }

    public readonly Tab.ID tab;

    public readonly AIProvider provider;

    public readonly string model;

    public readonly bool summary;

    public List<Turn> turns = new List<Turn> {  };

    public bool reading = true;

    public string draft = "";

    public string? notice;

    public string? trouble;

    public bool addressed = false;

    private AIPage.Read? read;

    private List<AIMessage> messages = new List<AIMessage> {  };

    private AIPage.Ask? waiting;

    private Task<void, Never>? task;

    public bool busy
    {
        get
        {
            return ((reading || turns.last.map)((__swiftArg1_0) => (!__swiftArg1_0.done)) ?? false);
        }
    }

    private void ask(AIPage.Ask ask)
    {
        if ((!provider.isLocal) && (!Store.settings.@bool)(forKey: $"ai.told.{(provider.rawValue)}"))
        {
            waiting = ask;
            notice = AIAssist.notice(@for: provider);
            return;
        }
        send(ask);
    }

    public void agree()
    {
        Store.settings.set(true, forKey: $"ai.told.{(provider.rawValue)}");
        notice = null;
        if ((waiting is { } __swiftOptional2))
        {
            send(__swiftOptional2);
        }
        waiting = null;
    }

    public static readonly long longest = 16_000;

    public void stop()
    {
        task?.cancel();
        task = null;
    }
}

partial class Browser
{
    public void summarizePage()
    {
        startAssistant(summary: true);
    }

    public void askAboutPage()
    {
        startAssistant(summary: false);
    }

    public void closeAssistant()
    {
        assisting?.stop();
        assisting = null;
    }
}

internal record struct AssistantPanel(bool drawn = false) : View
{
    public Browser browser;

    public Assistant assistant;

    private bool typing;

    private record struct TurnView(Assistant.Turn turn) : View
    {
        public Assistant.Turn turn { get; init; } = turn;
    }
}

internal record struct AISettings(bool drawn = false) : View
{
    public Browser browser;

    public Preferences prefs;

    private string pasted = "";

    private string? hint;

    private List<string> models = new List<string> {  };

    private bool looking = false;

    private struct Stand : View
    {
        public readonly string text;

        public bool menu = false;

        public double? width;

        public Stand(string text, bool menu = false, double? width = null)
        {
            this.text = text;
            this.menu = menu;
            this.width = width;
        }
    }
}
