using System.Globalization;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void ManageSavedLoginForCurrentTab()
    {
        if (app.IsTest || !IsActive) return;
        if (ActivePage is { } page) page.ManageSavedLogin();
        else Status("Open a regular HTTPS tab to manage its saved login.");
    }

    internal async void FillSavedLoginForCurrentTab()
    {
        if (app.IsTest || !IsActive) return;
        if (ActivePage is { } page) await page.FillSavedLogin();
        else Status("Open a regular HTTPS tab to fill a saved login.");
    }

    internal bool ClearSearchLogins(string logicalProfile)
    {
        if (app.IsTest) return true;
        try
        {
            PasswordProofWindows.Shared.Proof.Invalidate();
            new WindowsSavedLoginStore(app.DataPath).Clear(App.ProfileName(logicalProfile));
            return true;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            return false;
        }
    }
}

internal sealed partial class TabPage
{
    private const string PasswordFillWorld = "Search Saved Logins";
    private readonly Dictionary<int, string> passwordFillContexts = [];
    private long passwordDocumentRevision;
    private ulong? passwordLoadedNavigation;
    private bool passwordCertificateError;
    private bool fillingSavedLogin;

    private sealed record SavedLoginDocument(CoreWebView2 Core, BrowserWindow Window, Tab Tab,
        long Revision, string Address, SavedLoginSite Site);

    private async Task InstallPasswordProof(CoreWebView2 core)
    {
        if (Tab.Private || IsPeek) return;
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextCreated").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var context = json.RootElement.GetProperty("context");
            if (context.GetProperty("name").GetString() == PasswordFillWorld &&
                context.TryGetProperty("uniqueId", out var unique) && unique.GetString() is { Length: > 0 } id)
                passwordFillContexts[context.GetProperty("id").GetInt32()] = id;
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextDestroyed").DevToolsProtocolEventReceived += (_, args) =>
        {
            using var json = JsonDocument.Parse(args.ParameterObjectAsJson);
            var root = json.RootElement;
            var context = root.GetProperty("executionContextId").GetInt32();
            if (passwordFillContexts.TryGetValue(context, out var saved) &&
                (!root.TryGetProperty("executionContextUniqueId", out var unique) || unique.GetString() == saved))
                passwordFillContexts.Remove(context);
        };
        core.GetDevToolsProtocolEventReceiver("Runtime.executionContextsCleared").DevToolsProtocolEventReceived += (_, _) =>
            passwordFillContexts.Clear();
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Runtime.enable", "{}");
            if (disposed) return;
            await core.CallDevToolsProtocolMethodAsync("Page.addScriptToEvaluateOnNewDocument",
                JsonSerializer.Serialize(new { worldName = PasswordFillWorld, source = PasswordFillFields }));
            if (disposed) return;
            core.NavigationStarting += (_, args) =>
            {
                if (!args.IsRedirected) passwordCertificateError = false;
                passwordDocumentRevision++;
            };
            core.SourceChanged += (_, _) => passwordDocumentRevision++;
            control.IsVisibleChanged += (_, _) => passwordDocumentRevision++;
            core.ServerCertificateErrorDetected += (_, _) =>
            {
                passwordCertificateError = true;
                passwordLoadedNavigation = null;
                passwordDocumentRevision++;
            };
            core.NavigationCompleted += (_, args) =>
            {
                if (args.NavigationId == currentNavigationId)
                    passwordLoadedNavigation = args.IsSuccess && !passwordCertificateError ? args.NavigationId : null;
            };
        }
        catch (Exception error) when (SavedLoginUnavailable(error)) { }
    }

    internal void ManageSavedLogin()
    {
        if (app.IsTest) return;
        var window = owner;
        if (PasswordDocument() is not { } target)
        {
            window.Status("Open a regular HTTPS tab to manage its saved login.");
            return;
        }

        var store = new WindowsSavedLoginStore(app.DataPath);
        SavedLoginDialog.Show(window, target.Site.Origin, store.Contains(target.Site), login =>
        {
            if (PasswordDocument() != target) return "The tab changed. Open this command again for the current site.";
            try
            {
                if (login is null) store.Remove(target.Site);
                else store.Save(target.Site, login);
                PasswordProofWindows.Shared.Proof.Invalidate();
                window.Status(login is null ? "Saved login removed." : "Login saved in Search.");
                return null;
            }
            catch (Exception error) when (SavedLoginUnavailable(error))
            {
                return login is null ? "Search couldn’t remove this login." : "Search couldn’t save this login.";
            }
        });
    }

    internal async Task FillSavedLogin()
    {
        if (app.IsTest || fillingSavedLogin) return;
        var window = owner;
        if (PasswordDocument() is not { } target)
        {
            window.Status("Open a regular HTTPS tab to fill a saved login.");
            return;
        }

        fillingSavedLogin = true;
        try
        {
            var store = new WindowsSavedLoginStore(app.DataPath);
            var result = await FillSavedLogin(target, PasswordProofWindows.Shared.Proof, store,
                isCurrent => PasswordProofWindows.Verify(window, target.Site.Origin, isCurrent));
            if (window.IsClosed || window.Active != target.Tab) return;
            window.Status(result switch
            {
                SavedLoginFillResult.Filled => "Saved login filled.",
                SavedLoginFillResult.VerificationFailed => "Windows Hello didn’t verify this fill.",
                SavedLoginFillResult.SiteChanged => "The page changed while Search was preparing to fill.",
                SavedLoginFillResult.Unavailable => "Use Manage saved login for this site to add a login.",
                _ => "Focus the password field in a sign-in form for this site and check that its fields are empty."
            });
        }
        catch (Exception error) when (SavedLoginUnavailable(error))
        {
            if (!window.IsClosed && window.Active == target.Tab) window.Status("Search couldn’t fill this saved login.");
        }
        finally
        {
            fillingSavedLogin = false;
        }
    }

    internal Task<SavedLoginFillResult> FillSavedLoginForSmoke(PasswordProof proof, ISavedLoginStore store, Func<Task<bool>> verify) =>
        app.IsTest && PasswordDocument() is { } target
            ? FillSavedLogin(target, proof, store, _ => verify())
            : Task.FromResult(SavedLoginFillResult.SiteChanged);

    private SavedLoginDocument? PasswordDocument()
    {
        if (disposed || !visible || !control.IsVisible || Loading || IsPeek || Tab.Private || owner.PrivateWindow ||
            owner.IsClosed || !owner.IsVisible || owner.WindowState == WindowState.Minimized ||
            owner.WebsitePopup || owner.LittlePreview || owner.Active != Tab ||
            passwordLoadedNavigation != currentNavigationId || Core is not { } core ||
            core.Profile.IsInPrivateModeEnabled || Source is not { } source ||
            SavedLoginSite.For(Profile, source, regular: true) is not { } site) return null;

        return new(core, owner, Tab, passwordDocumentRevision, source.AbsoluteUri, site);
    }

    private async Task<SavedLoginFillResult> FillSavedLogin(SavedLoginDocument target, PasswordProof proof,
        ISavedLoginStore store, Func<Func<bool>, Task<bool>> verify)
    {
        if (!store.Contains(target.Site)) return SavedLoginFillResult.Unavailable;
        var requireProof = app.Prefs.ProvePasswordFill;
        var token = Guid.NewGuid().ToString("N");
        var core = target.Core;
        var origin = target.Site.Origin;
        var context = await PasswordFillContext(core).WaitAsync(TimeSpan.FromSeconds(2));
        if (!StillHere()) return SavedLoginFillResult.SiteChanged;
        if (context is null || !await PasswordFillCall(core, context,
            "function (token, origin) { return globalThis.searchSavedLogins?.prepare(token, origin) === true; }",
            token, origin).WaitAsync(TimeSpan.FromSeconds(2))) return SavedLoginFillResult.FieldsChanged;

        return await proof.FillAsync(target.Site, target.Window, requireProof, StillHere,
            () => verify(StillHere), store, login => PasswordFillCall(core, context,
                "function (token, origin, sentAt, name, password) { " +
                "return globalThis.searchSavedLogins?.fill(token, origin, sentAt, name, password) === true; }",
                token, origin, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds().ToString(CultureInfo.InvariantCulture),
                login.UserName, login.Password).WaitAsync(TimeSpan.FromSeconds(2)));

        bool StillHere() => app.Prefs.ProvePasswordFill == requireProof && PasswordDocument() == target;
    }

    private async Task<string?> PasswordFillContext(CoreWebView2 core)
    {
        using var tree = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
        var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
        using var world = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
            JsonSerializer.Serialize(new { frameId, worldName = PasswordFillWorld })));
        return world.RootElement.TryGetProperty("executionContextId", out var id)
            ? passwordFillContexts.GetValueOrDefault(id.GetInt32()) : null;
    }

    private static async Task<bool> PasswordFillCall(CoreWebView2 core, string uniqueContextId,
        string functionDeclaration, params string[] arguments)
    {
        var reply = await core.CallDevToolsProtocolMethodAsync("Runtime.callFunctionOn", JsonSerializer.Serialize(new
        {
            uniqueContextId,
            functionDeclaration,
            arguments = arguments.Select(value => new { value }).ToArray(),
            returnByValue = true,
            silent = true
        }));
        using var json = JsonDocument.Parse(reply);
        return !json.RootElement.TryGetProperty("exceptionDetails", out _) &&
            json.RootElement.TryGetProperty("result", out var result) && result.TryGetProperty("value", out var value) &&
            value.ValueKind == JsonValueKind.True;
    }

    private static bool SavedLoginUnavailable(Exception error) =>
        error is IOException or UnauthorizedAccessException or ExternalException or InvalidOperationException or
            ArgumentException or KeyNotFoundException or JsonException or TimeoutException or CryptographicException;

    private const string PasswordFillFields = """
        (() => {
          if (window !== window.top || location.protocol !== 'https:' || !isSecureContext) return;
          const formElements = Object.getOwnPropertyDescriptor(HTMLFormElement.prototype, 'elements').get;
          const setValue = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
          let selected;

          function autocomplete(box) {
            return (box.getAttribute('autocomplete') ?? '').trim().toLowerCase()
              .replace(/^section-\S+\s+/, '').replace(/\s+webauthn$/, '');
          }

          function postsHere(action, method, target) {
            if (method?.toLowerCase() !== 'post' || (target && target.toLowerCase() !== '_self')) return false;
            const url = action ? URL.parse(action, document.baseURI) : URL.parse(location.href);
            return url?.protocol === 'https:' && url.origin === location.origin && !url.username && !url.password;
          }

          function canFill(box) {
            return box.getRootNode() === document && !box.hasAttribute('is') &&
              !box.matches(':disabled, :autofill') && !box.readOnly &&
              !box.closest('[inert], [aria-hidden="true"]') &&
              box.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
              box.getBoundingClientRect().width > 3 && box.getBoundingClientRect().height > 3;
          }

          function emptyCopy(box) {
            const probe = box.cloneNode(false);
            probe.required = true;
            return probe.validity.valueMissing ? probe : null;
          }

          function accepts(box, value) {
            if ((box.maxLength >= 0 && value.length > box.maxLength) || box.minLength > value.length) return false;
            const probe = emptyCopy(box);
            if (!probe) return false;
            setValue.call(probe, value);
            return probe.validity.valid;
          }

          function signIn(password) {
            if (!(password instanceof HTMLInputElement) || password !== document.activeElement ||
                password.type !== 'password' || !['', 'on', 'off', 'current-password'].includes(autocomplete(password)) ||
                !canFill(password) || !password.form) return null;
            const form = password.form;
            const action = form.getAttribute('action');
            const method = form.getAttribute('method');
            const target = form.getAttribute('target') ?? document.querySelector('base[target]')?.getAttribute('target');
            if (!postsHere(action, method, target)) return null;
            const controls = Array.from(formElements.call(form));
            const submits = controls.filter(box => box.type === 'submit').concat(
              Array.from(document.querySelectorAll('input[type="image"]')).filter(box => box.form === form));
            if (submits.some(box => !postsHere(box.getAttribute('formaction') ?? action,
                box.getAttribute('formmethod') ?? method, box.getAttribute('formtarget') ?? target))) return null;
            if (controls.filter(box => box instanceof HTMLInputElement && box.type === 'password').length !== 1 ||
                controls.some(box => autocomplete(box) === 'new-password')) return null;
            const textFields = controls.filter(box => box instanceof HTMLInputElement &&
              ['text', 'email', 'tel'].includes(box.type) && canFill(box));
            const explicitNames = textFields.filter(box => autocomplete(box) === 'username');
            const names = explicitNames.length ? explicitNames : textFields.filter(box =>
              ['', 'on', 'off', 'email'].includes(autocomplete(box)));
            return { form, name: names.length === 1 ? names[0] : null };
          }

          globalThis.searchSavedLogins = Object.freeze({
            prepare(token, origin) {
              selected = null;
              if (location.origin !== origin) return false;
              const password = document.activeElement;
              const fields = signIn(password);
              if (!fields || !emptyCopy(password)) return false;
              selected = { token, href: location.href, password: new WeakRef(password),
                form: new WeakRef(fields.form), name: fields.name ? new WeakRef(fields.name) : null };
              return true;
            },
            fill(token, origin, sentAt, name, password) {
              const picked = selected;
              selected = null;
              // A stalled renderer must discard a fill that Search has already timed out.
              if (!picked || Math.abs(Date.now() - Number(sentAt)) >= 2000 ||
                  picked.token !== token || picked.href !== location.href || location.origin !== origin)
                return false;
              const box = picked.password.deref();
              const fields = signIn(box);
              if (!fields || fields.form !== picked.form.deref() || !accepts(box, password)) return false;
              const nameBox = fields.name;
              if (name && (!nameBox || nameBox !== picked.name?.deref() || !accepts(nameBox, name))) return false;
              if (name) setValue.call(nameBox, name);
              setValue.call(box, password);
              // Leave input events and submission to the user and the site.
              return true;
            }
          });
        })();
        """;
}

internal static class SavedLoginDialog
{
    internal static void Show(Window owner, string origin, bool exists, Func<SavedLogin?, string?> change)
    {
        var title = exists ? "Manage saved login" : "Add saved login";
        var panel = new StackPanel { Margin = new Thickness(22) };
        var dialog = new Window
        {
            Owner = owner, Title = title, ShowInTaskbar = false, Content = panel, Width = 440,
            SizeToContent = SizeToContent.Height, ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterOwner
        };
        panel.Children.Add(new TextBlock { Text = origin, TextWrapping = TextWrapping.Wrap, FontWeight = FontWeights.SemiBold });
        panel.Children.Add(new TextBlock
        {
            Text = exists ? "Enter a new login to replace the saved one." : "Enter a login to save in this Search profile.",
            TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 8, 0, 14)
        });

        var name = new TextBox { MaxLength = 512, MinHeight = 28, VerticalContentAlignment = VerticalAlignment.Center };
        var password = new PasswordBox { MaxLength = 4096, MinHeight = 28, VerticalContentAlignment = VerticalAlignment.Center };
        AddField("_Username (optional)", name);
        AddField("_Password", password);
        var message = new TextBlock { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 8) };
        AutomationProperties.SetLiveSetting(message, AutomationLiveSetting.Polite);
        panel.Children.Add(message);

        var actions = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
        panel.Children.Add(actions);
        if (exists)
            AddButton("_Remove login", () =>
            {
                if (MessageBox.Show(dialog, "Remove the saved Search login for " + origin + "?", title,
                    MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes)
                    Complete(null);
            });
        AddButton("Cancel", () => dialog.Close()).IsCancel = true;
        AddButton(exists ? "Replace login" : "Save login", () =>
        {
            var login = new SavedLogin(name.Text, password.Password);
            if (login.IsValid) Complete(login);
            else SetMessage("Enter a password to save this login.");
        }).IsDefault = true;
        dialog.Loaded += (_, _) => name.Focus();
        dialog.Closed += (_, _) => password.Clear();
        dialog.ShowDialog();

        void Complete(SavedLogin? login)
        {
            if (change(login) is { } failure) SetMessage(failure);
            else dialog.Close();
        }

        void SetMessage(string text)
        {
            message.Text = text;
            System.Windows.Automation.Peers.UIElementAutomationPeer.CreatePeerForElement(message)?
                .RaiseAutomationEvent(System.Windows.Automation.Peers.AutomationEvents.LiveRegionChanged);
        }

        void AddField(string caption, Control input)
        {
            var label = new Label { Content = caption, Target = input, Padding = new Thickness(0, 0, 0, 4) };
            AutomationProperties.SetLabeledBy(input, label);
            panel.Children.Add(label);
            input.Margin = new Thickness(0, 0, 0, 10);
            panel.Children.Add(input);
        }

        Button AddButton(string label, Action click)
        {
            var button = new Button { Content = label, Padding = new Thickness(12, 4, 12, 4), Margin = new Thickness(5, 0, 0, 0) };
            button.Click += (_, _) => click();
            actions.Children.Add(button);
            return button;
        }
    }
}
