using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class WebMIDIWindows
{
    // Chromium routes both ordinary MIDI and SysEx to this single permission.
    // A native grant could expose output. Search grants its input-only API instead.
    internal const string BrowserArguments = "--enable-features=BlockMidiByDefault";

    internal static bool DenyNative(CoreWebView2PermissionRequestedEventArgs args)
    {
        if (args.PermissionKind != CoreWebView2PermissionKind.MidiSystemExclusiveMessages) return false;
        args.Handled = true;
        args.SavesInProfile = false;
        args.State = CoreWebView2PermissionState.Deny;
        return true;
    }

    internal static async Task HideNative(CoreWebView2 core)
    {
        core.PermissionRequested += (_, args) => DenyNative(args);
        core.FrameCreated += GuardFrame;
        await core.AddScriptToExecuteOnDocumentCreatedAsync(Hide);
        // Earlier versions handled MIDI in the generic permission card.
        // Remove saved native grants before a document can reuse them.
        var profile = core.Profile;
        var settings = await profile.GetNonDefaultPermissionSettingsAsync();
        foreach (var setting in settings)
            if (setting.PermissionKind == CoreWebView2PermissionKind.MidiSystemExclusiveMessages &&
                setting.PermissionState == CoreWebView2PermissionState.Allow)
                await profile.SetPermissionStateAsync(setting.PermissionKind, setting.PermissionOrigin, CoreWebView2PermissionState.Default);
    }

    private static void GuardFrame(object? sender, CoreWebView2FrameCreatedEventArgs args)
    {
        args.Frame.PermissionRequested += (_, request) => DenyNative(request);
        args.Frame.FrameCreated += GuardFrame;
    }
}

internal sealed partial class TabPage
{
    private static readonly JsonSerializerOptions MIDISerialization = new(JsonSerializerDefaults.Web);
    private readonly Dictionary<int, string> midiContexts = [];
    private bool midiBridgeInstalled;
    private bool midiPrompt;
    private ulong midiNavigation;
    private long midiRevision;
    private string? midiCommitted;
    private string? midiRefused;
    private MIDIGrant? midiGrant;
    internal Func<IWebMIDIInput>? MIDIInputFixture { get; set; }

    private sealed record MIDIGrant(string Token, string Context, string Origin)
    {
        internal IWebMIDIInput? Input { get; set; }
        internal bool Ready { get; set; }
    }

    private bool MIDIEnabled => WebMIDI.Offered(app.Prefs.WebMIDI, Tab.Private || owner.PrivateWindow);
    private bool CanAskForMIDI => CanAsk && owner.IsActive && control.IsVisible && !PermissionPending;

    private async Task InstallWebMIDI(CoreWebView2 core)
    {
        await WebMIDIWindows.HideNative(core);
        if (disposed || Tab.Private || owner.PrivateWindow) return;
        core.NavigationStarting += (_, args) =>
        {
            if (args.Cancel) return;
            ResetWebMIDI();
            midiNavigation = args.NavigationId;
        };
        core.ContentLoading += (_, args) =>
        {
            if (args.NavigationId == midiNavigation && !args.IsErrorPage) midiCommitted = WebMIDI.Origin(Source);
        };
        core.ProcessFailed += (_, args) =>
        {
            if (args.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited or
                CoreWebView2ProcessFailedKind.BrowserProcessExited)
            {
                midiContexts.Clear();
                ResetWebMIDI();
            }
        };
        var contexts = core.GetDevToolsProtocolEventReceiver("Runtime.executionContextCreated");
        contexts.DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var context = json.RootElement.GetProperty("context");
            if (context.GetProperty("name").GetString() == WebMIDIWindows.World &&
                context.TryGetProperty("uniqueId", out var unique) && unique.GetString() is { Length: > 0 } id)
                midiContexts[context.GetProperty("id").GetInt32()] = id;
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextDestroyed").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var context = json.RootElement.GetProperty("executionContextId").GetInt32();
            if (!midiContexts.Remove(context, out var unique)) return;
            if (midiGrant?.Context == unique) EndWebMIDI(notify: false);
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextsCleared").DevToolsProtocolEventReceived += (_, _) =>
        {
            midiContexts.Clear();
            EndWebMIDI(notify: false);
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.bindingCalled").DevToolsProtocolEventReceived += MIDIBindingCalled;
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Runtime.enable", "{}");
            if (disposed) return;
            await core.CallDevToolsProtocolMethodAsync("Runtime.addBinding", JsonSerializer.Serialize(new
            {
                name = WebMIDIWindows.Binding, executionContextName = WebMIDIWindows.World
            }));
            if (disposed) return;
            await Register(core, [], WebMIDIWindows.Bridge, WebMIDIWindows.World);
            midiBridgeInstalled = !disposed;
        }
        catch (Exception error) when (IsRegistrationError(error)) { }
    }

    private string WebMIDIDocumentStart() => midiBridgeInstalled && MIDIEnabled ? "\n" + WebMIDIWindows.Offer : "";

    private void RefreshWebMIDI()
    {
        if (MIDIEnabled) return;
        midiRevision++;
        EndWebMIDI();
    }

    private void ResetWebMIDI()
    {
        midiRevision++;
        midiRefused = midiCommitted = null;
        EndWebMIDI();
    }

    private void EndWebMIDI(bool notify = true)
    {
        if (midiGrant is not { } grant) return;
        midiGrant = null;
        if (midiPrompt) CancelPermission();
        grant.Input?.Dispose();
        if (notify && Core is { } core) _ = ReplyMIDI(core, grant.Context, new { grant.Token, Error = "AbortError" });
    }

    private async void MIDIBindingCalled(object? sender, CoreWebView2DevToolsProtocolEventReceivedEventArgs args)
    {
        if (Core is not { } core) return;
        try
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var message = json.RootElement;
            if (message.GetProperty("name").GetString() != WebMIDIWindows.Binding ||
                !midiContexts.TryGetValue(message.GetProperty("executionContextId").GetInt32(), out var context) ||
                message.GetProperty("payload").GetString() is not { Length: <= 1024 } payload)
                return;
            using var request = JsonDocument.Parse(payload);
            var data = request.RootElement;
            var token = data.GetProperty("token").GetString();
            var origin = data.GetProperty("origin").GetString();
            if (!Guid.TryParseExact(token, "D", out _) || token is null) return;
            if (data.GetProperty("action").GetString() == "close")
            {
                if (midiGrant is { } active && active.Token == token && active.Context == context && active.Origin == origin)
                    EndWebMIDI(notify: false);
                return;
            }
            if (origin is null || origin != midiCommitted || origin != WebMIDI.Origin(Source) ||
                origin == midiRefused || !MIDIEnabled || !CanAskForMIDI || midiGrant is not null)
            {
                await ReplyMIDI(core, context, new { Token = token, Error = "NotAllowedError" });
                return;
            }

            var revision = midiRevision;
            // A same-origin navigation can leave old binding messages queued.
            // Resolve the current top frame's world before showing the consent card.
            using var tree = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
            var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
            using var world = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
                JsonSerializer.Serialize(new { frameId, worldName = WebMIDIWindows.World })));
            if (revision != midiRevision || Core != core ||
                !midiContexts.TryGetValue(world.RootElement.GetProperty("executionContextId").GetInt32(), out var current) ||
                current != context || origin != WebMIDI.Origin(Source) || origin == midiRefused ||
                !MIDIEnabled || !CanAskForMIDI || midiGrant is not null)
            {
                await ReplyMIDI(core, context, new { Token = token, Error = "NotAllowedError" });
                return;
            }

            var grant = new MIDIGrant(token, context, origin);
            midiGrant = grant;
            AskForMIDI(origin, (allow, refused) =>
            {
                if (midiGrant != grant) return;
                if (!allow || !MIDIEnabled || revision != midiRevision || Core != core || origin != WebMIDI.Origin(Source))
                {
                    if (refused) midiRefused = origin;
                    midiGrant = null;
                    _ = ReplyMIDI(core, context, new { Token = token, Error = "NotAllowedError" });
                    return;
                }
                _ = StartWebMIDI(core, grant);
            });
        }
        catch (Exception error) when (MIDIError(error)) { }
    }

    private async Task StartWebMIDI(CoreWebView2 core, MIDIGrant grant)
    {
        try
        {
            var input = app.IsTest
                ? (MIDIInputFixture ?? throw new InvalidOperationException("The test supplied no MIDI input."))()
                : new WindowsMIDIInput(owner.Dispatcher);
            grant.Input = input;
            input.Changed += (inputs, messages) =>
            {
                if (midiGrant != grant || !grant.Ready || !MIDIEnabled || Core != core ||
                    grant.Origin != WebMIDI.Origin(Source)) return;
                _ = ReplyMIDI(core, grant.Context, new { grant.Token, Inputs = inputs, Messages = messages });
            };
            await input.StartAsync();
            if (midiGrant != grant || Core != core || !MIDIEnabled) return;
            grant.Ready = true;
            await ReplyMIDI(core, grant.Context, new { grant.Token, Ready = true, Inputs = input.Inputs });
        }
        catch (Exception error) when (MIDIError(error))
        {
            if (midiGrant == grant) EndWebMIDI();
        }
    }

    private static async Task ReplyMIDI(CoreWebView2 core, string context, object response)
    {
        try
        {
            var literal = JsonSerializer.Serialize(response, MIDISerialization);
            await core.CallDevToolsProtocolMethodAsync("Runtime.evaluate", JsonSerializer.Serialize(new
            {
                uniqueContextId = context, expression = "globalThis.__searchMIDIReply?.(" + literal + ")"
            }));
        }
        catch (Exception error) when (MIDIError(error)) { }
    }

    private static bool MIDIError(Exception error) => IsRegistrationError(error) ||
        error is KeyNotFoundException or TimeoutException or OperationCanceledException or UnauthorizedAccessException;

    private void AskForMIDI(string origin, Action<bool, bool> answer)
    {
        var panel = new StackPanel();
        var card = new Border
        {
            Child = panel, CornerRadius = new CornerRadius(10),
            Padding = new Thickness(15), BorderThickness = new Thickness(1), Margin = new Thickness(8),
            VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Center,
            MaxWidth = 390
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Muted");
        var title = Design.Text($"Allow {origin} to read MIDI input?", "Ink", 14);
        title.FontWeight = FontWeights.SemiBold;
        title.TextWrapping = TextWrapping.Wrap;
        title.TextTrimming = TextTrimming.None;
        title.FlowDirection = FlowDirection.LeftToRight;
        panel.Children.Add(title);
        var description = Design.Text("This page can read notes and controls from your MIDI devices, including devices you connect later, even in the background. Access ends when you reload, leave or close this page.");
        description.TextWrapping = TextWrapping.Wrap;
        description.TextTrimming = TextTrimming.None;
        description.Margin = new Thickness(0, 5, 0, 10);
        panel.Children.Add(description);

        var choices = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right, IsEnabled = false };
        var delay = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        choices.Children.Add(Design.Button("Don’t Allow", "Deny MIDI input", () => Respond(false)));
        choices.Children.Add(Design.Button("Allow", "Allow MIDI input", () => Respond(true)));
        panel.Children.Add(choices);
        delay.Tick += (_, _) => { delay.Stop(); choices.IsEnabled = true; };
        permissionAnswer = Finish;
        midiPrompt = true;
        container.Children.Add(card);
        delay.Start();

        void Respond(bool allow)
        {
            if (choices.IsEnabled && owner.IsActive) Finish(allow, true);
        }

        void Finish(bool allow, bool answered)
        {
            if (permissionAnswer != Finish) return;
            permissionAnswer = null;
            midiPrompt = false;
            delay.Stop();
            container.Children.Remove(card);
            answer(answered && allow && CanAskForMIDI, answered && !allow);
        }
    }
}
