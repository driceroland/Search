using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private TouchpadSwipes? touchpadSwipes;
    private bool swipeInputRequested;

    internal void EnsureSwipeInput()
    {
        if (swipeInputRequested) return;
        swipeInputRequested = true;
        if (PresentationSource.FromVisual(this) is HwndSource source) Start(source);
        else SourceInitialized += (_, _) =>
        {
            if (PresentationSource.FromVisual(this) is HwndSource ready) Start(ready);
        };

        void Start(HwndSource hwnd)
        {
            touchpadSwipes = TouchpadSwipes.Create(hwnd, SwipePageAt);
            Closed += (_, _) => touchpadSwipes?.Dispose();
            Deactivated += (_, _) => touchpadSwipes?.Cancel();
        }
    }

    private TabPage? SwipePageAt(Point screen)
    {
        if (!IsActive || closed || overlay.Visibility == Visibility.Visible ||
            InputHitTest(PointFromScreen(screen)) is not Visual hit) return null;
        for (DependencyObject? item = hit; item != null; item = VisualTreeHelper.GetParent(item))
        {
            if (peek is { } preview && item == preview.View) return preview;
            var tab = web.Values.FirstOrDefault(page => page.View == item);
            if (tab != null) return tab;
        }
        return null;
    }

    internal bool CanSwipeClose(TabPage page) => !closed &&
        (!LittlePreview || CloseLittleOnEscape(ModifierKeys.None)) &&
        browser.Space.Tabs.Contains(page.Tab) && web.GetValueOrDefault(page.Tab.Id) == page &&
        Swipe.CanClose(Prefs, page.Tab, auxiliaryPage: Transient || page.IsPeek);

    internal void CloseFromSwipe(TabPage page)
    {
        if (CanSwipeClose(page)) CloseTab(page.Tab, goingBack: true);
    }
}

internal sealed partial class TabPage
{
    private PageSwipe? pageSwipe;
    private Border? swipeOverlay;

    private void AttachSwipe()
    {
        owner.EnsureSwipeInput();
        control.PreviewMouseWheel += (_, args) =>
        {
            if (pageSwipe?.PickingHistory == true && !Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) args.Handled = true;
        };
    }

    private async Task InstallSwipe(CoreWebView2 core)
    {
        await core.AddScriptToExecuteOnDocumentCreatedAsync(SwipeScrollWatch.Replace("__SEARCH_SWIPE__", SwipeScriptName));
        core.NavigationStarting += (_, _) => CancelSwipe();
        core.SourceChanged += (_, _) => CancelSwipe();
        core.HistoryChanged += (_, _) => CancelSwipe();
        control.IsVisibleChanged += (_, _) => { if (!control.IsVisible) CancelSwipe(); };
    }

    private void DetachSwipe()
    {
        CancelSwipe();
        if (swipeOverlay != null) container.Children.Remove(swipeOverlay);
    }

    private string SwipeScriptName => "__searchSwipe" + channel;

    internal void StartSwipe(Point screen)
    {
        CancelSwipe();
        if (Core is { } core && control.IsVisible && !pointerLocked)
            pageSwipe = new(this, core, control.PointFromScreen(screen));
    }

    internal void MoveSwipe(double x, double y, double scale) => pageSwipe?.Move(x, y, scale);

    internal void FinishSwipe() => pageSwipe?.Finish();

    internal void CancelSwipe() => pageSwipe?.Cancel();

    internal SwipeAction SwipeDestination(bool back) => Core is { } core
        ? Swipe.Destination(back, core.CanGoBack, core.CanGoForward, owner.CanSwipeClose(this))
        : SwipeAction.None;

    internal void CommitSwipe(bool back)
    {
        switch (SwipeDestination(back))
        {
            case SwipeAction.Back: Back(); break;
            case SwipeAction.Forward: Forward(); break;
            case SwipeAction.CloseTab: owner.CloseFromSwipe(this); break;
        }
    }

    internal sealed record SwipeHistoryEntry(int Id, string Title, string Url);

    internal async Task<SwipeHistoryEntry[]> ReadSwipeHistory(bool back)
    {
        if (Core is not { } core) return [];
        try
        {
            using var history = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getNavigationHistory", "{}"));
            if (Core != core) return [];
            var entries = history.RootElement.GetProperty("entries");
            var current = history.RootElement.GetProperty("currentIndex").GetInt32();
            var start = back ? Math.Max(0, current - Swipe.HistoryLimit) : current + 1;
            var end = back ? current : Math.Min(entries.GetArrayLength(), start + Swipe.HistoryLimit);
            var result = new List<SwipeHistoryEntry>();
            for (var index = start; index < end; index++)
            {
                var entry = entries[index];
                var url = entry.GetProperty("url").GetString() ?? "";
                var title = entry.GetProperty("title").GetString();
                result.Add(new(entry.GetProperty("id").GetInt32(), string.IsNullOrWhiteSpace(title) ? url : title, url));
            }
            return result.ToArray();
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or JsonException or KeyNotFoundException)
        {
            return [];
        }
    }

    internal async Task GoToSwipeHistory(SwipeHistoryEntry entry)
    {
        if (Core is not { } core) return;
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Page.navigateToHistoryEntry", JsonSerializer.Serialize(new { entryId = entry.Id }));
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { }
    }

    internal async Task<bool> SwipePageClaimed(Point viewPoint, bool back, long? gestureStarted = null)
    {
        if (Core is not { } core || pointerLocked) return true;
        var zoom = control.ZoomFactor;
        var since = gestureStarted ?? DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() - 400;
        var point = JsonSerializer.Serialize(new[] { viewPoint.X / zoom, viewPoint.Y / zoom, back ? -1 : 1, since });
        try
        {
            var result = await core.ExecuteScriptAsync($"window.{SwipeScriptName}?.(...{point})")
                .WaitAsync(TimeSpan.FromMilliseconds(180));
            // A document that cannot be checked may have an embedded scroll surface.
            return Core != core || result != "false";
        }
        catch (Exception error) when (error is TimeoutException or InvalidOperationException or COMException)
        {
            return true;
        }
    }

    private void DrawSwipe(bool back, SwipeAction action, bool armed, SwipeHistoryEntry[] history, int picked)
    {
        if (swipeOverlay == null)
        {
            swipeOverlay = new Border
            {
                VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false,
                Margin = new Thickness(12), Padding = new Thickness(8), CornerRadius = new CornerRadius(8)
            };
            Design.Use(swipeOverlay, Border.BackgroundProperty, "Ground");
            container.Children.Add(swipeOverlay);
        }
        swipeOverlay.HorizontalAlignment = back ? HorizontalAlignment.Left : HorizontalAlignment.Right;
        swipeOverlay.Opacity = armed ? 1 : 0.65;
        swipeOverlay.Visibility = Visibility.Visible;
        if (history.Length == 0)
        {
            var icon = Design.Text(action == SwipeAction.CloseTab ? "×" : back ? "←" : "→", size: 24);
            icon.TextAlignment = TextAlignment.Center;
            icon.MinWidth = 28;
            swipeOverlay.Child = icon;
            return;
        }
        var list = new StackPanel { MaxWidth = Math.Min(280, Math.Max(80, control.ActualWidth - 36)) };
        for (var index = 0; index < history.Length; index++)
        {
            var row = new Border { CornerRadius = new CornerRadius(4), Padding = new Thickness(8, 4, 8, 4) };
            if (index == picked) Design.Use(row, Border.BackgroundProperty, "Wash");
            var title = Design.Text(history[index].Title);
            title.TextTrimming = TextTrimming.CharacterEllipsis;
            title.ToolTip = history[index].Url;
            row.Child = title;
            list.Children.Add(row);
        }
        swipeOverlay.Child = list;
    }

    private sealed class PageSwipe(TabPage page, CoreWebView2 core, Point point)
    {
        private readonly SwipePull pull = new(Environment.TickCount64);
        private readonly long started = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() - 40;
        private DispatcherTimer? hold;
        private SwipeHistoryEntry[] history = [];
        private bool allowed, ended, shown;
        private bool? shownArmed;
        private SwipeAction shownAction;
        private int shownPick = -1;
        private int armVersion;

        private bool Current => page.pageSwipe == this && page.Core == core && page.control.IsVisible && page.owner.IsActive;
        internal bool PickingHistory => !ended && Current && history.Length >= 2 && page.app.Prefs.HoldsSwipeHistory;

        internal void Move(double x, double y, double scale)
        {
            if (ended || !Current) return;
            var hadDirection = pull.Back.HasValue;
            pull.Move(x, y, scale);
            if (pull.Rejected) { Cancel(); return; }
            if (!hadDirection && pull.Back is bool back)
            {
                if (page.SwipeDestination(back) == SwipeAction.None) { Cancel(); return; }
                _ = AskPage(back);
            }
            Update();
        }

        private async Task AskPage(bool back)
        {
            // Let the native wheel generated for this pointer message reach WebView2.
            await Task.Delay(32);
            if (ended || !Current) return;
            var claimed = await page.SwipePageClaimed(point, back, started);
            if (ended || !Current) return;
            if (claimed) Cancel();
            else { allowed = true; Update(); }
        }

        private void Update()
        {
            if (!allowed || !Current || pull.Back is not bool back) return;
            var action = page.SwipeDestination(back);
            if (action == SwipeAction.None) { Cancel(); return; }
            var changedArm = shownArmed != pull.Armed;
            if (changedArm)
            {
                if (pull.Armed || shownArmed == true) Tap(pull.Armed);
                shownArmed = pull.Armed;
                armVersion++;
                StopHold();
                if (pull.Armed && history.Length == 0 && action != SwipeAction.CloseTab && page.app.Prefs.HoldsSwipeHistory)
                {
                    hold = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(Swipe.HoldMilliseconds) };
                    hold.Tick += OpenHistory;
                    hold.Start();
                }
            }
            var changedPick = history.Length > 0 && shownPick != pull.Picked;
            if (changedPick)
            {
                if (shownPick >= 0) Tap(false);
                shownPick = pull.Picked;
            }
            var show = pull.Travel >= 6 || history.Length > 0;
            if (show && (!shown || changedArm || changedPick || shownAction != action))
                page.DrawSwipe(back, action, pull.Armed, history, pull.Picked);
            if (!show && shown && page.swipeOverlay != null) page.swipeOverlay.Visibility = Visibility.Collapsed;
            shown = show;
            shownAction = action;
        }

        private async void OpenHistory(object? sender, EventArgs args)
        {
            StopHold();
            if (ended || !Current || !page.app.Prefs.HoldsSwipeHistory || !pull.Armed || pull.Back is not bool back) return;
            var version = armVersion;
            if (await page.SwipePageClaimed(point, back, started))
            {
                if (!ended && Current) Cancel();
                return;
            }
            if (ended || !Current) return;
            var entries = await page.ReadSwipeHistory(back);
            if (ended || !Current || version != armVersion || !page.app.Prefs.HoldsSwipeHistory || !pull.OpenHistory(entries.Length)) return;
            history = entries;
            Tap(true);
            Update();
        }

        internal async void Finish()
        {
            if (ended) return;
            if (!Current || pull.Back is not bool back || !pull.Commits(Environment.TickCount64)) { Cancel(); return; }
            ended = true;
            StopHold();
            // Chromium can dispatch a wheel event or its scroll after lift.
            await Task.Delay(48);
            if (!Current || await page.SwipePageClaimed(point, back, started) || !Current) { Cancel(); return; }
            var picked = history.Length > 0 && page.app.Prefs.HoldsSwipeHistory ? history[pull.Picked] : null;
            if (shownArmed != true && picked == null) Tap(true);
            Cancel();
            if (picked == null) page.CommitSwipe(back);
            else await page.GoToSwipeHistory(picked);
        }

        internal void Cancel()
        {
            ended = true;
            StopHold();
            if (page.pageSwipe != this) return;
            page.pageSwipe = null;
            if (page.swipeOverlay != null) page.swipeOverlay.Visibility = Visibility.Collapsed;
        }

        private void StopHold()
        {
            if (hold == null) return;
            hold.Stop();
            hold.Tick -= OpenHistory;
            hold = null;
        }

        private void Tap(bool firm)
        {
            if (page.app.Prefs.SwipeTaps) SwipeHaptics.Play(firm);
        }
    }

    private const string SwipeScrollWatch = """
        (() => {
          const movement = new WeakMap();
          let claimedAt = -Infinity;
          const root = document.scrollingElement || document.documentElement;
          const parent = element => element.parentElement || element.getRootNode()?.host;
          const holds = value => value === 'contain' || value === 'none';
          const watch = event => {
            const element = event.target === document ? document.scrollingElement : event.target;
            if (!element || typeof element.scrollLeft !== 'number') return;
            const x = element.scrollLeft;
            const last = movement.get(element);
            if (x !== (last?.x ?? 0)) movement.set(element, { x, time: Date.now() });
          };
          addEventListener('scroll', watch, { capture: true, passive: true });

          function owns(element, dx, since) {
            if (document.pointerLockElement || window.visualViewport?.scale > 1.01) return true;
            for (; element instanceof Element; element = parent(element)) {
              const style = getComputedStyle(element);
              const isRoot = element === document.scrollingElement || element === root;
              const width = element.scrollWidth - element.clientWidth;
              const scrolls = (isRoot ? !['hidden', 'clip'].includes(style.overflowX) :
                ['auto', 'scroll'].includes(style.overflowX)) && width > 1;
              if (holds(style.overscrollBehaviorX) && (scrolls || !holds(style.overscrollBehaviorY))) return true;
              if (!scrolls) continue;
              const rtl = style.direction === 'rtl';
              const left = element.scrollLeft;
              if (dx > 0 ? left < (rtl ? 0 : width) - 1 : left > (rtl ? -width : 0) + 1) return true;
              if ((movement.get(element)?.time ?? -Infinity) >= since) return true;
            }
            return false;
          }

          addEventListener('wheel', event => {
            if (!event.isTrusted || !event.deltaX || Math.abs(event.deltaX) < Math.abs(event.deltaY)) return;
            if (event.ctrlKey || owns(event.composedPath()[0], event.deltaX, Date.now() - 40)) claimedAt = Date.now();
            setTimeout(() => { if (event.defaultPrevented) claimedAt = Date.now(); }, 0);
          }, { capture: true, passive: true });

          Object.defineProperty(window, '__SEARCH_SWIPE__', { value(x, y, dx, since) {
            if (claimedAt >= since) return true;
            let element = document.elementFromPoint(x, y);
            while (element?.shadowRoot) {
              const child = element.shadowRoot.elementFromPoint(x, y);
              if (!child || child === element) break;
              element = child;
            }
            if (!element || owns(element, dx, since)) return true;
            if (element instanceof HTMLIFrameElement || element instanceof HTMLFrameElement) {
              try {
                const bounds = element.getBoundingClientRect();
                return element.contentWindow.__SEARCH_SWIPE__(x - bounds.left - element.clientLeft,
                  y - bounds.top - element.clientTop, dx, since);
              } catch { return true; }
            }
            return false;
          }});
        })();
        """;
}

/// <summary>
/// Observes Windows Precision Touchpad manipulation phases. DefWindowProc
/// still translates the same touchpad input into WebView2's scroll and zoom.
/// </summary>
internal sealed class TouchpadSwipes : IDisposable
{
    private const int PointerUpdate = 0x0245, PointerDown = 0x0246, PointerUp = 0x0247, PointerCaptureChanged = 0x024C;
    private const uint Touchpad = 5, Manipulation = 1;
    private const uint Begin = 1, End = 2, Cancelled = 4;
    private const uint EnableManipulation = 0x17; // manipulation, X, Y, scaling
    private const uint FilterPointers = 3;
    private readonly HwndSource source;
    private readonly Func<Point, TabPage?> pageAt;
    private readonly InteractionCallback callback;
    private readonly PointerTouchInfo[] contacts = new PointerTouchInfo[8];
    private readonly PointerTypeInfo[] packets = new PointerTypeInfo[8];
    private nint interaction;
    private TabPage? target;
    private Point cursor;
    private uint? lastFrame;
    private bool registered, contactActive;

    private TouchpadSwipes(HwndSource source, Func<Point, TabPage?> pageAt)
    {
        this.source = source;
        this.pageAt = pageAt;
        callback = OnInteraction;
    }

    internal static TouchpadSwipes? Create(HwndSource source, Func<Point, TabPage?> pageAt)
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000)) return null;
        var input = new TouchpadSwipes(source, pageAt);
        try
        {
            if (CreateInteractionContext(out input.interaction) >= 0 &&
                GetProcAddress(GetModuleHandle("ninput.dll"), (nint)2507) != 0 &&
                GetProcAddress(GetModuleHandle("user32.dll"), (nint)2693) != 0 &&
                SetInteractionConfigurationInteractionContext(input.interaction, 1, new(Manipulation, EnableManipulation)) >= 0 &&
                SetPropertyInteractionContext(input.interaction, FilterPointers, 0) >= 0 &&
                RegisterOutputCallbackInteractionContext(input.interaction, input.callback, 0) >= 0 &&
                RegisterTouchpadCapableWindow(source.Handle, true))
            {
                input.registered = true;
                source.AddHook(input.WindowMessage);
                return input;
            }
        }
        catch (Exception error) when (error is DllNotFoundException or EntryPointNotFoundException) { }
        input.Dispose();
        return null;
    }

    private nint WindowMessage(nint hwnd, int message, nint wParam, nint lParam, ref bool handled)
    {
        if (message is not (PointerDown or PointerUpdate or PointerUp or PointerCaptureChanged)) return 0;
        var pointer = (uint)((long)wParam & 0xFFFF);
        if (!GetPointerType(pointer, out var type) || type != Touchpad) return 0;
        if (message == PointerCaptureChanged)
        {
            if (contactActive) Cancel();
        }
        else ProcessFrame(pointer);
        // The default path honors system scroll direction and pinch settings
        // and leaves wheel routing over browser chrome intact as well.
        handled = true;
        return DefWindowProc(hwnd, message, wParam, lParam);
    }

    private void ProcessFrame(uint pointer)
    {
        var count = (uint)contacts.Length;
        if (!GetPointerFrameTouchpadInfo(pointer, ref count, contacts) || count == 0) { Cancel(); return; }
        var first = contacts[0].Info;
        if (first.FrameId == lastFrame) return;
        lastFrame = first.FrameId;
        cursor = new(first.Pixel.X, first.Pixel.Y);
        for (var index = 0; index < count; index++) packets[index] = new(Touchpad, contacts[index]);
        if (ProcessPointerFramesInteractionContext2(interaction, 1, count, packets) < 0) Cancel();
    }

    private void OnInteraction(nint _, in InteractionOutput output)
    {
        if (output.Id != Manipulation || output.InputType != Touchpad) return;
        try
        {
            if ((output.Flags & Cancelled) != 0) { CancelTarget(); return; }
            if ((output.Flags & Begin) != 0)
            {
                CancelTarget();
                target = pageAt(cursor);
                target?.StartSwipe(cursor);
                contactActive = target != null;
            }
            if (!contactActive || target == null) return;
            var matrix = source.CompositionTarget?.TransformFromDevice ?? Matrix.Identity;
            var motion = matrix.Transform(new Vector(output.Cumulative.X, output.Cumulative.Y));
            target.MoveSwipe(motion.X, motion.Y, output.Cumulative.Scale);
            if ((output.Flags & End) == 0) return;
            target.FinishSwipe();
            contactActive = false;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException)
        {
            // A page or presentation source can close during an interaction.
            CancelTarget();
        }
    }

    private void CancelTarget()
    {
        target?.CancelSwipe();
        target = null;
        contactActive = false;
    }

    internal void Cancel()
    {
        CancelTarget();
        if (interaction != 0) StopInteractionContext(interaction);
        lastFrame = null;
    }

    public void Dispose()
    {
        Cancel();
        if (registered)
        {
            if (!source.IsDisposed)
            {
                source.RemoveHook(WindowMessage);
                RegisterTouchpadCapableWindow(source.Handle, false);
            }
            registered = false;
        }
        if (interaction == 0) return;
        DestroyInteractionContext(interaction);
        interaction = 0;
    }

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct NativePoint(int X, int Y);

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct NativeRect(int Left, int Top, int Right, int Bottom);

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct PointerInfo(uint Type, uint Id, uint FrameId, uint Flags,
        nint Device, nint Target, NativePoint Pixel, NativePoint Himetric, NativePoint PixelRaw, NativePoint HimetricRaw,
        uint Time, uint HistoryCount, int InputData, uint KeyStates, ulong PerformanceCount, uint ButtonChange);

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct PointerTouchInfo(PointerInfo Info, uint TouchFlags, uint TouchMask,
        NativeRect Contact, NativeRect ContactRaw, uint Orientation, uint Pressure);

    // POINTER_TOUCH_INFO is the largest member of the POINTER_TYPE_INFO union.
    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct PointerTypeInfo(uint Type, PointerTouchInfo Touch);

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct InteractionConfig(uint Id, uint Flags);

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct ManipulationTransform(float X, float Y, float Scale, float Expansion, float Rotation);

    // The manipulation member is the largest member of the output arguments union.
    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct InteractionOutput(uint Id, uint Flags, uint InputType, float X, float Y,
        ManipulationTransform Delta, ManipulationTransform Cumulative,
        float VelocityX, float VelocityY, float VelocityExpansion, float VelocityAngular, uint Rails);

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate void InteractionCallback(nint client, in InteractionOutput output);

    [DllImport("user32.dll", EntryPoint = "#2689", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RegisterTouchpadCapableWindow(nint hwnd, [MarshalAs(UnmanagedType.Bool)] bool capable);

    [DllImport("user32.dll", EntryPoint = "#2693", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetPointerFrameTouchpadInfo(uint pointer, ref uint count, [Out] PointerTouchInfo[] info);

    [DllImport("user32.dll", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetPointerType(uint pointer, out uint type);

    [DllImport("user32.dll", EntryPoint = "DefWindowProcW", ExactSpelling = true)]
    private static extern nint DefWindowProc(nint hwnd, int message, nint wParam, nint lParam);

    [DllImport("kernel32.dll", EntryPoint = "GetModuleHandleW", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern nint GetModuleHandle(string name);

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern nint GetProcAddress(nint module, nint ordinal);

    [DllImport("ninput.dll", ExactSpelling = true)]
    private static extern int CreateInteractionContext(out nint context);

    [DllImport("ninput.dll", ExactSpelling = true)]
    private static extern int DestroyInteractionContext(nint context);

    [DllImport("ninput.dll", ExactSpelling = true)]
    private static extern int StopInteractionContext(nint context);

    [DllImport("ninput.dll", ExactSpelling = true)]
    private static extern int SetPropertyInteractionContext(nint context, uint property, uint value);

    [DllImport("ninput.dll", ExactSpelling = true)]
    private static extern int SetInteractionConfigurationInteractionContext(nint context, uint count, in InteractionConfig config);

    [DllImport("ninput.dll", ExactSpelling = true)]
    private static extern int RegisterOutputCallbackInteractionContext(nint context, InteractionCallback output, nint data);

    [DllImport("ninput.dll", EntryPoint = "#2507", ExactSpelling = true)]
    private static extern int ProcessPointerFramesInteractionContext2(nint context, uint entries, uint count, [In] PointerTypeInfo[] packets);
}

internal static class SwipeHaptics
{
    private const string ManagerName = "Windows.Devices.Haptics.InputHapticsManager";
    private static readonly Guid ManagerStatics = new("7bb40f77-e187-5322-844e-aa58223c281a");
    private const ushort Align = 0x1013, Step = 0x1014;

    // The project targets an older Windows SDK. For supported devices, call
    // the Windows 11 Haptics Manager through its WinRT ABI on the input thread.
    internal static void Play(bool firm)
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 26100) || RoInitialize(0) < 0) return;
        try
        {
            if (WindowsCreateString(ManagerName, ManagerName.Length, out var className) < 0) return;
            try
            {
                if (RoGetActivationFactory(className, ManagerStatics, out var factory) < 0 || factory == 0) return;
                try
                {
                    // IInspectable occupies the first six slots. IsSupported,
                    // IsHapticDevicePresent and GetForCurrentThread follow it.
                    if (Method<IsSupported>(factory, 6)(factory, out var supported) < 0 || supported == 0 ||
                        Method<IsSupported>(factory, 7)(factory, out var present) < 0 || present == 0 ||
                        Method<GetManager>(factory, 8)(factory, out var manager) < 0 || manager == 0) return;
                    try { Method<SendWaveform>(manager, 9)(manager, firm ? Step : Align, 0, out _); }
                    finally { Marshal.Release(manager); }
                }
                finally { Marshal.Release(factory); }
            }
            finally { WindowsDeleteString(className); }
        }
        finally { RoUninitialize(); }
    }

    private static T Method<T>(nint instance, int slot) where T : Delegate =>
        Marshal.GetDelegateForFunctionPointer<T>(Marshal.ReadIntPtr(Marshal.ReadIntPtr(instance), slot * IntPtr.Size));

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate int IsSupported(nint instance, out byte result);

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate int GetManager(nint instance, out nint manager);

    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate int SendWaveform(nint instance, ushort waveform, ushort fallback, out byte sent);

    [DllImport("combase.dll", ExactSpelling = true)]
    private static extern int RoInitialize(uint kind);

    [DllImport("combase.dll", ExactSpelling = true)]
    private static extern void RoUninitialize();

    [DllImport("combase.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int WindowsCreateString(string text, int length, out nint value);

    [DllImport("combase.dll", ExactSpelling = true)]
    private static extern int WindowsDeleteString(nint text);

    [DllImport("combase.dll", ExactSpelling = true)]
    private static extern int RoGetActivationFactory(nint className, in Guid iid, out nint factory);
}
