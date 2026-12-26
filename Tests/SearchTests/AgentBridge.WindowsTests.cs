using System.Diagnostics;
using System.Text;
using System.Text.Json;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseAgentBridge(App app, CancellationToken token)
    {
        Check(app.IsTest && !app.AgentsEnabled && !app.HasAgent, "A new run cannot inherit agent permission.");
        var window = app.OpenWindow(new WindowSession(), show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        await Idle(window, token);
        var exe = Environment.ProcessPath!;
        var start = new ProcessStartInfo(exe)
        {
            CreateNoWindow = true, UseShellExecute = false, RedirectStandardInput = true, RedirectStandardOutput = true,
            StandardInputEncoding = new UTF8Encoding(false), StandardOutputEncoding = Encoding.UTF8,
            WorkingDirectory = AppContext.BaseDirectory
        };
        if (Path.GetFileNameWithoutExtension(exe).Equals("dotnet", StringComparison.OrdinalIgnoreCase))
            start.ArgumentList.Add(typeof(App).Assembly.Location);
        start.ArgumentList.Add("--mcp");
        start.ArgumentList.Add("--data-dir");
        start.ArgumentList.Add(app.DataPath);
        try
        {
            Check(app.SetAgentsEnabled(true), "Enabling agents starts the local listener.");
            for (var pass = 0; pass < 2; pass++)
            {
                using var process = Process.Start(start)!;
                try
                {
                    using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
                    limit.CancelAfter(TimeSpan.FromSeconds(15));
                    async Task Send(string line)
                    {
                        await process.StandardInput.WriteLineAsync(line.AsMemory(), limit.Token);
                        await process.StandardInput.FlushAsync(limit.Token);
                    }
                    async Task<JsonElement> Response()
                    {
                        var reply = await process.StandardOutput.ReadLineAsync(limit.Token);
                        if (reply == null) throw new InvalidOperationException("The Search agent bridge disconnected during discovery.");
                        using var json = JsonDocument.Parse(reply);
                        return json.RootElement.GetProperty("result").Clone();
                    }

                    await Send("""{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","clientInfo":{"name":"fixture","version":"1"},"capabilities":{}}}""");
                    Check((await Response()).GetProperty("protocolVersion").GetString() == "2025-03-26", "MCP handshake over Windows stdio.");
                    await Send("""{"jsonrpc":"2.0","id":2,"method":"tools/list"}""");
                    Check((await Response()).GetProperty("tools").GetArrayLength() == 5 && !app.HasAgent,
                        "Tool discovery does not open a window or share browser data.");
                    await Send("""{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"open","arguments":{"url":"https://agent.example/approval"}}}""");
                    while (!app.HasAgent && !process.HasExited) await Task.Delay(20, limit.Token);
                    Check(app.HasAgent, "An open request starts a separate confirmation.");
                    if (pass == 0)
                    {
                        Check(window.RunShortcut(Key.OemPeriod, ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Shift),
                            "The Stop Agent shortcut cancels a pending decision.");
                    }
                    else app.SetAgentsEnabled(false);
                    await process.WaitForExitAsync(limit.Token);
                    Check(!app.HasAgent && app.AgentsEnabled == (pass == 0),
                        "Stop disconnects the bridge. Disabling also removes the listener.");
                }
                finally
                {
                    if (!process.HasExited) process.Kill();
                }
            }
        }
        finally
        {
            app.SetAgentsEnabled(false);
            if (!window.IsClosed) window.CloseRequested();
        }
    }
}
