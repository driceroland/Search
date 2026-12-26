// Generated from Sources/Search/Accounts.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct AccountList(Browser.Suggesting asked, Action<CGRect>? onFrame = null, double top = 0) : View
{
    public Browser.Suggesting asked { get; init; } = asked;
    public Browser browser;

    public static readonly double margin = 8;

    public static readonly double least = 140;

    private bool onGlass
    {
        get
        {
            return (usesGlass && (!reduceTransparency));
        }
    }

    public bool usesGlass
    {
        get
        {
            return (((browser.glassy && (!browser.isPopup)) && (top == 0)) && ((((((((!asked.logins.isEmpty) || (!asked.passkeys.isEmpty)) || (!asked.apple.isEmpty)) || (!asked.codes.isEmpty)) || asked.appleConnect) || asked.appleOpen) || (asked.appleOffer != null))));
        }
    }

    private bool offerOnly
    {
        get
        {
            return ((((((((asked.appleOffer != null) && asked.logins.isEmpty) && asked.passkeys.isEmpty) && asked.apple.isEmpty) && asked.codes.isEmpty) && (!asked.appleConnect)) && asked.contacts.isEmpty) && asked.cards.isEmpty);
        }
    }

    private bool openOnly
    {
        get
        {
            return ((((((asked.appleOpen && asked.logins.isEmpty) && asked.passkeys.isEmpty) && asked.apple.isEmpty) && asked.codes.isEmpty) && asked.contacts.isEmpty) && asked.cards.isEmpty);
        }
    }

    private bool contactsOnly
    {
        get
        {
            return ((((((!asked.contacts.isEmpty) && asked.logins.isEmpty) && asked.passkeys.isEmpty) && asked.apple.isEmpty) && asked.codes.isEmpty) && (!asked.appleConnect));
        }
    }

    private string footer
    {
        get
        {
            if ((!asked.cards.isEmpty))
            {
                return "Saved in Search · Touch ID to fill";
            }
            if (contactsOnly)
            {
                return (asked.contacts.allSatisfy((__swiftArg1_0) => __swiftArg1_0.id.hasPrefix("saved-")) ? "Saved in Search" : "From your card in Contacts");
            }
            if ((((asked.logins.isEmpty && asked.apple.isEmpty) && asked.codes.isEmpty) && (!asked.appleConnect)))
            {
                return "Passkeys on this Mac";
            }
            if (asked.logins.isEmpty)
            {
                return "From Apple Passwords";
            }
            return (asked.apple.isEmpty ? "From your keychain" : "From your keychain and Apple Passwords");
        }
    }

    private record struct Capped(double room) : Layout
    {
        public double room { get; init; } = room;
    }

    public record struct QuietRow(string title, bool lit, Action pick) : View
    {
        public string title { get; init; } = title;
        public Action pick { get; init; } = pick;
        private bool hovering = false;
    }

    public record struct OfferRow(bool lit, Action use, Action never) : View
    {
        public Action use { get; init; } = use;
        public Action never { get; init; } = never;
        private bool hovering = false;

        private bool onCross = false;
    }

    private record struct Row(Mark mark, string name, string detail, bool lit, Action pick) : View
    {
        public Mark mark { get; init; } = mark;
        public string name { get; init; } = name;
        public string detail { get; init; } = detail;
        public Action pick { get; init; } = pick;
        private bool hovering = false;
    }
}
