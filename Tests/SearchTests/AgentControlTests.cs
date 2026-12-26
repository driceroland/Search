using System.Text;
using System.Text.Json;
using System.Threading.Channels;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AgentControlTests
{
    private const string Initialize = """
        {"jsonrpc":"2.0","id":"setup","method":"initialize","params":{"protocolVersion":"2025-03-26","clientInfo":{"name":"test","version":"1"},"capabilities":{}}}
        """;
    private const string Ping = """{"jsonrpc":"2.0","id":29,"method":"ping"}""";

    [Fact]
    public async Task DiscoveryAndNotificationsNeverInvokeTheBrowser()
    {
        await using var session = new Session();
        await session.SendAsync(Initialize[..32], newline: false);
        var initialized = await session.CallAsync(Initialize[32..] + "\r");
        Assert.Equal("setup", initialized.GetProperty("id").GetString());
        Assert.Equal("2025-03-26", initialized.GetProperty("result").GetProperty("protocolVersion").GetString());
        Assert.Equal("1.0.30", initialized.GetProperty("result").GetProperty("serverInfo").GetProperty("version").GetString());

        await session.SendAsync("""{"jsonrpc":"2.0","method":"notifications/initialized"}""");
        await session.SendAsync("""{"jsonrpc":"2.0","method":"tools/call","params":{"name":"read"}}""");
        var listed = await session.CallAsync("""{"jsonrpc":"2.0","id":42,"method":"tools/list"}""");
        Assert.Equal(42, listed.GetProperty("id").GetInt32());
        var tools = listed.GetProperty("result").GetProperty("tools").EnumerateArray().ToArray();
        Assert.Equal(new[] { "open", "read", "back", "forward", "stop" },
            tools.Select(tool => tool.GetProperty("name").GetString()));
        foreach (var tool in tools)
        {
            var schema = tool.GetProperty("inputSchema");
            Assert.False(schema.GetProperty("additionalProperties").GetBoolean());
            var required = schema.GetProperty("required").EnumerateArray().Select(property => property.GetString());
            Assert.Equal(tool.GetProperty("name").GetString() == "open" ? new[] { "url" } : Array.Empty<string>(), required);
        }
        Assert.Equal(29, (await session.CallAsync(Ping)).GetProperty("id").GetInt32());
        Assert.Empty(session.Requests);
    }

    [Fact]
    public async Task OnlyValidExplicitCallsReachTheHandlerInOrder()
    {
        await using var session = new Session(request => request.Action == "read"
            ? new(false, "Read declined in Search.") : new(true, "Done.\nNext line."));
        AssertError(await session.CallAsync(Call("read")), -32002);
        Assert.Empty(session.Requests);
        await session.CallAsync(Initialize);

        const string url = "https://example.test/a%20b?q=2#section";
        var opened = await session.CallAsync(Call("open", new { url }));
        Assert.Equal("call", opened.GetProperty("id").GetString());
        Assert.Equal("Done.\nNext line.", ToolText(opened));
        Assert.False(opened.GetProperty("result").GetProperty("isError").GetBoolean());
        var read = await session.CallAsync(Call("read"));
        Assert.Equal("Read declined in Search.", ToolText(read));
        Assert.True(read.GetProperty("result").GetProperty("isError").GetBoolean());

        foreach (var name in new[] { "back", "forward", "stop" })
        {
            await session.CallAsync(Call(name, new { }));
        }
        Assert.Equal(new AgentRequest[] { new("open", url), new("read"), new("back"), new("forward"), new("stop") },
            session.Requests);
    }

    [Theory]
    [InlineData("example.test")]
    [InlineData("//example.test")]
    [InlineData("http://example.test/")]
    [InlineData("file:///W:/private")]
    [InlineData("search://settings")]
    [InlineData("javascript:document.title")]
    [InlineData("https:example.test")]
    [InlineData("https:///path")]
    [InlineData("https://user:password@example.test/")]
    [InlineData("https://@example.test/")]
    [InlineData("https://%40example.test/")]
    [InlineData("https://example.test\\@elsewhere.test/")]
    [InlineData(" https://example.test/")]
    [InlineData("https://example.test/with space")]
    [InlineData("https://example.test/\nnext")]
    [InlineData("https://example.test/\u202Enext")]
    public async Task OpenRejectsInvalidAddresses(string url)
    {
        await using var session = new Session();
        await session.CallAsync(Initialize);
        AssertError(await session.CallAsync(Call("open", new { url })), -32602);
        Assert.Empty(session.Requests);
    }

    [Theory]
    [InlineData("{", -32700)]
    [InlineData("null", -32600)]
    [InlineData("[]", -32600)]
    [InlineData("""{"jsonrpc":"1.0","id":1,"method":"ping"}""", -32600)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"id":2,"method":"ping"}""", -32600)]
    [InlineData("""{"jsonrpc":"2.0","id":false,"method":"ping"}""", -32600)]
    [InlineData("""{"jsonrpc":"2.0","id":null,"method":"ping"}""", -32600)]
    [InlineData("""{"jsonrpc":"2.0","id":1.2,"method":"ping"}""", -32600)]
    [InlineData("""{"jsonrpc":"2.0","id":"\uD800","method":"ping"}""", -32700)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","clientInfo":{"name":"one","name":"two","version":"1"},"capabilities":{}}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/list","params":[]}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"open","arguments":{"url":"https://example.test/","url":"https://other.test/"}}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"open","arguments":{"url":"https://example.test/","tab":"normal"}}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"open","arguments":{"url":123}}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"open"}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"read","arguments":{"selector":"input"}}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"stop","arguments":null}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"run","arguments":{"script":"document.title"}}}""", -32602)]
    [InlineData("""{"jsonrpc":"2.0","id":1,"method":"private-secret"}""", -32601)]
    public async Task RejectsMalformedOrUnsupportedMessagesAndKeepsServing(string message, int code)
    {
        await using var session = new Session();
        await session.CallAsync(Initialize);
        var response = await session.CallAsync(message);
        AssertError(response, code);
        Assert.DoesNotContain("private-secret", response.GetRawText(), StringComparison.Ordinal);
        Assert.Equal(29, (await session.CallAsync(Ping)).GetProperty("id").GetInt32());
        Assert.Empty(session.Requests);
    }

    [Fact]
    public async Task BoundsMalformedFramesUrlsAndRepliesAndHidesHandlerExceptions()
    {
        await using var session = new Session(request => request.Action == "read"
            ? throw new InvalidOperationException("private path W:/example")
            : new(true, new string('x', 8190) + "🙂" + new string('y', 20000)));
        await session.CallAsync(Initialize);
        await session.SendBytesAsync(new byte[] { 0xC0, 0xAF, (byte)'\n' });
        AssertError(await session.ReceiveAsync(), -32700);
        AssertError(await session.CallAsync(Call("open", new { url = "https://example.test/" + new string('x', 2048) })), -32602);
        var response = await session.CallAsync(Call("read"));
        Assert.True(response.GetProperty("result").GetProperty("isError").GetBoolean());
        Assert.Equal("Search could not complete the request.", ToolText(response));
        var text = ToolText(await session.CallAsync(Call("open", new { url = "https://example.test/" })));
        Assert.Equal(new string('x', 8190) + "…", text);

        await session.SendBytesAsync(new byte[16 * 1024 + 1]);
        await session.Serving.WaitAsync(session.Token);
        Assert.Equal(2, session.Requests.Count);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task DisconnectOrFullQueueCancelsPendingHandler(bool overflow)
    {
        var entered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var cancelled = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        await using var session = new Session(async (_, token) =>
        {
            using var registration = token.Register(() => cancelled.TrySetResult());
            entered.SetResult();
            await Task.Delay(Timeout.Infinite, token);
            return new(true, "Done.");
        });
        await session.CallAsync(Initialize);
        await session.SendAsync(Call("read"));
        await entered.Task.WaitAsync(session.Token);
        var forward = Call("forward");
        if (overflow)
        {
            await session.SendAsync(string.Join('\n', Enumerable.Repeat(forward, 17)));
        }
        else
        {
            await session.SendAsync(forward);
            session.CloseInput();
        }
        await cancelled.Task.WaitAsync(session.Token);
        await session.Serving.WaitAsync(session.Token);
        Assert.Equal(new AgentRequest("read"), Assert.Single(session.Requests));
    }

    [Fact]
    public async Task RelayCarriesMcpBothWaysAndFinishesWhenStdinCloses()
    {
        await using var session = new Session();
        var initialized = await session.CallAsync(Initialize);
        Assert.Equal("2.0", initialized.GetProperty("jsonrpc").GetString());
        Assert.Equal("Done.", ToolText(await session.CallAsync(Call("open", new { url = "https://example.test/" }))));
        session.CloseInput();
        await session.Relaying.WaitAsync(session.Token);
        await session.Serving.WaitAsync(session.Token);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task RelayStopsOnPeerEofOrExternalCancellation(bool cancel)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        using var stopping = new CancellationTokenSource();
        var (stdin, _) = Duplex.Create();
        using var output = new MemoryStream();
        var (transport, peer) = Duplex.Create();
        using (stdin)
        using (transport)
        using (peer)
        {
            var relaying = AgentControl.RelayAsync(stdin, output, transport, stopping.Token);
            if (cancel)
            {
                stopping.Cancel();
                await Assert.ThrowsAnyAsync<OperationCanceledException>(() => relaying.WaitAsync(timeout.Token));
                Assert.True(relaying.IsCanceled);
            }
            else
            {
                peer.Dispose();
                await relaying.WaitAsync(timeout.Token);
            }
        }
    }

    private static string Call(string name, object? arguments = null)
    {
        object parameters = arguments is null ? new { name } : new { name, arguments };
        return JsonSerializer.Serialize(new { jsonrpc = "2.0", id = "call", method = "tools/call", @params = parameters });
    }

    private static string ToolText(JsonElement response) => response.GetProperty("result").GetProperty("content")[0].GetProperty("text").GetString()!;

    private static void AssertError(JsonElement response, int code) =>
        Assert.Equal(code, response.GetProperty("error").GetProperty("code").GetInt32());

    private sealed class Session : IAsyncDisposable
    {
        private readonly CancellationTokenSource timeout = new(TimeSpan.FromSeconds(5));
        private readonly Duplex stdin;
        private readonly Duplex relayInput;
        private readonly Duplex relayOutput;
        private readonly Duplex stdout;
        private readonly Duplex client;
        private readonly Duplex server;
        private readonly StreamReader replies;

        public CancellationToken Token => timeout.Token;
        public List<AgentRequest> Requests { get; } = [];
        public Task Serving { get; }
        public Task Relaying { get; }

        public Session(Func<AgentRequest, AgentReply>? handle = null)
            : this((request, _) => Task.FromResult(handle?.Invoke(request) ?? new(true, "Done.")))
        {
        }

        public Session(Func<AgentRequest, CancellationToken, Task<AgentReply>> handle)
        {
            (stdin, relayInput) = Duplex.Create();
            (relayOutput, stdout) = Duplex.Create();
            (client, server) = Duplex.Create();
            replies = new(stdout, leaveOpen: true);
            Serving = ServeAsync(handle);
            Relaying = RelayAsync();
        }

        private async Task ServeAsync(Func<AgentRequest, CancellationToken, Task<AgentReply>> handle)
        {
            using (server)
            {
                await AgentControl.ServeAsync(server, (request, token) =>
                {
                    Requests.Add(request);
                    return handle(request, token);
                }, Token);
            }
        }

        private async Task RelayAsync()
        {
            using (client)
            using (relayOutput)
            {
                await AgentControl.RelayAsync(relayInput, relayOutput, client, Token);
            }
        }

        public void CloseInput() => stdin.Dispose();

        public ValueTask SendBytesAsync(byte[] bytes) => stdin.WriteAsync(bytes, Token);

        public ValueTask SendAsync(string message, bool newline = true) =>
            SendBytesAsync(Encoding.UTF8.GetBytes(newline ? message + "\n" : message));

        public async Task<JsonElement> ReceiveAsync()
        {
            var line = await replies.ReadLineAsync(Token);
            Assert.NotNull(line);
            using var document = JsonDocument.Parse(line);
            return document.RootElement.Clone();
        }

        public async Task<JsonElement> CallAsync(string message)
        {
            await SendAsync(message);
            return await ReceiveAsync();
        }

        public async ValueTask DisposeAsync()
        {
            CloseInput();
            try { await Task.WhenAll(Serving, Relaying).WaitAsync(Token); }
            finally
            {
                timeout.Dispose();
                replies.Dispose();
                relayInput.Dispose();
                stdout.Dispose();
            }
        }
    }

    private sealed class Duplex(ChannelReader<byte[]> reader, ChannelWriter<byte[]> writer) : Stream
    {
        private ReadOnlyMemory<byte> remainder;

        public static (Duplex First, Duplex Second) Create()
        {
            var outgoing = Channel.CreateUnbounded<byte[]>();
            var incoming = Channel.CreateUnbounded<byte[]>();
            return (new(incoming.Reader, outgoing.Writer), new(outgoing.Reader, incoming.Writer));
        }

        public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken token = default)
        {
            if (remainder.IsEmpty)
            {
                if (!await reader.WaitToReadAsync(token)) return 0;
                if (!reader.TryRead(out var bytes)) throw new InvalidOperationException("Concurrent reads.");
                remainder = bytes;
            }
            var count = Math.Min(buffer.Length, remainder.Length);
            remainder.Span[..count].CopyTo(buffer.Span);
            remainder = remainder[count..];
            return count;
        }

        public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken token = default) =>
            writer.WriteAsync(buffer.ToArray(), token);

        protected override void Dispose(bool disposing)
        {
            if (disposing) writer.TryComplete();
            base.Dispose(disposing);
        }

        public override bool CanRead => true;
        public override bool CanSeek => false;
        public override bool CanWrite => true;
        public override long Length => throw new NotSupportedException();
        public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
        public override void Flush() { }
        public override int Read(byte[] buffer, int offset, int count) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
    }
}
