using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static class SleepResources
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Power
    {
        public byte Ac, Flags, Percent, Saver;
        public uint Remaining, Lifetime;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Memory
    {
        public uint Length, Load;
        public ulong Physical, Free, Swap, FreeSwap, Virtual, FreeVirtual, Extended;
    }

    [DllImport("kernel32.dll")]
    private static extern bool GetSystemPowerStatus(out Power power);
    [DllImport("kernel32.dll")]
    private static extern bool GlobalMemoryStatusEx(ref Memory memory);

    internal static bool Saving => GetSystemPowerStatus(out var power) && power.Saver == 1;
    internal static MemoryPressure Pressure()
    {
        var memory = new Memory { Length = (uint)Marshal.SizeOf<Memory>() };
        if (!GlobalMemoryStatusEx(ref memory)) return MemoryPressure.Normal;
        // Windows reports memory load in whole percents. Reserve the immediate
        // pass for a critically low physical-memory margin.
        return memory.Load switch { >= 97 => MemoryPressure.Critical, >= 90 => MemoryPressure.Warning, _ => MemoryPressure.Normal };
    }
}

internal readonly record struct SleepCheck(bool Typed, string? Busy, bool MayNotify, double X, double Y, ulong Revision);

internal sealed partial class TabPage
{
    private bool protectingDevTools;
    private bool sleepHeldDraft;
    private bool suspending;
    private bool sleepNeedsRefresh;
    private bool retryingWake;
    private bool wakeForActivity;
    private ulong sleepRevision;
    private readonly string sleepProbe = "__searchCanRest" + Guid.NewGuid().ToString("N");
    private const string WakeFailure = "Search couldn't wake this tab. Try selecting it again or reload the page.";

    internal void OpenSleepProtectedDevTools()
    {
        if (Core is not { } core) return;
        core.OpenDevToolsWindow();
        protectingDevTools = true;
    }

    // Only the draft flag crosses the browser boundary. Never ask for text,
    // a file name, or the contents of the user's session storage.
    private async Task InstallSleepGuard(CoreWebView2 core)
    {
        Tab.Suspended = false;
        var drafts = PageDrafts.Script.Replace("window.webkit.messageHandlers.officeDrafts.postMessage(true);", "void 0;",
            StringComparison.Ordinal);
        core.WebMessageReceived += SleepActivityChanged;
        core.FrameCreated += WatchSleepFrame;
        // The native event is an immediate invalidation when a picker opens.
        // The probe tracks the resulting request and stream through their end.
        try { core.ScreenCaptureStarting += (_, _) => sleepRevision++; }
        catch (Exception error) when (IsSleepRuntimeError(error)) { }
        await core.AddScriptToExecuteOnDocumentCreatedAsync(drafts + "\n" + SleepProbeScript(sleepProbe) +
            "\n" + TabUndoScript(sleepProbe));
    }

    private void WatchSleepFrame(object? sender, CoreWebView2FrameCreatedEventArgs args)
    {
        var frame = args.Frame;
        sleepRevision++;
        frame.ContentLoading += (_, _) => sleepRevision++;
        frame.Destroyed += (_, _) => sleepRevision++;
        frame.WebMessageReceived += SleepActivityChanged;
        try { frame.FrameCreated += WatchSleepFrame; }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException) { }
    }

    private void SleepActivityChanged(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (disposed) return;
        var message = args.WebMessageAsJson;
        if (message == $"\"{sleepProbe}:close-undo\"" || message == $"\"{sleepProbe}:close-undo-cancel\"")
        {
            owner.CloseUndoFromPage(this, message == $"\"{sleepProbe}:close-undo\"");
            return;
        }
        var active = message == $"\"{sleepProbe}:busy\"";
        if (!active && message != $"\"{sleepProbe}:idle\"") return;
        // Revoke an earlier answer while another frame or split pane is answering.
        sleepRevision++;
        if (active && !(Tab.Waiting && Tab.SharedPinUrl != null)) WakeIfNeeded(keepRunning: true);
    }

    // WebView2 supplies live audio state and can decline a suspend request. Its
    // permission and screen-picker events do not describe the lifetime of a stream.
    internal static string SleepProbeScript(string probe) => $$"""
            (() => {
              const draft = globalThis.__officeDrafts;
              const post = globalThis.chrome?.webview?.postMessage?.bind(globalThis.chrome.webview);
              const tracks = new Set(), sources = new WeakMap(), peers = new Set(), extra = new Set();
              let requesting = 0, last = null;

              function activity() {
                let calling = false, sharing = false;
                for (const ref of tracks) {
                  const track = ref.deref();
                  if (!track || track.readyState === "ended") tracks.delete(ref);
                  else if (sources.get(track) === "screen") sharing = true;
                  else calling = true;
                }
                for (const ref of peers) {
                  const peer = ref.deref();
                  if (!peer || peer.connectionState === "closed") peers.delete(ref);
                  else if (["connecting", "connected", "disconnected"].includes(peer.connectionState)) {
                    calling ||= peer.getTransceivers().some(({currentDirection, sender, receiver}) =>
                      ((currentDirection === "sendrecv" || currentDirection === "sendonly") && sender.track?.readyState === "live") ||
                      ((currentDirection === "sendrecv" || currentDirection === "recvonly") && receiver.track?.readyState === "live"));
                  }
                }
                return calling ? "on a call" : sharing ? "recording the screen" : requesting ? "a question waiting" : null;
              }

              function changed() {
                const now = activity();
                if (now === last) return;
                last = now;
                try { post?.("{{probe}}:" + (now ? "busy" : "idle")); } catch {}
              }

              function observe(track, source) {
                if (sources.has(track)) return;
                sources.set(track, source);
                tracks.add(new WeakRef(track));
                track.addEventListener("ended", changed, { once: true });
              }

              function wrap(prototype, name, after) {
                const method = prototype?.[name];
                if (typeof method !== "function") return;
                prototype[name] = new Proxy(method, { apply(method, target, args) {
                  const result = Reflect.apply(method, target, args);
                  try { after(target, result); } catch {}
                  return result;
                } });
              }

              for (const [name, source] of [["getUserMedia", "device"], ["getDisplayMedia", "screen"]]) {
                wrap(globalThis.MediaDevices?.prototype, name, (_, result) => {
                  requesting++;
                  changed();
                  result.then(stream => {
                    requesting--;
                    for (const track of stream.getTracks()) observe(track, source);
                    changed();
                  }, () => { requesting--; changed(); });
                });
              }
              wrap(globalThis.MediaStreamTrack?.prototype, "stop", changed);
              wrap(globalThis.MediaStreamTrack?.prototype, "clone", (track, copy) => {
                if (sources.has(track)) observe(copy, sources.get(track));
                changed();
              });
              wrap(globalThis.MediaStream?.prototype, "clone", (stream, copy) => {
                const original = stream.getTracks();
                copy.getTracks().forEach((track, i) => {
                  if (sources.has(original[i])) observe(track, sources.get(original[i]));
                });
                changed();
              });

              const Peer = globalThis.RTCPeerConnection;
              if (Peer) {
                wrap(Peer.prototype, "close", changed);
                const observed = new Proxy(Peer, { construct(Peer, args, type) {
                  const peer = Reflect.construct(Peer, args, type);
                  peers.add(new WeakRef(peer));
                  for (const event of ["connectionstatechange", "signalingstatechange", "negotiationneeded", "track"])
                    peer.addEventListener(event, changed);
                  return peer;
                } });
                if (globalThis.webkitRTCPeerConnection === Peer) globalThis.webkitRTCPeerConnection = observed;
                globalThis.RTCPeerConnection = observed;
              }

              document.addEventListener("change", e => {
                if (!e.isTrusted) return;
                const el = e.composedPath()[0];
                if (el instanceof HTMLSelectElement || el instanceof HTMLInputElement &&
                    ["password","file","checkbox","radio"].includes(el.type)) extra.add(new WeakRef(el));
              }, true);
              Object.defineProperty(globalThis, "{{probe}}", { value: () => {
                if (typeof draft !== "function") return null;
                let typed = draft() === true;
                for (const ref of extra) {
                  const el = ref.deref();
                  if (!el || !el.isConnected) { extra.delete(ref); continue; }
                  if (el instanceof HTMLSelectElement) typed ||= [...el.options].some(o => o.selected !== o.defaultSelected);
                  else if (el.type === "checkbox" || el.type === "radio") typed ||= el.checked !== el.defaultChecked;
                  else typed ||= !!el.value && el.value !== el.defaultValue;
                }
                const busy = activity() ?? (document.pictureInPictureElement ? "its video is out" :
                  [...document.querySelectorAll("audio, video")].some(m => !m.paused && !m.ended) ? "playing media" : null);
                return [typed, busy, globalThis.Notification?.permission === "granted", scrollX, scrollY];
              } });
            })();
            """;

    internal string? BusyReason()
    {
        if (disposed || Core == null) return "no page";
        if (suspending) return "still going to sleep";
        if (wakeForActivity) return "still waking up";
        if (protectingDevTools || WebInspectorOpen) return "a developer tool is open";
        if (PermissionPending) return "a question waiting";
        if (Loading) return "still loading";
        if (InPicture || owner.PageFillsScreen(this)) return "its video is out";
        if (Tab.PlayingAudio || Core.IsDocumentPlayingAudio) return "playing sound";
        return null;
    }

    internal bool LeftLongEnough(DateTimeOffset now, TimeSpan wait, bool pressure) =>
        Player.LeftLongEnough(Tab.LastLook, lastHeard, now, wait, pressure);

    internal ulong SleepDocument => currentNavigationId;
    internal (ulong Navigation, ulong Activity) SleepState => (SleepDocument, sleepRevision);

    internal async Task<SleepCheck?> CheckSleep()
    {
        if (Core is not { } core || disposed) return null;
        var script = $"globalThis.{sleepProbe}?.()";
        var document = SleepState;
        try
        {
            if (core.IsSuspended)
                return wakeForActivity ? null : new SleepCheck(sleepHeldDraft, null, false, Tab.ScrollX, Tab.ScrollY, document.Activity);
            // Some WebView2 builds leave a detached srcdoc frame in the set
            // before (or without) delivering its Destroyed event.
            mediaFrames.RemoveWhere(frame => frame.IsDestroyed() != 0);
            var frames = mediaFrames.ToArray();
            var answers = await Task.WhenAll(frames.Select(frame => frame.ExecuteScriptAsync(script))
                .Prepend(core.ExecuteScriptAsync(script))).WaitAsync(TimeSpan.FromSeconds(2));
            if (disposed || SleepState != document || !mediaFrames.SetEquals(frames)) return null;
            var typed = false;
            string? busy = null;
            bool notify = false;
            double x = 0, y = 0;
            for (var index = 0; index < answers.Length; index++)
            {
                using var result = JsonDocument.Parse(answers[index]);
                var fields = result.RootElement;
                if (fields.ValueKind != JsonValueKind.Array || fields.GetArrayLength() != 5) return null;
                typed |= fields[0].GetBoolean();
                busy ??= fields[1].GetString();
                if (index != 0) continue;
                notify = fields[2].GetBoolean();
                x = fields[3].GetDouble();
                y = fields[4].GetDouble();
            }
            return new SleepCheck(typed, busy, notify, x, y, document.Activity);
        }
        catch (Exception error) when (IsSleepRuntimeError(error) || error is JsonException or TimeoutException or ArgumentException)
        { return null; }
    }

    // A native suspension preserves history, arbitrary inner scroll positions,
    // document state and session storage without copying them out of WebView2.
    internal Task Suspend() => owner.PutToSleep(Tab, manual: true);

    internal async Task<bool> SuspendChecked(SleepCheck check)
    {
        var document = SleepState;
        if (visible || check.Revision != document.Activity || BusyReason() != null || Core is not { } core) return false;
        return await SuspendPage(core, document, check);
    }

    private async Task<bool> SuspendPage(CoreWebView2 core, (ulong Navigation, ulong Activity) document, SleepCheck? check)
    {
        if (suspending) return false;
        suspending = true;
        try
        {
            if (core.IsSuspended) return false;
            if (check is { } state)
            {
                Tab.ScrollX = state.X;
                Tab.ScrollY = state.Y;
                if (!Tab.Private) app.Dirty();
                sleepHeldDraft = state.Typed;
            }
            var success = await core.TrySuspendAsync();
            if (disposed || !success || !core.IsSuspended) return false;
            Tab.Suspended = true;
            sleepNeedsRefresh = true;
            if (visible || (check.HasValue ? SleepState != document : !Tab.Waiting))
            {
                WakeIfNeeded(keepRunning: true);
                return false;
            }
            if (!IsPeek)
            {
                PutAwayPlayer();
                app.ForgetMediaKeys(this);
            }
            owner.PageChanged(this);
            return true;
        }
        catch (Exception error) when (IsSleepRuntimeError(error)) { return false; }
        finally { suspending = false; }
    }

    private static bool IsSleepRuntimeError(Exception error) =>
        error is COMException or InvalidOperationException or NotSupportedException or NotImplementedException;

    private void WakeIfNeeded(bool keepRunning = false)
    {
        if (Core is not { } core) return;
        wakeForActivity |= keepRunning;
        if (!TryWake(core) && !retryingWake) _ = RetryWake(core, currentNavigationId);
    }

    private bool TryWake(CoreWebView2 core)
    {
        try
        {
            if (core.IsSuspended)
            {
                sleepNeedsRefresh = true;
                core.Resume();
                if (core.IsSuspended) return false;
            }
        }
        catch (Exception error) when (IsSleepRuntimeError(error)) { return false; }

        Tab.Suspended = false;
        wakeForActivity = false;
        // Showing the controller can resume it before this handler runs.
        if (notice.Text == WakeFailure) notice.Visibility = Visibility.Collapsed;
        if (sleepNeedsRefresh)
        {
            sleepNeedsRefresh = false;
            try { RefreshAfterWake(); }
            catch (Exception error) when (IsSleepRuntimeError(error)) { }
        }
        return true;
    }

    private async Task RetryWake(CoreWebView2 core, ulong navigation)
    {
        retryingWake = true;
        try
        {
            await Task.Delay(350);
            if (disposed || (!visible && !wakeForActivity) || currentNavigationId != navigation || core != Core) return;
            if (!TryWake(core) && visible)
            {
                notice.Text = WakeFailure;
                notice.Visibility = Visibility.Visible;
                owner.PageChanged(this);
            }
        }
        finally { retryingWake = false; }
    }

    private void RefreshAfterWake()
    {
        sleepHeldDraft = false;
        RefreshPullRequestStatus();
        RefreshMediaSettings();
        RefreshInputSettings();
        _ = ApplyCustomFilters();
    }
}

internal sealed partial class BrowserWindow
{
    private bool checkingSleep;
    private int visibilityVersion;
    internal Func<bool>? ConfirmDraftSleepForTest { get; set; }

    private void SetupSleep()
    {
        WatchCloseUndo();
        foreach (var tab in browser.Session.Spaces.SelectMany(space => space.Tabs).Where(tab => tab.Awake))
            Prefs.KeepAwake(tab, true);
        Loaded += (_, _) =>
        {
            if (!app.IsTest) _ = Dispatcher.BeginInvoke(() => _ = SleepOldTabs());
        };
        IsVisibleChanged += (_, _) =>
        {
            if (!IsLoaded || closed || app.IsExiting) return;
            var version = ++visibilityVersion;
            if (IsVisible)
            {
                foreach (var id in browser.Space.Panes) web.GetValueOrDefault(id)?.SetVisible(SplitPaneIsVisible(id));
                return;
            }
            if (!Prefs.SleepTabs || PrivateWindow || Transient || IsTucked) return;
            foreach (var id in browser.Space.Panes) web.GetValueOrDefault(id)?.SetVisible(false);
            _ = SleepHidden(version);
        };
    }

    private async Task SleepHidden(int version)
    {
        await SleepOldTabs();
        if (closed || IsVisible || !web.Values.Any(page => page.Loading)) return;
        await Task.Delay(TimeSpan.FromSeconds(15));
        if (!closed && !IsVisible && visibilityVersion == version) await SleepOldTabs();
    }

    private Task SleepOldTabs() => CheckInactive(DateTimeOffset.UtcNow, SleepResources.Saving, SleepResources.Pressure());

    internal async Task CheckInactive(DateTimeOffset now, bool energySaver, MemoryPressure pressure)
    {
        if (closed || checkingSleep || Transient || app.IsExiting) return;
        checkingSleep = true;
        try
        {
            if (Prefs.SleepTabs)
            {
                var delay = Sleep.Wait(Prefs, energySaver, pressure);
                var urgent = pressure != MemoryPressure.Normal;
                var hidden = !IsVisible && !IsTucked;
                var pending = web.Values.Where(page => hidden || page.LeftLongEnough(now, delay, urgent))
                    .OrderBy(page => page.Tab.LastLook).ToArray();
                foreach (var page in pending)
                {
                    if (closed || app.IsExiting || !Prefs.SleepTabs || hidden && IsVisible) break;
                    if (!hidden && !page.LeftLongEnough(now, delay, urgent)) continue;
                    try { await PutToSleep(page.Tab).WaitAsync(TimeSpan.FromSeconds(3)); }
                    catch (TimeoutException) { }
                }
            }
            if (!closed && !app.IsExiting && Prefs.CloseAfterHours > 0) await CloseLeftAlone(now);
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { }
        finally { checkingSleep = false; }
    }

    private Workspace? SpaceHolding(Tab tab) => browser.Session.Spaces.Find(space => space.Tabs.Contains(tab));

    private string? BusyTab(Workspace space, Tab tab)
    {
        if (app.Fetches.Running(space.Profile).Any(item => item.SourceTab == tab.Id)) return "downloading";
        if (documents.TryGetValue(tab.Id, out var document) && document.HasChanges) return "holding something typed";
        if (browser.Space.Tabs.Any(child => browser.Space.Panes.Contains(child.Id) && child.LinkOpener == tab.Id))
            return "the page on screen came from it";
        return web.GetValueOrDefault(tab.Id)?.BusyReason();
    }

    private string? AwakeReason(Tab tab, bool manual, bool onScreen, bool notify = false)
    {
        if (closed || app.IsExiting || SpaceHolding(tab) is not { } space) return "gone";
        if (!manual && !Prefs.SleepTabs) return "sleep disabled";
        var here = space == browser.Space && IsVisible;
        if (Sleep.Reason(tab, Prefs, onScreen && here && space.Panes.Contains(tab.Id), here, manual, notify)
            is { } why) return why;
        if (!web.TryGetValue(tab.Id, out var page)) return "no page";
        if (page.Core?.IsSuspended == true) return "already asleep";
        return BusyTab(space, tab);
    }

    internal void SleepFront()
    {
        if (Active is { } tab && browser.Space.Panes.Count == 1) SleepByHand(tab);
    }

    internal async void SleepByHand(Tab tab)
    {
        if (tab == Active && browser.Space.Panes.Count > 1) return;
        var reason = await PutToSleep(tab, manual: true, leaveFront: tab == Active);
        if (!closed && reason != null && reason != "cancelled") Status("Stays awake — " + reason);
    }

    internal async Task<string?> PutToSleep(Tab tab, bool manual = false, bool leaveFront = false)
    {
        if (AwakeReason(tab, manual, !leaveFront) is { } initial) return initial;
        var page = web[tab.Id];
        var document = page.SleepState;
        var touched = tab.LastLook;
        if (await page.CheckSleep() is not { } check) return "the page didn't answer";
        if (check.Busy != null) return check.Busy;
        if (AwakeReason(tab, manual, !leaveFront, check.MayNotify) is { } blocked) return blocked;
        var approved = false;
        if (check.Typed && !Prefs.AllowsTypedSleep(tab))
        {
            if (!manual) return "holding something typed";
            approved = app.IsTest ? ConfirmDraftSleepForTest?.Invoke() == true :
                MessageBox.Show(this, "This page may have text that isn’t saved yet. Put it to sleep anyway?",
                    "Put Tab to Sleep?", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes;
            if (!approved) return "cancelled";
        }
        if (page.SleepState != document || tab.LastLook != touched || page.IsDisposed) return "page changed";
        if (leaveFront)
        {
            if (tab != Active || browser.Space.Panes.Count != 1) return "page changed";
            var before = browser.TabToLeaveFor(tab, sleeping: true);
            if (before == null) OpenTab();
            else Select(before, focus: false);
            touched = tab.LastLook;
        }
        if (await page.CheckSleep() is not { } last || page.SleepState != document ||
            tab.LastLook != touched || page.IsDisposed) return "page changed";
        if (last.Busy != null) return last.Busy;
        if (last.Typed && !approved && !Prefs.AllowsTypedSleep(tab)) return "holding something typed";
        if (AwakeReason(tab, manual, true, last.MayNotify) is { } reason) return reason;
        return await page.SuspendChecked(last) ? null : "the page is still busy";
    }

    private void AddKeepAwake(Panel panel, TabPage target)
    {
        if (!Prefs.KeepsSitesAwake || target.Tab.AwakeHost is not { } host) return;
        var check = new CheckBox { Content = "Keep this site awake", IsChecked = Prefs.KeepsAwake(target.Tab),
            Margin = new Thickness(0, 8, 0, 6) };
        Design.Use(check, Control.ForegroundProperty, "Ink");
        check.Click += (_, _) =>
        {
            if (target.IsDisposed || target.Tab.AwakeHost != host) return;
            Prefs.KeepAwake(target.Tab, check.IsChecked == true);
            app.Dirty();
            DrawChrome();
        };
        panel.Children.Add(check);
    }
}

internal sealed partial class WpfSettings
{
    private void AddSleepSettings(string query, Func<string, bool> found)
    {
        tabSleepFocus = null;
        var saving = new TabSettingLine("tabs.sleep.selfSaving", SelfSavingSleepTitle, Prefs.SleepsSelfSaving,
            value => Prefs.SleepsSelfSaving = value, "Google Docs Sheets Slides autosave typed forms",
            Prefs.SleepTabs ? null : "Only when tabs are set to sleep");
        var showPace = query.Length == 0 || found($"{TabSleepTitle} How soon tabs sleep tabs.sleep tabs.sleep.pace " +
            "background idle memory discard suspend ram never later normal sooner");
        if (showPace)
        {
            var active = Prefs.SleepTabs ? Prefs.SleepAfterMinutes : 0;
            var panel = new StackPanel();
            System.Windows.Automation.AutomationProperties.SetAutomationId(panel, "tabs.sleep");
            var segments = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 };
            foreach (var (minutes, title) in new (int, string)[]
            {
                (0, "Never"), ((int)SleepPace.Later, "Later"), ((int)SleepPace.Normal, "Normal"), ((int)SleepPace.Sooner, "Sooner")
            })
            {
                var button = Design.Button(Design.Text(title, minutes == active ? "Ink" : "Muted", 11.5), title, () =>
                {
                    if (minutes == active) return;
                    Prefs.SleepTabs = minutes != 0;
                    if (minutes > 0) Prefs.SleepAfterMinutes = minutes;
                    Changed();
                    Render();
                    if (tabSleepFocus is { IsVisible: true } selected) selected.Focus();
                }, minutes == active ? "Ground" : "Wash");
                System.Windows.Automation.AutomationProperties.SetItemStatus(button, minutes == active ? "Selected" : "");
                button.MinHeight = 24;
                button.Padding = new Thickness(3, 3, 3, 3);
                button.Tag = new CornerRadius(7);
                segments.Children.Add(button);
                if (minutes == active) tabSleepFocus = button;
            }
            var track = new Border
            {
                Child = segments, CornerRadius = new CornerRadius(9), Padding = new Thickness(2)
            };
            Design.Use(track, Border.BackgroundProperty, "Wash");
            var choices = new Grid();
            choices.ColumnDefinitions.Add(new ColumnDefinition { MaxWidth = 340 });
            choices.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            choices.Children.Add(track);
            var detail = Design.Text(active switch
            {
                0 => "Every tab keeps its page, however long you leave it.",
                120 => "After two hours away, a tab rests and wakes when you go back to it.",
                30 => "After half an hour away, a tab rests and wakes when you go back to it.",
                10 => "After ten minutes away, a tab rests and wakes when you go back to it.",
                _ => $"After {active} minutes away, a tab rests and wakes when you go back to it."
            }, "Muted", 11);
            detail.Margin = new Thickness(0, 6, 0, 0);
            detail.TextWrapping = TextWrapping.Wrap;
            panel.Children.Add(choices);
            panel.Children.Add(detail);
            if (Prefs.SleepTabs)
            {
                var option = TabLine(saving);
                option.Margin = new Thickness(0, 8, 0, 0);
                panel.Children.Add(option);
            }
            Row(TabSleepTitle, panel, wide: true);
        }
        if (query.Length != 0 && (!showPace || !Prefs.SleepTabs) && found($"{saving.Title} {saving.Key} {saving.Words}"))
        {
            var (symbol, detail) = RowPresentation(saving.Title);
            Row(saving.Title, TabLineToggle(saving), presentation: (symbol, saving.Needs ?? detail));
        }
        if (!found("Close tabs you leave alone tabs.close.after archive inactive tabs auto close clean up")) return;
        string Life(TabLife time) => time switch
        {
            TabLife.Never => "Never", TabLife.HalfDay => "After 12 hours", TabLife.Day => "After a day",
            TabLife.Week => "After a week", TabLife.Month => "After a month", _ => $"After {(int)time} hours"
        };
        Row("Close tabs you leave alone", Picker("Close tabs you leave alone", Life((TabLife)Prefs.CloseAfterHours),
            Enum.GetValues<TabLife>().Select<TabLife, (string, Action?)>(time =>
                (Life(time), () => { Prefs.CloseAfterHours = (int)time; Changed(); Render(); }))));
    }

    private Button? tabSleepFocus;
}
