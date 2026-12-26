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

internal readonly record struct SleepCheck(bool Typed, string? Busy, bool MayNotify, double X, double Y);

internal sealed partial class TabPage
{
    private bool protectingDevTools;
    private bool sleepHeldDraft;
    private bool suspending;
    private readonly string sleepProbe = "__searchCanRest" + Guid.NewGuid().ToString("N");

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
        var drafts = PageDrafts.Script.Replace("window.webkit.messageHandlers.officeDrafts.postMessage(true);", "void 0;",
            StringComparison.Ordinal);
        var probe = $$"""
            (() => {
              const draft = globalThis.__officeDrafts;
              if (typeof draft !== "function") return;
              const live = new Set(), extra = new Set();
              for (const name of ["getUserMedia", "getDisplayMedia"]) {
                const devices = navigator.mediaDevices, get = devices?.[name];
                if (!get) continue;
                try {
                  devices[name] = function(...args) {
                    const result = get.apply(this, args);
                    result.then(stream => {
                      for (const track of stream.getTracks()) {
                        live.add(track);
                        track.addEventListener("ended", () => live.delete(track), { once:true });
                      }
                    }, () => {});
                    return result;
                  };
                } catch {}
              }
              document.addEventListener("change", e => {
                if (!e.isTrusted) return;
                const el = e.composedPath()[0];
                if (el instanceof HTMLSelectElement || el instanceof HTMLInputElement &&
                    ["password","file","checkbox","radio"].includes(el.type)) extra.add(new WeakRef(el));
              }, true);
              Object.defineProperty(globalThis, "{{sleepProbe}}", { value: () => {
                let typed = draft() === true;
                for (const ref of extra) {
                  const el = ref.deref();
                  if (!el || !el.isConnected) { extra.delete(ref); continue; }
                  if (el instanceof HTMLSelectElement) typed ||= [...el.options].some(o => o.selected !== o.defaultSelected);
                  else if (el.type === "checkbox" || el.type === "radio") typed ||= el.checked !== el.defaultChecked;
                  else typed ||= !!el.value && el.value !== el.defaultValue;
                }
                for (const track of live) if (track.readyState === "ended") live.delete(track);
                const busy = live.size ? "on a call or recording the screen" :
                  document.pictureInPictureElement ? "its video is out" :
                  [...document.querySelectorAll("audio, video")].some(m => !m.paused && !m.ended) ? "playing media" : null;
                return [typed, busy, globalThis.Notification?.permission === "granted", scrollX, scrollY];
              } });
            })();
            """;
        await core.AddScriptToExecuteOnDocumentCreatedAsync(drafts + "\n" + probe);
    }

    internal string? BusyReason()
    {
        if (disposed || Core == null) return "no page";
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

    internal async Task<SleepCheck?> CheckSleep()
    {
        if (Core is not { } core || disposed) return null;
        if (core.IsSuspended) return new SleepCheck(sleepHeldDraft, null, false, Tab.ScrollX, Tab.ScrollY);
        var script = $"globalThis.{sleepProbe}?.()";
        var navigation = currentNavigationId;
        try
        {
            // Some WebView2 builds leave a detached srcdoc frame in the set
            // before (or without) delivering its Destroyed event.
            mediaFrames.RemoveWhere(frame => frame.IsDestroyed() != 0);
            var frames = mediaFrames.ToArray();
            var answers = await Task.WhenAll(frames.Select(frame => frame.ExecuteScriptAsync(script))
                .Prepend(core.ExecuteScriptAsync(script))).WaitAsync(TimeSpan.FromSeconds(2));
            if (disposed || currentNavigationId != navigation || !mediaFrames.SetEquals(frames)) return null;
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
            return new SleepCheck(typed, busy, notify, x, y);
        }
        catch (Exception error) when (error is JsonException or TimeoutException or InvalidOperationException or
            ArgumentException or COMException or NotSupportedException) { return null; }
    }

    // A native suspension preserves history, arbitrary inner scroll positions,
    // document state and session storage without copying them out of WebView2.
    internal Task Suspend() => owner.PutToSleep(Tab, manual: true);

    internal async Task<bool> SuspendChecked(SleepCheck check)
    {
        if (suspending || visible || BusyReason() != null || Core is not { IsSuspended: false } core) return false;
        suspending = true;
        try
        {
            Tab.ScrollX = check.X;
            Tab.ScrollY = check.Y;
            if (!Tab.Private) app.Dirty();
            sleepHeldDraft = check.Typed;
            var success = await core.TrySuspendAsync();
            if (disposed) return false;
            if (visible && core.IsSuspended) WakeIfNeeded();
            if (!success || !core.IsSuspended) return false;
            if (!IsPeek)
            {
                PutAwayPlayer();
                app.ForgetMediaKeys(this);
            }
            owner.PageChanged(this);
            return true;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { return false; }
        finally { suspending = false; }
    }

    private void WakeIfNeeded()
    {
        if (Core is not { IsSuspended: true } core) return;
        try
        {
            core.Resume();
            if (core.IsSuspended) { _ = RetryWake(core, currentNavigationId); return; }
            RefreshAfterWake();
        }
        catch (Exception error) when (error is COMException or InvalidOperationException)
        {
            _ = RetryWake(core, currentNavigationId);
        }
    }

    private async Task RetryWake(CoreWebView2 core, ulong navigation)
    {
        await Task.Delay(350);
        if (disposed || !visible || currentNavigationId != navigation || core != Core) return;
        try
        {
            if (core.IsSuspended) core.Resume();
            if (!core.IsSuspended) { RefreshAfterWake(); return; }
        }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
        // Never reload over a draft or replay the last request without consent.
        Fail("Search couldn't wake this tab. Try selecting it again or reload the page.");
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
                foreach (var id in browser.Space.Panes) web.GetValueOrDefault(id)?.SetVisible(true);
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
        if (browser.Space.Tabs.Any(child => browser.Space.Panes.Contains(child.Id) && child.OpenedFrom == tab.Id))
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
        var navigation = page.SleepDocument;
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
        if (page.SleepDocument != navigation || tab.LastLook != touched || page.IsDisposed) return "page changed";
        if (leaveFront)
        {
            if (tab != Active || browser.Space.Panes.Count != 1) return "page changed";
            var before = browser.Space.Tabs.Where(candidate => candidate != tab && !candidate.PutDown && candidate.OpenedFrom != tab.Id)
                .MaxBy(candidate => candidate.LastLook);
            if (before == null) OpenTab();
            else Select(before, focus: false);
            touched = tab.LastLook;
        }
        if (await page.CheckSleep() is not { } last || page.SleepDocument != navigation ||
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
    private void AddSleepSettings(string query, Func<string, bool> found, Action<string, bool, Action<bool>, string, bool> toggle)
    {
        if (found("How soon tabs sleep background idle memory sleep pace suspended later sooner"))
        {
            string Title(int minutes) => minutes switch
            {
                0 => "Never", 120 => "Later", 30 => "Normal", 10 => "Sooner", _ => $"After {minutes} minutes"
            };
            var active = Prefs.SleepTabs ? Prefs.SleepAfterMinutes : 0;
            var options = new[] { 0, 120, 30, 10 };
            var picker = Picker("How soon tabs sleep", Title(active), options.Select<int, (string, Action?)>(minutes =>
                (Title(minutes), () =>
                {
                    Prefs.SleepTabs = minutes != 0;
                    if (minutes > 0) Prefs.SleepAfterMinutes = minutes;
                    Changed();
                    Render();
                })));
            picker.ToolTip = active switch
            {
                0 => "Every tab keeps its page, however long you leave it.",
                120 => "After two hours away.", 30 => "After half an hour away.",
                10 => "After ten minutes away.", _ => Title(active)
            };
            Row("How soon tabs sleep", picker);
        }
        if (Prefs.SleepTabs || query.Length != 0)
            toggle("Sleep pages that save by themselves", Prefs.SleepsSelfSaving, value => Prefs.SleepsSelfSaving = value,
                "Google Docs Sheets Slides autosave typed forms", Prefs.SleepTabs);
        toggle("Ring kept-awake tabs in their icon’s colours", Prefs.RingsKeptAwakeTabs,
            value => Prefs.RingsKeptAwakeTabs = value, "Keep this site awake favicon color pins", true);
        toggle("Show tab memory on hover", Prefs.ShowsTabMemory, value => Prefs.ShowsTabMemory = value,
            "RAM process memory working set", true);
        if (!found("Close tabs you leave alone archive inactive tabs auto close clean up")) return;
        string Life(TabLife time) => time switch
        {
            TabLife.Never => "Never", TabLife.HalfDay => "After 12 hours", TabLife.Day => "After a day",
            TabLife.Week => "After a week", TabLife.Month => "After a month", _ => $"After {(int)time} hours"
        };
        Row("Close tabs you leave alone", Picker("Close tabs you leave alone", Life((TabLife)Prefs.CloseAfterHours),
            Enum.GetValues<TabLife>().Select<TabLife, (string, Action?)>(time =>
                (Life(time), () => { Prefs.CloseAfterHours = (int)time; Changed(); Render(); }))));
    }
}
