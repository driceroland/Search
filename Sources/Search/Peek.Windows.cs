using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // Each stack belongs to its opener, including private openers. Only the
    // foreground WebView is attached to the panel, and none are serialized.
    private readonly Dictionary<Guid, List<TabPage>> peekStacks = [];
    private readonly Grid peekLayer = new() { Visibility = Visibility.Collapsed, ClipToBounds = true };
    private TabPage? peekInField;
    private TabPage? displayedPeek;
    private TextBlock? peekTitle;
    private PeekFan? peekFan;
    private Guid? peekFrom;
    internal TabPage? FrontPeek => peek;
    internal IReadOnlyList<TabPage> PeeksFor(Tab tab) =>
        peekStacks.TryGetValue(tab.Id, out var pages) ? pages : Array.Empty<TabPage>();

    internal void PeekLink(TabPage source, Uri target)
    {
        if (source != peek && (source.Tab != Active || !browser.Space.Tabs.Contains(source.Tab))) return;
        if (!Peek.IsWeb(target) || target.UserInfo.Length != 0) return;
        var page = new TabPage(this, app, new Tab { Url = target.AbsoluteUri, Private = source.Tab.Private },
            source.Profile, isPeek: true, inheritedProfile: source.Tab.Private ? null : source.RuntimeProfile);
        if (source.Tab.IsPin) source.PeekedLink = (target.IdnHost, DateTimeOffset.UtcNow);
        PushPeek(source, page);
    }

    internal bool FollowsPeek(TabPage source, Uri target) =>
        Prefs.PinsPeek && !Prefs.PinLinksOpenTabs && source.Tab.IsPin && Peek.IsWeb(target) &&
        source.PeekedLink is { } recent && DateTimeOffset.UtcNow - recent.At < TimeSpan.FromSeconds(3) &&
        Registrable.SameSite(recent.Host, target.IdnHost, Registrable.PublicSuffix);

    internal TabPage? OpenPeekPopup(TabPage source, Uri target, string profile)
    {
        if (source != peek && (peek != null || source.Tab != Active || !source.Tab.IsPin)) return null;
        var page = new TabPage(this, app, new Tab { Url = target.AbsoluteUri, Private = source.Tab.Private },
            source.Profile, isPeek: true, popup: true, inheritedProfile: profile);
        if (source.Tab.IsPin) source.PeekedLink = (target.IdnHost, DateTimeOffset.UtcNow);
        PushPeek(source, page);
        return page;
    }

    private void PushPeek(TabPage source, TabPage page)
    {
        page.WatchPeekEnter();
        var owner = source == peek ? peekFrom!.Value : source.Tab.Id;
        if (source != peek)
        {
            if (!Prefs.KeepPeeksOpen) CloseAllPeeks();
            else CloseStack(owner);
        }
        if (!peekStacks.TryGetValue(owner, out var pages)) peekStacks[owner] = pages = [];
        pages.Add(page);
        DismissOverlay();
        CloseDownloadsPopup();
        CloseExtensionPanel();
        if (libraryPanel != null)
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        }
        Front(owner, page);
        DrawChrome();
    }

    private void Front(Guid? owner, TabPage? page)
    {
        if (peek == page) return;
        CancelPageCapture();
        if (peekInField != null) DismissOverlay();
        if (findTerm != null) CloseFind();
        if (peek != null && !peek.IsDisposed)
        {
            peek.RememberPeekPreview();
            peek.HoldPeek(true);
        }
        DetachPeek();
        peek = page;
        peekFrom = owner;
        if (page == null) return;
        page.HoldPeek(false);
        ShowPeekPanel(page);
        if (!PeekMissionVisible) page.FocusPage();
    }

    private void DetachPeek()
    {
        if (displayedPeek?.View.Parent is Panel old) old.Children.Remove(displayedPeek.View);
        displayedPeek = null;
        peekTitle = null;
        peekFan = null;
        peekLayer.Children.Clear();
        peekLayer.Visibility = Visibility.Collapsed;
    }

    private void FollowPeeks()
    {
        if (PeekMissionVisible && !Prefs.PeekOverview) ClosePeekMission(animate: false);
        if (peekStacks.Count == 0) return;
        var active = Active?.Id;
        foreach (var id in peekStacks.Keys.ToArray())
        {
            if (!browser.Space.Tabs.Any(tab => tab.Id == id) ||
                !Prefs.KeepPeeksOpen && id != active) CloseStack(id);
        }
        if (active is { } front && peekStacks.TryGetValue(front, out var pages)) Front(front, pages[^1]);
        else if (peekFrom is { } from && !browser.Space.Panes.Contains(from)) Front(null, null);
    }

    private void ForgetPeek(TabPage page)
    {
        privateSites.Remove(page.Tab.Id);
        page.Dispose();
    }

    private void CloseStack(Guid owner)
    {
        if (!peekStacks.Remove(owner, out var pages)) return;
        if (owner == peekFrom)
        {
            if (peekInField != null) DismissOverlay();
            if (findTerm != null && !closed) CloseFind();
            DetachPeek();
            peek = null;
            peekFrom = null;
        }
        foreach (var page in pages) ForgetPeek(page);
        RefreshPeekMission();
    }

    private void ClosePeek()
    {
        if (peekFrom is { } owner) CloseStack(owner);
    }

    private void CloseAllPeeks(bool dismissMission = true)
    {
        if (dismissMission && !closed && PeekMissionVisible) DismissOverlay();
        foreach (var id in peekStacks.Keys.ToArray()) CloseStack(id);
    }

    private void RemovePeek(TabPage page, bool keep = false)
    {
        var stack = peekStacks.FirstOrDefault(entry => entry.Value.Contains(page));
        if (stack.Value == null) return;
        stack.Value.Remove(page);
        if (stack.Value.Count == 0) peekStacks.Remove(stack.Key);
        if (page == peek)
        {
            if (peekInField != null) DismissOverlay();
            if (findTerm != null) CloseFind();
            DetachPeek();
            peek = null;
            peekFrom = null;
            if (stack.Value.Count > 0) Front(stack.Key, stack.Value[^1]);
        }
        else RefreshPeekFan();
        if (!keep) ForgetPeek(page);
        RefreshPeekMission();
    }

    private void DismissPeek()
    {
        if (peek == null) return;
        RemovePeek(peek);
        DrawChrome();
        (peek ?? ActivePage)?.FocusPage();
    }

    private void KeepPeek(bool beside)
    {
        if (peek is not { } page || browser.Space.Tabs.Find(tab => tab.Id == peekFrom) is not { } from) return;
        RemovePeek(page, keep: true);
        var tab = page.Tab;
        tab.OpenedFrom = from.Id;
        if (!tab.Private && !from.IsPin) tab.GroupId = from.GroupId;
        var list = browser.Space.Tabs;
        var at = Prefs.NewTabPosition switch
        {
            NewTabPlacement.End => list.Count,
            NewTabPlacement.Top => list.FindLastIndex(item => item.IsPin || item.GroupId != null) + 1,
            _ => list.IndexOf(from) + 1
        };
        if (tab.GroupId != null) at = list.FindLastIndex(item => item.GroupId == tab.GroupId) + 1;
        list.Insert(at, tab);
        web[tab.Id] = page;
        page.PromotePeek();
        if (!beside || !browser.PairTabs(from, tab, beside: true)) browser.Select(tab);
        DismissOverlay();
        Draw();
        (peek ?? page).FocusPage();
        app.Dirty();
    }

    private void ShowPeekPanel(TabPage target)
    {
        if (displayedPeek == target) return;
        DetachPeek();
        displayedPeek = target;
        peekLayer.Visibility = Visibility.Visible;
        peekLayer.Background = new SolidColorBrush(Color.FromArgb(56, 0, 0, 0));
        var panel = SidePanel();
        var knobs = new StackPanel();
        knobs.Children.Add(PeekKnob("\uE711", "Close peek", DismissPeek));
        knobs.Children.Add(PeekKnob("\uE8A7", "Open peek as tab", () =>
            KeepPeek(Keyboard.Modifiers.HasFlag(ModifierKeys.Alt))));
        var split = PeekKnob(SplitDirectionIcon(across: true, size: 13), "Open peek in Split View", () => KeepPeek(true));
        split.ToolTip = "Open peek in Split View (Ctrl+Alt+Enter)";
        knobs.Children.Add(split);
        if (Prefs.PeekOverview)
            knobs.Children.Add(PeekKnob(Symbols.Draw("rectangle.3.group", "Ink", 13), "Show all peeks", ShowPeekOverview));

        peekTitle = Design.Text(Address.Display(target.Tab.Url), "Muted", 12);
        var field = Design.Button(peekTitle, "Peek address", () => FocusAddress(true));
        field.Margin = new Thickness(4, 2, 4, 2);
        DockPanel.SetDock(field, Dock.Top);
        panel.Children.Add(field);
        if (target.View.Parent is Panel old) old.Children.Remove(target.View);
        var content = new Grid { ClipToBounds = true };
        content.Children.Add(target.View);
        panel.Children.Add(content);
        var surface = PeekSurface(panel, 13);
        AutomationProperties.SetAutomationId(surface, "PeekCard");
        AutomationProperties.SetName(surface, "Peek");
        peekFan = new PeekFan(surface, knobs);
        peekLayer.Children.Add(peekFan);
        RefreshPeekFan();
        WatchPeekLoad(target, content);
        AttachPeekPinch(content, target, peekFan);
    }

    private void RefreshPeekFan()
    {
        if (peekFan is not { } fan || peekFrom is not { } from || !peekStacks.TryGetValue(from, out var pages)) return;
        fan.SetBackCards(pages.Take(Math.Max(0, pages.Count - 1)).TakeLast(PeekFan.MaxDepth).Select(page =>
        {
            var card = PeekSurface(PeekPicture(page), 13);
            card.IsHitTestVisible = false;
            AutomationProperties.SetAutomationId(card, "PeekBehind");
            return card;
        }));
    }

    private static Button PeekKnob(string glyph, string label, Action click, double size = 28) =>
        PeekKnob(Design.Icon(glyph, "Ink", 11), label, click, size);

    private static Button PeekKnob(FrameworkElement icon, string label, Action click, double size = 28)
    {
        var button = Design.Button(icon, label, click, "Ground");
        button.Width = button.Height = button.MinHeight = size;
        button.Padding = new Thickness(0);
        button.Margin = new Thickness(0, 0, 0, 8);
        button.Tag = new CornerRadius(size / 2);
        Design.Use(button, Control.BorderBrushProperty, "Hairline");
        return button;
    }

    private static Border PeekSurface(FrameworkElement child, double radius)
    {
        var surface = new Border
        {
            Child = child, CornerRadius = new CornerRadius(radius), BorderThickness = new Thickness(1),
            ClipToBounds = true
        };
        Design.Use(surface, Border.BorderBrushProperty, "Hairline");
        Design.Use(surface, Border.BackgroundProperty, "Ground");
        surface.SizeChanged += (_, args) =>
        {
            var size = args.NewSize;
            var corner = Math.Min(radius, Math.Min(size.Width, size.Height) / 2);
            surface.Clip = new RectangleGeometry(new Rect(size), corner, corner);
        };
        return surface;
    }

    private void WatchPeekLoad(TabPage target, Grid content)
    {
        if (target.PeekReady) return;
        var wait = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(150) };
        Grid? skeleton = null;
        wait.Tick += (_, _) =>
        {
            if (target != displayedPeek || target.IsDisposed || target.PeekReady)
            {
                wait.Stop();
                if (skeleton != null) content.Children.Remove(skeleton);
                if (target == displayedPeek && !target.IsDisposed) target.RememberPeekPreview();
                return;
            }
            if (skeleton != null) return;
            skeleton = PeekSkeleton();
            content.Children.Add(skeleton);
            if (AnimatePeeks) skeleton.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1,
                TimeSpan.FromMilliseconds(150)) { FillBehavior = FillBehavior.Stop });
            wait.Interval = TimeSpan.FromMilliseconds(40);
        };
        content.Unloaded += (_, _) => wait.Stop();
        wait.Start();
    }

    private Grid PeekSkeleton()
    {
        var surface = new Grid { IsHitTestVisible = false, ClipToBounds = true };
        AutomationProperties.SetAutomationId(surface, "PeekSkeleton");
        Design.Use(surface, Panel.BackgroundProperty, "Ground");
        var bones = new StackPanel { Margin = new Thickness(30, 25, 30, 0), MaxWidth = 640 };
        surface.Children.Add(bones);
        Brush? sheen = null;
        if (AnimatePeeks && !SystemParameters.HighContrast && TryFindResource("Wash") is SolidColorBrush wash)
        {
            var light = Design.IsDark(Prefs.Look) ? (byte)0x39 : (byte)0xf8;
            var offset = new TranslateTransform();
            sheen = new LinearGradientBrush
            {
                MappingMode = BrushMappingMode.Absolute, StartPoint = new Point(-160, 0), EndPoint = new Point(0, 0),
                Transform = offset,
                GradientStops = { new GradientStop(wash.Color, 0),
                    new GradientStop(Color.FromRgb(light, light, light), .5), new GradientStop(wash.Color, 1) }
            };
            offset.BeginAnimation(TranslateTransform.XProperty,
                new DoubleAnimation(0, 800, TimeSpan.FromSeconds(1.45)) { RepeatBehavior = RepeatBehavior.Forever });
            surface.Unloaded += (_, _) => offset.BeginAnimation(TranslateTransform.XProperty, null);
        }
        Bar(1, 10, 30);
        Bar(.72, 20, 10);
        Bar(.46, 18, 19);
        Bar(.26, 10, 23);
        Bar(1, 125, 22);
        foreach (var width in new[] { 1, .97, .93, .98, .62 }) Bar(width, 8, 12);
        return surface;

        void Bar(double width, double height, double gap)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, gap), Height = height };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(width, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1 - width, GridUnitType.Star) });
            var bar = new Border { CornerRadius = new CornerRadius(Math.Min(height / 2, 9)) };
            if (sheen == null) Design.Use(bar, Border.BackgroundProperty, "Wash");
            else bar.Background = sheen;
            row.Children.Add(bar);
            bones.Children.Add(row);
        }
    }

    private void AttachPeekPinch(Grid content, TabPage target, PeekFan fan)
    {
        const double opens = .30;
        var spread = 0d;
        content.IsManipulationEnabled = true;
        content.ManipulationStarting += (_, args) =>
        {
            if (target != peek || target.PageScale > 1.001) { args.Cancel(); return; }
            spread = 0;
            args.Mode = ManipulationModes.Scale;
            args.ManipulationContainer = peekLayer;
        };
        content.ManipulationDelta += (_, args) =>
        {
            var scale = args.CumulativeManipulation.Scale;
            spread = (scale.X + scale.Y) / 2 - 1;
            fan.Pinch = Math.Clamp(spread / opens, 0, 1);
        };
        content.ManipulationCompleted += (_, _) =>
        {
            fan.Pinch = 0;
            if (target != peek || spread < opens) return;
            if (!AnimatePeeks) { KeepPeek(false); return; }
            var grow = new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(240))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
            };
            grow.Completed += (_, _) =>
            {
                if (target == peek && peekFan == fan && !PeekMissionVisible) KeepPeek(false);
            };
            fan.BeginAnimation(PeekFan.ExpansionProperty, grow);
        };
    }
}

internal sealed class PeekFan(Border page, StackPanel knobs) : Grid
{
    internal const int MaxDepth = 4;
    internal const double KnobLane = 38;
    internal static readonly DependencyProperty ExpansionProperty = DependencyProperty.Register(
        "Expansion", typeof(double), typeof(PeekFan),
        new FrameworkPropertyMetadata(0d, FrameworkPropertyMetadataOptions.AffectsMeasure));
    private double pinch;

    internal double Pinch
    {
        get => pinch;
        set { pinch = value; InvalidateMeasure(); }
    }

    internal void SetBackCards(IEnumerable<Border> cards)
    {
        if (Children.Count == 0)
        {
            Children.Add(page);
            Children.Add(knobs);
        }
        Children.RemoveRange(0, Children.Count - 2);
        var index = 0;
        foreach (var card in cards) Children.Insert(index++, card);
    }

    internal static Rect Frame(Size size, int depth, double pinch = 0, double expansion = 0)
    {
        var step = Math.Clamp(depth, 0, MaxDepth);
        var lane = Math.Min(KnobLane, size.Width * .2);
        var scale = (1 + .04 * pinch) * (1 - .02 * step);
        var width = Math.Clamp((size.Width * .82 - lane) * scale, 0, size.Width);
        var height = Math.Min(size.Height * .86 * scale, size.Height);
        var x = Math.Clamp(size.Width / 2 + lane * .55 - step * 15 - (width + lane * scale) / 2,
            0, Math.Max(0, size.Width - width - (step == 0 ? lane : 0)));
        var y = Math.Clamp((size.Height - height) / 2 + step * 15, 0, size.Height - height);
        return new Rect(x * (1 - expansion), y * (1 - expansion),
            width + (size.Width - width) * expansion, height + (size.Height - height) * expansion);
    }

    protected override Size MeasureOverride(Size size)
    {
        if (double.IsInfinity(size.Width) || double.IsInfinity(size.Height)) return new Size();
        Place(size, arrange: false);
        return size;
    }

    protected override Size ArrangeOverride(Size size)
    {
        Place(size, arrange: true);
        return size;
    }

    private void Place(Size size, bool arrange)
    {
        var expansion = (double)GetValue(ExpansionProperty);
        var top = Frame(size, 0, Pinch, expansion);
        var count = Children.Count - 2;
        for (var index = 0; index < count; index++)
            Place(Children[index], Frame(size, count - index, Pinch));
        Place(page, top);
        Place(knobs, new Rect(Math.Min(size.Width, top.Right + 7), top.Top,
            Math.Max(0, Math.Min(28, size.Width - top.Right - 7)), Math.Min(top.Height, 144)));
        knobs.Opacity = 1 - expansion;
        knobs.IsHitTestVisible = expansion == 0;

        void Place(UIElement item, Rect frame)
        {
            if (arrange) item.Arrange(frame);
            else item.Measure(frame.Size);
        }
    }
}

internal sealed partial class TabPage
{
    private string? peekEnterScriptId;
    private string PeekEnterKey => "search-peek-enter-" + inputChannel;

    internal void WatchPeekEnter() => control.CoreWebView2InitializationCompleted += async (_, args) =>
    {
        if (!args.IsSuccess || !IsPeek || Core is not { } core) return;
        var source = $$"""
            (() => {
              if (window !== window.top || !/^https?:$/.test(location.protocol)) return;
              const key = Symbol.for('Search.peekEnter');
              if (globalThis[key]) return;
              const lifetime = globalThis[key] = new AbortController();
              const send = chrome.webview.postMessage.bind(chrome.webview);
              addEventListener('keydown', e => {
                if (!e.isTrusted || e.defaultPrevented || e.repeat || e.isComposing || e.key !== 'Enter' ||
                    !e.ctrlKey || e.shiftKey || e.metaKey || document.designMode === 'on' ||
                    document.fullscreenElement || document.pointerLockElement || document.hidden) return;
                const path = e.composedPath();
                if (path.some(el => el.isContentEditable || el.matches?.('textarea, select, [role="textbox"]') ||
                    el.matches?.('input') && !/^(button|checkbox|color|file|hidden|image|radio|range|reset|submit)$/.test(el.type)))
                  return;
                e.preventDefault();
                send('{{PeekEnterKey}}:' + (e.altKey ? 'split' : 'tab'));
              }, {capture: true, signal: lifetime.signal});
            })()
            """;
        try
        {
            core.WebMessageReceived += PeekEnterMessage;
            var id = await core.AddScriptToExecuteOnDocumentCreatedAsync(source);
            if (disposed) return;
            if (!IsPeek)
            {
                core.RemoveScriptToExecuteOnDocumentCreated(id);
                return;
            }
            peekEnterScriptId = id;
            await Execute(source);
        }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
    };

    private void PeekEnterMessage(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (!IsPeek || heldPeek || disposed || !control.IsKeyboardFocusWithin ||
            !Uri.TryCreate(args.Source, UriKind.Absolute, out var from) || Source != from ||
            !Peek.IsWeb(from)) return;
        var message = args.WebMessageAsJson;
        var prefix = "\"" + PeekEnterKey + ":";
        if (message != prefix + "split\"" && message != prefix + "tab\"") return;
        var navigation = currentNavigationId;
        _ = control.Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (IsPeek && !heldPeek && !disposed && navigation == currentNavigationId && Source == from)
                owner.KeepPeekFromPage(this, message.EndsWith("split\"", StringComparison.Ordinal));
        });
    }

    private void StopPeekEnter(CoreWebView2 core)
    {
        core.WebMessageReceived -= PeekEnterMessage;
        if (peekEnterScriptId is not { } id) return;
        peekEnterScriptId = null;
        try { core.RemoveScriptToExecuteOnDocumentCreated(id); }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
        _ = Execute("globalThis[Symbol.for('Search.peekEnter')]?.abort()");
    }

    private bool heldPeek;
    private bool mutedBeforeHold;
    internal (string Host, DateTimeOffset At)? PeekedLink { get; set; }
    private (Uri From, Uri Target, double At)? pinLinkClick;
    private (ulong Id, Uri From)? pinLinkNavigation;

    private bool RoutePinNavigation(Uri target, CoreWebView2NavigationStartingEventArgs args)
    {
        if (!args.IsRedirected)
        {
            var click = pinLinkClick;
            pinLinkClick = null;
            pinLinkNavigation = null;
            // Associate only a trusted link's first request with the page where the click happened.
            // Script, address-bar and history navigations can also raise NavigationStarting.
            if (pending == null && args.IsUserInitiated && args.NavigationKind == CoreWebView2NavigationKind.NewDocument &&
                click is { } link && PopupGesture.Now - link.At <= 2 &&
                target.AbsoluteUri == link.Target.AbsoluteUri && Source?.AbsoluteUri == link.From.AbsoluteUri)
                pinLinkNavigation = (args.NavigationId, link.From);
        }

        if (pinLinkNavigation is not { } navigation || navigation.Id != args.NavigationId ||
            IsPeek || !Tab.IsPin || Tab != owner.Active || target.UserInfo.Length != 0) return false;
        var way = Peek.Route(target, navigation.From, false, app.Prefs.PinsPeek, app.Prefs.PinLinksOpenTabs);
        if (way == PinWay.Stays) return false;

        pinLinkNavigation = null;
        args.Cancel = true;
        _ = owner.Dispatcher.BeginInvoke(() =>
        {
            if (disposed || Tab != owner.Active) return;
            if (way == PinWay.Peek) owner.PeekLink(this, target);
            else if (!app.RouteLink(target, Tab)) owner.OpenPageLink(Tab, target, foreground: true, controlClick: false);
        });
        return true;
    }
    internal bool PeekReady => notice.Visibility == Visibility.Visible ||
        !Loading && (currentNavigationId != 0 || popup && initialization?.IsCompletedSuccessfully == true);

    internal void RememberPeekPreview()
    {
        if (PreviewImage == null) RememberPreview(overview: true);
        _ = CaptureBrowserPreview();
    }

    internal void HoldPeek(bool hold)
    {
        if (disposed || !IsPeek || heldPeek == hold) return;
        if (hold) mutedBeforeHold = Core?.IsMuted ?? Tab.Muted;
        heldPeek = hold;
        SetVisible(!hold);
        ApplyPeekHold();
    }

    private void ApplyPeekHold()
    {
        if (Core is not { } core) return;
        var hold = heldPeek;
        try
        {
            core.IsMuted = hold || mutedBeforeHold;
            core.PostWebMessageAsJson(hold ? """{"type":"holdPeek","hold":true}""" : """{"type":"holdPeek","hold":false}""");
        }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
    }

    internal void PromotePeek()
    {
        IsPeek = false;
        Tab.SoundChanged += PlayerSoundChanged;
        if (Core is { } core)
        {
            StopPeekEnter(core);
            Tab.PlayingAudio = core.IsDocumentPlayingAudio;
            PlayerSoundChanged();
            pinMode = null;
            UpdatePinMode();
            _ = UpdateDocumentScript();
        }
    }
}
