// Generated from Sources/DevToolsFull/DeveloperSourcesView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct SourceBreakpoint(long line, long column);

internal sealed class SourceDocument : ObservableObject
{
    public record struct Display(long id, string text, List<long> lineStarts, long? caret = null);

    private record struct Pretty(string text, List<long> lineStarts, List<(long line, long column)> lines, Dictionary<long, long> firstLine, Dictionary<SourceBreakpoint, long> lineAt, List<(long offset, long line)> origins);

    public readonly string url;

    public readonly SourceLanguage language;

    private readonly string original;

    private readonly List<long> originalStarts;

    private Pretty? prettyResult;

    private Dictionary<long, List<SourceToken>> tokensByID = new Dictionary<long, List<SourceToken>> {  };

    public Display display;

    public (long id, List<SourceToken> list)? tokens;

    public bool pretty = false;

    public bool formatting = false;

    public bool minified = false;

    public bool offerDismissed;

    public long caret = 0;

    public double scrollY = 0;

    public string? editedText;

    private void finishPreparing(bool minified)
    {
        this.minified = minified;
        if (Self.prettyURLs.contains(url) && (!pretty))
        {
            togglePretty();
        }
    }

    public bool offersPrettyPrint
    {
        get
        {
            return ((((minified && (!pretty)) && (!offerDismissed)) && (!formatting)) && language.canPrettyPrint);
        }
    }

    public void dismissOffer()
    {
        offerDismissed = true;
        Self.dismissedURLs.insert(url);
    }

    private void highlighted(long id, List<SourceToken> list)
    {
        tokensByID[id] = list;
        if ((display.id == id))
        {
            tokens = (id, list);
        }
    }

    private void formatted(Pretty result)
    {
        prettyResult = result;
        formatting = false;
        pretty = true;
        show(id: 1, text: result.text, starts: result.lineStarts, caret: formattedOffset(forOriginal: caret, @in: result));
    }

    private void show(long id, string text, List<long> starts, long? caret)
    {
        tokens = null;
        display = new Display(id: id, text: text, lineStarts: starts, caret: caret);
        highlight(id: id, text: text);
    }

    private long originalOffset(long ofLine, Pretty @in)
    {
        if (!((ofLine < @in.lines.count)))
        {
            return 0;
        }
        var position = @in.lines[ofLine];
        return (originalStarts[Math.Min((position.line - 1), (originalStarts.count - 1))] + position.column);
    }

    public long? shownBreakpointLine(long line, long? column)
    {
        if (!(pretty && (prettyResult is { } __swiftOptional7)))
        {
            return line;
        }
        if ((column is { } __swiftOptional8))
        {
            return __swiftOptional7.lineAt[new SourceBreakpoint(line: line, column: __swiftOptional8)];
        }
        return __swiftOptional7.firstLine[line];
    }

    public string originalText
    {
        get
        {
            return original;
        }
    }

    public (long line, long? column) breakpointTarget(long line)
    {
        if (!(pretty && (prettyResult is { } __swiftOptional9) && ((line - 1) < __swiftOptional9.lines.count) && (line > 0)))
        {
            return (line, null);
        }
        var position = __swiftOptional9.lines[(line - 1)];
        if (((__swiftOptional9.firstLine[position.line] == line) || (position.column == 0)))
        {
            return (position.line, null);
        }
        return (position.line, position.column);
    }
}

internal record struct SourceGutterMarker(DeveloperDebugger.Breakpoint.Kind kind, bool enabled, long count = 1)
{
}

internal struct DeveloperSourcePane : View
{
    public DeveloperToolsSession session;

    private SourceDocument document;

    private DeveloperDebugger debugger;

    private DeveloperCoverage coverage;

    private (InlineKey key, Dictionary<long, string> lines)? inlineAnnotations;

    private bool codeFolding = false;

    private bool scrollPastEnd = true;

    private bool inlineValuesOn = true;

    public DeveloperSourcePane(DeveloperToolsSession session, SourceDocument document)
    {
        this.session = session;
        debugger = session.debugger;
        coverage = session.coverage;
        this.document = document;
    }

    private record struct InlineKey(long generation, string url, long displayID, bool formatting, bool shown, bool enabled)
    {
        public long generation { get; init; } = generation;
        public string url { get; init; } = url;
        public long displayID { get; init; } = displayID;
        public bool formatting { get; init; } = formatting;
        public bool shown { get; init; } = shown;
        public bool enabled { get; init; } = enabled;
    }

    private InlineKey inlineKey
    {
        get
        {
            var snippetEdited = (isSnippet && (snippets.snippet(named: snippetName)?.text != document.display.text));
            var mappedEdited = (mapped && (((document.editedText != null) || workspace.needsReload.contains(document.url))));
            return new InlineKey(generation: debugger.inlineGeneration, url: document.url, displayID: document.display.id, formatting: document.formatting, shown: (((!overridden) && (!snippetEdited)) && (!mappedEdited)), enabled: inlineValuesOn);
        }
    }

    private bool canSetBreakpoints
    {
        get
        {
            return ((session.sourceResource?.type == "Script") || ((isAuthored && session.sourceMaps.isAuthoredScript(document.url))));
        }
    }

    private bool isAuthored
    {
        get
        {
            return (session.sourceResource?.type == DeveloperSourceMaps.authoredType);
        }
    }

    private bool isSnippet
    {
        get
        {
            return (session.sourceResource?.type == "Snippet");
        }
    }

    private bool overridden
    {
        get
        {
            return ((!isSnippet) && overrides.isOverridden(document.url));
        }
    }

    private bool mapped
    {
        get
        {
            return ((((!isSnippet) && (!overridden)) && (session.sourceResource?.type != "ContentScript")) && workspace.isMapped(document.url, page: session.address?.absoluteString));
        }
    }

    private bool ran = false;

    private void runSnippet(string text)
    {
        session.evaluate(text);
        ran = true;
    }

    public static string positionText(SourceTextView.Position position)
    {
        if ((position.selected == 0))
        {
            return $"Line {(position.line.formatted())}, Column {(position.column.formatted())}";
        }
        if ((position.selectedLines > 1))
        {
            return $"{(position.selectedLines.formatted())} lines, {(position.selected.formatted())} characters selected";
        }
        return $"{(position.selected.formatted())} characters selected";
    }
}

internal sealed class SourceEditorActions
{
    public bool canSetBreakpoints = false;

    public Func<long, DeveloperDebugger.Breakpoint.Kind, Action, NSViewController?>? breakpointEditor;

    public bool paused = false;

    public Func<NSViewController?>? hoverValue;

    public Action? closeTab;

    public Action? showSearch;

    public string url = "";

    public bool isPretty = false;

    public bool canPrettyPrint = false;

    public Action<string>? run;

    public Action<string>? edited;

    public Action? save;

    public Action? overrideContent;

    public Action? revealInSidebar;

    public Action<string>? addSourceMap;

    public enum IgnoreState
    {
        listed,
        byRule,
        notIgnored,
    }

    public IgnoreState? ignoreState;
}

internal record struct SourceCodeView(Dictionary<long, SourceGutterMarker> markers, bool editable, bool folding, bool scrollPastEnd, SourceEditorActions actions, Reveal? reveal, long? execution, Dictionary<long, bool> coverage, Dictionary<long, double> profile, Dictionary<long, string> inlineValues, Action<SourceTextView.Position> moved) : NSViewRepresentable
{
    public SourceDocument document;

    public record struct Reveal(long line, long? column, long serial)
    {
        public long line { get; init; } = line;
        public long? column { get; init; } = column;
        public long serial { get; init; } = serial;
    }

    public SourceContainerView makeNSView(Context context)
    {
        var container = new SourceContainerView();
        update(container);
        return container;
    }

    public void updateNSView(SourceContainerView container, Context context)
    {
        update(container);
    }
}

internal sealed class SourceContainerView : NSView
{
    public readonly SourceTextView textView;

    public readonly SourceGutterView gutter;

    public long revealed = (-1);

    public Action<double>? onScroll;

    private void scrolled()
    {
        if ((window != null))
        {
            onScroll(scrollView.contentView.bounds.origin.y);
        }
        textView.paintVisible();
        if ((textView.hoverPopover != null))
        {
            textView.closeHover();
        }
    }

    private SourceQuickOpenView? quickOpen;

    public void hideQuickOpen()
    {
        if (!((quickOpen is { } __swiftOptional23)))
        {
            return;
        }
        __swiftOptional23.removeFromSuperview();
        this.quickOpen = null;
        window?.makeFirstResponder(textView);
    }

    public bool showsQuickOpen
    {
        get
        {
            return (quickOpen != null);
        }
    }

    public void chooseQuickOpen(long row)
    {
        quickOpen?.choose(row);
    }
}

internal sealed class SourceTextView : NSTextView
{
    public record struct Position(long line = 1, long column = 1, long selected = 0, long selectedLines = 0, long offset = 0);

    public List<long> lineStarts = new List<long> { 0 };

    public long displayID = (-1);

    public long tokensID = (-1);

    private List<SourceToken> tokens = new List<SourceToken> {  };

    private static readonly long chunk = 4096;

    public Dictionary<long, SourceGutterMarker> breakpointMarkers = new Dictionary<long, SourceGutterMarker> {  };

    public Dictionary<long, bool> coverageLines = new Dictionary<long, bool> {  };

    public Dictionary<long, double> profileLines = new Dictionary<long, double> {  };

    public Dictionary<long, string> inlineValues = new Dictionary<long, string> {  };

    public long? executionOffset;

    public bool canSetBreakpoints = false;

    public SourceEditorActions? actions;

    public Action<Position>? onMove;

    public Action<string>? askQuickOpen;

    public bool foldingEnabled = false;

    public Dictionary<long, SourceFold> foldsByLine = new Dictionary<long, SourceFold> {  };

    public List<SourceFolding.FoldedLine> foldedLines = new List<SourceFolding.FoldedLine> {  };

    public long foldGeneration = 0;

    public DispatchWorkItem? hoverTimer;

    public NSPopover? hoverPopover;

    public NSRange? hoverRange;

    public long hoverSerial = 0;

    private NSTrackingArea? hoverTracking;

    public List<long> extraCarets = new List<long> {  };

    private bool keepingCarets = false;

    public bool scrollsPastEnd = false;

    private static readonly double topInset = 4;

    public void updateScrollPastEnd()
    {
        var visible = (enclosingScrollView?.contentView.bounds.height ?? 0);
        var line = (layoutManager?.defaultLineHeight(@for: Self.codeFont) ?? 14);
        var room = (scrollsPastEnd ? Math.Max(0, ((visible - line) - (Self.topInset * 2))) : 0);
        var height = (Self.topInset + (room / 2));
        if (!((Math.Abs((textContainerInset.height - height)) > 0.5)))
        {
            return;
        }
        textContainerInset = new NSSize(width: 0, height: height);
    }

    public long? flashedLine;

    private DispatchWorkItem? flashClear;

    private NSPopover? breakpointPopover;

    public void perform(NSTextFinder.Action action)
    {
        var item = new NSMenuItem();
        item.tag = action.rawValue;
        performTextFinderAction(item);
    }

    private List<NSRange> addedOccurrences = new List<NSRange> {  };

    private void apply(SourceEditing.Edit edit)
    {
        if (!(isEditable && shouldChangeText(@in: edit.range, replacementString: edit.replacement)))
        {
            return;
        }
        textStorage?.replaceCharacters(@in: edit.range, with: edit.replacement);
        didChangeText();
        setSelectedRange(edit.selection);
        scrollRangeToVisible(new NSRange(location: edit.selection.location, length: 0));
    }

    public long caretLine
    {
        get
        {
            return (lineIndex(of: selectedRange().location) + 1);
        }
    }

    public void editBreakpointAtCaret()
    {
        if (!(canSetBreakpoints))
        {
            return;
        }
        var line = caretLine;
        DeveloperDebugger.Breakpoint.Kind kind = ((breakpointMarkers[line]?.kind == DeveloperDebugger.Breakpoint.Kind.logpoint) ? DeveloperDebugger.Breakpoint.Kind.logpoint : DeveloperDebugger.Breakpoint.Kind.conditional);
        editBreakpoint(line: line, kind: kind);
    }
}

internal sealed class SourceMenuItem : NSMenuItem
{
    public Action? handler;

    public void fire()
    {
        handler();
    }
}

internal sealed class SourceGutterView : NSRulerView
{
    public static readonly double foldWidth = 12;

    public double foldColumn
    {
        get
        {
            return ((textView?.foldingEnabled == true) ? Self.foldWidth : 0);
        }
    }

    private void drawFoldMarker(bool folded, double y, double height)
    {
        double size = 6;
        var x = ((bounds.maxX - 1) - (Self.foldWidth / 2));
        var mid = ((y + min)(height, 16) / 2);
        var path = new NSBezierPath();
        if (folded)
        {
            path.move(to: new NSPoint(x: (x - (size / 3)), y: (mid - (size / 2))));
            path.line(to: new NSPoint(x: ((x + ((size * 2) / 3)) - 1), y: mid));
            path.line(to: new NSPoint(x: (x - (size / 3)), y: (mid + (size / 2))));
        }
        else
        {
            path.move(to: new NSPoint(x: (x - (size / 2)), y: (mid - (size / 3))));
            path.line(to: new NSPoint(x: (x + (size / 2)), y: (mid - (size / 3))));
            path.line(to: new NSPoint(x: x, y: ((mid + ((size * 2) / 3)) - 1)));
        }
        path.close();
        ((folded ? SourceTheme.text : SourceTheme.lineNumber)).setFill();
        path.fill();
    }

    private void drawExecutionArrow(double at, double height)
    {
        var size = Math.Min(Math.Max((height - 4), 8), 12);
        var top = (at + (((Math.Min(height, 16) - size)) / 2));
        var path = new NSBezierPath();
        path.move(to: new NSPoint(x: 1, y: (top + (size * 0.3))));
        path.line(to: new NSPoint(x: 5, y: (top + (size * 0.3))));
        path.line(to: new NSPoint(x: 5, y: top));
        path.line(to: new NSPoint(x: 10, y: (top + (size / 2))));
        path.line(to: new NSPoint(x: 5, y: (top + size)));
        path.line(to: new NSPoint(x: 5, y: (top + (size * 0.7))));
        path.line(to: new NSPoint(x: 1, y: (top + (size * 0.7))));
        path.close();
        SourceTheme.executionOutline.setFill();
        path.fill();
        SourceTheme.gutter.setStroke();
        path.lineWidth = 1;
        path.stroke();
    }
}
