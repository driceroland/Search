using System.Windows.Automation;
using System.Windows.Documents;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private readonly Dictionary<object, FrameworkElement> shortcutRows = [];
    private readonly Dictionary<Guid, FrameworkElement> shortcutSpaces = [];
    private readonly List<(AdornerLayer Layer, NumberHint Hint)> numberHints = [];
    private ModifierKeys? hintedModifiers;

    private sealed class NumberHint : Adorner
    {
        private readonly Border badge;

        internal NumberHint(FrameworkElement row, int number, ModifierKeys modifiers) : base(row)
        {
            IsHitTestVisible = false;
            var text = Design.Text(number.ToString(), "Ink", 11);
            text.FontWeight = FontWeights.Medium;
            text.TextAlignment = TextAlignment.Center;
            text.VerticalAlignment = VerticalAlignment.Center;
            Typography.SetNumeralAlignment(text, FontNumeralAlignment.Tabular);
            if (!SystemParameters.HighContrast) text.Opacity = .65;
            badge = new Border { Child = text };
            AutomationProperties.SetName(badge, (modifiers == Ctrl ? "Ctrl+" : "Ctrl+Alt+") + number);
            AddVisualChild(badge);
        }

        protected override int VisualChildrenCount => 1;
        protected override Visual GetVisualChild(int index) => index == 0 ? badge : throw new ArgumentOutOfRangeException(nameof(index));
        protected override Size MeasureOverride(Size constraint)
        {
            badge.Measure(new Size(15, 15));
            return AdornedElement.RenderSize;
        }
        protected override Size ArrangeOverride(Size size)
        {
            badge.Arrange(new Rect(Math.Max(0, size.Width - 17), Math.Max(0, (size.Height - 15) / 2), 15, 15));
            return size;
        }
    }

    private void ClearHints()
    {
        foreach (var (layer, hint) in numberHints)
        {
            ReservePullRequestShortcut(hint.AdornedElement, false);
            layer.Remove(hint);
        }
        numberHints.Clear();
        hintedModifiers = null;
    }

    private void ResetShortcutRows()
    {
        ClearHints();
        shortcutRows.Clear();
        shortcutSpaces.Clear();
    }

    private int CountSharedTargets => PrivateWindow || browser.HidesPins || Prefs.TabKeyPins == TabKeyPins.None ? 0 : Library.SharedPins.Count;
    private IReadOnlyList<Browser.NumberTarget> TabTargets() =>
        browser.NumberedTabs(tab => web.GetValueOrDefault(tab.Id)?.Core?.IsSuspended == true);

    internal IReadOnlyDictionary<object, int> ShortcutNumbers(ModifierKeys held)
    {
        var numbers = new Dictionary<object, int>();
        if (!Prefs.ShowsTabShortcuts) return numbers;
        var spacesFirst = Prefs.UsesSpaces && Prefs.SpacesOnControl;
        if (held == (spacesFirst ? Ctrl | Alt : Ctrl))
        {
            var tabs = TabTargets();
            var shared = CountSharedTargets;
            var count = shared + tabs.Count;
            for (var n = 1; n <= Math.Min(count, 9); n++)
            {
                var slot = Browser.NumberIndex(n, count);
                object key = slot < shared ? Library.SharedPins[slot].Url : tabs[slot - shared].Id;
                numbers.TryAdd(key, n);
            }
        }
        else if (Prefs.UsesSpaces && !PrivateWindow && held == (spacesFirst ? Ctrl : Ctrl | Alt))
        {
            for (var i = 0; i < Math.Min(9, SpaceRows.Count); i++)
            {
                if (Prefs.Shortcuts.ContainsKey("spaces." + (i + 1))) continue;
                numbers[SpaceRows[i].Id] = i + 1;
            }
        }
        return numbers;
    }

    internal int NumberHintsShowing => numberHints.Count;
    internal void UpdateHints(ModifierKeys held)
    {
        if (hintedModifiers == held) return;
        ClearHints();
        if (cyclingRecent || !Prefs.ShowsTabShortcuts || held != Ctrl && held != (Ctrl | Alt)) return;
        hintedModifiers = held;
        foreach (var (id, number) in ShortcutNumbers(held))
        {
            var anchor = shortcutRows.GetValueOrDefault(id) ??
                (id is Guid key ? shortcutSpaces.GetValueOrDefault(key) : null);
            if (anchor?.IsVisible != true || AdornerLayer.GetAdornerLayer(anchor) is not { } layer) continue;
            var hint = new NumberHint(anchor, number, held);
            layer.Add(hint);
            ReservePullRequestShortcut(hint.AdornedElement, true);
            numberHints.Add((layer, hint));
        }
    }

    private void RestoreHints()
    {
        if (!IsActive || !Prefs.ShowsTabShortcuts || !Keyboard.Modifiers.HasFlag(Ctrl)) return;
        _ = Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Loaded, () =>
        {
            if (IsActive && !closed) UpdateHints(Keyboard.Modifiers);
        });
    }
}
