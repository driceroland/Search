// Generated from Sources/Search/ExtensionProxyAuth.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ExtensionProxyAuth
{
    private sealed class Ear
    {
        public readonly string extensionID;

        public readonly WKWebExtension.MessagePort port;

        public bool listening = false;

        public bool worker = false;

        public Ear(string extensionID, WKWebExtension.MessagePort port, WKWebExtensionContext context, Extensions owner)
        {
            this.extensionID = extensionID;
            this.port = port;
            this.context = context;
            this.owner = owner;
        }
    }

    private static Dictionary<ObjectIdentifier, Ear> ears = new Dictionary<ObjectIdentifier, Ear> {  };

    private static Dictionary<string, (ObjectIdentifier ear, CheckedContinuation<ProxyCredentials?, Never> done)> pending = new Dictionary<string, (ObjectIdentifier ear, CheckedContinuation<ProxyCredentials?, Never> done)> {  };

    private static List<Ear> listening(string extensionID)
    {
        return ears.values.filter((__swiftArg1_0) => (((__swiftArg1_0.extensionID == extensionID) && __swiftArg1_0.listening) && (!__swiftArg1_0.port.isDisconnected)));
    }
}
