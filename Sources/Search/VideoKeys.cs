using System.Text.Json;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private readonly string mediaGate = "__searchPlayback" + Guid.NewGuid().ToString("N");
    private (AutoplayChoice Autoplay, bool Keys, string? AllowedHost)? currentMedia;

    // Chromium also handles native media keys. Honor its event result as well as a site's
    // own handlers, and restrict Search's fallback to real keys on the focused element.
    // Chromium's native controls can seek before keydown bubbles and take
    // Space on keyup. Count the jump from the original position. For Space,
    // use Search's fallback only if the focused player did not toggle itself.
    private static readonly string NativeKeys = VideoKeys.Script
        .Replace("window.addEventListener('keydown', (e) => {", """
            const starts = new WeakMap();
              let space;
              window.addEventListener('keydown', e => {
                if (!e.isTrusted || e.repeat) return;
                space = null;
                if (!window.__searchVideoKeysOff && e.target instanceof HTMLMediaElement &&
                    (e.key === 'ArrowLeft' || e.key === 'ArrowRight')) starts.set(e, e.target.currentTime);
              }, true);
              const listen = handle => {
                window.addEventListener('keydown', handle);
                window.addEventListener('keyup', e => {
                  if (!e.isTrusted || e.key !== ' ') return;
                  const down = space;
                  space = null;
                  if (down && down.media === e.target && down.paused === e.target.paused) handle(e);
                });
              };
              listen((e) => {
            """, StringComparison.Ordinal)
        .Replace("const media = e.target;", """
            const media = e.target;
                if (!e.isTrusted || media !== document.activeElement || media.isContentEditable || e.isComposing) return;
            """, StringComparison.Ordinal)
        .Replace("if (e.key === ' ' && !e.shiftKey) {", """
            if (e.key === ' ' && !e.shiftKey) {
                  if (e.type === 'keydown') {
                    if (!e.repeat) space = {media, paused:media.paused};
                    e.preventDefault();
                    return;
                  }
            """, StringComparison.Ordinal)
        .Replace("const to = media.currentTime +", "const to = (starts.get(e) ?? media.currentTime) +", StringComparison.Ordinal);

    private (AutoplayChoice Autoplay, bool Keys, string? AllowedHost) MediaSettings(Uri? address)
    {
        var choice = app.Prefs.Autoplay;
        var allowed = address != null && choice == AutoplayChoice.Muted && !Tab.Private &&
            Autoplay.ForPage(choice, address, Tab.Private, owner.Site(this, address)?.AllowAutoplay == true) == AutoplayChoice.All;
        return (choice, app.Prefs.VideoKeys, allowed ? address!.IdnHost : null);
    }

    private string MediaDocumentStart(Uri? location)
    {
        if (location == null || location.AbsoluteUri == Address.Blank)
            Uri.TryCreate(Tab.Url, UriKind.Absolute, out location);
        var settings = MediaSettings(location);
        currentMedia ??= settings;
        return MediaScript(settings);
    }

    // Only the exception for this document can reach it. A redirect or another frame
    // with a different host gets the global policy. Native WebView2 policy still applies.
    private string MediaScript((AutoplayChoice Autoplay, bool Keys, string? AllowedHost) settings)
    {
        var video = settings.Keys ? NativeKeys : "window.__searchVideoKeysOff = true;";
        var policy = JsonSerializer.Serialize(settings.Autoplay.ToString());
        var host = JsonSerializer.Serialize(settings.AllowedHost);
        return "\n;" + video + "\n" + $$"""
            ;(() => {
              const key = '{{mediaGate}}';
              const mode = location.hostname === {{host}} && /^https?:$/.test(location.protocol) ? 'All' : {{policy}};
              if (window[key]) { window[key].mode = mode; return; }
              const state = {mode, touched: false};
              window[key] = state;
              const interacted = e => {
                if (!e.isTrusted || e.defaultPrevented) return;
                if (e.type === 'keydown' && (e.ctrlKey || e.metaKey || e.altKey || e.isComposing ||
                  ['Escape','Shift','Tab','CapsLock','Control','Meta','Alt'].includes(e.key))) return;
                state.touched = true;
              };
              for (const type of ['pointerdown', 'touchend', 'click', 'keydown'])
                document.addEventListener(type, interacted, true);
              const check = e => {
                const media = e.target;
                if (state.touched || state.mode === 'All' || !(media instanceof HTMLMediaElement) || media.paused) return;
                if (state.mode === 'Muted' && (media.muted || media.volume === 0 ||
                    media.srcObject?.getAudioTracks?.().length === 0 ||
                    media.readyState >= 1 && media.audioTracks?.length === 0)) return;
                media.pause();
              };
              for (const type of ['play', 'playing', 'volumechange'])
                document.addEventListener(type, check, true);
            })();
            """;
    }

    internal void RefreshMediaSettings()
    {
        if (Core is not { IsSuspended: false } || Source is not { } address) return;
        var settings = MediaSettings(address);
        if (currentMedia == settings) return;
        currentMedia = settings;
        _ = RunOnMediaFrames(MediaScript(settings));
    }
}

internal sealed partial class BrowserWindow
{
    private void AddAutoplayChoice(StackPanel panel, TabPage target, Uri uri)
    {
        if (target.Tab.Private) return;
        var allow = new CheckBox { Content = "Allow auto-play with sound", IsChecked = Site(target, uri)?.AllowAutoplay == true };
        Design.Use(allow, Control.ForegroundProperty, "Ink");
        allow.Margin = new Thickness(0, 7, 0, 0);
        allow.IsEnabled = Autoplay.SiteSwitch(Prefs.Autoplay, uri, target.Tab.Private);
        if (!allow.IsEnabled) allow.ToolTip = "Only with Stop Media with Sound in Browsing settings.";
        void Changed(object sender, RoutedEventArgs args)
        {
            if (target.IsDisposed || target.Source?.IdnHost != uri.IdnHost ||
                !Autoplay.SiteSwitch(Prefs.Autoplay, uri, target.Tab.Private) ||
                Site(target, uri, create: true) is not { } site) return;
            site.AllowAutoplay = allow.IsChecked == true;
            app.AutoplayChanged(target.Profile, uri.IdnHost);
        }
        allow.Checked += Changed;
        allow.Unchecked += Changed;
        panel.Children.Add(allow);
    }

    internal void RefreshSitePlayback(string profile, string host)
    {
        foreach (var target in web.Values.Append(peek))
        {
            if (target == null || target.IsDisposed || target.Tab.Private || target.Profile != profile ||
                target.Source?.IdnHost != host) continue;
            target.RefreshMediaSettings();
            _ = target.UpdateDocumentScript();
        }
    }
}

internal sealed partial class App
{
    internal void AutoplayChanged(string profile, string host)
    {
        foreach (var window in windows.Where(window => !window.IsClosed)) window.RefreshSitePlayback(profile, host);
        Dirty();
    }
}
