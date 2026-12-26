// Generated from Sources/Search/ApplePasswordsSettings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ApplePasswordsCard(bool bare = false) : View
{
    public Preferences prefs;

    private string code = "";

    private bool typing;

    private static readonly string fillPrompt = "Turn on Fill in sign-ins in Passwords settings to see Apple Passwords suggestions.";

    public static string connectedDetail(bool kept, bool fromNextConnect = false, bool fillsPasswords)
    {
        var duration = ((kept ? "Until you disconnect or restart your Mac" : fromNextConnect) ? "Until Search quits: this connection was made before Stay connected was on. Connect again once, with a new code, to stay connected after Search quits" : "Until Search quits");
        var suggestions = (fillsPasswords ? "Accounts show under sign-in boxes, marked Apple Passwords. macOS may ask for Touch ID before filling." : fillPrompt);
        return $"{(duration)}. {(suggestions)}";
    }
}

internal record struct ApplePairingCard(Browser.ApplePairing pairing, Action<CGRect>? onFrame = null) : View
{
    public Browser.ApplePairing pairing { get; init; } = pairing;
    public Browser browser;

    public ApplePasswords apple;

    private string code = "";

    private bool typing;
}

internal record struct PairingCodeField(bool checking, Action send) : View
{
    public string code;

    private string typed = "";
}
