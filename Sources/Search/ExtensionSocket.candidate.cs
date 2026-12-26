// Generated from Sources/Search/ExtensionSocket.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ExtensionSocket
{
    private static Dictionary<ObjectIdentifier, Connection> open = new Dictionary<ObjectIdentifier, Connection> {  };

    public static void connect(WKWebExtension.MessagePort port, string from, Guid profile)
    {
        var connection = new Connection(port: port, origin: $"{(Extensions.scheme)}://{(from)}", profile: profile);
        var key = new ObjectIdentifier(connection);
        open[key] = connection;
        connection.onEnd = () => { open[key] = null; };
    }

    public sealed class Connection : NSObject, URLSessionWebSocketDelegate
    {
        private readonly WKWebExtension.MessagePort port;

        private readonly string origin;

        private URLSessionWebSocketTask? task;

        private bool ended = false;

        public Action? onEnd;

        private readonly Guid profile;

        private void post(Dictionary<string, Any> message)
        {
            if (!((!port.isDisconnected)))
            {
                return;
            }
            port.sendMessage(message, completionHandler: null);
        }
    }
}
