// Generated from Tests/HistoryRegression/Stubs.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.HistoryRegression;

internal sealed class ChangePublisher
{
    public void send()
    {
        ChangePublisher.sent += 1;
    }
}

internal sealed class Favicons
{
    public void forget(Uri url)
    {
    }
}

internal enum AddressCommand
{
    settings,
}

internal static class Store
{
    public static Uri @file(string name)
    {
        return folder.appendingPathComponent(name);
    }
}

internal static class InternalPage
{
    public static readonly string scheme = "search";
}
