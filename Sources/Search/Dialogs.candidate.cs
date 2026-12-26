// Generated from Sources/Search/Dialogs.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FileChoice
{
    private Action<List<Uri>?>? reply;

    public FileChoice(Action<List<Uri>?> reply)
    {
        this.reply = reply;
    }

    public void answer(List<Uri>? urls)
    {
        var reply = reply;
        this.reply = null;
        reply(urls);
    }
}

internal sealed class HeldQuestion
{
    private readonly Action show;

    private Action? drop;

    public readonly bool travels;

    public HeldQuestion(Action show, Action drop, bool travels = false)
    {
        this.show = show;
        this.drop = drop;
        this.travels = travels;
    }

    public void present()
    {
        if (!((drop != null)))
        {
            return;
        }
        drop = null;
        show();
    }

    public void dismiss()
    {
        var drop = drop;
        this.drop = null;
        drop();
    }
}

internal sealed class PaneQuestion : Identifiable
{
    public readonly Tab.ID tab;

    public readonly string host;

    public readonly string message;

    public readonly Kind kind;

    private Action<bool, string?>? reply;

    public PaneQuestion(Tab.ID tab, string host, string message, Kind kind, Action<bool, string?> reply)
    {
        this.tab = tab;
        this.host = host;
        this.message = message;
        this.kind = kind;
        this.reply = reply;
    }

    public void answer(bool ok, string? text = null)
    {
        var reply = reply;
        this.reply = null;
        reply(ok, text);
    }
}

partial class Browser
{
    private void askInPane(Tab tab, WKFrameInfo frame, string message, PaneQuestion.Kind kind, Action<bool, string?> reply)
    {
        var host = frame.securityOrigin.host;
        paneQuestions.append(new PaneQuestion(tab: tab.id, host: host, message: message, kind: kind, reply: reply));
    }

    public void answer(PaneQuestion question, bool ok, string? text = null)
    {
        question.answer(ok: ok, text: text);
        paneQuestions.removeAll((__swiftArg1_0) => (__swiftArg1_0.id == question.id));
    }

    public void webView(WKWebView webView, long webContentProcessDidTerminateWithReason)
    {
        pageProcessEnded(webView, new PageEnd(webKit: webContentProcessDidTerminateWithReason));
    }
}

internal static class DialogsFile
{
    public static NSWindow? window(WKWebView @for)
    {
        return (@for.window ?? (NSApp.mainWindow ?? NSApp.windows.first))((__swiftArg13_0) => ((__swiftArg13_0.contentView != null) && __swiftArg13_0.isVisible));
    }
    public static List<string> askedInTest = new List<string> {  };
    public static bool isLoopback(string host)
    {
        if ((((host == "localhost") || (host == "::1")) || (host == "[::1]")))
        {
            return true;
        }
        var parts = host.split(separator: ".", omittingEmptySubsequences: false);
        if (!((parts.count == 4) && parts.allSatisfy((__swiftArg14_0) => (checked((byte)(__swiftArg14_0)) != null))))
        {
            return false;
        }
        return (parts[0] == "127");
    }
}
