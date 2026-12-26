// Generated from Tests/RegistrableRegression/main.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.RegistrableRegression;

internal static class mainFile
{
    public static long failures = 0;
    public static void expect(bool ok, string what)
    {
        if ((!ok))
        {
            failures += 1;
            print($"FAIL: {(what)}");
        }
        else
        {
            print($"ok    {(what)}");
        }
    }
}
