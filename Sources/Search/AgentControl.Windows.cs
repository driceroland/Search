using System.Diagnostics;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace Search.Windows;

internal sealed partial class App
{
    // Only the Settings gesture creates this listener. Neither a changed preferences
    // file, a folder sync, nor an MCP launch can turn on access in a later session.
    private NamedPipeServerStream? agentListener;
    private CancellationTokenSource? agentConnection;
    private AgentBanner? agentBanner;
    internal bool AgentsEnabled => agentListener != null;
    internal bool HasAgent => agentBanner != null;
    internal static bool IsStopAgentKey(Key key, ModifierKeys mods) =>
        key == Key.OemPeriod && mods == (ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Shift);

    private static string AgentPipe(string data) => "Search-Agent-" + Convert.ToHexString(
        SHA256.HashData(Encoding.UTF8.GetBytes(Path.GetFullPath(data).ToUpperInvariant())));

    [DllImport("kernel32.dll")]
    private static extern bool GetNamedPipeClientProcessId(SafePipeHandle pipe, out uint id);
    [DllImport("kernel32.dll")]
    private static extern bool GetNamedPipeServerProcessId(SafePipeHandle pipe, out uint id);

    private static bool SameSearchProcess(PipeStream pipe, bool server)
    {
        if (!(server ? GetNamedPipeClientProcessId(pipe.SafePipeHandle, out var id)
                     : GetNamedPipeServerProcessId(pipe.SafePipeHandle, out id))) return false;
        try
        {
            using var peer = Process.GetProcessById((int)id);
            using var self = Process.GetCurrentProcess();
            return peer.SessionId == self.SessionId && Environment.ProcessPath is { } exe &&
                exe.Equals(peer.MainModule?.FileName, StringComparison.OrdinalIgnoreCase);
        }
        catch (Exception error) when (error is InvalidOperationException or ArgumentException or System.ComponentModel.Win32Exception)
        {
            return false;
        }
    }

    private static int RunAgentBridge(string data)
    {
        // A stdio client never starts the browser or displays an error dialog.
        try
        {
            using var client = new NamedPipeClientStream(".", AgentPipe(data), PipeDirection.InOut,
                PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly, TokenImpersonationLevel.Identification);
            client.Connect(2000);
            if (!SameSearchProcess(client, server: false)) return 1;
            AgentControl.RelayAsync(Console.OpenStandardInput(), Console.OpenStandardOutput(), client, CancellationToken.None)
                .GetAwaiter().GetResult();
            return 0;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or TimeoutException or
            InvalidOperationException or ArgumentException or OperationCanceledException)
        {
            return 1;
        }
    }

    internal bool SetAgentsEnabled(bool enabled)
    {
        Dispatcher.VerifyAccess();
        if (enabled == AgentsEnabled) return true;
        if (!enabled)
        {
            var listener = agentListener;
            agentListener = null;
            StopAgent();
            listener?.Dispose();
            return true;
        }
        if (exiting) return false;
        try
        {
            agentListener = new NamedPipeServerStream(AgentPipe(DataPath), PipeDirection.InOut, 1,
                PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.FirstPipeInstance | PipeOptions.CurrentUserOnly);
            _ = AcceptAgentsAsync(agentListener);
            return AgentsEnabled;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { return false; }
    }

    internal void StopAgent()
    {
        var banner = agentBanner;
        agentBanner = null;
        agentConnection?.Cancel();
        banner?.Close();
    }

    private async Task AcceptAgentsAsync(NamedPipeServerStream listener)
    {
        try
        {
            while (listener == agentListener)
            {
                await listener.WaitForConnectionAsync(stop.Token);
                if (listener != agentListener) break;
                using var connection = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
                agentConnection = connection;
                try
                {
                    if (SameSearchProcess(listener, server: true))
                    {
                        Task<AgentReply> Handle(AgentRequest request, CancellationToken token) =>
                            Dispatcher.InvokeAsync(() => AgentAction(connection, request, token)).Task.Unwrap();
                        await AgentControl.ServeAsync(listener, Handle, connection.Token);
                    }
                }
                catch (Exception error) when (error is IOException or OperationCanceledException or ObjectDisposedException) { }
                finally
                {
                    if (connection == agentConnection)
                    {
                        agentConnection = null;
                        StopAgent();
                    }
                }
                if (listener == agentListener && listener.IsConnected) listener.Disconnect();
            }
        }
        catch (Exception error) when (error is IOException or InvalidOperationException or OperationCanceledException or
            UnauthorizedAccessException) { }
        finally
        {
            if (listener == agentListener) agentListener = null;
            listener.Dispose();
        }
    }

    private Task<AgentReply> AgentAction(CancellationTokenSource connection, AgentRequest request, CancellationToken token)
    {
        if (connection != agentConnection || connection.IsCancellationRequested || token.IsCancellationRequested || !AgentsEnabled)
            return Task.FromResult(new AgentReply(false, "Search is disconnected."));
        if (request.Action == "stop")
        {
            // A protocol stop should still receive its response. A subsequent
            // open starts from an empty browser with a new approval prompt.
            var banner = agentBanner;
            agentBanner = null;
            banner?.Close();
            return Task.FromResult(new AgentReply(true, "Agent session stopped."));
        }
        if (agentBanner == null)
        {
            if (request.Action != "open")
                return Task.FromResult(new AgentReply(false, "Open an agent tab first."));
            if (front is not { IsVisible: true, PrivateWindow: false, Transient: false, IsClosed: false } owner ||
                owner.Active?.Private == true || owner.WindowState == WindowState.Minimized)
                return Task.FromResult(new AgentReply(false, "A regular Search window must be visible."));
            AgentBanner? created = null;
            created = new AgentBanner(this, owner, () =>
            {
                if (agentBanner != created) return;
                agentBanner = null;
                connection.Cancel();
            });
            created.PreviewKeyDown += (_, args) =>
            {
                if (!IsStopAgentKey(args.Key == Key.System ? args.SystemKey : args.Key, Keyboard.Modifiers)) return;
                args.Handled = true;
                StopAgent();
            };
            agentBanner = created;
            created.Show();
        }
        return agentBanner.HandleAsync(request, token);
    }
}

internal sealed partial class BrowserWindow
{
    internal void CopyAgentCommand()
    {
        if (!app.AgentsEnabled || Environment.ProcessPath is not { } exe) return;
        try
        {
            Clipboard.SetText($"\"{exe}\" --mcp --data-dir \"{app.DataPath}\"");
            Status("Local agent command copied.");
        }
        catch (COMException) { Status("The clipboard is busy."); }
    }
}
