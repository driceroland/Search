// Generated from Sources/DevToolsFull/DeveloperHeaderOverridesEditor.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperHeaderOverridesEditor : View
{
    public record struct Row(string name, string value, Kind kind, bool added = false)
    {
        public enum Kind
        {
            response,
            own,
            inherited,
        }
    }

    public readonly string url;

    public readonly DeveloperLocalOverrides overrides;

    public readonly Action close;

    private List<Row> rows;

    private string? error;

    public DeveloperHeaderOverridesEditor(string url, DeveloperLocalOverrides overrides, DeveloperToolsSession? session, Action close, List<Row> initial)
    {
        this.url = url;
        this.overrides = overrides;
        this.session = session;
        this.close = close;
        _rows = new State(initialValue: initial);
    }
}

internal struct DeveloperHeadersFileEditor : View
{
    public readonly DeveloperLocalOverrides.File @file;

    public readonly DeveloperLocalOverrides overrides;

    public readonly Action close;

    private string text;

    private string? error;

    public static void present(DeveloperLocalOverrides.File @file, DeveloperLocalOverrides overrides)
    {
        DeveloperOverrideSheet.present((close) => new DeveloperHeadersFileEditor(@file: @file, overrides: overrides, close: close));
    }
}
