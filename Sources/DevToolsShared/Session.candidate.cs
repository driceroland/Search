// Generated from Sources/DevToolsShared/Session.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsShared;

internal enum DevTool
{
    lighthouse,
    recorder,
    device,
}

internal static class DevToolRawValues
{
    public static string RawValue(DevTool value) => value switch
    {
        DevTool.lighthouse => "lighthouse",
        DevTool.recorder => "recorder",
        DevTool.device => "device",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal sealed class DevToolsSession : ObservableObject
{
    public static readonly string channel = "searchDeveloper";

    public DevTool? panel;

    public readonly LighthouseModel lighthouse;

    public readonly RecorderModel recorder;

    public readonly DeviceEmulation device;

    public HTTPURLResponse? response;

    private DevToolsRelay? relay;

    public DevToolsSession(WKWebView web, DevToolsOwner plugin)
    {
        this.web = web;
        this.plugin = plugin;
        lighthouse = new LighthouseModel();
        recorder = new RecorderModel();
        device = new DeviceEmulation();
        lighthouse.session = this;
        recorder.session = this;
        device.session = this;
        lighthouse.restore();
        device.restore();
    }

    public bool idle
    {
        get
        {
            return ((((panel == null) && (!device.on)) && (!recorder.busy)) && (!lighthouse.running));
        }
    }

    public Any? setting(string key)
    {
        return plugin?.host?.setting(forKey: key);
    }

    public void keep(Any? value, string key)
    {
        if (!(keeps))
        {
            return;
        }
        plugin?.host?.setSetting(value, forKey: key);
    }

    public List<WKUserScript> scripts()
    {
        return ((lighthouse.scripts() + recorder.scripts)() + device.scripts)();
    }

    public void rearm()
    {
        if ((web is { } __swiftOptional1))
        {
            plugin?.host?.rearm(__swiftOptional1);
        }
    }

    public void invalidate()
    {
        plugin?.host?.invalidate();
    }

    public void end(bool quietly = false)
    {
        lighthouse.cancel();
        recorder.end();
        device.end(reloading: (!quietly));
        listen(false);
        panel = null;
    }

    private void heard(Dictionary<string, Any> body)
    {
        recorder.heard(body);
    }
}

private sealed class DevToolsRelay : NSObject, WKScriptMessageHandler
{
    public DevToolsRelay(DevToolsSession session)
    {
        this.session = session;
    }
}

internal record struct IconButton(string icon, string help, Action act) : View
{
    public string icon { get; init; } = icon;
    public Action act { get; init; } = act;
    private bool hovering = false;
}
