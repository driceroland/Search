// Generated from Sources/Search/Passwords.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct PasswordsPanel : View
{
    public PasswordsPanel() { }

    public Browser browser;

    private bool hunting;

    private string? open;

    private bool adding = false;

    private record struct Site(string host, List<Kept> logins, bool open, Action toggle, Action<Kept> copy, Action<Kept> forget) : View
    {
        public string host { get; init; } = host;
        public List<Kept> logins { get; init; } = logins;
        public bool open { get; init; } = open;
        public Action toggle { get; init; } = toggle;
        public Action<Kept> copy { get; init; } = copy;
        public Action<Kept> forget { get; init; } = forget;
        private bool hovering = false;
    }

    private record struct Account(Kept login, Action copy, Action forget) : View
    {
        public Kept login { get; init; } = login;
        public Action copy { get; init; } = copy;
        public Action forget { get; init; } = forget;
        private bool hovering = false;

        private bool shown = false;

        private string? secret;

        private DispatchWorkItem? hide;

        private void conceal()
        {
            hide?.cancel();
            shown = false;
            secret = null;
        }
    }

    private record struct AddForm(Action done) : View
    {
        public Action done { get; init; } = done;
        public Browser browser;

        private string site = "";

        private string user = "";

        private string password = "";

        private long? focus;
    }
}
