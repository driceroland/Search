// Generated from Tests/SearchTests/ExtensionPACTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPACTests
{
    public static readonly string tailchrome = "function FindProxyForURL(url, host) {\n  if (host === \"tailchrome-proxy-auth.invalid\") return \"PROXY 127.0.0.1:62351\";\n  host = host.toLowerCase().replace(/\\.$/, \"\");\n  if (host.charAt(0) === \"[\" && host.charAt(host.length - 1) === \"]\") host = host.slice(1, -1);\n  var proxy = \"PROXY 127.0.0.1:1\";\n  var isIPv4 = /^\\d{1,3}(?:\\.\\d{1,3}){3}$/.test(host);\n  if (dnsDomainIs(host, \".tail0000.ts.net\") || host === \"tail0000.ts.net\") return proxy;\n  if (isIPv4 && isInNet(host, \"100.64.0.0\", \"255.192.0.0\")) return proxy;\n  return \"DIRECT\";\n}";
}
