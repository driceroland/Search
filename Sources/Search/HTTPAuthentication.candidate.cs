// Generated from Sources/Search/HTTPAuthentication.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct HTTPAuthSpace
{
    public readonly string scheme;

    public readonly string host;

    public readonly long port;

    public readonly string? realm;

    public readonly string method;

    public string origin
    {
        get
        {
            var standard = ((((scheme == "https") && (port == 443))) || (((scheme == "http") && (port == 80))));
            var authority = ((host.contains(":") && (!host.hasPrefix)("[")) ? $"[{(host)}]" : host);
            return ($"{(scheme)}://{(authority)}" + ((standard ? "" : $":{(port)}")));
        }
    }
}

internal record struct HTTPAuthCredential(string user, string password)
{
    public string user { get; init; } = user;
    public string password { get; init; } = password;
}

internal static class HTTPAuthentication
{
    public static bool forPage(string? pageHost, string asking)
    {
        if (!((pageHost is { } __swiftOptional1) && (!__swiftOptional1.isEmpty)))
        {
            return false;
        }
        return (__swiftOptional1.lowercased() == asking.lowercased());
    }
}

internal sealed class HTTPAuthPrompt
{
    public static Action<HTTPAuthPrompt, Action<NSApplication.ModalResponse>>? answerInTest;

    public HTTPAuthPrompt(URLProtectionSpace space, long failures, bool canRemember)
    {
        alert.messageText = $"{((new HTTPAuthSpace(space)?.origin ?? space.host))} asks you to sign in";
        alert.informativeText = (space.realm.map((__swiftArg2_0) => $"“{(__swiftArg2_0)}”") ?? "The site wants a name and a password.");
        if ((failures > 0))
        {
            alert.informativeText += "\nThat wasn't accepted. Try again.";
        }
        alert.addButton(withTitle: "Sign In");
        alert.addButton(withTitle: "Cancel");
        name.placeholderString = "Name";
        password.placeholderString = "Password";
        foreach (var field in new[] { name, password })
        {
            field.cell?.usesSingleLineMode = true;
            field.cell?.wraps = false;
            field.cell?.isScrollable = true;
        }
        name.nextKeyView = password;
        password.nextKeyView = remember;
        remember.frame = new NSRect(x: 0, y: 0, width: 260, height: 20);
        remember.isEnabled = canRemember;
        remember.toolTip = (canRemember ? "Keep this sign-in in the macOS keychain" : "This sign-in is for this session only");
        var box = new NSView(frame: new NSRect(x: 0, y: 0, width: 260, height: 84));
        new[] { name, password, remember }.forEach((__swiftArg3_0) => box.addSubview(__swiftArg3_0));
        alert.accessoryView = box;
        alert.window.initialFirstResponder = name;
    }

    public HTTPAuthCredential credential
    {
        get
        {
            return new HTTPAuthCredential(user: name.stringValue, password: password.stringValue);
        }
    }
}
