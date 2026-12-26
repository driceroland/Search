// Generated from Sources/DevToolsFull/DeveloperQuickSource.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperQuickSource
{
    private List<(string url, string text, SourceDocument document)> documents = new List<(string url, string text, SourceDocument document)> {  };

    private static readonly long kept = 8;
}

internal struct DeveloperQuickSourceView : View
{
    public DeveloperToolsSession session;

    public DeveloperQuickSourceView(DeveloperToolsSession session)
    {
        this.session = session;
    }

    private List<SourceResource> openable
    {
        get
        {
            return (((session.resources + session.contentScripts) + session.sourceMaps.authoredResources) + session.workerScripts);
        }
    }

    private SourceEditorActions actions(SourceDocument document)
    {
        var actions = new SourceEditorActions();
        var session = session;
        actions.url = document.url;
        actions.isPretty = document.pretty;
        actions.canPrettyPrint = document.language.canPrettyPrint;
        actions.togglePretty = () => document.togglePretty();
        actions.evaluate = (__swiftArg4_0) => session.evaluate(__swiftArg4_0);
        actions.addWatch = (__swiftArg5_0) => session.debugger.addWatch(__swiftArg5_0);
        var view = this;
        actions.files = () => view.quickOpenFiles;
        actions.openFile = (__swiftArg7_0, __swiftArg7_1, __swiftArg7_2) => view.open(__swiftArg7_0, line: __swiftArg7_1, column: __swiftArg7_2);
        return actions;
    }
}
