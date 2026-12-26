// Generated from Sources/Search/InWindowFullScreen.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class InWindowFullScreen
{
    private record struct Client(CInt version, UnsafeRawPointer? info, Action<OpaquePointer, OpaquePointer, UnsafeRawPointer?> willEnter, Action<OpaquePointer, CGRect, CGRect, UnsafeRawPointer?> beganEnter, Action<OpaquePointer, UnsafeRawPointer?>? exit, Action<OpaquePointer, CGRect, CGRect, OpaquePointer, UnsafeRawPointer?>? beganExit);

    private sealed class ClientBox
    {
        public Client client;

        public ClientBox(Client client)
        {
            this.client = client;
        }
    }

    public static bool available
    {
        get
        {
            return (api != null);
        }
    }

    private sealed class Session
    {
        public enum Phase
        {
            entering,
            entered,
            alreadyFullScreen,
            exiting,
        }

        public Phase phase;

        public Session(PageView page, Phase phase)
        {
            this.page = page;
            this.phase = phase;
        }
    }

    private static readonly TimeInterval watchdogLimit = 30;

    public static void updatePages()
    {
        foreach (var web in Web.pages.allObjects)
        {
            update(web);
        }
    }
}
