// Generated from Sources/DevToolsFull/DeveloperIssuesIsolation.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperAriaElement
{
    public long index;

    public string label;

    public string? role;

    public List<(string name, string value)> attributes = new List<(string name, string value)> {  };

    public bool focusable = false;

    public bool containsFocusable = false;

    public bool formField = false;

    public DeveloperAriaElement(long index, string label, string? role = null, List<(string name, string value)> attributes = new List<(string name, string value)> {  }, bool focusable = false, bool containsFocusable = false, bool formField = false)
    {
        this.index = index;
        this.label = label;
        this.role = role;
        this.attributes = attributes;
        this.focusable = focusable;
        this.containsFocusable = containsFocusable;
        this.formField = formField;
    }
}

internal record struct DeveloperIsolationResponse
{
    public string requestID;

    public string url;

    public string type;

    public string? coop;

    public string? coep;

    public string? corp;

    public string? allowOrigin;

    public bool failed = false;

    public DeveloperIsolationResponse(string requestID, string url, string type, string? coop = null, string? coep = null, string? corp = null, string? allowOrigin = null, bool failed = false)
    {
        this.requestID = requestID;
        this.url = url;
        this.type = type;
        this.coop = coop;
        this.coep = coep;
        this.corp = corp;
        this.allowOrigin = allowOrigin;
        this.failed = failed;
    }
}
